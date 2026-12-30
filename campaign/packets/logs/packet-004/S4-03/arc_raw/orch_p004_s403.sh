#!/bin/bash
# orch_p004_s403.sh — packet-004 S4-03 GPU measurement series A (serial, first; NO replay run)
# 2 arms: p004log @ ub2048 / ub512; production shape; env 8 vars incl ZES_ENABLE_SYSMAN=1 (D3)
#   + observability env LLAMA_RESERVE_TENSOR_LOG=1 (NON-EMPTY per S4-02 F-01; ON for both arms).
# Mechanism: run-p004-replay.sh `vram` phase (canonical-harness v3.1 derivative, sha e7640305..;
#   D2 reuse - harness UNTOUCHED here). This file is driver-only: pre-audit (R4), guards (R1),
#   R3 slope checkpoint, reserve-breakdown parse (F-02 key-anchored), tensor-locator raw,
#   teardown record.
# R1 stop: llama-server.service active / any llama-server process / /dev/dri consumer /
#   GPU not idle at L0 baseline -> NEVER start a server; STOP-REPORT and exit 2.
# R3 gate (same-instrument bbase, arbitrated - see S4-03 report §Design-deviations):
#   |patched slope - bbase@S-05 slope| > 1.0 KiB/token -> STOP-REPORT before next arm, exit 3.
#   bbase@S-05 same-instrument slopes: ub2048=17.0736  ub512=1.0299 (slope.txt).
#   premise-sheet 42.6/39.7/37.4 = REFERENCE ONLY (single-B60 discrimination instrument;
#   S-05 README:52-55: absolute comparison not possible - bbase itself deviates ~-25 KiB/token
#   there, so it cannot serve as the perturbation gate).
# Estimates: per arm ~8-12 min (load 3-5 min + probes 19.7/68.4/141.8 s precedents + teardown);
#   whole window ~25-35 min. Longest silence ~6-7 min (load + 16k pp = 141.8 s precedent).
set -u

W=/mnt/nvme/XeLlama.cpp/.packet002/s403
REPO=/mnt/nvme/XeLlama.cpp/.packet002/repo
H_SRC=${H_SRC:-/mnt/nvme/XeLlama.cpp/.packet002/p004-run/run-p004-replay.sh}
H=$W/run-p004-replay.sh
H_SHA=e7640305d9207feb5ab9756715af7892b29fad497a0819a4bb230866d0baec37
BIN=$REPO/p004log/bin/llama-server
BIN_SHA=47e6b477117d02f193eb173937ae66b8adb5874c2b049c8df40f4d8739b8c554
BBASE_SHA=3047c467a3999275d4bc00292253338497c40595a9417aa2b235cc94e2ea04ed
BAFTER_SHA=3321b51ee10c9da74afd7e726f46028e7828d05a59d45465f61f0d21b823122f
HEAD_EXPECT=0adf435ae9795fbd725f1ae4fe9fb4d578f93cad
SHARED_HEAD_EXPECT=431b7ccf4

SLOPE_TOL=1.0
SLOPE_UB2048_BASE=17.0736
SLOPE_UB512_BASE=1.0299
REF_UB2048_SHEET=42.6
REF_UB512_SHEET=37.4

mkdir -p "$W"
cd "$W" || exit 1

ts(){ echo "[S403 $(date -u +%FT%TZ)] $*"; }
die(){ ts "ABORT: $*"; exit "${2:-1}"; }

export MODEL=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-QSA-Unsloth-UD-Q4_K_M.gguf
export DRAFTER=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-DFlash2-Q4_K_M-ownhead.gguf
export PORT=18099
export CTX=262144
export VRAM_PROBES="2048 8192 16384"
export OUT=$W/run
export BUILD_MODE='JIT (owner-confirmed 2026-12-16)'
export ZES_ENABLE_SYSMAN=1                    # 8th production var (D3); also guards l0 sampler
export LLAMA_RESERVE_TENSOR_LOG=1             # F-01: non-empty string; ON for BOTH arms
L0_IDLE_MAX=1073741824                        # 1 GiB; idle baseline ~62 MB (S-05/S4-05)

ARM_NOTES='bin=p004log@0adf435ae (sha 47e6b477..b8c554) packet-004 work1 reserve-breakdown run; production shape, NO deviation; -mg 0 omitted from argv = main_gpu default 0 (behavioral no-op, prod sets it explicitly); observability env LLAMA_RESERVE_TENSOR_LOG=1 (non-empty, ON both arms, F-01); END nodes_total is an upper bound (F-03); node lines parse at kind=node + key anchors (F-02)'

# ---------- 0. pre-audit (read-only; R4-class stop before any GPU touch) ----------
ts "=== PRE-AUDIT (read-only) ==="
[ -f "$H_SRC" ] || die "harness not found: $H_SRC (S4-05 scp expected)" 1
got=$(sha256sum "$H_SRC" | cut -d' ' -f1)
[ "$got" = "$H_SHA" ] || die "harness sha drift: $got != $H_SHA" 1
cp -f "$H_SRC" "$H"
ts "harness ok: $H_SRC sha=$got (copied to $H)"

got=$(sha256sum "$BIN" | cut -d' ' -f1)
[ "$got" = "$BIN_SHA" ] || die "p004log bin sha DRIFT (run-before recheck): got=$got want=$BIN_SHA -> STOP-REPORT, do not launch" 4
ts "p004log bin sha RE-VERIFIED ok: $got"
ts "bin --version: $("$BIN" --version 2>/dev/null | head -2 | tr '\n' ' | ')"

( cd "$REPO" && echo "nest HEAD=$(git rev-parse HEAD) branch=$(git branch --show-current || echo detached) ref_p004capacity=$(git rev-parse p004-capacity 2>/dev/null)" ) \
    | tee -a "$W/pre_audit.txt"
nest_head=$( cd "$REPO" && git rev-parse HEAD )
[ "$nest_head" = "$HEAD_EXPECT" ] || die "nest clone HEAD drift: $nest_head != $HEAD_EXPECT" 4
ts "nest clone HEAD ok: $nest_head (ref p004-capacity)"
got=$(sha256sum "$REPO/bbase/bin/llama-server" | cut -d' ' -f1)
[ "$got" = "$BBASE_SHA" ] || die "bbase sha drift: $got" 4
ts "bbase sha unchanged: $got"
got=$(sha256sum "$REPO/bafter-p003/bin/llama-server" | cut -d' ' -f1)
[ "$got" = "$BAFTER_SHA" ] || die "bafter-p003 sha drift: $got" 4
ts "bafter-p003 sha unchanged: $got"
shared_head=$(git -C /mnt/nvme/XeLlama.cpp rev-parse HEAD 2>/dev/null)
[ "${shared_head:0:9}" = "${SHARED_HEAD_EXPECT:0:9}" ] || die "shared tree HEAD moved: $shared_head" 4
ts "shared tree HEAD unchanged: $shared_head (zero git writes; read-only here)"
ts "disk: $(df -h /mnt/nvme | tail -1)"

# setvars: set +u guard (proven lesson: unset-var reference under set -u silently kills bash)
set +u; source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1 || die "setvars failed" 1; set -u
[ -z "${GGML_SYCL_DEVICE_ARCH:-}" ] || die "GGML_SYCL_DEVICE_ARCH is set (${GGML_SYCL_DEVICE_ARCH}) - JIT broken" 1
ts "toolchain ready (oneAPI); GGML_SYCL_DEVICE_ARCH unset = JIT confirmed for this window"

# ---------- guards (R1; read-only; same procedure as S4-03/S3-02/S4-05) ----------
guards(){
    _tag=$1
    svc=$(systemctl is-active llama-server.service 2>/dev/null || true)
    if [ "$svc" = active ]; then
        ts "STOP-REPORT R1: llama-server.service ACTIVE in guards[$_tag] - NOT launching; window is owner decision"
        exit 2
    fi
    if pgrep -x llama-server >/dev/null 2>&1; then
        ts "STOP-REPORT R1: a llama-server process exists in guards[$_tag] - NOT launching"
        exit 2
    fi
    fus=$(fuser /dev/dri/* 2>/dev/null || true)
    if [ -n "$fus" ]; then
        ts "STOP-REPORT R1: /dev/dri consumer in guards[$_tag]: $fus - NOT launching"
        exit 2
    fi
    _i=0
    while :; do
        l0=$(python3 "$OUT/tools/l0_vram.py" 2>/dev/null | tail -1)
        case "$l0" in OK\ used=*) : ;; *) die "guards[$_tag]: L0 sampler failed: $l0" 2 ;; esac
        used=${l0#*used=}; used=${used%% *}
        [ "$used" -le "$L0_IDLE_MAX" ] && break
        _i=$((_i+1))
        [ "$_i" -ge 12 ] && { ts "STOP-REPORT R1: GPU not idle in guards[$_tag]: $l0 (waited 120s) - NOT launching"; exit 2; }
        ts "guards[$_tag]: L0 used=$used > $L0_IDLE_MAX, waiting for teardown/settle ($_i/12)"; sleep 10
    done
    ts "guards[$_tag] OK: service=$svc pgrep=none fuser=empty L0_used=$used (idle; baseline ~62 MB) who=[$(who | tr '\n' ' ')]"
}

# ---------- 1. offline selftest (writes $OUT/tools; no GPU, no server) ----------
ts "=== harness selftest (offline) ==="
SELFTEST_TMP=$W/selftest-tmp sh "$H" selftest > "$W/selftest.out" 2>&1 || die "selftest failed - see $W/selftest.out" 1
[ -f "$OUT/tools/l0_vram.py" ] || die "tools missing after selftest" 1
ts "selftest PASS (tools at $OUT/tools)"

guards pre-window
guards pre-ub2048

# ---------- 2. arm ub2048 ----------
ts "=== ARM ub2048 START (production shape, env 8 vars + LLAMA_RESERVE_TENSOR_LOG=1) ==="
ARM=p004log BIN="$BIN" VRAM_UBS=2048 ARM_NOTES="$ARM_NOTES" sh "$H" vram || die "arm ub2048 harness rc=$? - read $OUT/p004log/vram/ub2048/server.log; do not continue blindly" 5
ts "=== ARM ub2048 END ==="
ts "post-arm teardown: $(python3 "$OUT/tools/l0_vram.py" 2>/dev/null | tail -1) pgrep=$(pgrep -x llama-server | wc -l)"

# ---------- 3. R3 checkpoint ub2048 (same-instrument bbase gate) ----------
r3check(){
    _ub=$1 _base=$2
    _sl="$OUT/p004log/vram/ub$_ub/slope.txt"
    [ -f "$_sl" ] || die "R3: slope.txt missing for ub$_ub" 5
    val=$(sed -n 's/^slope_kib_per_token=\([0-9.-]*\).*/\1/p' "$_sl")
    [ -n "$val" ] || die "R3: slope NA for ub$_ub (probes insufficient)" 5
    dev=$(python3 -c "print('%.4f' % ($val - $_base))")
    absdev=$(python3 -c "print('%.4f' % abs($val - $_base))")
    ref=$([ "$_ub" = 2048 ] && echo $REF_UB2048_SHEET || echo $REF_UB512_SHEET)
    refdev=$(python3 -c "print('%.4f' % ($val - $ref))")
    ts "R3[ub$_ub]: patched slope=$val vs same-instrument bbase(S-05)=$_base dev=$dev |dev|=$absdev (tol $SLOPE_TOL) | sheet-ref $ref dev-ref=$refdev (REFERENCE ONLY, non-comparable instrument)"
    echo "ub$_ub patched=$val same_instrument_bbase=$_base dev=$dev absdev=$absdev tol=$SLOPE_TOL sheet_ref=$ref dev_vs_sheet=$refdev" >> "$W/slope_check.txt"
    ok=$(python3 -c "print(1 if $absdev <= $SLOPE_TOL else 0)")
    [ "$ok" = 1 ] || { ts "STOP-REPORT R3: |dev|=$absdev KiB/token > $SLOPE_TOL at ub$_ub - suspect patch perturbation; NOT continuing"; exit 3; }
}
r3check 2048 "$SLOPE_UB2048_BASE"

guards between-arms

# ---------- 4. arm ub512 ----------
ts "=== ARM ub512 START ==="
ARM=p004log BIN="$BIN" VRAM_UBS=512 ARM_NOTES="$ARM_NOTES" sh "$H" vram || die "arm ub512 harness rc=$? - read $OUT/p004log/vram/ub512/server.log" 5
ts "=== ARM ub512 END ==="
ts "post-arm teardown: $(python3 "$OUT/tools/l0_vram.py" 2>/dev/null | tail -1) pgrep=$(pgrep -x llama-server | wc -l)"

# ---------- 5. R3 checkpoint ub512 ----------
r3check 512 "$SLOPE_UB512_BASE"

# ---------- 6. post-run state record (teardown evidence) ----------
post_svc=$(systemctl is-active llama-server.service 2>/dev/null || true)
ts "post-run: service=$post_svc pgrep=$(pgrep -x llama-server | wc -l) fuser=[$(fuser /dev/dri/* 2>/dev/null || true)] L0=[$(python3 "$OUT/tools/l0_vram.py" 2>/dev/null | tail -1)]"

# ---------- 7. per-arm extraction: breakdown parse (F-02) + locators + counts ----------
for _ub in 2048 512; do
    D=$OUT/p004log/vram/ub$_ub
    [ -f "$D/server.log" ] || { ts "WARN: no server.log for ub$_ub"; continue; }
    python3 - "$D/server.log" "$D/reserve_breakdown.tsv" "$D/reserve_summary.txt" <<'PY_PARSE'
import re, sys, collections
log, tsv, summ = sys.argv[1:4]
node_re = re.compile(r'kind=node idx=(\d+) name=(.*?) op=(\S+) ne=\[([^\]]*)\] nbytes=(\d+)')
begin = end = None
rows = []
empty_names = 0
with open(log, encoding='utf-8', errors='replace') as f:
    for ln in f:
        if 'BEGIN graph nodes' in ln:
            m = re.search(r'BEGIN graph nodes = (\d+)', ln)
            begin = int(m.group(1)) if m else begin
        if 'END nodes_total' in ln:
            m = re.search(r'END nodes_total = ([\d.]+) MiB', ln)
            end = float(m.group(1)) if m else end
        if 'kind=node ' in ln:
            m = node_re.search(ln)
            if m:
                idx, name, op, ne, nbytes = m.group(1), m.group(2), m.group(3), m.group(4), int(m.group(5))
                if not name.strip():
                    empty_names += 1
                rows.append((int(idx), name, op, ne, nbytes))
with open(tsv, 'w') as w:
    w.write('idx\tname\top\tne\tnbytes\n')
    for r in sorted(rows):
        w.write('%d\t%s\t%s\t%s\t%d\n' % r)
total = sum(r[4] for r in rows)
byop = collections.Counter()
for r in rows:
    byop[r[2]] += r[4]
ub = 2048 if 'ub2048' in tsv else 512
with open(summ, 'w') as w:
    w.write('BEGIN n_nodes=%s  parsed node lines=%d  empty-name nodes=%d  END nodes_total_MiB=%s\n'
            % (begin, len(rows), empty_names, end))
    w.write('parsed nbytes sum=%d (=%.2f MiB)  [upper bound: ggml-alloc alignment/reuse NOT reflected, F-03]\n'
            % (total, total/1024/1024))
    if ub:
        w.write('parsed_sum / ub = %.2f KiB/token (nominal per-token reserve upper bound at this ub)\n'
                % (total/1024.0/ub))
    w.write('top-20 node tensors by nbytes:\n')
    for r in sorted(rows, key=lambda r: -r[4])[:20]:
        w.write('  nbytes=%-12d op=%-24s idx=%-6d name=%s\n' % (r[4], r[2], r[0], r[1]))
    w.write('by-op totals (MiB):\n')
    for op, b in byop.most_common(30):
        w.write('  %-28s %10.2f\n' % (op, b/1024/1024))
print('parsed nodes=%d begin=%s end=%s -> %s' % (len(rows), begin, end, tsv))
PY_PARSE
    grep -inE 'indexer|index_kv|sel_?mask|score' "$D/server.log" > "$D/tensor_locations.txt" 2>/dev/null || true
    grep -inE 'sched_reserve|reserve took|compute buffer size|worst-case|max_nodes|KV|kv_' "$D/server.log" \
        | grep -ivE 'kind=node' > "$D/reserve_context_lines.txt" 2>/dev/null || true
    n=$(grep -c -E 'GGML_ASSERT|UR_RESULT_ERROR' "$D/server.log" 2>/dev/null || true)
    echo "assert_ur_error_lines=$n" > "$D/assert_ur.txt"
    {
        echo "LLAMA_RESERVE_TENSOR_LOG=1  (non-empty string per F-01; ON for BOTH arms; no ON/OFF mixing by design)"
        echo "source: exported by orch_p004_s403.sh; inherited by llama-server child"
        echo "patch: [TAG_P004_RESERVE_TENSOR_LOG] llama_log_reserve_tensors (src/llama-context.cpp @0adf435ae)"
        echo "ON confirmation this arm: BEGIN graph nodes lines present = $(grep -c 'BEGIN graph nodes' "$D/server.log" 2>/dev/null || echo 0)"
    } > "$D/observability_env.txt"
    ts "extraction ub$_ub: breakdown+locators done (assert/UR=$n; locators=$(grep -c '' "$D/tensor_locations.txt" 2>/dev/null || echo 0) lines)"
done

ts "SLOPE_CHECK file:"; cat "$W/slope_check.txt" 2>/dev/null
ts "=== S4-03 WINDOW DONE (all arms + R3 gates PASS) rc=0 ==="
