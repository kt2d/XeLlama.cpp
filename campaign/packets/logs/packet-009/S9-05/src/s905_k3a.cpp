// [TAG_P009] packet-009 S9-05 K3-A microbench: production-shape timing of the three
// CLS_IDX_TOPK ops {LIGHTNING_INDEXER, TOP_K, TOP_K_MASK} on the p009-probe build's
// ggml (same libggml* as the measurement server), via the real SYCL dispatch path.
// Shapes = shape_table.md formulas x hparams printed by the A0 load (passed as argv).
// Standalone per-op graphs isolate each op; the chain graph reproduces the production
// dependency (score -> top_k -> top_k_mask) and is the node-level primary number.
//
// MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY
//
// Usage: s905_k3a <d> <h> <top_k> <kpool> <scn>[,<scn>...]   scn = label:nt:n_pool
//   d      = hparams.indexer_head_size   (qwen35: KEY_LENGTH kv -> indexer_head_size)
//   h      = hparams.indexer_n_head
//   top_k  = hparams.indexer_top_k       (n_top_pool = min(n_pool, top_k/kpool))
//   kpool  = hparams.indexer_kpool       (>=2; tail_idxs = [kpool-1, nt])
// No P009_*/census env here (instruments inert); production FA env vars are irrelevant
// to these three ops and are NOT set (disclosed). Device = first GPU in the registry
// (name printed; disclosure: production runs tensor-split across both).
#include "ggml.h"
#include "ggml-backend.h"

#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

static int fail(const char * m) { std::fprintf(stderr, "K3A FAIL: %s\n", m); return 1; }

struct Timing { double median_us, min_us, mean_us; };

static Timing stats(std::vector<double> v) {
    std::sort(v.begin(), v.end());
    Timing t;
    t.median_us = v[v.size() / 2];
    t.min_us = v.front();
    double s = 0; for (double x : v) s += x;
    t.mean_us = s / v.size();
    return t;
}

int main(int argc, char ** argv) {
    if (argc != 6) {
        std::fprintf(stderr, "usage: s905_k3a <d> <h> <top_k> <kpool> label:nt:n_pool[,label:nt:n_pool...]\n");
        return 2;
    }
    const int64_t d = std::atoll(argv[1]);
    const int64_t h = std::atoll(argv[2]);
    const int64_t top_k = std::atoll(argv[3]);
    const int64_t kpool = std::atoll(argv[4]);
    if (d <= 0 || h <= 0 || top_k <= 0 || kpool < 2) { std::fprintf(stderr, "bad hparams (need kpool>=2)\n"); return 2; }

    ggml_backend_dev_t dev = nullptr;
    for (size_t i = 0; i < ggml_backend_dev_count(); ++i) {
        ggml_backend_dev_t dd = ggml_backend_dev_get(i);
        if (!dev && ggml_backend_dev_type(dd) == GGML_BACKEND_DEVICE_TYPE_GPU) dev = dd;
    }
    if (!dev) return fail("no GPU device");
    ggml_backend_t be = ggml_backend_dev_init(dev, nullptr);
    if (!be) return fail("backend init");
    std::printf("# K3A device=%s d=%lld h=%lld top_k=%lld kpool=%lld\n",
                ggml_backend_dev_name(dev), (long long) d, (long long) h, (long long) top_k, (long long) kpool);
    std::fflush(stdout);

    char * scns = strdup(argv[5]);
    for (char * tok = strtok(scns, ","); tok != nullptr; tok = strtok(nullptr, ",")) {
        // ---- parse scenario
        char lbl[64] = {0}; int nt_i = 0; long long np_i = 0;
        if (std::sscanf(tok, "%63[^:]:%d:%lld", lbl, &nt_i, &np_i) != 3) {
            std::fprintf(stderr, "bad scenario '%s'\n", tok); return 2;
        }
        const int64_t nt = nt_i, n_pool = np_i;
        const int64_t k = std::min<int64_t>(n_pool, top_k / kpool);
        const int64_t n_kv = kpool * n_pool;   // cells covered by the pool (disclosed approximation)

        ggml_init_params p{ /*mem_size*/ 16u << 20, /*mem_buffer*/ nullptr, /*no_alloc*/ true };
        ggml_context * ctx = ggml_init(p);

        ggml_tensor * q     = ggml_new_tensor_4d(ctx, GGML_TYPE_F32, d, h, nt, 1);
        ggml_tensor * kp    = ggml_new_tensor_4d(ctx, GGML_TYPE_F32, d, 1, n_pool, 1);
        ggml_tensor * w     = ggml_new_tensor_4d(ctx, GGML_TYPE_F32, h, nt, 1, 1);
        ggml_tensor * pmask = ggml_new_tensor_4d(ctx, GGML_TYPE_F16, n_pool, nt, 1, 1);
        ggml_tensor * keep  = ggml_new_tensor_4d(ctx, GGML_TYPE_F16, n_kv, 1, 1, 1);
        ggml_tensor * pidx  = ggml_new_tensor_2d(ctx, GGML_TYPE_I32, kpool, n_pool);
        ggml_tensor * tidx  = ggml_new_tensor_2d(ctx, GGML_TYPE_I32, kpool - 1, nt);
        ggml_tensor * score_in = ggml_new_tensor_4d(ctx, GGML_TYPE_F32, n_pool, nt, 1, 1);
        ggml_tensor * topk_in  = ggml_new_tensor_2d(ctx, GGML_TYPE_I32, k, nt);

        // graphs: per-op standalone (buffers as inputs) + production chain
        ggml_cgraph * g_idx  = ggml_new_graph(ctx);
        ggml_build_forward_expand(g_idx, ggml_lightning_indexer(ctx, q, kp, w, pmask));
        ggml_cgraph * g_top  = ggml_new_graph(ctx);
        ggml_build_forward_expand(g_top, ggml_top_k(ctx, score_in, (int) k));
        ggml_cgraph * g_mask = ggml_new_graph(ctx);
        ggml_build_forward_expand(g_mask, ggml_top_k_mask(ctx, keep, topk_in, score_in, pidx, tidx));
        ggml_cgraph * g_chain = ggml_new_graph(ctx);
        {
            ggml_tensor * sc = ggml_lightning_indexer(ctx, q, kp, w, pmask);
            ggml_tensor * tk = ggml_top_k(ctx, sc, (int) k);
            ggml_build_forward_expand(g_chain, ggml_top_k_mask(ctx, keep, tk, sc, pidx, tidx));
        }

        // ---- device binding (one buffer, manual offsets; smoke-precedent)
        size_t need = 0;
        for (ggml_tensor * t = ggml_get_first_tensor(ctx); t; t = ggml_get_next_tensor(ctx, t)) {
            if (t->view_src) continue;
            need += ggml_type_size(GGML_TYPE_F32); // slack for rounding, added per-tensor below
            need += ggml_backend_get_alignment(be) * 2;
            need += ggml_nbytes(t);
        }
        need += 1u << 20;
        ggml_backend_buffer_type_t buft = ggml_backend_get_default_buffer_type(be);
        ggml_backend_buffer_t buf = ggml_backend_buft_alloc_buffer(buft, need);
        if (!buf) { std::fprintf(stderr, "alloc fail (%zu bytes)\n", need); return 1; }
        char * base = (char *) ggml_backend_buffer_get_base(buf);
        const size_t align = ggml_backend_buffer_get_alignment(buf);
        size_t off = 0;
        for (ggml_tensor * t = ggml_get_first_tensor(ctx); t; t = ggml_get_next_tensor(ctx, t)) {
            if (t->view_src) continue;
            const size_t sz = ggml_backend_buffer_get_alloc_size(buf, t);
            if (ggml_backend_tensor_alloc(buf, t, base + off) != GGML_STATUS_SUCCESS) return fail("tensor_alloc");
            off = (off + sz + (align - 1)) & ~(align - 1);
        }
        for (ggml_tensor * t = ggml_get_first_tensor(ctx); t; t = ggml_get_next_tensor(ctx, t)) {
            if (t->view_src && ggml_backend_view_init(t) != GGML_STATUS_SUCCESS) return fail("view_init");
        }

        // ---- init inputs (bounded, in-range values)
        std::vector<float> fq((size_t) d * h * nt);
        for (size_t i = 0; i < fq.size(); ++i) fq[i] = 0.001f * (float) ((i * 1103515245u + 12345u) % 1000u);
        std::vector<float> fk((size_t) d * n_pool);
        for (size_t i = 0; i < fk.size(); ++i) fk[i] = 0.001f * (float) ((i * 214013u + 2531011u) % 1000u);
        std::vector<float> fw((size_t) h * nt, 0.088f);
        std::vector<ggml_fp16_t> fm((size_t) n_pool * nt), fkeep((size_t) n_kv, ggml_fp32_to_fp16(0.f));
        for (size_t i = 0; i < fm.size(); ++i) fm[i] = ggml_fp32_to_fp16(1.f);
        std::vector<int32_t> pi((size_t) kpool * n_pool), ti((size_t) (kpool - 1) * nt), tkv((size_t) k * nt);
        for (size_t i = 0; i < pi.size(); ++i) pi[i] = (int32_t) (i % n_pool);
        for (size_t i = 0; i < ti.size(); ++i) ti[i] = (int32_t) (i % n_pool);
        for (size_t i = 0; i < tkv.size(); ++i) tkv[i] = (int32_t) (i % n_pool);
        std::vector<float> fscore((size_t) n_pool * nt);
        for (size_t i = 0; i < fscore.size(); ++i) fscore[i] = 0.001f * (float) ((i * 16807u) % 1000u);

        ggml_backend_tensor_set(q, fq.data(), 0, sizeof(float) * fq.size());
        ggml_backend_tensor_set(kp, fk.data(), 0, sizeof(float) * fk.size());
        ggml_backend_tensor_set(w, fw.data(), 0, sizeof(float) * fw.size());
        ggml_backend_tensor_set(pmask, fm.data(), 0, sizeof(ggml_fp16_t) * fm.size());
        ggml_backend_tensor_set(keep, fkeep.data(), 0, sizeof(ggml_fp16_t) * fkeep.size());
        ggml_backend_tensor_set(pidx, pi.data(), 0, sizeof(int32_t) * pi.size());
        ggml_backend_tensor_set(tidx, ti.data(), 0, sizeof(int32_t) * ti.size());
        ggml_backend_tensor_set(score_in, fscore.data(), 0, sizeof(float) * fscore.size());
        ggml_backend_tensor_set(topk_in, tkv.data(), 0, sizeof(int32_t) * tkv.size());

        // ---- time
        const int64_t area = n_pool * nt;
        const int warm = (area > 4ll << 20) ? 10 : 3;
        const int iters = (area > 4ll << 20) ? 30 : (area > 1ll << 20 ? 60 : 120);
        struct G { const char * name; ggml_cgraph * g; } gs[4] = {
            { "lightning_indexer", g_idx }, { "top_k", g_top }, { "top_k_mask", g_mask }, { "chain3", g_chain },
        };
        for (auto & G : gs) {
            for (int i = 0; i < warm; ++i)
                if (ggml_backend_graph_compute(be, G.g) != GGML_STATUS_SUCCESS) {
                    std::fprintf(stderr, "compute fail %s (%s)\n", G.name, tok); return 1;
                }
            std::vector<double> ts;
            for (int i = 0; i < iters; ++i) {
                auto t0 = std::chrono::steady_clock::now();
                if (ggml_backend_graph_compute(be, G.g) != GGML_STATUS_SUCCESS) return fail("compute");
                auto t1 = std::chrono::steady_clock::now();
                ts.push_back(std::chrono::duration<double, std::micro>(t1 - t0).count());
            }
            Timing t = stats(std::move(ts));
            std::printf("K3A\t%s\tnt=%lld\tn_pool=%lld\tk=%lld\tn_kv=%lld\tgraph=%s\twarm=%d\titers=%d\tmedian_us=%.1f\tmin_us=%.1f\tmean_us=%.1f\n",
                        lbl, (long long) nt, (long long) n_pool, (long long) k, (long long) n_kv, G.name,
                        warm, iters, t.median_us, t.min_us, t.mean_us);
            std::fflush(stdout);
        }
        ggml_backend_buffer_free(buf);
        ggml_free(ctx);
    }
    ggml_backend_free(be);
    std::printf("K3A_OK\n");
    return 0;
}
