// [TAG_P007_ABLATE] packet-007 S7-05: offline CPU-only test of the P007_ABLATE parser and the
// process-startup state. MEASUREMENT ONLY - NEVER MERGE - NEVER DEPLOY.
//
// The parser (p007_ablate::parse_mask) is a pure function; the state (p007_ablate::get) is
// constructed once per process from the environment, so the ON cases are exercised in child
// processes re-executing this binary with P007_ABLATE set. No GPU, no server, no ggml link
// (the header machinery is enum-only at parse time).
//
// usage:
//   s705_test_ablate            parent: parse table + own ctor (env must be unset) + children
//   s705_test_ablate --child    child mode: prints ACTIVE/BITS/CANONICAL of this process
#include "ggml-sycl/p007_ablate.hpp"

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>

#include <unistd.h>
#include <sys/wait.h>

static int fails = 0;

#define CHECK(cond, ...)                        \
    do {                                        \
        if (!(cond)) {                          \
            std::printf("FAIL: ");              \
            std::printf(__VA_ARGS__);           \
            std::printf("\n");                  \
            ++fails;                            \
        }                                       \
    } while (0)

static void expect_inactive(const char * v, const char * what) {
    bool        m[p007_census2::CLS_COUNT];
    std::string can, err;
    const int   r = p007_ablate::parse_mask(v, m, can, err);
    CHECK(r == 0 && can.empty(), "[%s] expected inactive(0), got r=%d can='%s'", what, r, can.c_str());
}

static void expect_active(const char * v, const char * want_canonical, const char * what) {
    bool        m[p007_census2::CLS_COUNT];
    std::string can, err;
    const int   r = p007_ablate::parse_mask(v, m, can, err);
    CHECK(r == 1 && can == want_canonical, "[%s] expected active canonical '%s', got r=%d can='%s' err='%s'",
          what, want_canonical, r, can.c_str(), err.c_str());
}

static void expect_error(const char * v, const char * substr, const char * what) {
    bool        m[p007_census2::CLS_COUNT];
    std::string can, err;
    const int   r = p007_ablate::parse_mask(v, m, can, err);
    CHECK(r == -1 && err.find(substr) != std::string::npos, "[%s] expected error containing '%s', got r=%d err='%s'",
          what, substr, r, err.c_str());
}

// run this binary as a child with P007_ABLATE=<envval> (or unset when envval==nullptr),
// capture its stdout, compare to want. NOTE: "/proc/self/exe" as a popen STRING would resolve
// through the shell (exit 2, no output) -- readlink the real path in THIS process first.
static void child_state(const char * envval, const char * want) {
    if (envval) {
        setenv("P007_ABLATE", envval, 1);
    } else {
        unsetenv("P007_ABLATE");
    }
    char self[4096];
    const ssize_t n = readlink("/proc/self/exe", self, sizeof(self) - 1);
    CHECK(n > 0, "[child:%s] readlink(/proc/self/exe) failed", envval ? envval : "<unset>");
    if (n <= 0) {
        return;
    }
    self[n] = '\0';
    std::string cmd = std::string(self) + " --child 2>/dev/null";
    FILE *      p   = popen(cmd.c_str(), "r");
    CHECK(p != nullptr, "[child:%s] popen failed", envval ? envval : "<unset>");
    if (!p) {
        return;
    }
    char        buf[512] = {};
    std::string out;
    if (fgets(buf, sizeof(buf), p)) {
        out = buf;
    }
    const int rc = pclose(p);
    CHECK(rc == 0, "[child:%s] child exit=%d", envval ? envval : "<unset>", rc);
    const size_t nl = out.find('\n');
    if (nl != std::string::npos) {
        out.resize(nl);
    }
    CHECK(out == want, "[child:%s] expected '%s', got '%s'", envval ? envval : "<unset>", want, out.c_str());
    std::printf("child P007_ABLATE=%-20s -> %s\n", envval ? envval : "<unset>", out.c_str());
}

int main(int argc, char ** argv) {
    if (argc > 1 && std::strcmp(argv[1], "--child") == 0) {
        const p007_ablate::state & s = p007_ablate::get(); // constructs from env right here
        std::printf("ACTIVE=%d BITS=%d CANONICAL=%s\n", s.active ? 1 : 0, s.bits, s.canonical.c_str());
        return 0;
    }

    std::printf("== p007_ablate parse table ==\n");
    // inactive cases
    expect_inactive(nullptr, "null");
    expect_inactive("", "empty");

    // active cases (canonical = encounter order, canonical case)
    expect_active("fa", "fa", "single");
    expect_active("FA", "fa", "case-insensitive");
    expect_active(" copy ,small ", "copy,small", "blanks tolerated");
    expect_active("fa,fa", "fa", "dedup");
    expect_active("fa,,copy", "fa,copy", "empty field tolerated");
    expect_active("small,fa,idx_topk,gdn_conv,copy", "small,fa,idx_topk,gdn_conv,copy", "all five");

    // hard rejections (owner ruling: K1 has no mask; unknowns are fail-closed)
    expect_error("lm_head", "EXCLUDED", "lm_head rejected");
    expect_error("LM_HEAD", "EXCLUDED", "lm_head rejected (case-insensitive)");
    expect_error("fa,lm_head", "EXCLUDED", "lm_head rejected in a list");
    expect_error("K2", "unknown class token", "K-id is not a token");
    expect_error("fa,mumble", "unknown class token", "unknown token");
    expect_error(",", "no valid class token", "only comma");
    expect_error("  ", "no valid class token", "only blanks");

    // mask bit layout used by the TSV abl_mask column
    {
        bool        m[p007_census2::CLS_COUNT];
        std::string can, err;
        p007_ablate::parse_mask("fa", m, can, err);
        CHECK(m[p007_census2::CLS_FA] && !m[p007_census2::CLS_COPY], "bit layout fa");
        const int fa_bit = 1 << p007_census2::CLS_FA; // 32
        CHECK(fa_bit == 32, "fa bit == 32 (TSV contract)");
        CHECK((1 << p007_census2::CLS_SMALL) == 512, "small bit == 512 (TSV contract)");
    }

    std::printf("== process-state construction (child processes) ==\n");
    // self ctor with env unset must be inactive (the runner never sets P007_ABLATE)
    unsetenv("P007_ABLATE");
    {
        const p007_ablate::state & s = p007_ablate::get(); // constructs here: silent
        CHECK(!s.active && s.bits == 0 && s.canonical.empty(), "self ctor with env unset is inactive");
    }
    child_state(nullptr, "ACTIVE=0 BITS=0 CANONICAL=");
    child_state("fa", "ACTIVE=1 BITS=32 CANONICAL=fa");
    child_state("copy,small", "ACTIVE=1 BITS=768 CANONICAL=copy,small");
    child_state("lm_head", "ACTIVE=0 BITS=0 CANONICAL="); // fail-closed
    child_state("nonsense", "ACTIVE=0 BITS=0 CANONICAL="); // fail-closed

    if (fails == 0) {
        std::printf("PASS: p007_ablate parse + state semantics (unset OFF, fail-closed, K1 refused)\n");
        return 0;
    }
    std::printf("FAILED: %d checks\n", fails);
    return 1;
}
