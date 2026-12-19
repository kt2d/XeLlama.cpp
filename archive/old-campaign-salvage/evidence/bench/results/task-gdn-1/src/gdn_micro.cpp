// TASK-B-GDN-1 — gdn_micro: standalone microbench of the PIN GDN launch face vs
// roofline instruments (packet 25_task_packets/TASK-B-GDN-1.md §5). Scratch
// (single process; no model, no graph, no cache, no production linkage).
//
// FIDELITY (§5.2): the pin `gated_delta_net.cpp` is compiled VERBATIM into this
// binary via the #include below — the launch function is `static` at pin `:229`,
// so compiling the pin bytes in is the only fidelity-preserving route. The copy
// at ./gated_delta_net.cpp MUST be byte-identical to the pin anchor (sha256
// 37231c7f1fd3ec143edd295470ac7ec65c39616446785d7ccbc62ecbc29c6ad5); build_gdn1.sh
// re-verifies before compiling, Code Review verifies at §5.4a. The harness never
// copies launch math: grid/block/template selection (incl. the 1024-warp switch)
// lives exclusively in the pinned launch_gated_delta_net.
//
// Shapes/strides/instantiation: frozen by observation in
// evidence/gdn1-shapes-v1.md — S_v=128, H=48, H_k=16, K=1 (KDA=false, keep_rs=false),
// q/k contiguous, v a strided view (row 10240 floats) reproducing the qwen35
// conv_qkv_mix layout, beta/g contiguous [1,48,T,S], state [128,128,48,S],
// dst [128,48,T,S] (scores only). Production FUSED-CACHE face: state written to a
// dedicated cache row with state_slot_stride 0 — fusion matches at K=1 (observation
// chain frozen in gdn1-shapes-v1.md [U-7]); the dst tail is never touched.
//
// Modes (one process = one leg; sampler lifecycle is SCRIPT-owned, C-R3 item 1):
//   --mode gdn      timed GDN launches at the frozen face
//   --mode bwcopy   copy-bandwidth roofline instrument (pre-declared regions)
//   --mode flops    non-tuned f32 dot-product kernel (roofline FLOPS instrument)
//   --mode selfcheck  device/allocation face + 1 timed C1 launch (S-1 drill)
//
// NEVER does this binary spawn samplers, touch files outside --out, or read
// anything under /mnt/nvme/llama.cpp.
#include <algorithm>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cmath>
#include <string>
#include <vector>

// ---- PIN BODY: compiled verbatim (see header note; sha-checked at build) ----
#include "gated_delta_net.cpp"
// -----------------------------------------------------------------------------

// ggml-sycl info face (real, from the linked pin ggml-sycl library): used by the
// pinned launch for warp_size. NOTE (disclosed): ggml_sycl_get_device() is the
// backend TLS index (default 0); warp_size is 32 on BOTH production devices, so
// the launch math is device-identical here either way.
// (declared via common.hpp chain from the pin include)

static int64_t now_ns_ch() {
    return (int64_t)std::chrono::duration_cast<std::chrono::nanoseconds>(
               std::chrono::steady_clock::now().time_since_epoch()).count();
}

struct Opts {
    std::string mode = "gdn", dev = "B60", out = "/dev/stdout";
    long T = 2048, S = 1, K = 1;
    long warmup = 5, reps = 25;
    long seed = 20261214;
    double footprint = 0, mix = 0.40;
    long nflops = 1024;
};

static void die(const char *m) { fprintf(stderr, "GDNMICRO_DIE: %s\n", m); exit(2); }

static Opts parse(int argc, char **argv) {
    Opts o;
    for (int i = 1; i < argc - 1; i += 1) {
        std::string a = argv[i];
        auto next = [&]() { if (i + 1 >= argc) die("missing arg value"); return std::string(argv[++i]); };
        if (a == "--mode") o.mode = next();
        else if (a == "--device") o.dev = next();
        else if (a == "--out") o.out = next();
        else if (a == "--T") o.T = atol(next().c_str());
        else if (a == "--S") o.S = atol(next().c_str());
        else if (a == "--warmup") o.warmup = atol(next().c_str());
        else if (a == "--reps") o.reps = atol(next().c_str());
        else if (a == "--seed") o.seed = atol(next().c_str());
        else if (a == "--footprint") o.footprint = atof(next().c_str());
        else if (a == "--mix") o.mix = atof(next().c_str());
        else if (a == "--nflops") o.nflops = atol(next().c_str());
        else fprintf(stderr, "GDNMICRO_WARN unknown arg %s\n", a.c_str());
    }
    return o;
}

// deterministic host LCG fill (seed recorded per leg; identical across windows)
struct Lcg { uint64_t s; explicit Lcg(uint64_t seed) : s(seed ? seed : 1) {}
    double u01() { s = s * 6364136223846793005ULL + 1442695040888963407ULL;
                   return (double)(s >> 11) * (1.0 / 9007199254740992.0); } };

static sycl::queue make_queue(const std::string & name_sub) {
    auto devs = sycl::device::get_devices(sycl::info::device_type::gpu);
    for (auto & d : devs) {
        std::string nm = d.get_info<sycl::info::device::name>();
        if (nm.find(name_sub) != std::string::npos) {
            return sycl::queue(d, [](sycl::exception_list e) {
                for (auto & x : e) { fprintf(stderr, "GDNMICRO_ASYNC: %s\n",
                        std::current_exception() ? "exception" : "?"); }
            }, sycl::property::queue::enable_profiling());
        }
    }
    fprintf(stderr, "GDNMICRO_DIE device '%s' not found among GPUs\n", name_sub.c_str());
    exit(3);
}

// (No in-binary summary statistics: the verdict script recomputes median/p05/p95
// from the R rows — the binary only times, per re-computability discipline.)

// ----------------------------- GDN mode --------------------------------------
// Buffer plan reproducing the frozen production stride face (gdn1-shapes-v1 §2):
//   q,k : [128,16,T,S] contiguous
//   mix : [10240, T*S] f32; v_d = mix + 4096, sv1=128 sv2=10240 sv3=10240*T
//   g,beta : [1,48,T,S] contiguous (sb1=1 sb2=48 sb3=48T)
//   sin  : [128,128,48,S] contiguous (build_rs view of the state cache)
//   STATE FACE = production FUSED-CACHE face (observation-confirmed, shapes-v1
//     [U-7]): graph fusion matches at K=1 (gdn->non-OUTPUT + next-computed node is
//     the new_state->ssm_states_all CPY; dst ne {D, S, 1, 1} via
//     n_embd_s = ssm_d_state*ssm_d_inner = 786432 = D; llama-hparams.cpp:271;
//     ggml-sycl.cpp:6631-6697), so the kernel writes the final state to the
//     DEDICATED cache row and state_slot_stride = 0 (K=1, ggml-sycl.cpp:6696) --
//     NOT the dst tail. Buffer `dcache` mirrors that dedicated row. Kernel bytes,
//     grid/block/template and per-launch byte COUNTS are identical between the two
//     faces (only the state-write base pointer differs); disclosed choice:
//     measure the production face. `dcache` is a distinct buffer from `dsin`
//     (production may alias the same row for read+write on single-seq faces --
//     sub-2 % page-identity effect; frozen B(s) counts state 1R+1W per packet
//     §6.1 which matches distinct buffers).
static int run_gdn(sycl::queue & q, const Opts & o, FILE * f) {
    const int64_t T = o.T, S = o.S, H = 48, Hk = 16, Sv = 128;
    const int64_t nq = Hk * Sv * T * S;             // q/k elements
    const int64_t nmix = 10240 * T * S;             // conv_qkv_mix row width 10240
    const int64_t ngb = H * T * S;                  // g/beta
    const int64_t nst = H * Sv * Sv * S;            // state (in)
    const int64_t ndst = H * Sv * T * S;            // scores ONLY (fused face: no tail written)
    float *dq = (float *)sycl::malloc_device(nq * 4, q);
    float *dk = (float *)sycl::malloc_device(nq * 4, q);
    float *dmix = (float *)sycl::malloc_device(nmix * 4, q);
    float *dg = (float *)sycl::malloc_device(ngb * 4, q);
    float *db = (float *)sycl::malloc_device(ngb * 4, q);
    float *dsin = (float *)sycl::malloc_device(nst * 4, q);
    float *ddst = (float *)sycl::malloc_device(ndst * 4, q);
    float *dcache = (float *)sycl::malloc_device(nst * 4, q); // fused-cache dedicated row
    if (!dq || !dk || !dmix || !dg || !db || !dsin || !ddst || !dcache) die("device alloc failed");
    fprintf(stderr, "GDNMICRO_ALLOC q=%.1fMB mix=%.1fMB dst=%.1fMB state=%.1fMB cache=%.1fMB (MiB)\n",
            nq * 4 / 1048576.0, nmix * 4 / 1048576.0, ndst * 4 / 1048576.0, nst * 4 / 1048576.0,
            nst * 4 / 1048576.0);

    // deterministic fills into host scratch (bounded ranges; no NaN/inf paths)
    auto fill = [&](float *dst_d, size_t n, int kind) {
        std::vector<float> h(n);
        Lcg l((uint64_t)o.seed + kind * 7919ULL + (uint64_t)(T * 31 + S));
        for (size_t i = 0; i < n; i++) {
            double u = l.u01();
            h[i] = kind == 0 ? (float)(2.0 * u - 1.0)            // q,k,state-ish [-1,1)
                 : kind == 1 ? (float)(-8.0 * u)                  // g   [-8,0]
                 :            (float)u;                           // beta [0,1)
        }
        q.memcpy(dst_d, h.data(), n * 4).wait();
    };
    fill(dq, nq, 0);
    fill(dk, nq, 0);
    fill(dmix, nmix, 0);            // v region read at +4096; whole mix filled (production face:
                                    // neighbors hold live conv outputs; realistic DRAM)
    fill(dg, ngb, 1);
    fill(db, ngb, 2);
    fill(dsin, nst, 0);
    q.memset(ddst, 0, ndst * 4).wait();
    q.memset(dcache, 0, nst * 4).wait();

    // strides in FLOATS per the frozen table (pin impl passes float strides)
    const int64_t sq1 = 128, sq2 = 2048, sq3 = 2048 * T;
    const int64_t sv1 = 128, sv2 = 10240, sv3 = 10240 * T;
    const int64_t sb1 = 1, sb2 = 48, sb3 = 48 * T;
    const float scale = 1.0f / sqrtf((float)Sv);
    float * v_d = dmix + 4096;
    // FUSED-CACHE production face (see header): state_d = dedicated cache row base
    // (fused_state_cpy.data), slot_stride 0 at K=1 (ggml-sycl.cpp:6695-6696). The
    // kernel adds (sequence*H + h_idx)*S_v*S_v internally from this base.
    float * state_out_d = dcache;
    const int64_t slot_stride = 0;
    dpct::queue_ptr stream = &q;

    auto launch = [&]() {
        // PRODUCTION instantiation per gdn1-shapes-v1: <KDA=false, keep_rs=false>
        launch_gated_delta_net</*KDA=*/false, /*keep_rs_t=*/false>(
            dq, dk, v_d, dg, db, dsin, ddst, state_out_d,
            Sv, H, T, S, sq1, sq2, sq3, sv1, sv2, sv3, sb1, sb2, sb3,
            /*neqk1=*/Hk, /*rq3=*/1, scale, slot_stride, (int)o.K, stream);
    };

    for (long i = 0; i < o.warmup; i++) launch();
    q.wait_and_throw();

    for (long r = 0; r < o.reps; r++) {
        auto t0 = now_ns_ch();
        launch();
        q.wait();
        auto t1 = now_ns_ch();
        fprintf(f, "R,%ld,%.1f\n", r, (double)(t1 - t0));
    }
    sycl::free(dq, q); sycl::free(dk, q); sycl::free(dmix, q);
    sycl::free(dg, q); sycl::free(db, q); sycl::free(dsin, q); sycl::free(ddst, q);
    sycl::free(dcache, q);
    return 0;
}

// ----------------------------- bw_copy instrument ----------------------------
// Pre-declared region rule (gdn1-shapes-v1): write W = mix*F, read R = (1-w)*F,
// R >= W for the declared w=0.40. Copy region C = W (read src[0:W), write
// dst[0:W)); read-only region (R-W) consumed by an FMA reduction (one atomic
// per work group -> result printed). ONE kernel launch per timed rep.
// (float4 units; region sizes rounded up to 256 float4; F reported as the ACTUAL
// touched bytes recomputed from the rounded sizes and printed in the header.)

// D-f (record #33 lineage, fix act 2): local dpct-style 16 B `float4` for this
// region ONLY. Probe faces: no global `float4` exists in the pin tree or in
// dpct/helper.hpp (the pin uses qualified sycl::float4 elsewhere; the pinned
// kernel itself uses NO float4) — the bare uses below were a first-compile
// defect in this file. Mirror of dpct's non-MSVC face: exactly 4 floats at
// offsets 0/4/8/12, 16 B aligned (helper.hpp:53 __dpct_align__(16) ==
// __attribute__((aligned(16)))), dpct-style accessors. Trivially copyable:
// `dst[i] = src[i]` is ONE 16 B copy (region's write face), `.x().. .w()` read
// the four floats (read-only region face). Region byte sizes/rounding/address
// math are unchanged by this definition — the timed access pattern is identical
// to what these byte-specified regions always specified.
struct alignas(16) float4 {
    float e0, e1, e2, e3;
    float& x() { return e0; }
    float& y() { return e1; }
    float& z() { return e2; }
    float& w() { return e3; }
    float x() const { return e0; }
    float y() const { return e1; }
    float z() const { return e2; }
    float w() const { return e3; }
};
static_assert(sizeof(float4) == 16, "bw_copy unit must be 16 B");
static_assert(std::is_trivially_copyable<float4>::value, "16 B unit-copy semantics");

static int run_bwcopy(sycl::queue & q, const Opts & o, FILE * f) {
    const double F = o.footprint, w = o.mix;
    if (F < 1024 || w <= 0.0 || w > 0.5) die("bwcopy: bad footprint/mix (0<mix<=0.5)");
    size_t W = (size_t)(w * F), R = (size_t)((1.0 - w) * F);
    W = (W + 1023) & ~(size_t)1023; R = (R + 1023) & ~(size_t)1023;
    if (R < W) die("bwcopy: rounded regions invert");
    size_t ncp = W / 4, nro = (R - W) / 4;                 // float4 counts
    size_t nsrc4 = ncp + nro, ndst4 = ncp;
    float4 *src = (float4 *)sycl::malloc_device(nsrc4 * 16, q);
    float4 *dst = (float4 *)sycl::malloc_device(ndst4 * 16, q);
    // I-1 (instrument change, record #33 lineage, 2026-12-15 owner option (c)):
    // accumulator face double -> float. S-1 measured face: A770 exposes NO fp64
    // aspect (submit-time throw, verbatim recorded): the f64 landing buffer,
    // local tree, per-item accumulator and the group atomic ALL block A770.
    // ALL FOUR become f32; traffic, timers, one-atomic-per-work-group structure
    // and fixed halving-tree order UNCHANGED (dossier + faces: draft section 17).
    float *res = (float *)sycl::malloc_device(4, q);
    if (!src || !dst || !res) die("bwcopy alloc");
    q.memset(res, 0, 4).wait();
    // fill src deterministically (bounded time: strided memset pattern via memset is fine here)
    q.memset(src, 1, nsrc4 * 16).wait();

    const size_t gs = 256;
    size_t g = ((ncp + nro + gs - 1) / gs) * gs;
    // D-g fix (record #33 lineage, act 3; class (b) of draft §12.3, owner scope
    // = the :269 group reduction): per-work-group sum in local memory, FIXED
    // halving-tree order -> bit-deterministic group sum; the following
    // one-atomic-per-work-group line is UNCHANGED (frozen region structure).
    // 2026.2 libdevice has NO runtime local_accessor(range, nd_item, alloc_mode)
    // ctor (alloc_mode absent tree-wide); command-group-scope allocation is the
    // pin-proven pattern on this exact toolchain (local_accessor(range, cgh)
    // compiles into step-1 libggml-sycl: fwht.cpp:220, topk-radix.cpp:496), so
    // once() wraps submit() instead of the queue::parallel_for sugar. Timed
    // face unchanged: same single kernel launch, same nd_range, same copy/FMA
    // traffic; +1 KB local scratch per group (256 x f32, I-1; was 2 KB f64)
    // disclosed to CR.
    auto once = [&]() {
        q.submit([&](sycl::handler & cgh) {
            sycl::local_accessor<float, 1> part(sycl::range<1>(gs), cgh);
        cgh.parallel_for(sycl::nd_range<1>(g, gs), [=](sycl::nd_item<1> it) {
            size_t i = it.get_global_id(0);
            float acc = 0.f;
            if (i < ncp) {
                dst[i] = src[i];
            } else if (i < ncp + nro) {
                float4 x = src[i];
                // I-1: f32 accumulate (was (double)x.x() upcast); inputs ARE f32
                // elements — see draft §17 error model.
                acc = x.x() + x.y() + x.z() + x.w();
            }
            // D-g (replaced the never-compiling `sycl::reduce(sycl::this_group_of(...))`
            // line): fixed-order local halving tree; sycl::group_barrier(Group)
            // free function per group_barrier.hpp:24 (non-deprecated form).
            part[it.get_local_id()] = acc;
            sycl::group_barrier(it.get_group());
            for (size_t s = gs / 2; s > 0; s >>= 1) {
                if (it.get_local_id()[0] < s)
                    part[it.get_local_id()] += part[sycl::id<1>(it.get_local_id()[0] + s)];
                sycl::group_barrier(it.get_group());
            }
            acc = part[sycl::id<1>(0)];
            if (it.get_local_id(0) == 0) sycl::atomic_ref<float, sycl::memory_order::relaxed,
                sycl::memory_scope::device>(res[0]).fetch_add(acc);  // I-1: float (fp32 atomics are SYCL-mandatory; probe face §17)
            });
        }).wait();
    };
    for (long r = 0; r < o.reps; r++) {
        auto t0 = now_ns_ch();
        once();
        q.wait();
        auto t1 = now_ns_ch();
        fprintf(f, "R,%ld,%.1f\n", r, (double)(t1 - t0));
    }
    float hres; q.memcpy(&hres, res, 4).wait();  // I-1: f32 landing (printed via %g promotion)
    fprintf(stderr, "BWCOPY_RESULT res=%g bytes_touched=%zu (read=%zu write=%zu mix=%.4f)\n",
            hres, R + W, R, W, (double)W / (double)(R + W));
    sycl::free(src, q); sycl::free(dst, q); sycl::free(res, q);
    return 0;
}

// ----------------------------- flops_ref instrument --------------------------
// Naive f32 dot-product kernel C = A*B^T (one output element per work item; row
// A[i*N+k], col B^T[j*N+k] both coalesced; NO tiling / NO hints). Deliberately
// non-tuned (§6.1: conservative). F_ref = 2*N^3 exactly.
static int run_flops(sycl::queue & q, const Opts & o, FILE * f) {
    const size_t N = (size_t)o.nflops;
    float *A = (float *)sycl::malloc_device(N * N * 4, q);
    float *B = (float *)sycl::malloc_device(N * N * 4, q);
    float *C = (float *)sycl::malloc_device(N * N * 4, q);
    if (!A || !B || !C) die("flops alloc");
    { std::vector<float> h(N * N); Lcg l((uint64_t)o.seed + 42);
      for (size_t i = 0; i < N * N; i++) h[i] = (float)(2.0 * l.u01() - 1.0);
      q.memcpy(A, h.data(), N * N * 4).wait();
      for (size_t i = 0; i < N * N; i++) h[i] = (float)(2.0 * l.u01() - 1.0);
      q.memcpy(B, h.data(), N * N * 4).wait(); }
    const size_t gs = 256, g = ((N * N + gs - 1) / gs) * gs;
    auto once = [&]() {
        q.parallel_for(sycl::range<1>(g), [=](sycl::id<1> id) {
            size_t gid = id[0];
            if (gid >= N * N) return;
            size_t i = gid % N, j = gid / N;
            float acc = 0.f;
            for (size_t k = 0; k < N; k++) acc += A[i * N + k] * B[j * N + k];
            C[gid] = acc;
        }).wait();
    };
    once(); q.wait();
    for (long r = 0; r < o.reps; r++) {
        auto t0 = now_ns_ch();
        once();
        q.wait();
        auto t1 = now_ns_ch();
        fprintf(f, "R,%ld,%.1f\n", r, (double)(t1 - t0));
    }
    sycl::free(A, q); sycl::free(B, q); sycl::free(C, q);
    return 0;
}

// ----------------------------- selfcheck mode --------------------------------
// Device face + one tiny timed C1 leg (S-1 drill; allocations small; VRAM face
// comes from the leg sampler CSV + window attestations).
static int run_selfcheck(sycl::queue & q, Opts & o, FILE * f) {
    fprintf(stderr, "SELFCHECK device=%s\n",
            q.get_device().get_info<sycl::info::device::name>().c_str());
    fprintf(stderr, "SELFCHECK max_work_group=%u global_mem_GB=%.2f\n",
            q.get_device().get_info<sycl::info::device::max_work_group_size>(),
            q.get_device().get_info<sycl::info::device::global_mem_size>() / 1e9);
    o.T = 1; o.S = 1; o.warmup = 3; o.reps = 5;
    return run_gdn(q, o, f);
}

int main(int argc, char **argv) {
    Opts o = parse(argc, argv);
    sycl::queue q = make_queue(o.dev);
    FILE * f = fopen(o.out.c_str(), "w");
    if (!f) die("cannot open --out");
    fprintf(f, "H,mode,%s,device,%s,T,%ld,S,%ld,K,%ld,KDA,0,keep_rs,0,stateface,fused_cache,slot_stride,0,seed,%ld,warmup,%ld,reps,%ld,mix,%.4f,footprint,%.0f,nflops,%ld\n",
            o.mode.c_str(), o.dev.c_str(), o.T, o.S, o.K, o.seed, o.warmup, o.reps, o.mix,
            o.footprint, o.nflops);
    int rc = 0;
    if (o.mode == "gdn") rc = run_gdn(q, o, f);
    else if (o.mode == "bwcopy") rc = run_bwcopy(q, o, f);
    else if (o.mode == "flops") rc = run_flops(q, o, f);
    else if (o.mode == "selfcheck") rc = run_selfcheck(q, o, f);
    else rc = 2, fprintf(stderr, "GDNMICRO_DIE unknown mode\n");
    fflush(f);
    if (f != stdout) fclose(f);
    return rc;
}
