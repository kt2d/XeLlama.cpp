#!/bin/bash
# S5-01 Phase A (Arc ryzen-5600, nest clone .packet002/repo):
#   guards (production llama-server: confirm only), GPU enumeration (READ-ONLY:
#   sycl-ls + lspci; NO GPU work started), shared-tree HEAD before (git read-only),
#   existing-assets shas before, bundle verify/fetch, checkout d957b22e2 (acc 1),
#   cut working branch p005-xmx (acc 2, D6).
#   GATE: A770 (06:00.0 DG2) absent OR sycl-ls GPU modules != 2 -> exit 42, NO BUILD,
#   stop-and-report (Open Question 2).
# Lessons honored: set +u guard around setvars.sh; absolute paths (no cd side effects).
set -u
P002=/mnt/nvme/XeLlama.cpp/.packet002
R=$P002/repo
S=$P002/s501
BUNDLE=$S/p005-campaign-d957b22e2.bundle
BUNDLE_SHA=da96b62757857a3e5d49a26805e40e5480594377b687a87e7f1144251251ca86
TIP=d957b22e294f6140149890eea6c86565682c41bb
ts(){ date -u +%FT%TZ; }
say(){ echo "[$(ts)] $*"; }
mkdir -p "$S"

say "=== shared tree git state BEFORE (READ-ONLY via --no-optional-locks) ==="
say "shared HEAD: $(git --no-optional-locks -C /mnt/nvme/XeLlama.cpp rev-parse HEAD 2>&1)"
say "shared branch: $(git --no-optional-locks -C /mnt/nvme/XeLlama.cpp branch --show-current 2>&1)"

say "=== guard: production llama-server (confirm only, NEVER touch) ==="
say "systemctl is-active llama-server: $(systemctl is-active llama-server 2>&1)"
say "pgrep llama-server count: $(pgrep -x llama-server 2>/dev/null | wc -l)"

say "=== GPU enumeration (read-only; acceptance 5) ==="
set +u
source /opt/intel/oneapi/setvars.sh >/dev/null 2>&1
set -u
export PATH=/opt/intel/oneapi/2026.2/bin:$PATH
unset ONEAPI_DEVICE_SELECTOR 2>/dev/null || true
sycl-ls > "$S/sycl-ls.txt" 2>&1; say "sycl-ls exit=$?"
cat "$S/sycl-ls.txt"
say "--- lspci module audit (read-only) ---"
lspci -nn 2>/dev/null | grep -iE 'vga|display|3d controller' > "$S/lspci-gpu.txt"; cat "$S/lspci-gpu.txt"
# NOTE gate fix v2 (2026-12-17): first run counted 4 ':gpu' lines because BOTH runtimes
# (opencl + level_zero) enumerate BOTH physical modules. "2 modules" = 2 level_zero GPUs
# (SYCL0=B60 / SYCL1=A770 per result-001 sec.4). Physical BDF audit stays in lspci.
NL0=$(grep -c 'level_zero:gpu' "$S/sycl-ls.txt" 2>/dev/null || echo 0)
A770_OK=0; B60_OK=0
grep -E '^\s*06:00\.0' "$S/lspci-gpu.txt" | grep -qiE 'DG2|A770' && A770_OK=1
grep -E '^\s*10:00\.0' "$S/lspci-gpu.txt" | grep -qiE 'Battlemage|B60|G21' && B60_OK=1
grep -q 'A770' "$S/sycl-ls.txt" && SYCL_A770=1 || SYCL_A770=0
grep -q 'B60' "$S/sycl-ls.txt" && SYCL_B60=1 || SYCL_B60=0
say "level_zero :gpu count: $NL0 (expect 2) | lspci A770(06:00.0 DG2)=$A770_OK B60(10:00.0)=$B60_OK | sycl-ls A770=$SYCL_A770 B60=$SYCL_B60"
if [ "$A770_OK" != 1 ] || [ "$B60_OK" != 1 ] || [ "$NL0" != 2 ] || [ "$SYCL_A770" != 1 ] || [ "$SYCL_B60" != 1 ]; then
  say "FATAL: expected 2 modules (A770 06:00.0 DG2 + B60 10:00.0 Battlemage G21) NOT confirmed."
  say "STOP-AND-REPORT per acceptance 5 / Open Question 2. NO BUILD performed."
  exit 42
fi
say "GPU enumeration PASS: both modules present."

say "=== existing assets BEFORE (acceptance 6) ==="
sha256sum "$R/bbase/bin/llama-server" "$R/bafter-p003/bin/llama-server" "$R/bafter/bin/llama-server" "$R/p004log/bin/llama-server" "$R/p004log/bin/"libllama.so.* > "$S/assets-before.txt" 2>&1; cat "$S/assets-before.txt"
sha256sum "$P002/s09-control/run-topk-mask-v3.sh" >> "$S/assets-before.txt" 2>&1; tail -1 "$S/assets-before.txt"
{ ls -d "$R"/p004-run "$R"/p003-run "$P002"/p004-run "$P002"/p003-run 2>/dev/null; } > "$S/run-dirs.txt" || true
say "run dirs present: $(tr '\n' ' ' < "$S/run-dirs.txt")"

say "=== bundle verify + fetch (one direction: workspace -> bundle -> nest clone) ==="
say "bundle sha256 expected: $BUNDLE_SHA"
say "bundle sha256 actual:   $(sha256sum "$BUNDLE" | cut -d' ' -f1)"
[ "$(sha256sum "$BUNDLE" | cut -d' ' -f1)" = "$BUNDLE_SHA" ] || { say "FATAL bundle sha"; exit 43; }
cd "$R"
say "nest HEAD before: $(git rev-parse HEAD) (branch: $(git branch --show-current 2>/dev/null || echo DETACHED))"
say "nest refs:"; git for-each-ref --format='%(refname) %(objectname:short)' refs/heads | tee "$S/nest-refs-before.txt"
git bundle verify "$BUNDLE" > "$S/bundle-verify.txt" 2>&1; say "bundle verify exit=$?"
tail -4 "$S/bundle-verify.txt"
git fetch "$BUNDLE" campaign-2026-12 > "$S/fetch.txt" 2>&1; say "fetch exit=$?"
cat "$S/fetch.txt"
FV=$(git rev-parse FETCH_HEAD); say "FETCH_HEAD=$FV"
[ "$FV" = "$TIP" ] || { say "FATAL: FETCH_HEAD $FV != $TIP"; exit 43; }

say "=== checkout (acceptance 1) ==="
git checkout --detach "$TIP" > "$S/checkout.txt" 2>&1; say "checkout exit=$?"
tail -2 "$S/checkout.txt"
say "HEAD now: $(git rev-parse HEAD)"
say "tracked dirty lines (expect 0): $(git status --porcelain | grep -v '^??' | wc -l)"

say "=== cut working branch p005-xmx (acceptance 2, D6) ==="
git rev-parse -q --verify p005-xmx > /dev/null 2>&1 && { say "FATAL: p005-xmx already exists on nest clone"; exit 44; }
git checkout -b p005-xmx > "$S/branch_cut.txt" 2>&1; say "branch cut exit=$?"
cat "$S/branch_cut.txt"
say "BRANCH now: $(git branch --show-current) @ $(git rev-parse HEAD)"
say "git log -1: $(git log --format='%H %s' -1)"
say "=== PHASE A DONE (proceed to Phase B build) ==="
