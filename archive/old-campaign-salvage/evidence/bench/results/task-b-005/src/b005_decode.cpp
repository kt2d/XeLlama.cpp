// TASK-B-005 / Gate B — D2 thin decode harness (semantics-preserving, out-of-tree).
// Links the pinned F1 fork libllama via the public API (oracle-arm pattern).
// No fork source change. Observes only what is host-visible:
//   O_s (host-outer), D_s (llama_process -> logits-on-host), per-step walls,
//   per-step thread CPU time.  DESIGN r1 §1.2/§2.1.
//
// Face (fixed by DESIGN r1 §6.3): -ngl 99 -sm tensor -dev SYCL0/SYCL1 -fa on
//   -ctk q8_0 -ctv q5_1 -b 4096 -ub 2048, n_threads default (6), no MTP.
//   -ts given via --ts a/b. ctx = depth + warmup + measure + slack (recorded).
//
// Build: icpx -O2 b005_decode.cpp -I<F1 install/include> -L<F1 install/lib> -Wl,-rpath-link=...
//        -lllama -lggml -o b005_decode   (runtime LD_LIBRARY_PATH selects F1 libs)
#include "llama.h"
#include "ggml-backend.h"

#include <cstdarg>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <ctime>
#include <algorithm>
#include <string>
#include <vector>

static long long mono_ns() {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (long long) ts.tv_sec * 1000000000LL + ts.tv_nsec;
}
static long long thread_cpu_ns() {
    struct timespec ts;
    clock_gettime(CLOCK_THREAD_CPUTIME_ID, &ts);
    return (long long) ts.tv_sec * 1000000000LL + ts.tv_nsec;
}
static long long epoch_ms() {
    struct timespec ts;
    clock_gettime(CLOCK_REALTIME, &ts);
    return (long long) ts.tv_sec * 1000LL + ts.tv_nsec / 1000000;
}
// deterministic fill tokens
static unsigned long long splitmix64(unsigned long long x) {
    x += 0x9e3779b97f4a7c15ULL;
    x = (x ^ (x >> 30)) * 0xbf58476d1ce4e5b9ULL;
    x = (x ^ (x >> 27)) * 0x94d049bb133111ebULL;
    return x ^ (x >> 31);
}
static void logk(const char * fmt, ...) {
    va_list ap;
    fprintf(stderr, "[%llu] ", (unsigned long long) epoch_ms());
    va_start(ap, fmt);
    vfprintf(stderr, fmt, ap);
    va_end(ap);
    fputc('\n', stderr);
    fflush(stderr);
}

int main(int argc, char ** argv) {
    const char * model_path = nullptr;
    const char * ts_spec    = "7/3";
    const char * tokens_out = nullptr;
    int depth = 4096, warmup = 16, measure = 300, slack = 64;
    unsigned long long seed = 42;

    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--model") && i + 1 < argc) model_path = argv[++i];
        else if (!strcmp(argv[i], "--ts") && i + 1 < argc) ts_spec = argv[++i];
        else if (!strcmp(argv[i], "--depth") && i + 1 < argc) depth = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--warmup") && i + 1 < argc) warmup = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--measure") && i + 1 < argc) measure = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--seed") && i + 1 < argc) seed = strtoull(argv[++i], nullptr, 10);
        else if (!strcmp(argv[i], "--tokens-out") && i + 1 < argc) tokens_out = argv[++i];
        else { fprintf(stderr, "bad arg %s\n", argv[i]); return 1; }
    }
    if (!model_path) { fprintf(stderr, "--model required\n"); return 1; }

    double a = 0, b = 0;
    if (sscanf(ts_spec, "%lf/%lf", &a, &b) != 2 || a <= 0 || b <= 0) {
        fprintf(stderr, "bad --ts\n"); return 1;
    }

    // stdout: timeline lines "STEP n t0 t1 t2 t3 c0 c1 c2 tok_in tok_out" (ns, CLOCK_MONOTONIC)
    // stderr: human log with epoch-ms stamps
    logk("HARNESS argv: %s --ts %s --depth %d --warmup %d --measure %d --seed %llu",
         model_path, ts_spec, depth, warmup, measure, seed);

    // ---- devices: two GPUs, enumeration order = SYCL0/SYCL1 face
    std::vector<ggml_backend_dev_t> gpus;
    for (size_t i = 0; i < ggml_backend_dev_count(); i++) {
        ggml_backend_dev_t d = ggml_backend_dev_get(i);
        ggml_backend_dev_props p;
        ggml_backend_dev_get_props(d, &p);
        logk("dev[%zu] type=%d name=%s device_id=%s", i, (int) p.type, p.name,
             p.device_id ? p.device_id : "NULL");
        if (p.type == GGML_BACKEND_DEVICE_TYPE_GPU) gpus.push_back(d);
    }
    if (gpus.size() != 2) {
        logk("ERR expected exactly 2 GPU devices, got %zu", gpus.size());
        return 3;
    }

    // ---- model load (F1 face params)
    const uint64_t t_load0 = mono_ns();
    auto mp = llama_model_default_params();
    std::vector<ggml_backend_dev_t> devs = { gpus[0], gpus[1], nullptr };
    mp.devices       = devs.data();
    mp.n_gpu_layers  = 99;
    mp.split_mode    = LLAMA_SPLIT_MODE_TENSOR;
    mp.main_gpu      = 0;
    std::vector<float> tsplit(llama_max_devices(), 0.0f);
    tsplit[0] = (float) (a / (a + b));
    tsplit[1] = (float) (b / (a + b));
    mp.tensor_split = tsplit.data();
    llama_model * model = llama_model_load_from_file(model_path, mp);
    if (!model) { logk("ERR model load failed"); return 4; }
    const uint64_t t_load1 = mono_ns();
    logk("LOAD_MS %.1f", (t_load1 - t_load0) / 1e6);

    // ---- context (F1 face)
    auto cp = llama_context_default_params();
    // M-3 correction (MEASUREMENT W0): recorded config face is n_threads 6
    // (anchor JSON face, §6.3); context default resolved 4 on this host.
    cp.n_threads       = 6;
    cp.n_threads_batch = 6;
    cp.n_ctx           = (uint32_t) (depth + warmup + measure + slack);
    cp.n_batch         = 4096;
    cp.n_ubatch        = 2048;
    cp.n_seq_max       = 1;
    cp.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_ENABLED;
    cp.type_k          = GGML_TYPE_Q8_0;
    cp.type_v          = GGML_TYPE_Q5_1;
    llama_context * ctx = llama_init_from_model(model, cp);
    if (!ctx) { logk("ERR ctx init failed"); return 5; }
    logk("CTX n_ctx=%u n_threads=%d n_threads_batch=%d (slack=%d)",
         cp.n_ctx, llama_n_threads(ctx), llama_n_threads_batch(ctx), slack);

    const llama_vocab * vocab = llama_model_get_vocab(model);
    const int32_t n_vocab = llama_vocab_n_tokens(vocab);

    // ---- fill to depth (fixed seed; chunks = n_batch)
    llama_batch_ext * batch = llama_batch_ext_init(ctx);
    if (!batch) { logk("ERR batch init"); return 6; }

    const uint64_t t_fill0 = mono_ns();
    llama_token cur = 1001; // replaced below by first fill token
    int32_t pos = 0;
    int rc = 0;
    for (int i = 0; i < depth; i++) {
        llama_token tok = (llama_token) (1000 + (long long) (splitmix64(seed + (unsigned long long) i) % (unsigned long long) (n_vocab - 1001)));
        int32_t idx = llama_batch_ext_add_token(batch, 0, tok);
        llama_pos p = (llama_pos) pos;
        llama_batch_ext_set_pos(batch, idx, &p);
        pos++;
        bool last = (i + 1 == depth) || ((i + 1) % 4096 == 0);
        if (i + 1 == depth) llama_batch_ext_set_output_logits(batch, idx, true);
        if (last) {
            rc = llama_process(ctx, LLAMA_PROCESS_TYPE_DECODE, batch);
            if (rc != 0) { logk("ERR fill process rc=%d at token %d", rc, i); return 7; }
            llama_batch_ext_clear(batch);
            if (i + 1 == depth) cur = tok;
        }
    }
    const uint64_t t_fill1 = mono_ns();
    logk("FILL_MS %.1f depth=%d", (t_fill1 - t_fill0) / 1e6);

    // first sampled token after fill (host-outer work of step 0 prep)
    llama_sampler * gr = llama_sampler_init_greedy();
    llama_token tok = llama_sampler_sample(gr, ctx, -1);
    llama_sampler_accept(gr, tok);

    // ---- decode loop with per-step timeline
    std::vector<float> w_med;
    std::vector<double> f_o;
    std::vector<llama_token> out_tokens;
    long long step_prev_end = mono_ns();
    for (int s = 0; s < warmup + measure; s++) {
        const llama_token in_tok = tok;
        const long long t0 = step_prev_end;
        const long long c0 = thread_cpu_ns();
        // batch prep (host-outer O part 1)
        llama_batch_ext_clear(batch);
        int32_t idx = llama_batch_ext_add_token(batch, 0, tok);
        llama_pos p = (llama_pos) pos;
        llama_batch_ext_set_pos(batch, idx, &p);
        llama_batch_ext_set_output_logits(batch, idx, true);
        pos++;
        const long long t1 = mono_ns();
        const long long c1 = thread_cpu_ns();
        rc = llama_process(ctx, LLAMA_PROCESS_TYPE_DECODE, batch);
        const long long t2a = mono_ns();
        float * logits = llama_get_logits_ith(ctx, 0); // logits-on-host
        const long long t2 = mono_ns();
        const long long c2 = thread_cpu_ns();
        if (rc != 0) { logk("ERR decode rc=%d step %d", rc, s); return 8; }
        if (!logits) { logk("ERR no logits step %d", s); return 9; }
        llama_token next = llama_sampler_sample(gr, ctx, -1); // sampling + detok class
        llama_sampler_accept(gr, next);
        const long long t3 = mono_ns();
        step_prev_end = t3;
        if (s >= warmup) {
            w_med.push_back((t3 - t0) / 1e6f);
            f_o.push_back((double) ((t1 - t0) + (t3 - t2)) / (double) (t3 - t0));
        }
        out_tokens.push_back(next);
        tok = next;
        printf("STEP %d %lld %lld %lld %lld %lld %lld %lld %d %d\n",
               s, t0, t1, t2, t3, c0, c1, c2, (int) in_tok, (int) next);
        if (s >= warmup && (s - warmup) % 50 == 0)
            logk("MEASURED %d/%d wall=%.1fms O=%.2f%%", s - warmup, measure,
                 (t3 - t0) / 1e6, 100.0 * f_o.back());
    }
    // proper token stream out
    if (tokens_out) {
        FILE * fp = fopen(tokens_out, "w");
        if (!fp) { logk("ERR tokens_out"); return 10; }
        for (auto t : out_tokens) fprintf(fp, "%d\n", (int) t);
        fclose(fp);
        logk("TOKENS_OUT %s n=%zu", tokens_out, out_tokens.size());
    }

    std::sort(w_med.begin(), w_med.end());
    double fsum = 0;
    for (auto v : f_o) fsum += v;
    printf("RUN walls_med_ms=%.2f O_frac_mean=%.5f n=%d LOAD_MS=%.1f FILL_MS=%.1f\n",
           w_med.empty() ? 0.0 : (double) w_med[w_med.size() / 2],
           f_o.empty() ? 0.0 : fsum / f_o.size(), (int) f_o.size(),
           (t_load1 - t_load0) / 1e6, (t_fill1 - t_fill0) / 1e6);
    logk("RUN DONE");

    llama_batch_ext_free(batch);
    llama_sampler_free(gr);
    llama_free(ctx);
    llama_model_free(model);
    return 0;
}
