#!/usr/bin/env python3
"""Runs the variants of methods.json on the test files that call a direct method, and nothing else: a body that only those files call cannot
be caught elsewhere, so the whole suite that evidence/process-review-3/variants.py runs for a survivor adds nothing here.
Files of the manifest that <rev> does not hold, and files without such a call at <rev>, are left out.

usage: python3 -I run_methods.py <repo> <rev> <scratch dir> <methods.json> [--only NAME,NAME..]     (`moon` on PATH)"""
import json, re, shutil, subprocess, sys, threading, time
from pathlib import Path

repo, rev, W, man = sys.argv[1], sys.argv[2], Path(sys.argv[3]).resolve(), json.loads(Path(sys.argv[4]).read_text())
only = sys.argv[6].split(",") if len(sys.argv) > 6 else None
FLAGS = ["--target", "native", "--strip"]
CONN = re.compile(r"too many clients|remaining connection slots|too many connections|Is the server running on that host|failed: \S*DriverError\.ConnectionFailed", re.I)
W.mkdir(parents=True, exist_ok=True); base = W / "base"
T0 = time.time()


def sh(args, cwd):
    r = subprocess.run(args, cwd=cwd, capture_output=True, text=True, errors="replace")
    return r.returncode, re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)


def test(root, sel):
    rc, o = sh(["moon", "test", *FLAGS, *sel], root)
    if CONN.search(o): return "UNUSABLE", []
    t = re.findall(r"Total tests: (\d+), passed: (\d+), failed: (\d+)", o)
    if not t: return ("BROKEN" if "rror" in o and "Total" not in o and re.search(r"\[\d{4}\]", o) else "CRASHED"), [o[-400:]]
    bad = re.findall(r"^\[[^\]]+\] test (.*?) failed", o, re.M)
    return ("caught" if int(t[-1][2]) else "PASSES"), bad


shutil.rmtree(base, ignore_errors=True)
for args, cwd in ((["git", "clone", "-q", "--no-hardlinks", repo, str(base)], None), (["git", "checkout", "-q", rev], base), (["bash", "scripts/ensure-deps.sh"], base)):
    rc, o = sh(args, cwd)
    if rc: sys.exit(o[-2000:])
CALL = re.compile(r"\b(?:bt|sp|btx|sp_bt|scope|tx)\s*\.\s*(?:create_fact|create_facts_batch|update_fact|delete_fact|create_relation|update_relation|delete_relation)\(")
sel = [f for f in man["files"] if (base / f).is_file() and CALL.search((base / f).read_text())]
print("files with a call:", *sel, sep="\n  ", flush=True)
r = test(base, sel); print(f"unchanged source: {r[0]}", flush=True)
if r[0] != "PASSES": sys.exit("\n".join(r[1]))
jobs = [v for v in man["variants"] if not only or v["name"].split()[0] in only]
trees = [W / "t0", W / "t1"]
for t in trees:
    shutil.rmtree(t, ignore_errors=True); subprocess.run(["cp", "-c", "-R", "-p", str(base), str(t)], check=True)
lock, res = threading.Lock(), {}


def work(root):
    while True:
        with lock:
            if not jobs: return
            v = jobs.pop(0)
        orig = {e["file"]: (root / e["file"]).read_text() for e in v["edits"]}
        for e in v["edits"]:
            p = root / e["file"]; s = p.read_text()
            if s.count(e["old"]) != 1:
                with lock: res[v["name"]] = "TEXT NOT FOUND"; print("TEXT NOT FOUND", v["name"], flush=True)
                break
            p.write_text(s.replace(e["old"], e["new"]))
        else:
            r = test(root, sel)
            with lock:
                res[v["name"]] = r[0]
                print(f"{time.time()-T0:7.1f}  {r[0]} {v['name']}" + "".join("\n            " + b[:170] for b in r[1]), flush=True)
        for f, s in orig.items(): (root / f).write_text(s)


ts = [threading.Thread(target=work, args=(t,)) for t in trees]; [t.start() for t in ts]; [t.join() for t in ts]
print("survive:", ",".join(sorted(n.split()[0] for n, r in res.items() if r == "PASSES")))
print("not caught nor surviving:", sorted((n, r) for n, r in res.items() if r not in ("PASSES", "caught")))
for t in trees + [base]: shutil.rmtree(t, ignore_errors=True)
