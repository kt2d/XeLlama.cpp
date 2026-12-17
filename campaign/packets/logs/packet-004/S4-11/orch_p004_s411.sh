#!/bin/bash
# orch_p004_s411.sh — packet-004 S4-11: owner-ordered additional measurement (GPU; after result-004)
# Owner ruling 2026-12-16: "Run the additional measurement (ub=1-class load arm and -c 131072
# arm) as an added step after result-004." Design source: .workflow_doc/20_challenge.md
# "additional measurement able to move the verdict" (S4-09 line).
#
# Arms (serial, same window):
#   E (F-01): ub=1 (fallback ub=128) load-only, -lv 4, ctx 262144.
#       Third ub point near ub->0 dissolves the 2-point linearity premise of the reserve
#       ctx-intercept extrapolation (cb(2048)/cb(512) from S4-03 C/D). Breakdown TSV captured too.
#   F (F-02): ctx=131072, ub=2048, load + probes 2048/8192, -lv 4.
#       Severs the ctx-dependence of the first-inference step constant term ~592 MiB
#       (jump model 592.4 + 0.2776*ub from S4-03 ub2048/ub512). Loaded L0 level at half ctx
#       additionally bounds the PHYSICAL (both-slice) reserve ctx content.
#
# Same instrument as S4-03: Arc rig, p004log bin sha 47e6b477..b8c554 (patch 0adf435ae),
#   production argv (byte-copied from run-p004-replay.sh start_server), env 8 vars incl
#   ZES_ENABLE_SYSMAN=1 (D3), LLAMA_RESERVE_TENSOR_LOG=1 non-empty (S4-02 F-01), JIT.
#   Deviations vs production argv, both named per-arm in conditions.txt:
#     -lv 4 (observability-only, S4-03 deviation B mechanism: llama-lib INFO -> TRACE(4) map)
#     arm F also deviates CTX 131072 (this IS the designed measurement variable, not a hidden one).
#   Probe workload byte-identical to harness vram phase (same filler + ask.py + sampling order).
#
# R1 stop (before every launch, read-only): llama-server.service active / any llama-server
#   process / /dev/dri consumer / L0 used > 1 GiB (idle baseline ~62 MB) -> NEVER launch,
#   STOP-REPORT, exit 2 (window is owner decision).
# R4 stop (pre-audit): p004log bin sha / nest clone HEAD / bbase / bafter-p003 / shared-tree
#   HEAD drift -> exit 4 before any GPU touch.
# Estimates (S4-03/S4-07 warm precedents): E load ~20-30 s; F load ~20-30 s + probe 2048
#   ~19.5 s + probe 8192 ~40-70 s; whole window ~3-6 min + guards. Longest silence < ~80 s.
set -u

W=/mnt/nvme/XeLlama.cpp/.packet002/s411
REPO=/mnt/nvme/XeLlama.cpp/.packet002/repo
H_SRC=/mnt/nvme/XeLlama.cpp/.packet002/p004-run/run-p004-replay.sh
H=$W/run-p004-replay.sh
H_SHA=e7640305d9207feb5ab9756715af7892b29fad497a0819a4bb230866d0baec37
BIN=$REPO/p004log/bin/llama-server
BIN_SHA=47e6b477117d02f193eb173937ae66b8adb5874c2b049c8df40f4d8739b8c554
BBASE_SHA=3047c467a3999275d4bc00292253338497c40595a9417aa2b235cc94e2ea04ed
BAFTER_SHA=3321b51ee10c9da74afd7e726f46028e7828d05a59d45465f61f0d21b823122f
HEAD_EXPECT=0adf435ae9795fbd725f1ae4fe9fb4d578f93cad
SHARED_HEAD_EXPECT=431b7ccf4
L0_IDLE_MAX=1073741824

UB_E=${UB_E:-1}            # arm E third point (owner ruling: ub=1, or ub128)
UB_E_FALLBACK=128
CTX_F=131072
UB_F=2048
PROBES_F="2048 8192"
PORT=18099

mkdir -p "$W"
cd "$W" || exit 1
L0=$W/run/tools/l0_vram.py

ts(){ echo "[S411 $(date -u +%FT%TZ)] $*"; }
die(){ ts "ABORT: $*"; exit "${2:-1}"; }

export MODEL=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-QSA-Unsloth-UD-Q4_K_M.gguf
export DRAFTER=/mnt/nvme/XeLlama.cpp/models/MTP/Qwen3.8-27B-DFlash2-Q4_K_M-ownhead.gguf
export ZES_ENABLE_SYSMAN=1                    # 8th production var (D3)
export GGML_SYCL_SPARSE_FA=1 GGML_SYCL_FA_DPAS_SG8=1 GGML_SYCL_SPARSE_FA_PREFILL=32
export GGML_SYCL_FA_ONEDNN=0 GGML_SYCL_DPAS_GEMM=0 LLAMA_SERVER_SLOTS_DEBUG=1 LLAMA_DFLASH_DEV=0
export LLAMA_RESERVE_TENSOR_LOG=1             # non-empty (S4-02 F-01)

# ---------- 0. pre-audit (read-only; R4 before any GPU touch) ----------
ts "=== PRE-AUDIT (read-only) ==="
[ -f "$H_SRC" ] || die "harness not found: $H_SRC" 1
got=$(sha256sum "$H_SRC" | cut -d' ' -f1)
[ "$got" = "$H_SHA" ] || die "harness sha drift: $got != $H_SHA" 1
cp -f "$H_SRC" "$H"
ts "harness ok sha=$got (copied to $H)"
got=$(sha256sum "$BIN" | cut -d' ' -f1)
[ "$got" = "$BIN_SHA" ] || die "p004log bin sha DRIFT: got=$got want=$BIN_SHA -> STOP-REPORT" 4
ts "p004log bin sha RE-VERIFIED ok: $got"
got=$(sha256sum "$REPO/bbase/bin/llama-server" | cut -d' ' -f1)
[ "$got" = "$BBASE_SHA" ] || die "bbase sha drift: $got" 4
ts "bbase sha unchanged: $got"
got=$(sha256sum "$REPO/bafter-p003/bin/llama-server" | cut -d' ' -f1)
[ "$got" = "$BAFTER_SHA" ] || die "bafter-p003 sha drift: $got" 4
ts "bafter-p003 sha unchanged: $got"
( cd "$REPO" && echo "nest HEAD=$(git rev-parse HEAD) branch=$(git branch --show-current || echo detached) ref_p004capacity=$(git rev-parse p004-capacity 2>/dev/null)" ) | tee "$W/pre_audit.txt"
nest_head=$( cd "$REPO" && git rev-parse HEAD )
[ "$nest_head" = "$HEAD_EXPECT" ] || die "nest clone HEAD drift: $nest_head != $HEAD_EXPECT" 4
ts "nest clone HEAD ok: $nest_head (ref p004-capacity)"
shared_head=$(git -C /mnt/nvme/XeLlama.cpp rev-parse HEAD 2>/dev/null)
[ "${shared_head:0:9}" = "${SHARED_HEAD_EXPECT:0:9}" ] || die "shared tree HEAD moved: $shared_head" 4
ts "shared tree HEAD unchanged: $shared_head (zero git writes)"
ts "disk: $(df -h /mnt/nvme | tail -1)"

# setvars under set -u silently kills bash (S4-01 lesson) -> +u/-u guard
set +u; source /opt/intel/oneapi/setvars.sh --force >/dev/null 2>&1 || die "setvars failed" 1; set -u
[ -z "${GGML_SYCL_DEVICE_ARCH:-}" ] || die "GGML_SYCL_DEVICE_ARCH set (${GGML_SYCL_DEVICE_ARCH}) - JIT broken" 1
ts "toolchain ready; JIT confirmed (ARCH unset)"

# ---------- guards (R1; read-only; same procedure as S4-03/S4-07) ----------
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
    l0=$(python3 "$L0" 2>/dev/null | tail -1)
    case "$l0" in OK\ used=*) : ;; *) die "guards[$_tag]: L0 sampler failed: $l0" 2 ;; esac
    used=${l0#*used=}; used=${used%% *}
    [ "$used" -le "$L0_IDLE_MAX" ] || { ts "STOP-REPORT R1: GPU not idle in guards[$_tag]: $l0 - NOT launching"; exit 2; }
    ts "guards[$_tag] OK: service=$svc pgrep=none fuser=empty L0_used=$used (idle; baseline ~62 MB)"
}

vram_sample(){   # vram_sample DIR LABEL -> echoes used_bytes; appends TSV
    _dir=$1 _label=$2
    _l0=$(python3 "$L0" 2>/dev/null | tail -1)
    case "$_l0" in OK\ used=*) : ;; *) echo "VRAM sample failed for $_label" >> "$W/$_dir/vram_samples.tsv"; return 1 ;; esac
    _val=$(echo "$_l0" | sed -E 's/OK used=([0-9]+) total=([0-9]+)/\1/')
    _tot=$(echo "$_l0" | sed -E 's/OK used=([0-9]+) total=([0-9]+)/\2/')
    python3 "$L0" > "$W/$_dir/vram_l0_audit.txt" 2>&1
    printf '%s\t%s\t%s\t%s\n' "$(date +%s)" "$_label" "$_val" "$_tot" >> "$W/$_dir/vram_samples.tsv"
    echo "$_val"
}

write_conditions(){  # write_conditions DIR UB CTX EXTRA_NOTES
    _dir=$1 _ub=$2 _ctx=$3 _notes=$4
    {
        echo "== measurement conditions (premise-sheet v1 hard gate 3) =="
        echo "arm=p004log-s411 phase=$_dir ub=$_ub ctx=$_ctx"
        echo "date=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
        echo "model=$MODEL"
        echo "drafter=$DRAFTER"
        echo "bin=$BIN bin_sha=$BIN_SHA"
        echo "build_mode=JIT (owner-confirmed 2026-12-16) notes=$ARM_NOTES; $_notes"
        echo "kv=-ctk q8_0 -ctv q4_0 | -sm tensor -ts 6,4 | -b 4096 -ub $_ub -c $_ctx"
        echo "-np 1 --ctx-checkpoints 4 --checkpoint-min-step 8192"
        echo "dflash=draft-dflash n-max 3 draft-ubatch 256 dev SYCL0 (ngld 99)"
        echo "env=GGML_SYCL_SPARSE_FA=$GGML_SYCL_SPARSE_FA GGML_SYCL_FA_DPAS_SG8=$GGML_SYCL_FA_DPAS_SG8 GGML_SYCL_SPARSE_FA_PREFILL=$GGML_SYCL_SPARSE_FA_PREFILL GGML_SYCL_FA_ONEDNN=$GGML_SYCL_FA_ONEDNN GGML_SYCL_DPAS_GEMM=$GGML_SYCL_DPAS_GEMM LLAMA_SERVER_SLOTS_DEBUG=$LLAMA_SERVER_SLOTS_DEBUG LLAMA_DFLASH_DEV=$LLAMA_DFLASH_DEV ZES_ENABLE_SYSMAN=$ZES_ENABLE_SYSMAN"
        echo "env_observability=LLAMA_RESERVE_TENSOR_LOG=1 (non-empty, S4-02 F-01)"
    } > "$W/$_dir/conditions.txt"
}

start_server_lv4(){  # start_server_lv4 DIR UB CTX -> sets SRV_PID; argv byte-copied + -lv 4
    _dir=$1 _ub=$2 _ctx=$3
    printf '%s\n' "$BIN" -m "$MODEL" -md "$DRAFTER" --spec-type draft-dflash \
      --spec-draft-n-max 3 --spec-draft-n-ubatch 256 -devd SYCL0 -ngld 99 -ngl 99 \
      -sm tensor -ts 6,4 -ctk q8_0 -ctv q4_0 -fa on -np 1 -t 6 -b 4096 -ub "$_ub" \
      -c "$_ctx" --ctx-checkpoints 4 --checkpoint-min-step 8192 --jinja \
      --host 127.0.0.1 --port "$PORT" -lv 4 > "$W/$_dir/argv.txt"
    ( nohup "$BIN" -m "$MODEL" -md "$DRAFTER" \
        --spec-type draft-dflash --spec-draft-n-max 3 \
        --spec-draft-n-ubatch 256 -devd SYCL0 -ngld 99 \
        -ngl 99 -sm tensor -ts 6,4 \
        -ctk q8_0 -ctv q4_0 -fa on -np 1 -t 6 \
        -b 4096 -ub "$_ub" -c "$_ctx" \
        --ctx-checkpoints 4 --checkpoint-min-step 8192 \
        --jinja --host 127.0.0.1 --port "$PORT" -lv 4 \
        > "$W/$_dir/server.log" 2>&1 & echo $! > "$W/$_dir/srv.pid" )
    SRV_PID=$(cat "$W/$_dir/srv.pid")
    _i=0
    while [ "$_i" -lt 360 ]; do
        if curl -s "http://127.0.0.1:$PORT/health" 2>/dev/null | grep -q '"status":"ok"'; then
            return 0
        fi
        kill -0 "$SRV_PID" 2>/dev/null || { tail -8 "$W/$_dir/server.log"; return 1; }
        sleep 2; _i=$((_i + 1))
    done
    kill "$SRV_PID" 2>/dev/null
    return 1
}

extract_arm(){  # extract_arm DIR  -> presence counts, Meta/KV context lines, assert/UR, observability
    _dir=$1
    _D=$W/$_dir
    nb=$(grep -c "kind=node " "$_D/server.log" 2>/dev/null || true)
    bg=$(grep -c "BEGIN graph nodes" "$_D/server.log" 2>/dev/null || true)
    en=$(grep -c "END nodes_total" "$_D/server.log" 2>/dev/null || true)
    ts "ub-info $_dir: BEGIN=$bg kind=node=$nb END=$en log=$(grep -c '' "$_D/server.log") lines"
    if [ "$bg" -lt 1 ] || [ "$en" -lt 1 ]; then
        return 6
    fi
    grep -inE 'sched_reserve|reserve took|compute buffer size|KV buffer size|rotation buffer|RS buffer|model buffer|output buffer|memory breakdown|unaccounted|indexer KV' "$_D/server.log" \
      | grep -ivE 'kind=node' > "$_D/buffer_context_lines.txt" 2>/dev/null || true
    n=$(grep -c -E 'GGML_ASSERT|UR_RESULT_ERROR' "$_D/server.log" 2>/dev/null || true)
    echo "assert_ur_error_lines=$n" > "$_D/assert_ur.txt"
    {
        echo "LLAMA_RESERVE_TENSOR_LOG=1 (non-empty; S4-02 F-01)"
        echo "ON confirmation this arm: BEGIN graph nodes lines present = $bg"
    } > "$_D/observability_env.txt"
    return 0
}

# ---------- 1. offline selftest (installs $OUT/tools; no GPU, no server) ----------
export OUT=$W/run
ts "=== harness selftest (offline) ==="
SELFTEST_TMP=$W/selftest-tmp sh "$H" selftest > "$W/selftest.out" 2>&1 || die "selftest failed - see $W/selftest.out" 1
[ -f "$L0" ] || die "tools missing after selftest" 1
ts "selftest PASS (tools at $W/run/tools)"

# ---------- 2. ARM E (F-01): ub=$UB_E load-only, -lv 4, ctx 262144 ----------
ARM_NOTES='S4-11 additional measurement (owner ruling 2026-12-16) arm E = F-01 third ub point; bin=p004log@0adf435ae; production shape + -lv 4 only; load-only (no probes; sched_reserve happens at context-creation/load)'
guards pre-armE
E_DIR=breakdown/f01_ub${UB_E}
mkdir -p "$W/$E_DIR"
write_conditions "$E_DIR" "$UB_E" 262144 "deviation=SINGLE named vs production argv: -lv 4 (observability-only, S4-03 deviation B; allocation zero-diff). Purpose: cb(ub) third point near ub->0 + reserve breakdown"
ts "=== ARM E START (ub=$UB_E load-only -lv 4, ctx 262144) ==="
if start_server_lv4 "$E_DIR" "$UB_E" 262144; then
    sleep 5
    python3 "$L0" > "$W/$E_DIR/vram_l0_audit.txt" 2>&1
    ts "armE loaded: $(tail -1 "$W/$E_DIR/vram_l0_audit.txt")"
    if ! extract_arm "$E_DIR"; then
        kill "$SRV_PID" 2>/dev/null; sleep 5
        die "armE breakdown lines absent at -lv 4 - logger assumption broken; STOP-REPORT" 6
    fi
    kill "$SRV_PID" 2>/dev/null; wait "$SRV_PID" 2>/dev/null; sleep 5
    ts "=== ARM E DONE (ub=$UB_E) ==="
else
    ts "armE ub=$UB_E FAILED to load (raw kept, renamed _FAILED) - fallback ub=$UB_E_FALLBACK"
    mv "$W/$E_DIR" "${E_DIR}_FAILED"
    guards pre-armE-fallback
    UB_E=$UB_E_FALLBACK
    E_DIR=breakdown/f01_ub${UB_E}
    mkdir -p "$W/$E_DIR"
    write_conditions "$E_DIR" "$UB_E" 262144 "deviation=SINGLE named vs production argv: -lv 4 (observability-only). ub=1 attempt failed at load (raw: breakdown/f01_ub1_FAILED); ub128 is the designed alternative of the owner ruling. Purpose: cb(ub) third point + breakdown"
    ts "=== ARM E (fallback) START (ub=$UB_E) ==="
    start_server_lv4 "$E_DIR" "$UB_E" 262144 || { tail -12 "$W/$E_DIR/server.log"; die "armE fallback ub=$UB_E also failed - STOP-REPORT" 5; }
    sleep 5
    python3 "$L0" > "$W/$E_DIR/vram_l0_audit.txt" 2>&1
    ts "armE fallback loaded: $(tail -1 "$W/$E_DIR/vram_l0_audit.txt")"
    extract_arm "$E_DIR" || { kill "$SRV_PID" 2>/dev/null; sleep 5; die "armE fallback breakdown lines absent - STOP-REPORT" 6; }
    kill "$SRV_PID" 2>/dev/null; wait "$SRV_PID" 2>/dev/null; sleep 5
    ts "=== ARM E (fallback ub=$UB_E) DONE ==="
fi

# ---------- 3. ARM F (F-02): ctx=131072 ub=2048 load + probes, -lv 4 ----------
guards between-arms
F_DIR=run/f02_ctx131k_ub2048
mkdir -p "$W/$F_DIR"
ARM_NOTES='S4-11 additional measurement (owner ruling 2026-12-16) arm F = F-02 ctx-dependence severing; bin=p004log@0adf435ae; production shape + -lv 4; CTX=131072 is the DESIGNED variable (not hidden); probes byte-identical to harness vram phase'
write_conditions "$F_DIR" "$UB_F" "$CTX_F" "deviations vs production argv: -lv 4 (observability-only, S4-03 deviation B) + -c 131072 (designed measurement variable). Purpose: first-inference jump const-term ctx-dependence + loaded-level physical reserve bound"
ts "=== ARM F START (ctx=$CTX_F ub=$UB_F load+probes [$PROBES_F] -lv 4) ==="
printf 'epoch\tlabel\tused_bytes\ttotal_bytes\n' > "$W/$F_DIR/vram_samples.tsv"
: > "$W/$F_DIR/probes.jsonl"
_used=$(vram_sample "$F_DIR" pre_load) || die "F: VRAM sampler unusable" 5
ts "F VRAM at load start: $_used"
start_server_lv4 "$F_DIR" "$UB_F" "$CTX_F" || { tail -12 "$W/$F_DIR/server.log"; die "F: server failed to load at ctx=$CTX_F" 5; }
_used=$(vram_sample "$F_DIR" loaded) || ts "warn: F loaded sample failed"
ts "F VRAM after load: $_used"
for p in $PROBES_F; do
    _f="$W/$F_DIR/probe-$p.txt"
    python3 - "$_f" "$p" <<'PY_PROBE'
import sys
# ~16 tokens/line filler (byte-identical to run-p004-replay.sh vram phase)
out, tokens = sys.argv[1], int(sys.argv[2])
n_lines = max(1, int(tokens / 15.5))
with open(out, "w") as w:
    for i in range(n_lines):
        w.write("Probe line %05d: the warehouse ledger lists crates, "
                "barrels, and pallets moved between the depots.\n" % i)
PY_PROBE
    REC="$W/$F_DIR/probes.jsonl" PORT="$PORT" NEEDLE_CODE="" \
        python3 "$W/run/tools/ask.py" "probe-$p" comp "$_f" 1 false 1234 0 || die "F: probe $p failed" 5
    _used=$(vram_sample "$F_DIR" "probe_$p") || ts "warn: F probe sample failed"
    python3 - "$W/$F_DIR/probes.jsonl" "$_used" <<'PY_PATCH'
import json, sys
path, used = sys.argv[1], int(sys.argv[2])
lines = [json.loads(x) for x in open(path) if x.strip()]
if lines:
    lines[-1]["vram_used"] = used
    with open(path, "w") as f:
        for l in lines:
            f.write(json.dumps(l) + "\n")
PY_PATCH
    ts "F probe-$p done (vram_used=$_used)"
done
kill "$SRV_PID" 2>/dev/null; wait "$SRV_PID" 2>/dev/null
sleep 5
_used=$(vram_sample "$F_DIR" post_stop) || ts "warn: F post-stop sample failed"
ts "F VRAM after stop: $_used (should return near pre_load)"
python3 "$W/run/tools/slope.py" "$W/$F_DIR/probes.jsonl" "$W/$F_DIR/slope.txt"
extract_arm "$F_DIR" || ts "warn: F breakdown presence check returned $?"
ts "=== ARM F DONE ==="

# ---------- 4. teardown record ----------
post_svc=$(systemctl is-active llama-server.service 2>/dev/null || true)
ts "post-run: service=$post_svc pgrep=$(pgrep -x llama-server | wc -l) fuser=[$(fuser /dev/dri/* 2>/dev/null || true)] L0=[$(python3 "$L0" 2>/dev/null | tail -1)]"
ts "=== S4-11 WINDOW DONE (arm E ub=$UB_E + arm F ctx=$CTX_F) rc=0 ==="
