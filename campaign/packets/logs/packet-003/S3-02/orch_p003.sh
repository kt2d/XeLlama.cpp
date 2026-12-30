#!/bin/bash
# orch_p003.sh - packet-003 measurement orchestrator (S3-02 artifact).
# Runs ON the Arc host (opencode@192.168.0.31). Serial GPU series only;
# the production llama-server is never started/stopped by this script
# (read-only service checks; abort on conflict).
#
# What it codes (10_plan.md v2 S3-02 acceptance ①-④):
#   ① accuracy repeat-control: bbase x2 (bb_rep1/2), after x2 (af_rep1/2)
#      -> within-arm run-to-run sha verdict + cross-arm info
#      (p003_verdict.py phase1; bbase pair checked right after bb_rep2)
#   ② >=62k step0-only runs, 3 single-deviation arms x 2 reps on bbase:
#      dfoff (DFlash off) / sdev (tensor split -> single device) /
#      spfa0 (GGML_SYCL_SPARSE_FA=0)        (harness session0, H4)
#   ③ before EVERY run: llama-server.service inactive, no llama-server
#      process, fuser /dev/dri empty, L0 sampler idle baseline
#   ④ stop condition as code: within-arm instability at <=34k exits 3 and
#      phase2 refuses to start without OVERALL=STABLE (D5); incomplete
#      evidence exits 4 (cannot prove stability)
#
# Bins (S3-01 handover, campaign/packets/logs/packet-003/S3-01/bin_identity.txt):
#   bbase  sha 3047c467a399...ea04ed (baseline @714a139ec, re-verified R4)
#   after  sha 3321b51ee10c...3122f  (campaign-2026-12 @431b7ccf4 new build)
# Phase2 arms all use bbase so that every arm differs from the >=62k
# reference (the existing 3 bbase samples, D4) in exactly ONE variable.
# build_mode = JIT (owner-confirmed 2026-12-16) everywhere (no UNCONFIRMED).
#
# Commands:
#   selftest      no GPU: syntax, harness selftest, verdict selfcheck,
#                 fake-binary argv probes (proves default argv byte-identical
#                 to canonical v3.1), dryrun. Run before anything else.
#   list-devices  $BBASE_BIN --list-devices (backend enumeration only, no
#                 model load) -> confirm DEV_TARGET is the 24 GB B60
#   guards-check  run the per-run guards once read-only (③) and report
#   dryrun        print the 10-run matrix + guards (no execution at all)
#   phase1        ① + ④ (S3-04)
#   phase2        ② (S3-05; hard-blocked unless phase1 verdict is STABLE)
#   all           phase1 then phase2
#
# Suggested invocation (evidence): nohup bash orch_p003.sh phase1 \
#   > /mnt/nvme/XeLlama.cpp/.packet002/p003-run/matrix_phase1.out 2>&1 &
#
# Estimates (updated by S3-02 from prior-generation actuals; S3-04/S3-05
# re-measure): phase1 4 x ~12-15 min accuracy (S-05 actual 14m16s/12m10s)
#   + guards/sleeps => ~55-65 min, longest silence ~4 min (34k pp + load).
# phase2 6 x ~9-11 min (load ~2 min + step0 pp 351s + decode + teardown)
#   => ~60-75 min, longest silence ~6-8 min, sdev arm max ~10 min (R6);
#   sdev load-failure attempts add ~1-2 min each (fast-fail; 12 min only
#   if a load hangs without dying).
#
# Lesson carried from S3-01: setvars is sourced FIRST, before any piped
# command substitution (setvars stopped a piped pipeline shell last time).
set -u
# setvars FIRST (S3-01 lesson: sourcing it inside a piped shell stopped it).
# ALLOW_NO_SETVARS=1 exists only for static inspection runs off the Arc host
# (e.g. dryrun); GPU runs on Arc must use the real setvars (default).
SETVARS=${SETVARS:-/opt/intel/oneapi/setvars.sh}
if [ -f "$SETVARS" ]; then
    set +u
    source "$SETVARS" --force >/dev/null 2>&1 || { echo "[P003] setvars FAILED"; exit 1; }
    set -u
else
    echo "[P003] setvars not found at $SETVARS"
    [ "${ALLOW_NO_SETVARS:-0}" = 1 ] || exit 1
    echo "[P003] ALLOW_NO_SETVARS=1 -> continuing (static/off-host inspection only)"
fi
echo "[P003] GGML_SYCL_DEVICE_ARCH before unset = [${GGML_SYCL_DEVICE_ARCH:-UNSET}]; JIT (owner-confirmed 2026-12-16), explicit unset as defense"
unset GGML_SYCL_DEVICE_ARCH 2>/dev/null || true

# resolve our own path BEFORE any cd (used by selftest's bash -n)
ORCH_SELF=$(readlink -f "$0" 2>/dev/null || true)

# cwd outside the git tree: conditions.txt then omits the stale git= line
# (S-09 F-05 hygiene; arm identity rides on bin_sha + notes)
cd "$HOME" || exit 1

W2=${W2:-/mnt/nvme/XeLlama.cpp/.packet002/p003-run}
H=$W2/run-p003-arms.sh
V=$W2/p003_verdict.py
H_SHA_EXPECT=${H_SHA_EXPECT:-8b4d17d20f8736d59a88d4e9ff1f777dce4591dc9ed08db08f17e01c018a533c}
CANON=${CANON:-/mnt/nvme/XeLlama.cpp/.packet002/s09-control/run-topk-mask-v3.sh}
CANON_SHA=b1fea5823ac42571857f7ba26f7f140f16d021953ec98d195890944967f51359

REPO=/mnt/nvme/XeLlama.cpp/.packet002/repo
BBASE_BIN=$REPO/bbase/bin/llama-server
BBASE_SHA=3047c467a3999275d4bc00292253338497c40595a9417aa2b235cc94e2ea04ed
AFTER_BIN=$REPO/bafter-p003/bin/llama-server
AFTER_SHA=3321b51ee10c9da74afd7e726f46028e7828d05a59d45465f61f0d21b823122f

export MODEL=${MODEL:-/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-QSA-Unsloth-UD-Q4_K_M.gguf}
export DRAFTER=${DRAFTER:-/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-DFlash2-Q4_K_M-ownhead.gguf}
export PORT=18099
export OUT=$W2/run
export CTX=262144
export SESSION_APPENDS=3
export BUILD_MODE='JIT (owner-confirmed 2026-12-16)'

# guards / arm knobs
L0_IDLE_MAX=${L0_IDLE_MAX:-1073741824}          # 1 GiB; idle baseline 62 MB (S-05/S-09)
DEV_TARGET=${DEV_TARGET:-SYCL0}                 # confirm via list-devices: must be the 24 GB B60 (R1)
SDEV_CTX_CANDIDATES=${SDEV_CTX_CANDIDATES:-"262144 131072 98304 81920 73728 65536"}  # descending: first fit = largest fitting ctx (R1). floor 65536 >= step0 61,961+128
PROD_SPLIT="-sm tensor -ts 6,4"

log() { echo "[P003] $* | UTC $(date -u +%FT%TZ)"; }
die() { echo "[P003] ABORT: $*" >&2; exit "${2:-1}"; }

verify_bins() {
    local got
    for pair in "$BBASE_BIN|$BBASE_SHA" "$AFTER_BIN|$AFTER_SHA"; do
        local b=${pair%%|*} want=${pair##*|}
        [ -x "$b" ] || die "bin not executable: $b" 4
        got=$(sha256sum "$b" | cut -d' ' -f1)
        [ "$got" = "$want" ] || die "bin sha drift (R4): $b got=$got want=$want" 4
        log "bin ok: $b sha=$got"
    done
}

# ③ per-run guards: production service inactive / no llama-server / no
# /dev/dri consumer / GPU idle at the L0 baseline. Never touches anything.
guards() {
    local tag=$1
    local svc fus l0 used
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

# comparability: regenerated fixtures MUST equal the S-05 bundle files
# (byte-identical fixtures = same workload as packet-002 evidence; verified
# by S3-02 local + on-host regeneration, sha256sum -c below)
fixture_check() {
    mkdir -p "$OUT/fixtures"
    if [ ! -f "$OUT/fixtures/session-step0.txt" ]; then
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
EOF
    ) || die "fixture sha mismatch vs S-05 bundle (comparability broken; stop and report)"
    log "fixtures OK: 6 accuracy + session-step0 == S-05 bundle bytes"
}

prep() {
    [ -d "$W2" ] || die "missing $W2 (Arc-side working dir; create + scp the S3-02 scripts first)" 1
    verify_bins
    if [ "${SKIP_SELFTEST:-0}" != 1 ]; then
        log "harness on-host selftest before first use (S-09 operational rule; no GPU)"
        SELFTEST_TMP=$W2/selftest-tmp sh "$H" selftest || die "harness selftest FAILED before first use" 1
    fi
    [ -f "$OUT/tools/l0_vram.py" ] || die "harness tools missing ($OUT/tools) - run selftest first" 1
    fixture_check
}

run_acc() { # $1 rep $2 bin $3 notes   (production shape, NO deviation)
    guards "$1"
    log "==== $1 accuracy START"
    local rc=0
    ARM="$1" BIN="$2" ARM_NOTES="$3" \
        DRAFT_ON=1 SPLIT_ARGS="$PROD_SPLIT" GGML_SYCL_SPARSE_FA=1 CTX=262144 \
        sh "$H" accuracy || rc=$?
    log "==== $1 accuracy END rc=$rc"
    [ $rc -eq 0 ] || die "accuracy $1 rc=$rc (a failed run is not evidence; stop and report)" $rc
    sleep 15
}

verdict() { # $@ -> p003_verdict.py args; non-zero = coded stop
    local rc=0
    python3 "$V" "$@" || rc=$?
    return $rc
}

phase1() {
    log "PHASE1 (<=34k repeat-control) start"
    prep
    local rc=0
    run_acc bb_rep1 "$BBASE_BIN" "bin=bbase@714a139ec (sha 3047c467..) baseline arm; production shape, NO deviation; p003 <=34k repeat-control rep1"
    run_acc bb_rep2 "$BBASE_BIN" "bin=bbase@714a139ec (sha 3047c467..) baseline arm; production shape, NO deviation; p003 <=34k repeat-control rep2"
    verdict "$OUT" phase1 bbase || { rc=$?; log "STOP CONDITION: bbase within-arm not STABLE (rc=$rc) - after-arm reps and phase2 are blocked; report with phase1_verdict.txt"; exit $rc; }
    run_acc af_rep1 "$AFTER_BIN" "bin=bafter-p003@431b7ccf4 (sha 3321b51e..) after arm; production shape, NO deviation; p003 <=34k repeat-control rep1"
    run_acc af_rep2 "$AFTER_BIN" "bin=bafter-p003@431b7ccf4 (sha 3321b51e..) after arm; production shape, NO deviation; p003 <=34k repeat-control rep2"
    verdict "$OUT" phase1 both || { rc=$?; log "phase1 verdict NOT STABLE (rc=$rc) - phase2 blocked"; exit $rc; }
    log "PHASE1 done OVERALL=STABLE (verdict: $OUT/phase1_verdict.txt)"
}

run_step0_pair() { # $1 prefix $2 bin $3 deviation-notes $4 DRAFT_ON $5 SPLIT_ARGS $6 SPARSE_FA
    local prefix=$1 bin=$2 notes=$3 draft=$4 split=$5 spfa=$6
    local rep c rc ladder="262144"
    [ "$prefix" = sdev ] && ladder="$SDEV_CTX_CANDIDATES"
    for rep in r1 r2; do
        rc=1
        local try="$ladder"
        # sdev rep2 reuses the ctx that fit in rep1 (both reps must share ctx)
        [ "$prefix" = sdev ] && [ -n "${SDEV_CTX_USED:-}" ] && try="$SDEV_CTX_USED"
        for c in $try; do
            guards "${prefix}_${rep}"
            log "==== ${prefix}_${rep} session0 START ctx=$c draft_on=$draft split=[$split] sparse_fa=$spfa"
            local rc2=0
            ARM="${prefix}_${rep}" BIN="$bin" ARM_NOTES="$notes (rep $rep, ctx $c)" \
                DRAFT_ON="$draft" SPLIT_ARGS="$split" GGML_SYCL_SPARSE_FA="$spfa" CTX="$c" \
                sh "$H" session0 || rc2=$?
            log "==== ${prefix}_${rep} session0 END rc=$rc2"
            if [ $rc2 -eq 0 ]; then
                [ "$prefix" = sdev ] && export SDEV_CTX_USED=$c
                rc=0
                break
            fi
            if [ "$prefix" = sdev ]; then
                # R1: keep every failed load as evidence; largest fitting ctx wins
                [ -d "$OUT/${prefix}_${rep}" ] && mv "$OUT/${prefix}_${rep}" "$OUT/${prefix}_${rep}_loadfail_ctx${c}"
                log "sdev load failed at ctx=$c; evidence kept at $OUT/${prefix}_${rep}_loadfail_ctx${c}; next candidate"
                continue
            fi
            die "${prefix}_${rep} rc=$rc2 (non-sdev session0 failure stops the series for diagnosis)" $rc2
        done
        if [ $rc -ne 0 ] && [ "$prefix" = sdev ]; then
            log "sdev: no ctx candidate in [$ladder] fits on $DEV_TARGET (floor 65536 = step0 61,961+128). Arm stays CANNOT-EVALUATE with loadfail evidence (R1); remaining reps skipped"
            break
        fi
        sleep 20
    done
}

phase2() {
    log "PHASE2 (>=62k step0-only isolation) start"
    # ④ hard gate in code: no >=62k unless phase1 said OVERALL=STABLE (D5)
    grep -q "^OVERALL=STABLE" "$OUT/phase1_verdict.txt" 2>/dev/null \
        || die "phase1 verdict missing or not STABLE - phase2 not allowed (stop condition)" 3
    prep
    run_step0_pair dfoff "$BBASE_BIN" \
        "SINGLE DEVIATION from production shape: DFlash off (no drafter, no spec decoding; acceptance/mean len undefined for this arm, R5). bin=bbase@714a139ec (sha 3047c467..) = same binary as the >=62k reference samples. All other knobs = production (S-09 conditions)" \
        0 "$PROD_SPLIT" 1
    run_step0_pair sdev "$BBASE_BIN" \
        "SINGLE DEVIATION from production shape: tensor split (-sm tensor -ts 6,4) -> single device $DEV_TARGET (-sm none -dev $DEV_TARGET); ctx reduction below 262144 is the capacity consequence of this same deviation (R1), actual -c on the conditions/START lines. bin=bbase@714a139ec (sha 3047c467..) = same binary as the >=62k reference samples. All other knobs = production" \
        1 "-sm none -dev $DEV_TARGET" 1
    run_step0_pair spfa0 "$BBASE_BIN" \
        "SINGLE DEVIATION from production shape: GGML_SYCL_SPARSE_FA=0 (sparse FA off; remaining 6 env vars unchanged = production). bin=bbase@714a139ec (sha 3047c467..) = same binary as the >=62k reference samples. All other knobs = production" \
        1 "$PROD_SPLIT" 0
    local rc=0
    verdict "$OUT" phase2 || { rc=$?; die "phase2 verdict NO-EVIDENCE rc=$rc" $rc; }
    log "PHASE2 done (verdict: $OUT/phase2_verdict.txt)"
}

# ---- no-GPU selftest pieces -----------------------------------------------
argv_probe() { # $1 name [VAR=VAL ...]; fake bin prints its argv and exits ->
    # start_server dies; argv lands in probe/session/server.log. No GPU.
    local name=$1 p=$W2/argvprobe/$1
    shift
    rm -rf "$p"; mkdir -p "$p"
    printf '#!/bin/sh\nprintf "%%s\\n" "$@"\nexit 7\n' > "$p/fake-bin"
    chmod +x "$p/fake-bin"
    ( ARM=probe BIN="$p/fake-bin" OUT="$p" CTX=262144 BUILD_MODE="$BUILD_MODE" \
        env "$@" sh "$H" session ) >/dev/null 2>&1 || true
    cat "$p/probe/session/server.log" > "$p/argv.txt" 2>/dev/null || : > "$p/argv.txt"
    echo "[P003] argv-probe $name: $(wc -w < "$p/argv.txt") words"
}

argv_probe_canon() { # same probe against canonical v3.1 (default knobs)
    local p=$W2/argvprobe/canon_default
    rm -rf "$p"; mkdir -p "$p"
    printf '#!/bin/sh\nprintf "%%s\\n" "$@"\nexit 7\n' > "$p/fake-bin"
    chmod +x "$p/fake-bin"
    ( ARM=probe BIN="$p/fake-bin" OUT="$p" CTX=262144 \
        sh "$CANON" session ) >/dev/null 2>&1 || true
    cat "$p/probe/session/server.log" > "$p/argv.txt" 2>/dev/null || : > "$p/argv.txt"
    echo "[P003] argv-probe canon_default (canonical v3.1): $(wc -w < "$p/argv.txt") words"
}

argv_probe_all() {
    echo "[P003] ---- argv probes (fake binary; proves mechanism equivalence, not by eye) ----"
    if [ -f "$CANON" ] && [ "$(sha256sum "$CANON" | cut -d' ' -f1)" = "$CANON_SHA" ]; then
        argv_probe_canon
        argv_probe p003_default
        if diff -q "$W2/argvprobe/canon_default/argv.txt" "$W2/argvprobe/p003_default/argv.txt" >/dev/null; then
            echo "[P003] OK: default-arm argv is BYTE-IDENTICAL to canonical v3.1"
        else
            echo "[P003] FAIL: default argv differs from canonical v3.1:"
            diff "$W2/argvprobe/canon_default/argv.txt" "$W2/argvprobe/p003_default/argv.txt" | head -10
            exit 1
        fi
    else
        echo "[P003] WARN: canonical v3.1 copy not found at \$CANON with sha $CANON_SHA - byte-identity probe skipped (run from a tree containing it)"
        argv_probe p003_default
    fi
    # single-deviation arms: expected deltas against p003_default
    argv_probe p003_dfoff DRAFT_ON=0
    argv_probe p003_sdev "SPLIT_ARGS=-sm none -dev $DEV_TARGET"
    argv_probe p003_spfa0 GGML_SYCL_SPARSE_FA=0
    for a in dfoff sdev spfa0; do
        echo "[P003] ---- argv delta p003_$a vs default (< default, > arm) ----"
        diff "$W2/argvprobe/p003_default/argv.txt" "$W2/argvprobe/p003_$a/argv.txt" || true
    done
    echo "[P003] ---- conditions excerpts (built by the harness conditions fn) ----"
    for a in p003_default p003_dfoff p003_sdev; do
        echo "-- $a --"
        grep -E "^(arm|bin=|build_mode|kv|dflash|env)" "$W2/argvprobe/$a/probe/session/conditions.txt" 2>/dev/null
    done
}

dryrun() {
    echo "[P003] ---- planned run matrix (dryrun; nothing executed) ----"
    printf '%-7s %-10s %-9s %-5s %-11s %-9s %-18s %-10s %-8s %s\n' \
        PHASE RUN KIND BIN BIN_SHA DRAFT_ON SPLIT SPARSE_FA CTX DEVIATION
    for r in bb_rep1 bb_rep2; do
        printf '%-7s %-10s %-9s %-5s %-11s %-9s %-18s %-10s %-8s %s\n' phase1 "$r" accuracy bbase 3047c467.. 1 "tensor ts 6,4" 1 262144 "NONE (production shape)"
    done
    for r in af_rep1 af_rep2; do
        printf '%-7s %-10s %-9s %-5s %-11s %-9s %-18s %-10s %-8s %s\n' phase1 "$r" accuracy after 3321b51e.. 1 "tensor ts 6,4" 1 262144 "NONE (production shape)"
    done
    for r in dfoff_r1 dfoff_r2; do
        printf '%-7s %-10s %-9s %-5s %-11s %-9s %-18s %-10s %-8s %s\n' phase2 "$r" session0 bbase 3047c467.. 0 "tensor ts 6,4" 1 262144 "DFlash off"
    done
    for r in sdev_r1 sdev_r2; do
        printf '%-7s %-10s %-9s %-5s %-11s %-9s %-18s %-10s %-8s %s\n' phase2 "$r" session0 bbase 3047c467.. 1 "none dev $DEV_TARGET" 1 "262144>" "single device (ctx ladder, R1)"
    done
    for r in spfa0_r1 spfa0_r2; do
        printf '%-7s %-10s %-9s %-5s %-11s %-9s %-18s %-10s %-8s %s\n' phase2 "$r" session0 bbase 3047c467.. 1 "tensor ts 6,4" 0 262144 "GGML_SYCL_SPARSE_FA=0"
    done
    echo "[P003] guards before every run: service inactive / pgrep llama-server empty / fuser /dev/dri empty / L0 used<= $L0_IDLE_MAX"
    echo "[P003] stop condition: p003_verdict.py phase1 exit 3 (within-arm instability) blocks everything after; exit 4 (incomplete) too; phase2 hard-requires OVERALL=STABLE"
    echo "[P003] sdev: ctx ladder [$SDEV_CTX_CANDIDATES] descending, first fit = measured largest; failed loads kept as ${W2}/run/sdev_*_loadfail_ctx*"
}

selftest() {
    echo "[P003] ==== selftest (no GPU, no model load) start UTC $(date -u +%FT%TZ) host=$(hostname) ===="
    [ -n "$ORCH_SELF" ] && bash -n "$ORCH_SELF" || die "bash -n orchestrator FAILED (path=$ORCH_SELF)" 1
    echo "[P003] OK bash -n orchestrator"
    sh -n "$H" && echo "[P003] OK sh -n harness(p003)"
    local hs; hs=$(sha256sum "$H" | cut -d' ' -f1)
    echo "[P003] harness(p003) sha256=$hs"
    if [ "$H_SHA_EXPECT" != "set-at-commit" ]; then
        [ "$hs" = "$H_SHA_EXPECT" ] || die "harness(p003) sha mismatch: $hs != $H_SHA_EXPECT" 1
        echo "[P003] OK harness(p003) sha matches expectation"
    fi
    SELFTEST_TMP=$W2/selftest-tmp sh "$H" selftest || die "harness selftest FAILED" 1
    python3 "$V" selfcheck || die "verdict selfcheck FAILED" 1
    argv_probe_all
    dryrun
    echo "[P003] list-devices hint: run '$0 list-devices' on the Arc host to confirm DEV_TARGET ($DEV_TARGET) is the 24 GB B60"
    echo "[P003] ==== selftest DONE UTC $(date -u +%FT%TZ) (no GPU was touched) ===="
}

list_devices() {
    echo "[P003] device enumeration via '$BBASE_BIN --list-devices' (backend init only; no model load, no kernel, no port binding)"
    "$BBASE_BIN" --list-devices
    echo "[P003] confirm which index is the 24 GB Arc B60 and set DEV_TARGET accordingly (default SYCL0)"
}

case "${1:-}" in
    selftest)     selftest ;;
    list-devices) verify_bins; list_devices ;;
    guards-check) [ -f "$OUT/tools/l0_vram.py" ] || die "run selftest first (creates $OUT/tools)"; guards manual-check; echo "[P003] guards-check PASS (read-only; nothing started)" ;;
    fixture-check) [ -f "$OUT/tools/fixtures.py" ] || die "run selftest first (creates $OUT/tools)"; fixture_check ;;
    dryrun)       dryrun ;;
    phase1)       phase1 ;;
    phase2)       phase2 ;;
    all)          phase1; phase2 ;;
    *)            die "usage: $0 {selftest|list-devices|guards-check|fixture-check|dryrun|phase1|phase2|all}" 64 ;;
esac
