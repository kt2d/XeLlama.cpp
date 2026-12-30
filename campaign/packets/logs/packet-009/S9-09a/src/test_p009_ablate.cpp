// [TAG_P009_ABLATE] packet-009 S9-09a host self-test for p009_ablate.hpp.
//
// MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY
//
// CPU-only (ggml host context to build ops; no SYCL device work). One scenario per
// process (env is parsed once into statics) - the runner exports env and checks rc.
//   scenario=off          : no P009_ABLATE -> OFF: startup silent, parse 0, skip_class
//                           always -1, note_boundary never arms.
//   scenario=fa           : census + P009_ABLATE=fa -> active, bits==32 (CLS_FA), only
//                           the fa mask slot set; pre-B1 nothing skips; note_boundary(0)
//                           must NOT arm; note_boundary(>=1) arms; then FA skips and no
//                           other class does (routing), arming is sticky.
//   scenario=fa_ws        : " FA , fa " -> trim + case-insensitive + dedup -> active.
//   scenario=fa_emptyfld  : "fa,,fa"    -> empty fields tolerated -> active.
//   bad* scenarios        : startup_check MUST abort -> rc=134 via the runner:
//     bad_lm_head / bad_copy / bad_idx_topk / bad_gdn_conv / bad_small / bad_unknown /
//     bad_no_token(",") / bad_mix(fa,copy) / bad_no_census / bad_with_skip(P009_SKIP=1)
//   scenario=bad_banner   : never reached (aborts in an earlier bad*) - the banner text
//     itself is asserted from the runner over the captured rc=134 logs.
#include "p009_ablate.hpp"

#include "ggml.h"

#include <cstdio>
#include <cstring>
#include <string>

static int g_fail = 0;
#define CHECK(cond, msg)                                                        \
    do {                                                                        \
        if (!(cond)) { ++g_fail; std::printf("FAIL: %s (%s:%d)\n", msg, __FILE__, __LINE__); } \
        else         { std::printf("ok: %s\n", msg); }                          \
    } while (0)

int main(int argc, char ** argv) {
    const std::string sc = argc > 1 ? argv[1] : "off";
    std::printf("[P009_ABLATE_TEST] scenario=%s\n", sc.c_str());

    // ---- startup_check: fail-CLOSED validation (bad* scenarios abort in here) ----
    p009_ablate::startup_check();
    std::printf("[P009_ABLATE_TEST] startup_check passed (active=%d bits=%d)\n",
                (int) p009_ablate::active(), p009_ablate::bits());

    if (sc == "off") {
        CHECK(!p009_ablate::active(), "inactive with no env");
        CHECK(p009_ablate::bits() == 0, "bits 0 when OFF");
        // note_boundary must not arm while OFF (and never with a zero row):
        p009_ablate::note_boundary(3);
        CHECK(!p009_ablate::armed().load(), "OFF: note_boundary does not arm");
        // skip_class inert for every op shape:
        ggml_init_params p{ /*mem_size*/ 1u << 20, /*mem_buffer*/ nullptr, /*no_alloc*/ false };
        ggml_context * ctx = ggml_init(p);
        ggml_tensor * q = ggml_new_tensor_4d(ctx, GGML_TYPE_F32, 128, 1, 1, 1);
        ggml_tensor * k = ggml_new_tensor_4d(ctx, GGML_TYPE_F16, 128, 256, 1, 1);
        ggml_tensor * v = ggml_new_tensor_4d(ctx, GGML_TYPE_F16, 128, 256, 1, 1);
        ggml_tensor * fa = ggml_flash_attn_ext(ctx, q, k, v, nullptr, 0.088f, 0.0f, 0.0f);
        CHECK(p009_ablate::skip_class(fa) == -1, "OFF: FA not skipped");
        ggml_free(ctx);
        return g_fail == 0 ? 0 : 1;
    }

    // ---- armed scenarios (fa / fa_ws / fa_emptyfld) ----
    CHECK(p009_ablate::active(), "active after valid P009_ABLATE");
    CHECK(p009_ablate::bits() == (1 << p007_census2::CLS_FA), "bits == 32 (CLS_FA bit only)");
    CHECK(p009_ablate::get().canonical == "fa", "canonical == \"fa\"");
    int n_set = 0;
    for (int i = 0; i < p007_census2::CLS_COUNT; ++i) {
        if (p009_ablate::get().mask[i]) {
            ++n_set;
            CHECK(i == p007_census2::CLS_FA, "only the CLS_FA mask slot is set");
        }
    }
    CHECK(n_set == 1, "exactly one class masked");

    // parse_mask direct checks (pure):
    {
        bool m[p007_census2::CLS_COUNT]; std::string can, err;
        CHECK(p009_ablate::parse_mask(nullptr, m, can, err) == 0, "parse(nullptr) = inactive");
        CHECK(p009_ablate::parse_mask("", m, can, err) == 0, "parse(\"\") = inactive");
        CHECK(p009_ablate::parse_mask(" FA ,fa,,fa", m, can, err) == 1,
              "parse trim/case/dedup/empty-fields = active");
        CHECK(can == "fa" && m[p007_census2::CLS_FA], "canonical/dedup exact");
        CHECK(p009_ablate::parse_mask("lm_head", m, can, err) == -1, "lm_head rejected");
        CHECK(err.find("owner ruling") != std::string::npos, "lm_head message names the ruling");
        CHECK(p009_ablate::parse_mask("copy", m, can, err) == -1, "copy rejected (R3)");
        CHECK(p009_ablate::parse_mask("idx_topk", m, can, err) == -1, "idx_topk rejected (R3/D4-3)");
        CHECK(p009_ablate::parse_mask("gdn_conv", m, can, err) == -1, "gdn_conv rejected (desk-closed)");
        CHECK(p009_ablate::parse_mask("small", m, can, err) == -1, "small rejected (desk-closed)");
        CHECK(p009_ablate::parse_mask(",", m, can, err) == -1, "\"(\".\",\") -> no valid token");
        CHECK(p009_ablate::parse_mask("zzz", m, can, err) == -1, "unknown token rejected");
    }

    // ---- B1 gate + class routing on real ggml ops ----
    ggml_init_params p{ /*mem_size*/ 1u << 20, /*mem_buffer*/ nullptr, /*no_alloc*/ false };
    ggml_context * ctx = ggml_init(p);
    ggml_tensor * q = ggml_new_tensor_4d(ctx, GGML_TYPE_F32, 128, 1, 1, 1);
    ggml_tensor * k = ggml_new_tensor_4d(ctx, GGML_TYPE_F16, 128, 256, 1, 1);
    ggml_tensor * v = ggml_new_tensor_4d(ctx, GGML_TYPE_F16, 128, 256, 1, 1);
    ggml_tensor * fa = ggml_flash_attn_ext(ctx, q, k, v, nullptr, 0.088f, 0.0f, 0.0f);

    ggml_tensor * ba = ggml_new_tensor_1d(ctx, GGML_TYPE_F32, 1024);
    ggml_tensor * bb = ggml_new_tensor_1d(ctx, GGML_TYPE_F32, 1024);
    ggml_tensor * cpy = ggml_cpy(ctx, ba, bb);

    ggml_tensor * kv  = ggml_new_tensor_2d(ctx, GGML_TYPE_F32, 8, 16);
    ggml_tensor * idx = ggml_new_tensor_1d(ctx, GGML_TYPE_I32, 1);
    ggml_tensor * gr  = ggml_get_rows(ctx, kv, idx);

    ggml_tensor * w  = ggml_new_tensor_2d(ctx, GGML_TYPE_F32, 1024, 64);  // ne[0]=1024 < LM_HEAD_MIN(65536)
    ggml_tensor * mv = ggml_mul_mat(ctx, w, ba);   // -> CLS_MV_F16 (not lm_head)

    CHECK(p007_census2::class_of(fa) == p007_census2::CLS_FA, "class_of(FA) == CLS_FA");

    // pre-B1: nothing may skip, at any node shape
    CHECK(!p009_ablate::armed().load(), "not armed before boundary");
    CHECK(p009_ablate::skip_class(fa) == -1, "pre-B1: FA NOT skipped");
    CHECK(p009_ablate::skip_class(cpy) == -1, "pre-B1: CPY not skipped");

    p009_ablate::note_boundary(0);
    CHECK(!p009_ablate::armed().load(), "zero-count row does NOT arm");
    p009_ablate::note_boundary(1);
    CHECK(p009_ablate::armed().load(), "B1: row with n_idx_topk>0 arms");

    CHECK(p009_ablate::skip_class(fa) == p007_census2::CLS_FA, "post-B1: FA skips (returns CLS_FA)");
    CHECK(p009_ablate::skip_class(cpy) == -1, "post-B1: CPY never skips (class not masked)");
    CHECK(p009_ablate::skip_class(gr)  == -1, "post-B1: GET_ROWS never skips");
    CHECK(p009_ablate::skip_class(mv)  == -1, "post-B1: MUL_MAT never skips");
    // sticky:
    p009_ablate::note_boundary(0);
    CHECK(p009_ablate::armed().load(), "arming is sticky (no disarm path)");
    CHECK(p009_ablate::skip_class(fa) == p007_census2::CLS_FA, "post-B1: FA still skips");

    ggml_free(ctx);
    std::printf("[P009_ABLATE_TEST] %s: %s (%d failures)\n", sc.c_str(), g_fail ? "FAIL" : "PASS", g_fail);
    return g_fail == 0 ? 0 : 1;
}
