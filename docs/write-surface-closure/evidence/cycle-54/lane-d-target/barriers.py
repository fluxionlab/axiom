#!/usr/bin/env python3
"""Judges the meeting points of src/async_computations/async_concurrency_and_retry_test.mbt before and after their change.

usage: python3 -I barriers.py <repo> <rev before> <rev after> <scratch dir> [only cases that contain this text]
In a clone, for the test file of either revision and the engine of <rev after>: one side comes late, one side does not come, and
the faults the races are for. Prints, for native and js, what fails first. PostgreSQL and `moon` as for the tests."""
import re, subprocess, sys
from pathlib import Path

repo, before, after, scratch = sys.argv[1:5]
only = sys.argv[5] if len(sys.argv) > 5 else ""
W = Path(scratch) / "tree"
T = "src/async_computations/async_concurrency_and_retry_test.mbt"
ENGINE, PG = "src/async_computations/engine.mbt", "src/driver/pg_common.mbt"
def sh(*a, cwd=None): return subprocess.run(a, cwd=cwd, capture_output=True, text=True, errors="replace")
def show(rev, f): return sh("git", "show", f"{rev}:{f}", cwd=repo).stdout
if not W.exists():
    r = sh("git", "clone", "-q", "--shared", repo, str(W)); assert r.returncode == 0, r.stderr
r = sh("git", "checkout", "-q", "-f", "--detach", sh("git", "rev-parse", after, cwd=repo).stdout.strip(), cwd=W); assert r.returncode == 0, r.stderr
if not (W / "node_modules").exists(): (W / "node_modules").symlink_to(Path(repo) / "node_modules")

SLOT = 'if result_opt is Some(Object(o)) && o.get("slot") == Some(Json::string("s2")) { @async.sleep(900) }\n            '
UPGRADE = 'raise @runtime.RuntimeError::RequireSerializableRetry(\n              reason="SSI invariant guard'
STARTED, ENTERED = "toctou_t2_delivery_started.val = true\n", "toctou_t1_entered.val = true\n"
late1 = (T, ENTERED, "@async.sleep(900)\n              " + ENTERED)
late2 = (T, STARTED, "@async.sleep(900)\n            " + STARTED)
near2 = (T, STARTED, STARTED + "            @async.sleep(400)\n")
late3 = (T, UPGRADE, SLOT + UPGRADE)
# Only for the partitions of the race at hand: without the lock anywhere, a race before it fails first and this one is not reached.
nolock = (ENGINE, """          " ASC FOR UPDATE"
        let _ = tx.query(lock_sql, [@driver""", """          (if pre_fk.contains("toctou_fk_") { " ASC" } else { " ASC FOR UPDATE" })
        let _ = tx.query(lock_sql, [@driver""")
noserial = (PG, '"BEGIN ISOLATION LEVEL SERIALIZABLE"', '"BEGIN ISOLATION LEVEL READ COMMITTED"')
never1 = (T, ENTERED, "()\n")
never2 = (T, STARTED, "()\n")
never3 = (T, "rctx.attempt == 2 &&", 'rctx.attempt == 2 && slot != "s2" &&')
CASES = [("as it is", []),
  ("T1 enters 900 ms late", [late1]), ("T2 is delivered 900 ms late", [late2]), ("s2 comes 900 ms late", [late3]),
  ("T2 takes 400 ms from there to the lock", [near2]),
  ("fault: no FOR UPDATE", [nolock]), ("fault: no FOR UPDATE, T1 late", [nolock, late1]), ("fault: no FOR UPDATE, T2 late", [nolock, late2]),
  ("fault: no FOR UPDATE, T2 takes 400 ms to the lock", [nolock, near2]),
  ("fault: not SERIALIZABLE", [noserial]), ("fault: not SERIALIZABLE, s2 late", [noserial, late3]),
  ("T1 does not say it entered", [never1]), ("T2 does not come", [never2]), ("s2 does not come", [never3])]
def failures(out):
    out = re.sub(r"\x1b\[[0-9;]*m", "", out); got = []
    for m in re.finditer(r"^\[[^\]]+\] test (\S+?):\d+ .*? failed: (.*)$", out, re.M):
        line = re.search(r"_test\.mbt:(\d+):", m[2])
        text = lines[int(line[1]) - 1].strip() if line else ""
        got.append(f"{'line ' + line[1] + ' `' + text + '`: ' if line else ''}{re.sub(r'^.*?FAILED: ', '', m[2])[:330]}")
    return got
for name, edits in CASES:
    if only not in name: continue
    for which, rev in (("before", before), ("after", after)):
        files = {f: show(after, f) for f in (ENGINE, PG)}; files[T] = show(rev, T)
        for f, old, new in edits:
            assert files[f].count(old) == 1, (name, which, old, files[f].count(old)); files[f] = files[f].replace(old, new)
        for f, s in files.items(): (W / f).write_text(s)
        lines = files[T].splitlines()
        for target in ("native", "js"):
            o = subprocess.run(["moon", "test", "--target", target, T], cwd=W, capture_output=True, text=True, errors="replace",
                               env={**__import__("os").environ, "NODE_PATH": str(W / "node_modules")})
            out = o.stdout + o.stderr; total = re.search(r"Total tests: .*", out)
            print(f"{name} | {which} | {target} | " + ("; ".join(failures(out)) or (total[0] if total else "?? " + out[-300:])), flush=True)
