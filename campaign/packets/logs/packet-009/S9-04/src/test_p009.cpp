// [TAG_P009] packet-009 S9-04 host self-test for p009_probe.hpp.
//
// MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY
//
// CPU-only (ggml CPU context; no SYCL device work). Scenario per process (env is parsed
// once per process into statics): the runner script exports the env and checks rc.
//   scenario=off      : no P009_* env -> mode OFF, startup_check silent pass, scan/skip
//                       inert, no sub file.
//   scenario=sub      : census + P009_CPY_SPLIT=<sub> -> sub lines + CHK line written;
//                       skip never fires (mode != SUBSKIP) even after B1 arming.
//   scenario=skip1    : + P009_SKIP=1 -> only P1 (gdn snapshot cpy) skips.
//   scenario=skip2    : + P009_SKIP=2 -> P1 + P2 + P3 skip; P4-classes (GET_ROWS/SET_ROWS)
//                       never skip.
//   scenario=bad*     : startup_check must abort (rc!=0 via runner) - see runner.
#include "p009_probe.hpp"

#include "ggml.h"

#include <cstdio>
#include <cstring>
#include <string>
#include <vector>
#include <fstream>

static int g_fail = 0;
#define CHECK(cond, msg)                                                        \
    do {                                                                        \
        if (!(cond)) { ++g_fail; std::printf("FAIL: %s (%s:%d)\n", msg, __FILE__, __LINE__); } \
        else         { std::printf("ok: %s\n", msg); }                          \
    } while (0)

static std::vector<std::string> lines_of(const char * path) {
    std::vector<std::string> out;
    std::ifstream f(path);
    std::string s;
    while (std::getline(f, s)) {
        out.push_back(s);
    }
    return out;
}

int main(int argc, char ** argv) {
    const std::string sc = argc > 1 ? argv[1] : "off";
    std::printf("[P009_TEST] scenario=%s\n", sc.c_str());

    // ---- startup_check: fail-CLOSED validation (abort scenarios end here) ----
    p009_probe::startup_check();
    std::printf("[P009_TEST] startup_check passed (mode=%d)\n", (int) p009_probe::cfg_mode());

    if (sc == "off") {
        CHECK(p009_probe::cfg_mode() == p009_probe::M_OFF, "mode OFF with no env");
        CHECK(p009_probe::sub_file() == nullptr, "no sub file when OFF");
        return g_fail == 0 ? 0 : 1;
    }
    if (sc == "buckets") {
        using namespace p009_probe;
        CHECK(bucket_of("cache_r_l0") == B_GDN_STATE, "cache_r_l -> gdn_state");
        CHECK(bucket_of("cache_s_l3") == B_GDN_STATE, "cache_s_l -> gdn_state");
        CHECK(bucket_of("cache_spk_l1") == B_GDN_STATE, "cache_spk -> gdn_state");
        CHECK(bucket_of("cache_spgb_l2") == B_GDN_STATE, "cache_spgb -> gdn_state");
        CHECK(bucket_of("cache_ple_r_l5") == B_GDN_STATE, "cache_ple_r -> gdn_state");
        CHECK(bucket_of("cache_rk_l0") == B_KVS, "cache_rk -> kvs (not gdn)");
        CHECK(bucket_of("cache_rv_l0") == B_KVS, "cache_rv -> kvs (not gdn)");
        CHECK(bucket_of("cache_k_l0") == B_KVS, "cache_k -> kvs");
        CHECK(bucket_of("cache_k_rot_l0") == B_KVS, "cache_k_rot -> kvs");
        CHECK(bucket_of("blk.0.attn_weight") == B_NAMED, "named non-cache -> named");
        CHECK(bucket_of("") == B_UNNAMED, "empty -> unnamed");
        CHECK(bucket_of(nullptr) == B_UNNAMED, "null -> unnamed");
        return g_fail == 0 ? 0 : 1;
    }

    // armed scenarios need a sub path
    const char * subpath = getenv("P009_CPY_SPLIT");
    CHECK(subpath != nullptr && subpath[0] != '\0', "P009_CPY_SPLIT set");
    CHECK(p009_probe::sub_file() != nullptr, "sub file created by startup_check");

    // ---- build a small graph mirroring the production copy classes ----
    // fork ggml_init_params: { mem_size, mem_buffer, no_alloc }
    ggml_init_params p{ /*mem_size*/ 1 << 20, /*mem_buffer*/ nullptr, /*no_alloc*/ false };
    ggml_context * ctx = ggml_init(p);

    ggml_tensor * big_a = ggml_new_tensor_1d(ctx, GGML_TYPE_F32, 8192);
    ggml_tensor * big_b = ggml_new_tensor_1d(ctx, GGML_TYPE_F32, 8192);
    ggml_tensor * cp_big = ggml_cpy(ctx, big_a, big_b);            // never skipped

    ggml_tensor * r_a = ggml_new_tensor_1d(ctx, GGML_TYPE_F32, 1);
    ggml_tensor * r_b = ggml_new_tensor_1d(ctx, GGML_TYPE_F32, 1);
    ggml_tensor * cp_1row = ggml_cpy(ctx, r_a, r_b);               // P2

    ggml_tensor * g_src = ggml_new_tensor_1d(ctx, GGML_TYPE_F32, 1024);
    ggml_tensor * g_dst = ggml_new_tensor_1d(ctx, GGML_TYPE_F32, 1024);
    ggml_set_name(g_dst, "cache_r_l3");
    ggml_tensor * cp_gdn = ggml_cpy(ctx, g_src, g_dst);            // P1

    ggml_tensor * kv = ggml_new_tensor_2d(ctx, GGML_TYPE_F32, 8, 16);
    ggml_set_name(kv, "cache_k_l0");
    ggml_tensor * idx = ggml_new_tensor_1d(ctx, GGML_TYPE_I32, 1);
    ggml_tensor * gr = ggml_get_rows(ctx, kv, idx);                // never skipped

    ggml_tensor * four = ggml_new_tensor_1d(ctx, GGML_TYPE_F32, 4);
    ggml_tensor * v1 = ggml_view_1d(ctx, four, 1, 0);
    ggml_tensor * ct_1row = ggml_cont(ctx, v1);                    // P3

    ggml_cgraph * gf = ggml_new_graph(ctx);
    ggml_build_forward_expand(gf, cp_big);
    ggml_build_forward_expand(gf, cp_1row);
    ggml_build_forward_expand(gf, cp_gdn);
    ggml_build_forward_expand(gf, gr);
    ggml_build_forward_expand(gf, ct_1row);

    // ---- scan + B1 gate + skip decisions ----
    p009_probe::scan_graph(7, 0, gf);

    // discover node indices dynamically: the fork's cgraph ALSO contains view nodes,
    // so positions are not the build order of the five ops above.
    int i_big = -1, i_1row = -1, i_gdn = -1, i_get = -1, i_cont = -1;
    {
        int ncpy = 0;
        const int nn = ggml_graph_n_nodes(gf);
        for (int i = 0; i < nn; ++i) {
            const ggml_tensor * nd = ggml_graph_node(gf, i);
            if (nd->op == GGML_OP_CPY) {
                if (ncpy == 0) { i_big  = i; } else if (ncpy == 1) { i_1row = i; } else { i_gdn = i; }
                ++ncpy;
            } else if (nd->op == GGML_OP_GET_ROWS && i_get  < 0) { i_get  = i; }
            else if (nd->op == GGML_OP_CONT       && i_cont < 0) { i_cont = i; }
        }
    }
    CHECK(i_big >= 0 && i_1row >= 0 && i_gdn >= 0 && i_get >= 0 && i_cont >= 0,
          "all five op nodes found in graph (3 CPY / 1 GET_ROWS / 1 CONT)");

    // pre-B1: nothing may skip, at any level
    CHECK(!p009_probe::skip_node(gf, i_gdn), "pre-B1: gdn cpy not skipped");
    CHECK(!p009_probe::skip_node(gf, i_1row), "pre-B1: 1-row cpy not skipped");
    CHECK(!p009_probe::skip_node(gf, i_cont), "pre-B1: 1-row cont not skipped");

    // note_boundary(0) must NOT arm; note_boundary(n>0) arms
    p009_probe::note_boundary(0);
    CHECK(!p009_probe::sub_skip_armed().load(), "boundary not armed by zero-count row");
    p009_probe::note_boundary(3);
    const bool armed = p009_probe::sub_skip_armed().load();

    if (sc == "sub") {
        CHECK(armed, "SUB mode arms the marker too (harmless - skip gated by mode)");
        CHECK(!p009_probe::skip_node(gf, i_gdn), "SUB mode: skip_node always false (gdn)");
        CHECK(!p009_probe::skip_node(gf, i_1row), "SUB mode: skip_node always false (1row)");
    } else if (sc == "skip1") {
        CHECK(armed, "B1 armed after idx row");
        CHECK(p009_probe::skip_node(gf, i_gdn), "L1: gdn cpy skips (P1)");
        CHECK(!p009_probe::skip_node(gf, i_1row), "L1: 1-row cpy does NOT skip");
        CHECK(!p009_probe::skip_node(gf, i_cont), "L1: 1-row cont does NOT skip");
        CHECK(!p009_probe::skip_node(gf, i_big), "L1: big cpy never skips");
        CHECK(!p009_probe::skip_node(gf, i_get), "L1: get_rows never skips");
    } else if (sc == "skip2") {
        CHECK(armed, "B1 armed after idx row");
        CHECK(p009_probe::skip_node(gf, i_gdn), "L2: gdn cpy skips (P1)");
        CHECK(p009_probe::skip_node(gf, i_1row), "L2: 1-row cpy skips (P2)");
        CHECK(p009_probe::skip_node(gf, i_cont), "L2: 1-row cont skips (P3)");
        CHECK(!p009_probe::skip_node(gf, i_big), "L2: big cpy never skips");
        CHECK(!p009_probe::skip_node(gf, i_get), "L2: get_rows NEVER skips");
    } else {
        std::printf("unknown armed scenario %s\n", sc.c_str());
        return 2;
    }

    // ---- flush + self-check line (census counts mirror the same 5 nodes:
    //      3 CPY, 1 GET_ROWS, 1 CONT) ----
    p009_probe::flush_row(7, /*n_cpy*/ 3, /*n_get*/ 1, /*n_cont*/ 1);

    auto ls = lines_of(subpath);
    size_t n_sub = 0, chk_idx = 0; bool chk = false;
    for (size_t i = 0; i < ls.size(); ++i) {
        if (ls[i].rfind("P009_SUB", 0) == 0)  ++n_sub;
        if (ls[i].rfind("P009_CHK", 0) == 0)  { chk = true; chk_idx = i; }
        if (sc != "sub") { /* skip lines counted below */ }
    }
    CHECK(n_sub == 5, "5 sub lines (3 cpy + 1 get_rows + 1 cont)");
    CHECK(chk, "CHK line present");
    if (chk) {
        std::printf("[P009_TEST] chk line: %s\n", ls[chk_idx].c_str());
        // fields: P009_CHK seq nsub_cpy cpy nsub_get get nsub_cont cont n_skip skip_unnamed spill
        const std::string & c = ls[chk_idx];
        // fields: P009_CHK seq nsub_cpy cpy nsub_get get nsub_cont cont n_skip skip_unnamed spill
        // (getline strips the newline -> compare the FULL line)
        std::string exp = "P009_CHK\t7\t3\t3\t1\t1\t1\t1\t";
        if (sc == "sub") {
            exp += "0\t0\t0";
        } else {
            // this fork auto-names every tensor (leaf_N / op names), so the unnamed
            // bucket is structurally empty -> skip_unnamed counts 0 here.
            exp += (sc == "skip1" ? "1" : "3");
            exp += "\t0\t0";  // skip_unnamed=0, spill=0
        }
        CHECK(c == exp, "CHK line exact (tallies == census counts; n_skip/unnamed/spill)");
    }
    size_t n_skipline = 0;
    for (auto & s : ls) if (s.rfind("P009_SKIP", 0) == 0) ++n_skipline;
    const size_t exp_skip = sc == "sub" ? 0 : sc == "skip1" ? 1 : 3;
    CHECK(n_skipline == exp_skip, "P009_SKIP audit line count matches level");
    // P1 line must carry bytes=4096 and pattern 1 (1024-float gdn snapshot copy):
    bool p1 = false;
    for (auto & s : ls) if (s.rfind("P009_SKIP", 0) == 0 && s.find("\t4096\t1") != std::string::npos) p1 = true;
    CHECK(sc == "sub" ? !p1 : p1, "P1 skip audit line present iff skip level >= 1");

    ggml_free(ctx);
    std::printf("[P009_TEST] %s: %s (%d failures)\n", sc.c_str(), g_fail ? "FAIL" : "PASS", g_fail);
    return g_fail == 0 ? 0 : 1;
}
