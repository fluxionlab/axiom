#!/usr/bin/env python3
"""Runs source variants (mutations) in several warm trees at once and says which test catches each.

usage: python3 -I variants.py <repo> <rev> <scratch dir> <variants.json> [options]
  --trees N        source trees working at once (default 6)
  --only A|B       only variants whose name starts with A or B
  --out FILE       also write the results as JSON (default <scratch dir>/results.json)
  --keep           keep the trees afterwards

variants.json: {"files": [test files for variants without "killers"],
                "variants": [{"name": .., "edits": [{"file": .., "old": .., "new": ..}, ..], "killers": [test files, may be empty]}, ..]}
  One edit may be written directly as "file"/"old"/"new". Every "old" must occur exactly once.

Each variant: build the selected tests (no build: BROKEN) -> run "killers", or "files" when there are none -> if nothing fails, run
the whole native suite. So a stale "killers" entry costs time, never a wrong PASSES. Before the variants, the unchanged source must
pass all selected files. A run in which a connection to PostgreSQL failed gets the verdict UNUSABLE and is not retried.
`moon` must be on PATH. Read the failing tests of a "caught (whole native suite)": a loaded machine alone can fail the wall-clock
assertions of src/v21_batch_create_and_facade_test.mbt:515-516."""
import argparse, json, re, shutil, subprocess, sys, threading, time
from pathlib import Path

ap = argparse.ArgumentParser()
for a in ("repo", "rev", "scratch", "manifest"): ap.add_argument(a)
ap.add_argument("--trees", type=int, default=6)
ap.add_argument("--only", default=""); ap.add_argument("--out"); ap.add_argument("--keep", action="store_true")
a = ap.parse_args()
W = Path(a.scratch).resolve(); W.mkdir(parents=True, exist_ok=True); base = W / "base"
LOGS = W / "logs"; LOGS.mkdir(exist_ok=True)     # the raw output of every run
m = json.loads(Path(a.manifest).read_text())
FILES = m.get("files", [])
VS = [v for v in m["variants"] if any(v["name"].startswith(o) for o in a.only.split("|"))]
for v in VS:
    v.setdefault("edits", [{k: v[k] for k in ("file", "old", "new")}] if "file" in v else [])
    v["sel"] = v.get("killers") or FILES
    if not v["edits"] or not v["sel"]: sys.exit(f"{v['name']}: no edit, or neither killers nor files")
if len({v["name"] for v in VS}) != len(VS): sys.exit("variant names are not unique")
FLAGS = ["--target", "native", "--strip"]     # --strip: no debug information, about a tenth less build time
T0 = time.time(); FULL = threading.Lock(); SOME = threading.Semaphore(3)
# One whole-suite run at a time: two together take as long as one after the other, and new connections to PostgreSQL then time out,
# which fails a dozen tests that have nothing to do with the variant. `-j 3` costs it 6 s and halves its connections (116 -> 52).
CONN = re.compile(r"too many clients|remaining connection slots|too many connections|Is the server running on that host|failed: \S*DriverError\.ConnectionFailed", re.I)

def sh(args, cwd=None):
    r = subprocess.run(args, cwd=cwd, capture_output=True, text=True, errors="replace")
    return r.returncode, re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
def must(args, cwd=None):
    rc, o = sh(args, cwd)
    if rc: sys.exit(f"{' '.join(map(str, args))}\n{o[-3000:]}")
def say(s): print(f"{time.time()-T0:7.1f}  {s}", flush=True)

def test(root, sel, full=False, log=None):
    """-> (verdict, number failing, number run, names of the failing tests or the error text)"""
    rc, o = sh(["moon", "test", *FLAGS, "--build-only", *sel], root)
    if rc: return "BROKEN", 0, 0, [l for l in o.splitlines() if "rror" in l][:4] or [o[-400:]]
    with FULL if full else SOME: rc, o = sh(["moon", "test", *FLAGS, *(["-j", "3"] if full else []), *sel], root)
    if log: (LOGS / (re.sub(r"\W+", "_", log)[:90] + ("-full" if full else "") + ".txt")).write_text(o)
    if CONN.search(o): return "UNUSABLE", 0, 0, ["PostgreSQL refused or timed out a connection: something else is using it, or --trees is too high"]
    t = re.findall(r"Total tests: (\d+), passed: (\d+), failed: (\d+)", o)
    bad = re.findall(r"^\[[^\]]+\] test (.*?) failed", o, re.M)
    if not t: return "CRASHED", 0, 0, [o[-600:]]
    if int(t[-1][0]) == 0: return "UNUSABLE", 0, 0, ["the selection holds no test"]
    n = max(len(bad), int(t[-1][2]))
    if rc and not n: return "CRASHED", 0, int(t[-1][0]), [o[-600:]]
    return ("caught" if n else "PASSES"), n, int(t[-1][0]), bad

shutil.rmtree(base, ignore_errors=True)
must(["git", "clone", "-q", "--no-hardlinks", a.repo, base]); must(["git", "checkout", "-q", a.rev], base)
must(["bash", "scripts/ensure-deps.sh"], base)
for v in VS:
    for e in v["edits"]:
        n = (base / e["file"]).read_text().count(e["old"])
        if n != 1: sys.exit(f"{v['name']}: the text to replace occurs {n} times in {e['file']}")
sel = sorted({f for v in VS for f in v["sel"]})
for f in sel:
    if not (base / f).is_file(): sys.exit(f"no such test file: {f}")
must(["moon", "test", *FLAGS, "--build-only"], base)
c = test(base, sel); say(f"unchanged source: {c[0]}, {c[1]} failing of {c[2]} in the {len(sel)} selected files")
if c[0] != "PASSES": sys.exit("\n".join(c[3]))
trees = [W / f"t{i}" for i in range(min(a.trees, len(VS)))]
for t in trees:
    shutil.rmtree(t, ignore_errors=True)
    must(["cp", "-c", "-R", "-p", base, t])       # APFS clone: the build products come along, only the edit is rebuilt
say(f"{len(trees)} trees ready, {len(VS)} variants")

jobs = sorted(VS, key=lambda v: bool(v.get("killers"))); fulls = []     # fulls: nothing failed so far, the whole suite is next
cv = threading.Condition(); res = {}; busy = {"first": 0, "full": 0}
def take():
    """The next piece of work. At most two trees are on the whole suite: one builds while the other runs."""
    with cv:
        while True:
            if fulls and busy["full"] < 2: busy["full"] += 1; return fulls.pop(0), True
            if jobs: busy["first"] += 1; return jobs.pop(0), False
            if not fulls and not busy["first"]: return None, False
            cv.wait()
def work(root):
    while True:
        v, full = take()
        if v is None: return
        orig = {e["file"]: (root / e["file"]).read_text() for e in v["edits"]}; t = time.time()
        stage = "whole native suite" if full else "killers" if v.get("killers") else "files"
        try:
            for e in v["edits"]:
                p = root / e["file"]; s = p.read_text()
                if s.count(e["old"]) != 1: raise RuntimeError(f"{e['file']}: text not unique after an earlier edit")
                p.write_text(s.replace(e["old"], e["new"]))
            r = test(root, [] if full else v["sel"], full, v["name"])
        except Exception as x: r = "ERROR", 0, 0, [repr(x)]
        for f, s in orig.items(): (root / f).write_text(s)
        with cv:
            busy["full" if full else "first"] -= 1
            if r[0] == "PASSES" and not full: fulls.append(v)
            else:
                res[v["name"]] = dict(verdict=r[0], failing=r[1], total=r[2], stage=stage, seconds=round(time.time() - t, 1), tests=r[3])
                say(f"{r[0]} {v['name']}: {r[1]} failing of {r[2]} ({stage}, {time.time()-t:.0f}s)" + "".join("\n            " + b[:190] for b in r[3][:3]))
            cv.notify_all()
ts = [threading.Thread(target=work, args=(t,)) for t in trees]; [t.start() for t in ts]; [t.join() for t in ts]
Path(a.out or W / "results.json").write_text(json.dumps(res, ensure_ascii=False, indent=1))
if set(res) != {v["name"] for v in VS}: sys.exit("not every variant has a result")
count = {}
for r in res.values(): count[r["verdict"]] = count.get(r["verdict"], 0) + 1
say("done: " + ", ".join(f"{n} {k}" for k, n in sorted(count.items())))
if not a.keep:
    for t in trees + [base]: shutil.rmtree(t, ignore_errors=True)
sys.exit(1 if set(count) - {"caught", "PASSES", "BROKEN"} else 0)
