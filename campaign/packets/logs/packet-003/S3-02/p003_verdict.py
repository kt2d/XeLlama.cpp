#!/usr/bin/env python3
"""p003_verdict.py OUTDIR COMMAND [ARG] -- packet-003 run-to-run judgments.

Encodes the packet-003 stop condition as code (10_plan.md S3-02 ④, D5):
"<=34k run-to-run instability" must STOP everything after it, and the
>=62k per-arm STABLE/MOVES matrix. Pure offline reader of the harness's
requests.jsonl files; touches no GPU and no service.

Commands
  phase1 [bbase|both]  <=34k repeat-control. Checks within-arm run-to-run
                       stability of the accuracy pairs
                       (bbase: bb_rep1 vs bb_rep2, after: af_rep1 vs af_rep2;
                       'bbase' = early check right after bb_rep2).
                       Also reports the cross-arm agreement
                       (bbase-vs-after, rep1 vs rep1) as INFORMATION ONLY:
                       the packet's stop condition is run-to-run
                       instability, cross-arm DIFFER is a gate-review flag
                       for S3-04/S3-06, not an automatic stop.
                       Writes OUTDIR/phase1_verdict.txt.
                       exit 0 = evaluated STABLE (may proceed to >=62k)
                       exit 3 = STOP CONDITION: within-arm sha instability
                       exit 4 = incomplete evidence (missing run/ID/ERR sha;
                                a run without full evidence cannot prove
                                stability - stop and report)
  phase2               >=62k isolation arms: dfoff/sdev/spfa0, step0-only,
                       rep1 vs rep2 per arm. Writes OUTDIR/phase2_verdict.txt.
                       exit 0 = matrix written (a missing arm is written as
                       CANNOT-EVALUATE per plan R1 - an arm is never dropped,
                       its failed-load evidence dirs stay in place)
                       exit 4 = not a single arm has evidence (run broken)
  selfcheck            synthetic stable/unstable/incomplete trees in a temp
                       dir; asserts the exit-code contract above. No GPU.

Note (D4): n=2 per arm is weak evidence; the verdict wording says so.
"""
import json
import os
import sys
import tempfile

ACC_IDS = ["greedy-a", "greedy-b", "greedy-c",
           "needle-early-short", "needle-late-long", "needle-early-long"]


def shas(path):
    """id -> (content_sha256, prompt_tokens); missing file -> None."""
    if not os.path.exists(path):
        return None
    d = {}
    with open(path, encoding="utf-8") as f:
        for line in f:
            if line.strip():
                r = json.loads(line)
                d[r.get("id")] = (r.get("content_sha256") or "ERR",
                                  r.get("prompt_tokens"))
    return d


def pair_check(tag, out, dir1, dir2, ids, lines):
    """Compare two runs of one arm over ids. Returns (ok, complete).
    Harness layout: OUT/RUN/PHASE/requests.jsonl (phase=accuracy here)."""
    a = shas(os.path.join(out, dir1, "accuracy", "requests.jsonl"))
    b = shas(os.path.join(out, dir2, "accuracy", "requests.jsonl"))
    if a is None or b is None:
        lines.append("%s: INCOMPLETE (%s present=%s %s present=%s)" %
                     (tag, dir1, a is not None, dir2, b is not None))
        return False, False
    complete = True
    differ = []
    for i in ids:
        x = a.get(i)
        y = b.get(i)
        if x is None or y is None or x[0] == "ERR" or y[0] == "ERR":
            complete = False
            lines.append("%s id=%s: INCOMPLETE (evidence missing/ERR)" %
                         (tag, i))
            continue
        same = x[0] == y[0]
        if not same:
            differ.append(i)
        lines.append("%s id=%s: %s sha1=%s.. sha2=%s.. prompt_n=%s/%s" %
                     (tag, i, "SAME" if same else "DIFFER",
                      x[0][:12], y[0][:12], x[1], y[1]))
    if differ:
        lines.append("%s: within-arm run-to-run = MOVES (%d/%d differ: %s)" %
                     (tag, len(differ), len(ids), ",".join(differ)))
        return False, complete
    if not complete:
        return False, False
    lines.append("%s: within-arm run-to-run = STABLE (%d/%d identical)" %
                 (tag, len(ids), len(ids)))
    return True, True


def phase1(out, mode):
    lines = ["== p003 phase1 verdict (<=34k accuracy repeat-control) ==",
             "rule: stop iff within-arm run-to-run instability (packet-003 "
             "stop condition / 10_plan.md D5)"]
    pairs = [("bbase", "bb_rep1", "bb_rep2")]
    if mode == "both":
        pairs.append(("after", "af_rep1", "af_rep2"))
    all_ok, all_complete = True, True
    for tag, r1, r2 in pairs:
        ok, complete = pair_check(tag, out, r1, r2, ACC_IDS, lines)
        all_ok = all_ok and ok
        all_complete = all_complete and complete
    if mode == "both" and all_complete:
        a = shas(os.path.join(out, "bb_rep1", "accuracy", "requests.jsonl"))
        b = shas(os.path.join(out, "af_rep1", "accuracy", "requests.jsonl"))
        n_diff = 0
        for i in ACC_IDS:
            same = a[i][0] == b[i][0]
            n_diff += 0 if same else 1
            lines.append("crossarm id=%s: %s" % (i, "AGREE" if same else "DIFFER"))
        cross = "AGREE" if n_diff == 0 else "GATE-REVIEW(%d differ)" % n_diff
        lines.append("crossarm bbase_rep1 vs after_rep1: %s "
                     "(information only: the stop condition is within-arm "
                     "run-to-run, see header)" % cross)
    if not all_complete:
        lines.append("OVERALL=INCOMPLETE (exit 4: stop, missing/ERR evidence)")
        rc = 4
    elif not all_ok:
        lines.append("OVERALL=UNSTABLE (exit 3: STOP CONDITION HIT - "
                     "nothing after <=34k may run)")
        rc = 3
    else:
        lines.append("OVERALL=STABLE (exit 0: >=62k phase2 allowed)")
        rc = 0
    with open(os.path.join(out, "phase1_verdict.txt"), "w") as f:
        f.write("\n".join(lines) + "\n")
    print("\n".join(lines))
    return rc


def phase2(out):
    lines = ["== p003 phase2 verdict (>=62k step0-only isolation arms) ==",
             "rule: per-arm STABLE iff both reps' step0 content_sha256 are "
             "equal; n=2 is WEAK evidence (10_plan.md D4); CANNOT-EVALUATE "
             "keeps the arm with its failed-load evidence (R1)"]
    arms = [("dfoff", "DFlash off"),
            ("sdev", "single device (no tensor split)"),
            ("spfa0", "GGML_SYCL_SPARSE_FA=0")]
    have_any = 0
    rc = 0
    for arm, dev in arms:
        a = shas(os.path.join(out, "%s_r1" % arm, "session0", "requests.jsonl"))
        b = shas(os.path.join(out, "%s_r2" % arm, "session0", "requests.jsonl"))
        if a is None or b is None:
            lines.append("%s (%s): CANNOT-EVALUATE (r1 present=%s r2 present=%s"
                         " - see %s_*/loadfail evidence dirs + orchestrator log)"
                         % (arm, dev, a is not None, b is not None, arm))
            continue
        x = a.get("step0")
        y = b.get("step0")
        if not x or not y or x[0] == "ERR" or y[0] == "ERR":
            lines.append("%s (%s): CANNOT-EVALUATE (step0 record missing/ERR)"
                         % (arm, dev))
            continue
        have_any += 1
        same = x[0] == y[0]
        lines.append("%s (%s): %s sha_r1=%s.. sha_r2=%s.. prompt_n=%s/%s "
                     "[n=2 weak: a STABLE verdict from 2 runs cannot prove "
                     "determinism]" % (arm, dev,
                                       "STABLE" if same else "MOVES",
                                       x[0][:12], y[0][:12], x[1], y[1]))
    lines.append("reference: production shape >=62k bbase = existing 3 "
                 "samples (S-05 baseline + S-09 ctrl1/ctrl2, step0 3/3 "
                 "distinct = MOVES; D4: not re-run)")
    if have_any == 0:
        lines.append("OVERALL=NO-EVIDENCE (exit 4)")
        rc = 4
    with open(os.path.join(out, "phase2_verdict.txt"), "w") as f:
        f.write("\n".join(lines) + "\n")
    print("\n".join(lines))
    return rc


def selfcheck():
    """Synthetic trees prove the exit-code contract above."""
    import subprocess
    tmp = tempfile.mkdtemp(prefix="p003-verdict-selfcheck-")
    def mk(d, vals):
        os.makedirs(os.path.join(tmp, d), exist_ok=True)
        with open(os.path.join(tmp, d, "requests.jsonl"), "w") as f:
            for i, v in vals:
                f.write(json.dumps({"id": i, "content_sha256": v,
                                    "prompt_tokens": 100}) + "\n")
    def mkacc(d, vals):
        mk(os.path.join(d, "accuracy"), vals)
    good = [(i, "sha_" + i) for i in ACC_IDS]
    bad = [(i, "shaX_" + i if i == "greedy-b" else "sha_" + i)
           for i in ACC_IDS]
    # 1) stable: bb equal, af equal -> 0
    for d in ("bb_rep1", "bb_rep2", "af_rep1", "af_rep2"):
        mkacc(d, good)
    r = subprocess.run([sys.executable, __file__, tmp, "phase1", "both"],
                       capture_output=True, text=True)
    assert r.returncode == 0, "stable tree must exit 0\n" + r.stdout
    # 2) unstable bbase -> 3
    mkacc("bb_rep2", bad)
    r = subprocess.run([sys.executable, __file__, tmp, "phase1", "bbase"],
                       capture_output=True, text=True)
    assert r.returncode == 3, "unstable bbase must exit 3\n" + r.stdout
    # 3) incomplete -> 4
    mkacc("bb_rep2", good[:-1])
    r = subprocess.run([sys.executable, __file__, tmp, "phase1", "bbase"],
                       capture_output=True, text=True)
    assert r.returncode == 4, "incomplete must exit 4\n" + r.stdout
    mkacc("bb_rep2", good)
    # 4) phase2: dfoff STABLE, sdev CANNOT, spfa0 MOVES; exit 0 written
    for arm, s2 in (("dfoff", "sha_step0"), ("spfa0", "zzz_step0")):
        mk(os.path.join(arm + "_r1", "session0"), [("step0", "sha_step0")])
        mk(os.path.join(arm + "_r2", "session0"), [("step0", s2)])
    r = subprocess.run([sys.executable, __file__, tmp, "phase2"],
                       capture_output=True, text=True)
    assert r.returncode == 0, "phase2 with one arm must exit 0\n" + r.stdout
    assert "dfoff (DFlash off): STABLE" in r.stdout
    assert "sdev" in r.stdout and "CANNOT-EVALUATE" in r.stdout
    assert "spfa0" in r.stdout and "MOVES" in r.stdout
    print("p003_verdict selfcheck: OK (stable=0, unstable=3, incomplete=4, "
          "phase2 STABLE/MOVES/CANNOT-EVALUATE) - tree %s" % tmp)
    return 0


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    if sys.argv[1] == "selfcheck":
        sys.exit(selfcheck())
    outdir = sys.argv[1]
    cmd = sys.argv[2]
    if cmd == "phase1":
        sys.exit(phase1(outdir, sys.argv[3] if len(sys.argv) > 3 else "both"))
    elif cmd == "phase2":
        sys.exit(phase2(outdir))
    sys.exit("unknown command: " + cmd)
