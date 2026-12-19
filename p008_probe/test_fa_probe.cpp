// [TAG_P008_PROBE] packet-008 S8-02 offline unit test for the FA probe CORE.
//
// MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY
//
// CPU-only: compiles p008_fa_probe_core.hpp (no ggml.h, no <sycl>) and checks the three
// machines whose behavior the S8-03/04 readout depends on:
//   1. parse_level   - the env gate incl. the fail-CLOSED invalid inputs (S8-02 ④)
//   2. digest64      - determinism + every tuple field contributes
//   3. fa_run        - probe_spec §3 aggregation + all fa_anom bits + append_row schema
// plus half2float_bits against known IEEE-754 encodings (level-2 mask stats).
//
// Exit 0 = all checks pass. Prints one [CASE] line per check group.
#include "p008_fa_probe_core.hpp"

#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

static int g_fail = 0;

#define CHECK(cond, name)                                                      \
    do {                                                                       \
        if (cond) {                                                            \
            std::printf("[CASE] PASS %s\n", (name));                           \
        } else {                                                               \
            std::printf("[CASE] FAIL %s (%s:%d)\n", (name), __FILE__, __LINE__); \
            g_fail++;                                                          \
        }                                                                      \
    } while (0)

int main() {
    using namespace p008_probe;

    // ---- 1. parse_level: unset/empty/0 OFF; 1/2 levels; everything else invalid ----
    CHECK(parse_level(nullptr) == 0, "parse: unset -> OFF");
    CHECK(parse_level("")      == 0, "parse: empty -> OFF");
    CHECK(parse_level("0")     == 0, "parse: '0' -> OFF");
    CHECK(parse_level("1")     == 1, "parse: '1' -> level 1");
    CHECK(parse_level("2")     == 2, "parse: '2' -> level 2");
    CHECK(parse_level("3")     == -1, "parse: '3' invalid (fail-closed input)");
    CHECK(parse_level("01")    == -1, "parse: '01' invalid");
    CHECK(parse_level(" 1")    == -1, "parse: ' 1' invalid (no trimming)");
    CHECK(parse_level("1 ")    == -1, "parse: '1 ' invalid");
    CHECK(parse_level("-1")    == -1, "parse: '-1' invalid");
    CHECK(parse_level("on")    == -1, "parse: 'on' invalid");
    CHECK(parse_level("1,2")   == -1, "parse: '1,2' invalid");

    // ---- 2. digest64: deterministic; every field changes the value ----
    {
        const uint64_t base = digest64(256, 24, 4, /*K=q8_0*/ 10, /*V=q4_0*/ 8, 1, 0, 1);
        CHECK(base == digest64(256, 24, 4, 10, 8, 1, 0, 1), "digest: deterministic");
        CHECK(base != digest64(128, 24, 4, 10, 8, 1, 0, 1), "digest: D matters");
        CHECK(base != digest64(256, 23, 4, 10, 8, 1, 0, 1), "digest: q_heads matters");
        CHECK(base != digest64(256, 24, 5, 10, 8, 1, 0, 1), "digest: kv_heads matters");
        CHECK(base != digest64(256, 24, 4, 11, 8, 1, 0, 1), "digest: K type matters");
        CHECK(base != digest64(256, 24, 4, 10, 9, 1, 0, 1), "digest: V type matters");
        CHECK(base != digest64(256, 24, 4, 10, 8, 0, 0, 1), "digest: has_mask matters");
        CHECK(base != digest64(256, 24, 4, 10, 8, 1, 1, 1), "digest: causal matters");
        CHECK(base != digest64(256, 24, 4, 10, 8, 1, 0, 2), "digest: n_stream matters");
    }

    // ---- 3. half2float_bits: known encodings incl. +-INF / NaN / zero ----
    CHECK(half2float_bits(0x0000) == 0.0f, "half: +0");
    CHECK(half2float_bits(0x8000) == 0.0f, "half: -0 == 0");
    CHECK(half2float_bits(0x3C00) == 1.0f, "half: 1.0");
    CHECK(half2float_bits(0xBC00) == -1.0f, "half: -1.0");
    CHECK(half2float_bits(0xFC00) < -1e30f, "half: -inf is huge-negative");
    CHECK(!(half2float_bits(0x7C00) < 1e30f), "half: +inf is huge-positive");
    {
        const float n = half2float_bits(0x7E00);
        CHECK(n != n, "half: NaN fails self-equality"); // the finite test uses this
    }

    // ---- 4. fa_run aggregation (probe_spec §3) ----
    {
        fa_run fa;
        fa.note(9, 0, 1, 300, 300, 2051, 0xAAAAll);
        fa.note(9, 0, 1, 301, 301, 2051, 0xAAAAll); // the +1 wiggle
        CHECK(fa.branch == 9 && fa.calls == 2, "agg: same branch kept");
        CHECK(fa.n_kv == 301 && fa.n_kv_eff == 301, "agg: n_kv/eff take max");
        CHECK(fa.q_rows == 1 && fa.sel_cap == 2051, "agg: q_rows/cap take min");
        CHECK(fa.digest == 0xAAAAll && fa.anom == 0, "agg: clean run has no anomalies");
        fa.final_anomalies("prefill");
        CHECK(fa.anom == 0, "agg: prefill label never sets bit4");
    }
    {
        fa_run fa;
        fa.note(4, 0, 1, 300, 300, 2051, 0x1111ull);
        fa.note(9, 0, 1, 300, 300, 2051, 0x2222ull);
        CHECK(fa.branch == FA_BR_MIXED, "agg: branch mix -> -1");
        CHECK((fa.anom & FA_ANOM_BRANCH_MIXED) != 0, "agg: bit0 branch mixed");
        CHECK((fa.anom & FA_ANOM_SHAPE_MIXED) != 0, "agg: bit1 shape mixed");
        CHECK(fa.digest == 0x1111ull, "agg: first digest kept on mix");
    }
    {
        fa_run fa;
        fa.note(1, 1, 1, 39727, 2560, 2051, 0x3333ull); // sparse gather decode
        CHECK(fa.branch == FA_BR_S_XE2 && fa.sparse == 1, "agg: sparse decode fields");
        CHECK(fa.n_kv == 39727 && fa.n_kv_eff == 2560, "agg: sparse n_kv vs eff");
        CHECK(fa.anom == 0, "agg: sparse eff<n_kv is NOT an anomaly");
    }
    {
        fa_run fa;
        fa.note(1, 1, 1, 6000, 7000, 2051, 0x4444ull); // impossible: eff > n_kv
        CHECK((fa.anom & FA_ANOM_EFF_GT_NKV) != 0, "agg: bit2 eff > n_kv");
    }
    {
        fa_run fa;
        fa.note(1, 1, 1, 6000, 2560, 0, 0x5555ull); // sparse but op_param[4] unset
        CHECK((fa.anom & FA_ANOM_SPARSE_NOCAP) != 0, "agg: bit3 sparse cap<=0");
    }
    {
        fa_run fa;
        fa.note(9, 0, 5, 300, 300, 2051, 0x6666ull);
        fa.final_anomalies("decode");
        CHECK((fa.anom & FA_ANOM_QROWS_RANGE) != 0, "agg: bit4 decode q_rows=5");
        fa_run ok;
        ok.note(9, 0, 4, 300, 300, 2051, 0x6666ull);
        ok.final_anomalies("verify");
        CHECK((ok.anom & FA_ANOM_QROWS_RANGE) == 0, "agg: bit4 not for q_rows=4");
        fa_run none;
        none.final_anomalies("verify");
        CHECK((none.anom & FA_ANOM_QROWS_RANGE) != 0, "agg: bit4 verify without FA calls");
        fa_run pre;
        pre.final_anomalies("prefill");
        CHECK((pre.anom & FA_ANOM_QROWS_RANGE) == 0, "agg: prefill without FA calls ok");
    }
    {
        // fresh default struct: branch 0, q_rows/sel_cap -1, everything else 0
        fa_run d;
        CHECK(d.branch == 0 && d.q_rows == -1 && d.sel_cap == -1 && d.calls == 0,
              "agg: default row values for a run without FA");
    }

    // ---- 5. append_row schema: 11 tab-separated fields, digest fixed 16 hex ----
    {
        fa_run fa;
        fa.note(FA_BR_MIXED, 1, 1, 39727, 2560, 2051, 0xdeadbeefcafe1234ull);
        fa.mask_rows   = 2;
        fa.mask_finite = 84;
        fa.mask_nz     = 0;
        char buf[512];
        FILE * t = tmpfile();
        if (t == nullptr) {
            CHECK(false, "append_row: tmpfile");
        } else {
            append_row(t, fa);
            fflush(t);
            rewind(t);
            const size_t n = std::fread(buf, 1, sizeof(buf) - 1, t);
            buf[n] = '\0';
            std::fclose(t);
            const std::string s(buf);
            int tabs = 0;
            for (char c : s) {
                if (c == '\t') tabs++;
            }
            CHECK(tabs == 11, "append_row: 11 tab-separated fields");
            CHECK(!s.empty() && s[0] == '\t', "append_row: starts with tab (byte-suffix)");
            CHECK(s.size() > 1 && s[s.size() - 1] == '\n', "append_row: ends with \\n");
            CHECK(s.find("-1") == 0 + 1, "append_row: branch -1 printed first");
            CHECK(s.find("deadbeefcafe1234") != std::string::npos,
                  "append_row: digest as 16 lowercase hex");
        }
    }

    std::printf(g_fail == 0 ? "TEST_FA_PROBE_OK\n" : "TEST_FA_PROBE_FAILED (%d)\n", g_fail);
    return g_fail == 0 ? 0 : 1;
}
