#!/bin/bash
# orch_p004_replay.sh - packet-004 work2 (案E): standing session-replay
# driver (S4-05 artifact). Runs ON the Arc host (opencode@192.168.0.31);
# the production llama-server is never started/stopped here (read-only
# guards; abort on conflict). GPU runs happen only via `replay`/`replay2`
# and only after guards pass.
#
# What it codes (10_plan.md v1 S4-05 acceptance ①-⑤):
#   ① the replay is the v3.1 session mechanism (initial prefill ~32k->62k
#      fixture + SESSION_APPENDS=3 incremental prefills + decode, server
#      args --ctx-checkpoints 4 --checkpoint-min-step 8192). Mechanism
#      byte-identity to canonical v3.1 is PROVEN per run-set by the
#      fake-binary argv probe in `selftest` (default-arm argv byte-identical),
#      not asserted by eye. run-p004-replay.sh carries the documented R1-R6
#      diff (conditions wording + env8 + raw extras + gate3 + selftest).
#   ② acceptance / mean len raw: requests.jsonl + acceptance_snapshots.tsv
#      + acceptance_lines.txt + per-step deltas in session_summary.txt
#      (all written by the unchanged v3.1 machinery).
#   ③ TOTAL_SESSION machine-readable: fixed path
#      $OUT/<arm>/session/session_summary.txt, line
#      "TOTAL_SESSION wall_s=<sec> n_requests=<n>" (regex
#      ^TOTAL_SESSION wall_s=([\d.]+) n_requests=(\d+)$). Consumed by
#      `run-p004-replay.sh gate3` (interface = v3.1 compare.py gate3,
#      parsing + WORSE_LIMIT_PCT default 2.0). In `replay2` the gate3
#      comparison between rep1/rep2 is INFO ONLY (D5: output determinism
#      is not a gate; >=62k nondeterminism is out of scope; content shas
#      are raw in requests.jsonl).
#   ④ conditions header complete: written by the harness conditions() with
#      build_mode=JIT (owner-confirmed 2026-12-16) and the 8 production env
#      vars incl. ZES_ENABLE_SYSMAN=1 (D3) + env8_note PROD-DIFF vs the
#      packet-003 series. The selftest greps the probe conditions file to
#      prove it (machine check, not by eye).
#   ⑤ idempotent output paths: fixed $OUT/<arm>/ tree; a previous run dir
#      is MOVED to <arm>.superseded-<UTC> before a rerun (evidence kept,
#      no append pollution: requests.jsonl grows by append inside one run
#      by design, so reusing a dirty dir is refused by supersession).
#
# Bin for the replay runs (D4): bafter-p003
#   $REPO/bafter-p003/bin/llama-server  sha 3321b51ee10c...3122f
#   (431b7ccf4..5b9d26fc6 product-range empty - measured in 10_plan v1 and
#    re-measured in S4-01; re-verified before EVERY run, sha drift exits 4.
#    Fallback if drifted: full build of the work-branch base, point
#    BIN_OVERRIDE/BIN_SHA_OVERRIDE at it and record the switch.)
#
# Commands (no-GPU ones run anywhere; GPU ones only on the Arc host):
#   selftest        syntax + harness selftest (incl. gate3 both sides) +
#                   argv probe byte-identity + fixture sha check + dryrun.
#                   Never touches the GPU, never runs a llama-server.
#   guards-check    run the per-run guards once read-only
#   fixture-check   regenerated fixtures == S-05 bundle bytes (sha256 -c)
#   dryrun          print the replay2 matrix + policy (executes nothing)
#   replay <arm>    ONE idempotent replay run (production shape, NO
#                   deviation): guards -> supersede old dir -> session ->
#                   post-check (TOTAL_SESSION + n_requests=4 + raw齐)
#   replay2         the S4-07 series: prep, replay replay_r1, replay
#                   replay_r2, then INFO gate3 r1-vs-r2 (not a gate, D5)
#   gate3           offline TOTAL_SESSION interface passthrough
#                   (ARM1/ARM2/WORSE_LIMIT_PCT/CMP_OUT env)
#
# Estimates (source: S-05 actuals; S4-07 re-measures on use):
#   one replay run: load ~2-4 min + session wall 739.6s (S-05 baseline
#   summary: step0 351.3s + 3 appends 121.1/129.0/138.2s) + guards/teardown
#   => ~17-21 min; longest silence ~7 min (model load + step0 62k pp 351s).
#   replay2 (2 runs + guards + sleep): ~35-50 min. selftest ~2 min.
#
# Lessons carried (S3-01/S4-01 verified):
#   - setvars.sh referenced unset vars can silently kill a `set -u` shell:
#     source it between set +u / set -u, FIRST.
#   - self-path ($0) resolved BEFORE any cd.
#   - read raw logs, not just exit codes (post-check greps the real files).
set -u
SETVARS=${SETVARS:-/opt/intel/oneapi/setvars.sh}
if [ -f "$SETVARS" ]; then
    set +u
    source "$SETVARS" --force >/dev/null 2>&1 || { echo "[P004R] setvars FAILED"; exit 1; }
    set -u
else
    echo "[P004R] setvars not found at $SETVARS"
    [ "${ALLOW_NO_SETVARS:-0}" = 1 ] || exit 1
    echo "[P004R] ALLOW_NO_SETVARS=1 -> continuing (static/off-host inspection only)"
fi
echo "[P004R] GGML_SYCL_DEVICE_ARCH before unset = [${GGML_SYCL_DEVICE_ARCH:-UNSET}]; JIT (owner-confirmed 2026-12-16), explicit unset as defense"
unset GGML_SYCL_DEVICE_ARCH 2>/dev/null || true

# resolve our own path BEFORE any cd (selftest's bash -n depends on it)
ORCH_SELF=$(readlink -f "$0" 2>/dev/null || true)

# cwd outside the git tree: conditions.txt omits the stale git= line
# (S-09 F-05 hygiene; arm identity rides on bin_sha + notes)
cd "$HOME" || exit 1

W4=${W4:-/mnt/nvme/XeLlama.cpp/.packet002/p004-run}
H=$W4/run-p004-replay.sh
H_SHA_EXPECT=${H_SHA_EXPECT:-e7640305d9207feb5ab9756715af7892b29fad497a0819a4bb230866d0baec37}
CANON=${CANON:-/mnt/nvme/XeLlama.cpp/.packet002/s09-control/run-topk-mask-v3.sh}
CANON_SHA=b1fea5823ac42571857f7ba26f7f140f16d021953ec98d195890944967f51359

REPO=${REPO:-/mnt/nvme/XeLlama.cpp/.packet002/repo}
BIN_REPLAY=${BIN_OVERRIDE:-$REPO/bafter-p003/bin/llama-server}
BIN_REPLAY_SHA=${BIN_SHA_OVERRIDE:-3321b51ee10c9da74afd7e726f46028e7828d05a59d45465f61f0d21b823122f}

export MODEL=${MODEL:-/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-QSA-Unsloth-UD-Q4_K_M.gguf}
export DRAFTER=${DRAFTER:-/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-DFlash2-Q4_K_M-ownhead.gguf}
export PORT=18099
export OUT=$W4/run
export CTX=262144
export SESSION_APPENDS=3
export BUILD_MODE='JIT (owner-confirmed 2026-12-16)'
# R2/D3 is the harness's own export; mirror here so guards/gate3 inherit it
export ZES_ENABLE_SYSMAN=${ZES_ENABLE_SYSMAN:-1}

L0_IDLE_MAX=${L0_IDLE_MAX:-1073741824}   # 1 GiB; idle baseline ~62 MB (S-05/S-09/S3-02)
ARM_NOTES_BASE=${ARM_NOTES_BASE:-"bin=bafter-p003@431b7ccf4 (sha 3321b51e..) D4 reuse; production shape, NO deviation; -mg 0 omitted from argv = main_gpu default 0 (behavioral no-op, prod sets it explicitly); p004 standing session replay (work2/案E)"}

log() { echo "[P004R] $* | UTC $(date -u +%FT%TZ)"; }
die() { echo "[P004R] ABORT: $*" >&2; exit "${2:-1}"; }

verify_bin() {
    local got
    [ -x "$BIN_REPLAY" ] || die "replay bin not executable: $BIN_REPLAY (D4 fallback: full-build the work-branch base, set BIN_OVERRIDE/BIN_SHA_OVERRIDE)" 4
    got=$(sha256sum "$BIN_REPLAY" | cut -d' ' -f1)
    [ "$got" = "$BIN_REPLAY_SHA" ] || die "bin sha drift (R4): $BIN_REPLAY got=$got want=$BIN_REPLAY_SHA (D4 fallback applies)" 4
    log "bin ok: $BIN_REPLAY sha=$got"
}

# read-only guards before EVERY run (same procedure as S4-03/S3-02):
# production service inactive / no llama-server process / no /dev/dri
# consumer / GPU idle at the L0 baseline. Never touches anything.
guards() {
    local tag=$1 svc fus l0 used
    svc=$(systemctl is-active llama-server.service 2>/dev/null || true)
    [ "$svc" = active ] && die "[$tag] llama-server.service ACTIVE (run window lost; owner restart detected)" 2
    pgrep -x llama-server >/dev/null 2>&1 && die "[$tag] a llama-server process exists" 2
    fus=$(fuser /dev/dri/* 2>/dev/null || true)
    [ -n "$fus" ] && die "[$tag] /dev/dri consumer: $fus" 2
    l0=$(python3 "$OUT/tools/l0_vram.py" 2>/dev/null | tail -1)
    case "$l0" in OK\ used=*) : ;; *) die "[$tag] L0 sampler failed: $l0" 2 ;; esac
    used=${l0#*used=}; used=${used%% *}
    [ "$used" -le "$L0_IDLE_MAX" ] || die "[$tag] GPU not idle: used=$used > $L0_IDLE_MAX" 2
    log "guards[$tag] OK: service=$svc pgrep=none fuser=empty L0_used=$used who=[$(who | tr '\n' ' ')]"
}

# comparability: regenerated fixtures MUST equal the S-05 bundle bytes
# (fixture generation determinism was proven in S3-02 §7; here it is gated)
fixture_check() {
    mkdir -p "$OUT/fixtures"
    if [ ! -f "$OUT/fixtures/session-step3.txt" ]; then
        OUT="$OUT/fixtures" SESSION_APPENDS=3 NEEDLE_CODE=KX-7391-QZ \
            python3 "$OUT/tools/fixtures.py" >/dev/null \
            || die "fixture pre-generation failed"
    fi
    ( cd "$OUT/fixtures" && sha256sum -c - <<'EOF'
57c39b389001a01e67e53f13375e1da353615e3fee5e371936ac31a6906db626  greedy-a.txt
818023aa894897e1eb9302ceb7b2a1f7eb1787bf76f2e309b388f7ac68e10ecb  greedy-b.txt
95501be6ca7e9c30bb11c48463e46889d052f61299b5aa8c4c0487c11ac159c7  greedy-c.txt
1ac318359c078788eb4816a3b1f14de893a1fa22cefb6c22b5f44df2cceaff59  needle-early-short.txt
584deed6772efd1ee1e2fa0e7dec6f5ea84d0931b6fe038ce680aebef54bee05  needle-late-long.txt
d17d1d08604d79dcfdd496f1b2feba7e077f2cfe1a758ee2c260d2a4fb9103f7  needle-early-long.txt
6516ad6423c58752640c4b9540d9f2a1544187899c365dad61fb81fe0fc2ba01  session-step0.txt
47a4bd68cf9cb092946c39ca63de373fc748f693bf451d161bda41adb867b041  session-step1.txt
186deb29cf34b96dadd626cd5e70a4024fd34a969b188448b1c336b6cde48572  session-step2.txt
a74ba72a3eb4203b6e4f4f081e24d43eced007e34bb085abc0a59422ea38fb1b  session-step3.txt
EOF
    ) || die "fixture sha mismatch vs S-05 bundle (comparability broken; stop and report)"
    log "fixtures OK: 6 accuracy + 4 session == S-05 bundle bytes"
}

prep() {
    [ -d "$W4" ] || die "missing $W4 (Arc-side working dir; create + scp the S4-05 scripts first)" 1
    verify_bin
    if [ "${SKIP_SELFTEST:-0}" != 1 ]; then
        log "harness on-host selftest before first use (S-09 operational rule; no GPU)"
        SELFTEST_TMP=$W4/selftest-tmp sh "$H" selftest || die "harness selftest FAILED before first use" 1
    fi
    [ -f "$OUT/tools/l0_vram.py" ] || die "harness tools missing ($OUT/tools) - run selftest first" 1
    fixture_check
}

# ⑤ idempotent: fixed output path; a previous dir is superseded, never
# polluted (append-mode requests.jsonl would double-count TOTAL_SESSION).
supersede() { # $1 arm
    [ -d "$OUT/$1" ] || return 0
    local ts mv="$OUT/$1.superseded-$(date -u +%Y%m%dT%H%M%SZ)"
    mv "$OUT/$1" "$mv" || die "cannot supersede $OUT/$1 -> $mv" 1
    log "superseded previous $1 run dir -> $mv (idempotency policy: fresh tree, old evidence kept)"
}

post_check() { # $1 arm  -> the run counts as evidence only with full raw
    local sdir="$OUT/$1/session" tot acc ckpt n f
    [ -f "$sdir/session_summary.txt" ] || die "$1: session_summary.txt missing" 5
    tot=$(grep -E '^TOTAL_SESSION wall_s=[0-9.]+ n_requests=[0-9]+$' "$sdir/session_summary.txt" || true)
    [ -n "$tot" ] || die "$1: TOTAL_SESSION machine-readable line missing" 5
    log "post-check[$1]: $tot"
    n=${tot##*n_requests=}
    [ "$n" -eq "$((SESSION_APPENDS + 1))" ] || die "$1: n_requests=$n != SESSION_APPENDS+1=$((SESSION_APPENDS + 1)) (incomplete series)" 5
    for f in requests.jsonl acceptance_snapshots.tsv acceptance_lines.txt conditions.txt checkpoint_events.txt fixture_shas.txt; do
        [ -f "$sdir/$f" ] || die "$1: raw file missing: $sdir/$f" 5
    done
    acc=$(grep -c '' "$sdir/acceptance_snapshots.tsv" 2>/dev/null || echo 0)
    ckpt=$(sed -n 's/^checkpoint_event_lines=//p' "$sdir/session_summary.txt" || true)
    log "post-check[$1]: raw齐 (requests/acceptance/conditions/checkpoint_events/fixture_shas; acc-snap rows=$acc, checkpoint_event_lines=${ckpt:-NA})"
}

run_replay() { # $1 arm
    local rc=0
    guards "$1"
    supersede "$1"
    log "==== $1 replay START (production shape; env 8 vars incl. ZES; SESSION_APPENDS=$SESSION_APPENDS)"
    ARM="$1" BIN="$BIN_REPLAY" ARM_NOTES="$ARM_NOTES_BASE (run $1)" \
        sh "$H" session || rc=$?
    log "==== $1 replay END rc=$rc"
    [ $rc -eq 0 ] || die "$1 replay rc=$rc (a failed run is not evidence; read $OUT/$1/session/server.log and stop-report)" $rc
    post_check "$1"
}

gate3_info() {
    # ③ INFO only between reps (D5): determinism / total-time delta is NOT
    # the packet-004 work2 gate; future packets wire `gate3` as a gate.
    local rc=0
    ARM1=replay_r1 ARM2=replay_r2 CMP_OUT="$OUT" \
        sh "$H" gate3 || rc=$?
    log "INFO gate3 replay_r1 vs replay_r2 rc=$rc (informational ONLY - D5: output equality is not a gate; >=62k nondeterminism out of scope)"
}

replay2() {
    log "REPLAY2 (S4-07 series: the same replay twice, serial) start"
    prep
    run_replay replay_r1
    sleep 20
    run_replay replay_r2
    gate3_info
    log "REPLAY2 done: 2 runs complete + conditions + raw (work2 gate). Evidence: $OUT/replay_r{1,2}/session/"
}

# ---- no-GPU selftest pieces -----------------------------------------------
# one shared dummy model/drafter for ALL argv probes (same -m/-md argv words
# everywhere -> only real mechanism diffs show up in the byte-identity diff)
PROBE_DUMMIES=$W4/argvprobe/dummies
mk_probe_dummies() {
    mkdir -p "$PROBE_DUMMIES"
    : > "$PROBE_DUMMIES/model.gguf"; : > "$PROBE_DUMMIES/drafter.gguf"
}
resolve_canon() { # echo first canonical v3.1 copy with matching sha, or ""
    local c
    for c in "$CANON" "$(dirname "$H")/run-topk-mask-v3.sh" "./campaign/run-topk-mask-v3.sh"; do
        if [ -f "$c" ] && [ "$(sha256sum "$c" | cut -d' ' -f1)" = "$CANON_SHA" ]; then
            echo "$c"; return 0
        fi
    done
    echo ""
}

argv_probe() { # $1 name [VAR=VAL ...]; fake bin prints argv and exits ->
    # start_server dies; argv lands in probe/session/server.log. No GPU,
    # no model, no port binding. Dummy MODEL/DRAFTER files keep preflight
    # happy off the Arc host.
    local name=$1 p=$W4/argvprobe/$1
    shift
    rm -rf "$p"; mkdir -p "$p"
    printf '#!/bin/sh\nprintf "%%s\\n" "$@"\nexit 7\n' > "$p/fake-bin"
    chmod +x "$p/fake-bin"
    ( ARM=probe BIN="$p/fake-bin" OUT="$p" CTX=262144 BUILD_MODE="$BUILD_MODE" \
        MODEL="$PROBE_DUMMIES/model.gguf" DRAFTER="$PROBE_DUMMIES/drafter.gguf" \
        env "$@" sh "$H" session ) >/dev/null 2>&1 || true
    cat "$p/probe/session/server.log" > "$p/argv.txt" 2>/dev/null || : > "$p/argv.txt"
    echo "[P004R] argv-probe $name: $(wc -w < "$p/argv.txt") words"
}

argv_probe_all() {
    echo "[P004R] ---- argv probes (fake binary; proves session mechanism argv equivalence to canonical v3.1, not by eye) ----"
    mk_probe_dummies
    local canon; canon=$(resolve_canon)
    if [ -n "$canon" ]; then
        local p=$W4/argvprobe/canon_default
        rm -rf "$p"; mkdir -p "$p"
        printf '#!/bin/sh\nprintf "%%s\\n" "$@"\nexit 7\n' > "$p/fake-bin"
        chmod +x "$p/fake-bin"
        ( ARM=probe BIN="$p/fake-bin" OUT="$p" CTX=262144 \
            MODEL="$PROBE_DUMMIES/model.gguf" DRAFTER="$PROBE_DUMMIES/drafter.gguf" \
            sh "$canon" session ) >/dev/null 2>&1 || true
        cat "$p/probe/session/server.log" > "$p/argv.txt" 2>/dev/null || : > "$p/argv.txt"
        echo "[P004R] argv-probe canon_default (canonical v3.1 @ $canon): $(wc -w < "$p/argv.txt") words"
        argv_probe p004_default
        if diff -q "$p/argv.txt" "$W4/argvprobe/p004_default/argv.txt" >/dev/null \
           && [ -s "$p/argv.txt" ]; then
            echo "[P004R] OK: replay-arm server argv is BYTE-IDENTICAL to canonical v3.1 (R1-R6 touch no argv)"
        else
            echo "[P004R] FAIL: replay argv differs from canonical v3.1 (or probe empty):"
            diff "$p/argv.txt" "$W4/argvprobe/p004_default/argv.txt" | head -20
            exit 1
        fi
    else
        echo "[P004R] WARN: canonical v3.1 copy (sha $CANON_SHA) not found - byte-identity probe skipped (set CANON=/path)"
        argv_probe p004_default
    fi
    echo "[P004R] ---- conditions excerpt (built by the replay harness conditions fn; ④ machine check) ----"
    grep -E "^(arm|bin=|build_mode|kv|-np|dflash|env)" "$W4/argvprobe/p004_default/probe/session/conditions.txt" 2>/dev/null \
        || die "conditions excerpt missing (probe did not produce conditions.txt)" 1
    grep -q 'build_mode=JIT (owner-confirmed 2026-12-16)' "$W4/argvprobe/p004_default/probe/session/conditions.txt" \
        || die "④ build_mode wording wrong" 1
    local nenv; nenv=$(grep '^env=' "$W4/argvprobe/p004_default/probe/session/conditions.txt" | tail -1 | tr ' ' '\n' | grep -c '=')
    [ "$nenv" -eq 8 ] || die "④ conditions env count=$nenv != 8 (D3)" 1
    grep -q 'ZES_ENABLE_SYSMAN=1' "$W4/argvprobe/p004_default/probe/session/conditions.txt" \
        || die "④ ZES_ENABLE_SYSMAN missing from conditions env (D3)" 1
    echo "[P004R] OK ④: build_mode=JIT(owner-confirmed) + env 8 vars incl. ZES_ENABLE_SYSMAN=1 + env8_note present"
}

dryrun() {
    echo "[P004R] ---- planned replay2 matrix (dryrun; nothing executed) ----"
    printf '%-9s %-10s %-10s %-7s %-11s %-5s %-8s %-32s %s\n' \
        PHASE ARM KIND BIN BIN_SHA APPS CTX ENV DEVIATION
    for a in replay_r1 replay_r2; do
        printf '%-9s %-10s %-10s %-7s %-11s %-5s %-8s %-32s %s\n' \
            replay2 "$a" session bafter 3321b51e.. 3 262144 "8 vars (ZES in)" "NONE (production shape)"
    done
    echo "[P004R] workloads per run: step0 (~62k initial prefill) + 3 incremental appends + decode 128 tok each; --ctx-checkpoints 4 --checkpoint-min-step 8192"
    echo "[P004R] outputs (fixed, idempotent): \$OUT/<arm>/session/{conditions.txt,requests.jsonl,acceptance_snapshots.tsv,acceptance_lines.txt,checkpoint_events.txt,fixture_shas.txt,session_summary.txt(TOTAL_SESSION machine-readable),server.log}"
    echo "[P004R] idempotency: rerun supersedes the previous dir to <arm>.superseded-<UTC> (kept, never appended into)"
    echo "[P004R] gate (packet-004 作業2): 2 runs complete + conditions header + raw (acceptance/mean len, TOTAL_SESSION). sha equality of outputs is NOT a gate (D5); shas recorded raw"
    echo "[P004R] future gate interface: sh run-p004-replay.sh gate3 (BASE_OUT/AFTER_OUT/ARM1/ARM2/WORSE_LIMIT_PCT default 2.0; regex ^TOTAL_SESSION wall_s=([0-9.]+) n_requests=([0-9]+)\$ = v3.1 compare gate3)"
    echo "[P004R] guards before every run: service inactive / pgrep llama-server empty / fuser /dev/dri empty / L0 used<= $L0_IDLE_MAX"
    echo "[P004R] estimates: one run ~17-21 min (load 2-4 + session 739.6s S-05 actual + guards); replay2 ~35-50 min; longest silence ~7 min"
}

selftest() {
    echo "[P004R] ==== selftest (no GPU, no model load, no llama-server) start UTC $(date -u +%FT%TZ) host=$(hostname) ===="
    [ -n "$ORCH_SELF" ] && bash -n "$ORCH_SELF" || die "bash -n orchestrator FAILED (path=$ORCH_SELF)" 1
    echo "[P004R] OK bash -n orchestrator"
    [ -f "$H" ] || die "harness copy missing: $H (scp it next to this script)" 1
    sh -n "$H" && echo "[P004R] OK sh -n harness(p004-replay)"
    local hs; hs=$(sha256sum "$H" | cut -d' ' -f1)
    echo "[P004R] harness(p004-replay) sha256=$hs"
    if [ "$H_SHA_EXPECT" != "SET_AT_DISPATCH" ]; then
        [ "$hs" = "$H_SHA_EXPECT" ] || die "harness(p004-replay) sha mismatch: $hs != $H_SHA_EXPECT" 1
        echo "[P004R] OK harness(p004-replay) sha matches expectation"
    fi
    SELFTEST_TMP=$W4/selftest-tmp sh "$H" selftest || die "harness selftest FAILED" 1
    argv_probe_all
    fixture_check
    dryrun
    local n_srv; n_srv=$(pgrep -xc llama-server 2>/dev/null || true)
    echo "[P004R] no-GPU audit: llama-server procs now = ${n_srv:-0} (expected 0)"
    echo "[P004R] ==== selftest DONE UTC $(date -u +%FT%TZ) (no GPU was touched) ===="
}

case "${1:-}" in
    selftest)     selftest ;;
    guards-check) [ -f "$OUT/tools/l0_vram.py" ] || die "run selftest first (creates $OUT/tools)"; guards manual-check; echo "[P004R] guards-check PASS (read-only; nothing started)" ;;
    fixture-check) [ -f "$OUT/tools/fixtures.py" ] || die "run selftest first (creates $OUT/tools)"; fixture_check ;;
    dryrun)       dryrun ;;
    replay)       [ -n "${2:-}" ] || die "usage: $0 replay <arm-name>" 64; prep; run_replay "$2" ;;
    replay2)      replay2 ;;
    gate3)        shift; BASE_OUT=${BASE_OUT:-$OUT} sh "$H" gate3 ;;
    *)            die "usage: $0 {selftest|guards-check|fixture-check|dryrun|replay <arm>|replay2|gate3}" 64 ;;
esac
