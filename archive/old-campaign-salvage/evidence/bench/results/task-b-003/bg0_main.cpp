// bg0_main.cpp — TASK-B-003 BG-0 byte-face characterization.
//
// Contract: .workflow_doc/46_fa1_kv_byte_face.md §4 (P-B4-2: `*_ref` is the
// authoritative KV byte face; P-B8-3 binding). Four faces compared BYTE-EXACT
// against the authoritative *_ref bytes, per 34-B (q8_0) / 24-B (q5_1) block:
//   ref    = q8_0_block_ref / q5_1_block_ref (authoritative generator;
//            verbatim from xellama/tests/parity/op_parity_main.cpp:114-179)
//   asset  = launch_kv_write_q8_0/_q5_1 (campaign asset KvQ8K/KvQ5K, verbatim;
//            ne00=1024 face = same kernel over virtual 256-elt rows — the
//            kernel is per-32-block and layout-order-preserving, hence
//            byte-identical to any row split)
//   f0dev  = ggml_set_rows graph on libggml@ab789a246 SYCL backend
//            (production write lane: set_rows.cpp:359/:377 -> cpy.hpp convs)
//   f0cpu  = same graph on the ggml CPU backend
//            (x86-optimized quantize_row_q8_0/q5_1 face: ggml-cpu.c:270/:276
//             via ggml-cpu.cpp:448 SET_ROWS support)
// Matrix: {main, tie} x {q8_0,q5_1} x rows {1,4096,16384} x ne00 {256,1024}
// on one device per invocation (P-B7 windows: one measurement process).
// main data: gen_in(n, seed=5000, amp=2.0)  [002 magnitude face, 46_ §4.1]
// tie data : deterministic tie/edge sub-probe (46_ §4.1; derivation
//            pre-registered in 30_implement/TASK-B-003.md §2a BEFORE run).
// Output: CSV (--out) + stderr mismatch/class dumps (first diverging block).
//
// argv: --device B60|A770 --out file.csv [--only main|tie]
#include "bench/arms.h"
#include "kernels/ops.h"

#include "ggml.h"
#include "ggml-backend.h"
#include "ggml-alloc.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <cfloat>
#include <random>
#include <stdexcept>
#include <string>
#include <vector>

using namespace xellama;

// ---------------- authoritative *_ref face (verbatim op_parity_main L69-179)
static std::vector<float> gen_in(size_t n, uint64_t seed, float amp = 1.0f) {
    std::mt19937_64 rng(seed);
    std::uniform_real_distribution<float> u(-1.f, 1.f);
    std::vector<float> v(n);
    for (auto & x : v) x = u(rng) * amp * (1 + 3 * u(rng) * u(rng));
    return v;
}

static float cr_div(float x, float y) {
    uint32_t bx, by;
    std::memcpy(&bx, &x, 4); std::memcpy(&by, &y, 4);
    const uint32_t s = (bx ^ by) & 0x80000000u;
    const int ea = (int)((bx >> 23) & 0xFFu), eb = (int)((by >> 23) & 0xFFu);
    if (ea == 0 || eb == 0 || ea == 0xFF || eb == 0xFF) return x / y;
    const uint64_t mx = ((uint64_t)(bx & 0x7FFFFFu) | 0x800000u) << 26;
    const uint64_t my = ((uint64_t)(by & 0x7FFFFFu) | 0x800000u);
    uint64_t q = 0, r = 0;
    for (int i = 49; i >= 0; --i) {
        r = (r << 1) | ((mx >> (uint32_t)i) & 1u);
        if (r >= my) { r -= my; q |= 1ull << (uint32_t)i; }
    }
    uint32_t mant; int e;
    bool sticky, rnd;
    if (q >> 26) { mant = (uint32_t)(q >> 3); rnd = (q >> 2) & 1u;
                   sticky = (r != 0u) || ((q & 3u) != 0u); e = ea - eb + 127; }
    else         { mant = (uint32_t)(q >> 2); rnd = (q >> 1) & 1u;
                   sticky = (r != 0u) || ((q & 1u) != 0u); e = ea - eb + 126; }
    if (rnd && (sticky || (mant & 1u))) { ++mant; if (mant >> 24) { mant >>= 1; ++e; } }
    if (e <= 0 || e >= 255) return x / y;
    uint32_t out = s | ((uint32_t)e << 23) | (mant & 0x7FFFFFu);
    float f; std::memcpy(&f, &out, 4); return f;
}

// byte generator (authoritative face); dequant arrays not needed (byte contract)
static void q8_0_block_ref(const float * x, uint8_t bytes[34]) {
    float amax = 0.0f;
    for (int j = 0; j < 32; ++j) amax = std::fmax(amax, std::fabs(x[j]));
    const float d = cr_div(amax, 127.0f);
    const float id = d ? cr_div(1.0f, d) : 0.0f;
    sycl::half d16(d);
    std::memcpy(bytes, &d16, 2);
    for (int j = 0; j < 32; ++j) {
        const int8_t q = (int8_t)std::round((double)(x[j] * id));  // pin roundf
        bytes[2 + j] = (uint8_t)q;
    }
}
static void q5_1_block_ref(const float * x, uint8_t bytes[24]) {
    float mn = FLT_MAX, mx = -FLT_MAX;
    for (int j = 0; j < 32; ++j) { if (x[j] < mn) mn = x[j]; if (x[j] > mx) mx = x[j]; }
    const float d = cr_div(mx - mn, 31.0f);
    const float id = d ? cr_div(1.0f, d) : 0.0f;
    sycl::half d16(d), m16(mn);
    std::memcpy(bytes, &d16, 2); std::memcpy(bytes + 2, &m16, 2);
    uint32_t qh = 0; uint8_t qs[16];
    for (int j = 0; j < 16; ++j) {
        const float x0 = (x[j]      - mn) * id;
        const float x1 = (x[j + 16] - mn) * id;
        const uint8_t xi0 = (uint8_t)(x0 + 0.5f);   // pin trunc
        const uint8_t xi1 = (uint8_t)(x1 + 0.5f);
        qs[j] = (xi0 & 0x0F) | ((xi1 & 0x0F) << 4);
        qh |= ((xi0 & 0x10u) >> 4) << (j + 0);
        qh |= ((xi1 & 0x10u) >> 4) << (j + 16);
    }
    std::memcpy(bytes + 4, &qh, 4);
    std::memcpy(bytes + 8, qs, 16);
}

// ---------------------------------------- tie/edge probe (pre-registered)
// q8_0 class (a): amax = 127*2^e => d = 2^e and BOTH id faces (1/d and
// 127/amax) equal 2^-e exactly; tie elements x = ±(2k+0.5)*2^e (exact
// dyadic) give x*id = ±(2k+0.5): rint/half-to-even -> 2k (even side),
// roundf/half-away -> ±(2k+1). e grid {Q8_E}; k = 0..15, both signs.
// q8_0 class (a'): CPU-only deterministic sweep for amax where
// cr_div(127,amax) != cr_div(1, cr_div(amax,127)); blocks carry those amax.
// q5_1 class (c): mn = 0 or -13*step, exact max = mn + 31*step => d = step
// (2^s), id = 1/step exact; x0 == 31.5 exactly (element mn + 31.5*step),
// nextafter(31.5) edge, and a beyond-clamp construction (scan redefines d —
// records whether the clamp face is reachable/divergent at all).
static const int Q8_E[] = { -2, -3, -4, -6, -10, -16, 3 };
static const int Q5_S[] = { -2, -3, -4, -6, -10, 3 };

static std::vector<float> find_comp_diff_amax(size_t want, size_t & scanned) {
    std::vector<float> found;
    scanned = 0;
    for (int e = -20; e <= 10 && found.size() < want; ++e) {
        for (int m = 0; m < 512 && found.size() < want; ++m) {
            float amax = std::ldexp(127.0f * (1.0f + (float)m / 256.0f), e);
            if (!(amax > 0) || !std::isfinite(amax)) continue;
            ++scanned;
            const float d = cr_div(amax, 127.0f);
            const float idr = d ? cr_div(1.0f, d) : 0.0f;
            const float idp = amax != 0.0f ? cr_div(127.0f, amax) : 0.0f;
            uint32_t a, b; std::memcpy(&a, &idr, 4); std::memcpy(&b, &idp, 4);
            if (a != b) found.push_back(amax);
        }
    }
    return found;
}

static std::vector<float> tie_dataset(int rows, int ne00) {
    std::vector<float> x((size_t)rows * ne00, 0.0f);
    std::size_t scanned = 0;
    const std::vector<float> cd = find_comp_diff_amax(24, scanned);
    fprintf(stderr, "tie-probe: composition-diff sweep scanned=%zu found=%zu\n",
            scanned, cd.size());
    for (int r = 0; r < rows; ++r) {
        for (int b = 0; b < ne00 / 32; ++b) {
            float * xb = &x[(size_t)r * ne00 + (size_t)b * 32];
            const int p = (int)(((size_t)r * (ne00 / 32) + b) % 32);
            const int ev = (p / 4) % 7, var = p % 4;
            const int ev5 = (p / 4) % 6;   // Q5_S has 6 regimes (OOB fix r5)
            if (p < 28) {
                if (var < 2) {  // q8_0 class (a) tie block
                    const float e2 = std::ldexp(1.0f, Q8_E[ev]);   // 2^e
                    xb[0] = 127.0f * e2;                            // exact amax
                    for (int j = 1; j < 32; ++j) {
                        const int k = (j - 1) / 2;                  // 0..15
                        const float sgn = (var == 0)
                            ? ((j & 1) ? 1.0f : -1.0f)
                            : ((j & 1) ? -1.0f : 1.0f);
                        xb[j] = sgn * (float)(2 * k) * e2 + sgn * 0.5f * e2;
                    }
                } else {        // q5_1 class (c) clamp-edge block
                    const float step = std::ldexp(1.0f, Q5_S[ev5]);
                    const float mn = (var == 2) ? 0.0f : -13.0f * step;
                    for (int j = 0; j < 32; ++j) xb[j] = mn + step * (float)(j % 8);
                    xb[0] = mn;                               // exact min
                    xb[1] = mn + 31.0f * step;                // exact max -> d = step
                    xb[2] = mn + 31.5f * step;                // x0 == 31.5 exactly
                    xb[3] = mn + std::nextafterf(31.5f, FLT_MAX) * step;
                    xb[4] = mn + 32.5f * step;                // beyond-clamp face
                    xb[5] = mn + std::nextafterf(31.0f, 0.f) * step;  // below 31
                }
            } else if (!cd.empty()) {  // q8_0 class (a') id-composition block
                const float amax = cd[(size_t)(p - 28) % cd.size()];
                xb[0] = amax;
                for (int j = 1; j < 32; ++j)
                    xb[j] = ((j & 1) ? 0.5f : -0.75f) * amax * (float)(1 + (j % 5)) / 3.0f;
            }
            // else: all-zero block edge (d = 0 face on both lanes)
        }
    }
    return x;
}

// ------------------------------------------------------------- mismatch cls
static const char * cls_q8_0(int by, const float * xb, uint8_t got) {
    float amax = 0.0f;
    for (int j = 0; j < 32; ++j) amax = std::fmax(amax, std::fabs(xb[j]));
    const float d = cr_div(amax, 127.0f);
    const float idr = d ? cr_div(1.0f, d) : 0.0f;
    const float idp = amax != 0.0f ? cr_div(127.0f, amax) : 0.0f;
    uint32_t ar, ap; std::memcpy(&ar, &idr, 4); std::memcpy(&ap, &idp, 4);
    if (by < 2) return "dm";           // f16 d byte differs (CR-div face gap)
    const int j = by - 2;
    const float v = xb[j] * idr;
    if (v == std::floor(v) + 0.5f) return "a";        // exact-half tie
    if (ar != ap) {
        const float vp = xb[j] * idp;
        const uint8_t qp = (uint8_t)(int8_t)(int)std::nearbyint(vp);  // RNE = pin rint
        if (qp == got) return "a'";
        return "a'b";
    }
    return "b";                       // device mul/round divergence
}
static const char * cls_q5_1(int by, const float * xb) {
    float mn = FLT_MAX, mx = -FLT_MAX;
    for (int j = 0; j < 32; ++j) { if (xb[j] < mn) mn = xb[j]; if (xb[j] > mx) mx = xb[j]; }
    const float d = cr_div(mx - mn, 31.0f);
    const float id = d ? cr_div(1.0f, d) : 0.0f;
    if (by < 4) return "dm";
    if (by >= 8) {                     // qs byte j: nib lo=elem j, hi=elem j+16
        const int j = by - 8;
        const float x0l = (xb[j] - mn) * id;
        const float x0h = (xb[j + 16] - mn) * id;
        if (x0l >= 31.5f || x0h >= 31.5f) return "c";
        return "b";
    }
    for (int j = 0; j < 32; ++j) {     // qh bits: attribute to (c) if any in clamp
        const float x0 = (xb[j] - mn) * id;
        if (x0 >= 31.5f) return "c";
    }
    return "b";
}

// ------------------------------------------------------------------ ggml arm
struct F0Face {
    ggml_backend_dev_t dev = nullptr;
    ggml_backend_t be = nullptr;
    ggml_backend_t cpu = nullptr;
};
static F0Face init_f0(const std::string & dev_tag) {
    static std::once_flag load_once;
    std::call_once(load_once, [] { ggml_backend_load_all(); });
    F0Face f;
    const DeviceSpec & spec = device_by_tag(dev_tag);
    int matches = 0;
    for (size_t i = 0; i < ggml_backend_dev_count(); i++) {
        ggml_backend_dev_t d = ggml_backend_dev_get(i);
        if (ggml_backend_dev_type(d) != GGML_BACKEND_DEVICE_TYPE_GPU) continue;
        const char * desc = ggml_backend_dev_description(d);
        if (desc && std::strstr(desc, spec.name_part)) { f.dev = d; ++matches; }
    }
    if (matches != 1) throw std::runtime_error("expected exactly 1 ggml GPU for " + dev_tag);
    f.be = ggml_backend_dev_init(f.dev, nullptr);
    if (!f.be) throw std::runtime_error("gpu backend init failed");
    f.cpu = ggml_backend_init_by_type(GGML_BACKEND_DEVICE_TYPE_CPU, nullptr);
    if (!f.cpu) throw std::runtime_error("cpu backend init failed");
    return f;
}

// One ggml_set_rows graph (production op constructor; identity idx) executed
// directly on the target backend (ggml_backend_graph_compute — the same op
// dispatch the sched uses once a node is assigned; SYCL lane:
// ggml_sycl_compute -> ggml_sycl_op_set_rows; CPU lane: ggml_cpu_compute).
static bool set_rows_graph(ggml_backend_t be, ggml_type q, int ne00, int rows,
                           const std::vector<float> & xf,
                           std::vector<uint8_t> & out_bytes, std::string & err) {
    const size_t rs = ggml_row_size(q, ne00);
    // no_alloc=true defers tensor DATA to ggml_backend_alloc_ctx_tensors
    // (ggml-alloc.c:1142 assert); pool still holds tensor/graph metadata.
    ggml_init_params p{ /*mem_size=*/(size_t)8 << 20, nullptr, /*no_alloc=*/true };
    ggml_context * ctx = ggml_init(p);
    if (!ctx) { err = "ctx init failed"; return false; }
    bool ok = false;
    ggml_backend_buffer_t buf = nullptr;
    try {
        ggml_tensor * dst = ggml_new_tensor_2d(ctx, q, ne00, rows);
        ggml_tensor * src = ggml_new_tensor_2d(ctx, GGML_TYPE_F32, ne00, rows);
        ggml_tensor * idx = ggml_new_tensor_1d(ctx, GGML_TYPE_I64, rows);
        ggml_tensor * out = ggml_set_rows(ctx, dst, src, idx);
        ggml_cgraph * g = ggml_new_graph(ctx);
        ggml_build_forward_expand(g, out);
        buf = ggml_backend_alloc_ctx_tensors(ctx, be);
        if (!buf) err = "ctx tensors alloc failed";
        else {
            ggml_backend_tensor_set(src, xf.data(), 0, xf.size() * 4);
            std::vector<int64_t> ids(rows);
            for (int r = 0; r < rows; ++r) ids[r] = r;   // production k_idxs face
            ggml_backend_tensor_set(idx, ids.data(), 0, ids.size() * 8);
            ggml_status st = ggml_backend_graph_compute(be, g);
            if (st != GGML_STATUS_SUCCESS) err = "compute failed: " + std::to_string((int)st);
            else {
                out_bytes.resize((size_t)rows * rs);
                ggml_backend_tensor_get(out, out_bytes.data(), 0, out_bytes.size());
                ok = true;
            }
        }
    } catch (const std::exception & e) { err = std::string("exception: ") + e.what(); }
    if (buf) ggml_backend_buffer_free(buf);
    ggml_free(ctx);
    return ok;
}

// ------------------------------------------------------------------ cell run
static void dump_block(FILE * f, const char * face, const char * tname, const char * ds,
                       long long r, long long b, int by, const char * cls,
                       const float * xb,
                       const uint8_t * refb, const uint8_t * gotb, int rsz) {
    fprintf(f, "%s %s/%s r=%lld b=%lld by=%d cls=%s ref=", face, tname, ds, r, b, by, cls);
    for (int i = 0; i < rsz; ++i) fprintf(f, "%02x", refb[i]);
    fprintf(f, " got=");
    for (int i = 0; i < rsz; ++i) fprintf(f, "%02x", gotb[i]);
    fprintf(f, " x=");
    for (int j = 0; j < 32; ++j) { uint32_t u; std::memcpy(&u, &xb[j], 4); fprintf(f, "%08x", u); }
    fprintf(f, "\n");
}

// got vs authoritative want; flat block layout: block bi at bi*rsz,
// row r = bi/(ne00/32), block-in-row blk = bi%(ne00/32)
static void emit_face(FILE * fp, const char * ds, const char * face, const char * tname,
                      const std::string & dev, int rows, int ne00, int rsz, bool q8,
                      const std::vector<uint8_t> & got, const std::vector<uint8_t> & want,
                      const std::vector<float> & x) {
    uint64_t mm = 0;
    long long fr = -1, fb = -1, fby = -1;
    std::pair<const char *, uint64_t> cls[8];
    int ncls = 0;
    auto add_cls = [&](const char * t) {
        for (int i = 0; i < ncls; ++i) if (!strcmp(cls[i].first, t)) { ++cls[i].second; return; }
        if (ncls < 8) { cls[ncls] = { t, 1u }; ++ncls; }
    };
    for (size_t i = 0; i < want.size(); ++i) {
        if (got[i] == want[i]) continue;
        ++mm;
        const long long bi = (long long)(i / rsz), boff = (long long)(i % rsz);
        const long long r = bi / (ne00 / 32), blk = bi % (ne00 / 32);
        const float * xb = &x[(size_t)r * ne00 + (size_t)blk * 32];
        const char * t = q8 ? cls_q8_0((int)boff, xb, got[i]) : cls_q5_1((int)boff, xb);
        if (mm == 1) {
            fr = r; fb = blk; fby = boff;
        }
        // dump first mismatching block of EACH class in this cell
        bool seen = false;
        for (int i2 = 0; i2 < ncls; ++i2) if (!strcmp(cls[i2].first, t)) seen = true;
        if (!seen)
            dump_block(stderr, face, tname, ds, r, blk, (int)boff, t, xb,
                       &want[(size_t)bi * rsz], &got[(size_t)bi * rsz], rsz);
        add_cls(t);
    }
    char clbuf[256] = ""; size_t cp = 0;
    for (int i = 0; i < ncls; ++i)
        cp += snprintf(clbuf + cp, sizeof clbuf - cp, "%s:%llu;", cls[i].first,
                       (unsigned long long)cls[i].second);
    if (cp == 0) snprintf(clbuf, sizeof clbuf, "none");
    fprintf(fp, "%s,%s,%s,%s,%d,%d,%llu,%zu,%lld,%lld,%lld,%s,ok\n",
            ds, face, tname, dev.c_str(), rows, ne00,
            (unsigned long long)mm, want.size(), fr, fb, fby, clbuf);
}

// --------------------------------------------------------------------- main
int main(int argc, char ** argv) {
    std::string dev = "B60", out = "-";
    const char * only = nullptr;
    bool smoke = false;
    for (int i = 1; i < argc; ++i) {
        if (!strcmp(argv[i], "--device")) dev = argv[++i];
        else if (!strcmp(argv[i], "--out")) out = argv[++i];
        else if (!strcmp(argv[i], "--only")) only = argv[++i];
        else if (!strcmp(argv[i], "--smoke")) smoke = true;
    }
    sycl::device sdev;
    try { sdev = pick_device(dev); }
    catch (const std::exception & e) { fprintf(stderr, "device: %s\n", e.what()); return 2; }
    fprintf(stderr, "bg0: sycl device=%s driver=%s\n",
            sdev.get_info<sycl::info::device::name>().c_str(),
            sdev.get_info<sycl::info::device::driver_version>().c_str());
    F0Face f = init_f0(dev);
    fprintf(stderr, "bg0: f0 gpu-backend=%s buft=%s | cpu-backend=%s buft=%s\n",
            ggml_backend_name(f.be),
            ggml_backend_buft_name(ggml_backend_get_default_buffer_type(f.be)),
            ggml_backend_name(f.cpu),
            ggml_backend_buft_name(ggml_backend_get_default_buffer_type(f.cpu)));
    sycl::queue Q(sdev, sycl::property::queue::enable_profiling{});

    FILE * fp = stdout;
    if (out != "-") { fp = fopen(out.c_str(), "w");
        if (!fp) { fprintf(stderr, "open %s failed\n", out.c_str()); return 2; } }
    fprintf(fp, "dataset,face,type,device,rows,ne00,byte_mismatch,nbytes,first_mm_row,first_mm_blk,first_mm_byte,classes,status\n");

    const char * datasets[] = { "main", "tie" };
    const std::vector<int> rows_v = smoke ? std::vector<int>{ 1 } : std::vector<int>{ 1, 4096, 16384 };
    const std::vector<int> ne00_v = smoke ? std::vector<int>{ 256 } : std::vector<int>{ 256, 1024 };
    for (const char * ds : datasets) {
        if (only && strcmp(only, ds)) continue;
        for (int ty = 0; ty < 2; ++ty) {
            const char * tname = ty ? "q5_1" : "q8_0";
            const ggml_type q = ty ? GGML_TYPE_Q5_1 : GGML_TYPE_Q8_0;
            const int rsz = ty ? 24 : 34;
            const bool q8 = !ty;
            for (int rows : rows_v) {
                for (int ne00 : ne00_v) {
                    // authoritative expected bytes (generator = *_ref face)
                    std::vector<float> x = !strcmp(ds, "main")
                        ? gen_in((size_t)rows * ne00, 5000, 2.0f)
                        : tie_dataset(rows, ne00);
                    const size_t nblk = (size_t)rows * ne00 / 32;
                    std::vector<uint8_t> want(nblk * rsz);
                    for (size_t i = 0; i < nblk; ++i) {
                        if (q8) q8_0_block_ref(&x[i * 32], &want[i * rsz]);
                        else    q5_1_block_ref(&x[i * 32], &want[i * rsz]);
                    }
                    // face ref (authoritative identity record)
                    emit_face(fp, ds, "ref", tname, dev, rows, ne00, rsz, q8, want, want, x);
                    // face asset (device; verbatim launcher, virtual 256-elt rows)
                    {
                        std::string err;
                        const size_t xbytes = x.size() * 4;
                        float * dx = (float *) sycl::malloc_device(xbytes, Q);
                        uint8_t * dd = (uint8_t *) sycl::malloc_device(want.size(), Q);
                        if (dx && dd) {
                            Q.wait(); Q.memcpy(dx, x.data(), xbytes);
                            Q.wait();   // B60: drain uploads before launch (rc#28 rule)
                            KvWriteParams p{ dx, dd, rows * (ne00 / 256),
                                             256, 8 * rsz, 256 };
                            try {
                                if (q8) launch_kv_write_q8_0(Q, p);
                                else    launch_kv_write_q5_1(Q, p);
                                Q.wait();
                                std::vector<uint8_t> got(want.size());
                                Q.memcpy(got.data(), dd, got.size()); Q.wait();
                                emit_face(fp, ds, "asset", tname, dev, rows, ne00, rsz, q8, got, want, x);
                            } catch (const std::exception & e) { err = e.what(); }
                        } else err = "malloc_device failed";
                        if (dx) sycl::free(dx, Q);
                        if (dd) sycl::free(dd, Q);
                        if (!err.empty())
                            fprintf(fp, "%s,asset,%s,%s,%d,%d,,,,,,ERR:%s\n",
                                    ds, tname, dev.c_str(), rows, ne00, err.c_str());
                    }
                    // faces f0dev (SYCL lane) + f0cpu (CPU lane, x86 quant face)
                    for (int gpu = 1; gpu >= 0; --gpu) {
                        const char * face = gpu ? "f0dev" : "f0cpu";
                        std::vector<uint8_t> got;
                        std::string err;
                        bool ok = set_rows_graph(gpu ? f.be : f.cpu, q, ne00, rows, x, got, err);
                        if (!ok || got.size() != want.size())
                            fprintf(fp, "%s,%s,%s,%s,%d,%d,,,,,,ERR:%s\n",
                                    ds, face, tname, dev.c_str(), rows, ne00, err.c_str());
                        else emit_face(fp, ds, face, tname, dev, rows, ne00, rsz, q8, got, want, x);
                    }
                    fflush(fp);
                }
            }
        }
    }
    fprintf(stderr, "bg0: done device=%s\n", dev.c_str());
    return 0;
}
