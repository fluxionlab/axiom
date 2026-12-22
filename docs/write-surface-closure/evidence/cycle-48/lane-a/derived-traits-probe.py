#!/usr/bin/env python3
"""Cycle 48 lane A: does any non-test code compare or print a computation target structurally?

`BindingTarget` and `ComputationTarget` derive `Eq` and `Debug`. Derived equality and the derived
debug text of a `Properties` target depend on the order in which its columns are written, so a use of
either as a key or a comparison would be a quantity that depends on more than the target's identity.
The compiler is asked: in a copy of <rev> without its test files, the trait is removed from the two
enums; every error at a field of a type that derives the trait removes the trait from that type too;
this repeats until `moon check --target native` reports no error, or reports errors that are not such
fields. Those remaining errors are the uses.

usage (repository root): python3 -I derived-traits-probe.py <rev> <scratch-dir>
"""
import os
import re
import shutil
import subprocess
import sys

REV, SCRATCH = sys.argv[1], os.path.abspath(sys.argv[2])
ENV = dict(os.environ)
ENV["PATH"] = (os.path.expanduser("~/.moon/bin") + ":/Users/camus/.nvm/versions/node/v26.11.1/bin:"
               "/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:" + ENV["PATH"])
ENUMS = [("src/core/open_schema.mbt", "BindingTarget"), ("src/runtime/protocol.mbt", "ComputationTarget")]
TYPE_HEAD = re.compile(r"^(pub\(all\) |pub |priv )?(enum|struct) ")
CODE_HEAD = re.compile(r"^(pub )?(async )?fn |^test |^async test |^impl |^pub impl ")


def strip(derive_line, trait):
    new = re.sub(r"\b%s, |, %s\b|\b%s\b" % (trait, trait, trait), "", derive_line, count=1)
    return "" if new == "#derive()" else new


def run(trait):
    tree = os.path.join(SCRATCH, "tree-" + trait)
    shutil.rmtree(tree, ignore_errors=True)
    os.makedirs(tree)
    archive = subprocess.run(["git", "archive", REV], capture_output=True, check=True).stdout
    subprocess.run(["tar", "-x", "-C", tree], input=archive, check=True)
    removed = 0
    for root, _dirs, files in os.walk(os.path.join(tree, "src")):
        for f in files:
            if f.endswith("_test.mbt") or f.endswith("_wbtest.mbt"):
                os.remove(os.path.join(root, f))
                removed += 1
    print("## %s: copy of %s, %d test files removed" % (trait, REV, removed))
    for path, name in ENUMS:
        fp = os.path.join(tree, path)
        lines = open(fp).read().split("\n")
        k = next(i for i, l in enumerate(lines) if l.startswith("pub(all) enum %s {" % name))
        assert lines[k - 1].startswith("#derive(") and trait in lines[k - 1], (path, lines[k - 1])
        print("removed from %s:%d %s (was %s)" % (path, k + 1, name, lines[k - 1]))
        lines[k - 1] = strip(lines[k - 1], trait)
        open(fp, "w").write("\n".join(lines))
    for it in range(40):
        p = subprocess.run(["moon", "check", "--target", "native"], cwd=tree, capture_output=True, text=True, env=ENV)
        txt = p.stdout + p.stderr
        blocks = txt.split("Error: [")[1:]
        if not blocks:
            last = [l for l in txt.splitlines() if l.startswith("Finished") or "error" in l.lower()]
            print("round %d: moon check exit %d, no error. %s" % (it, p.returncode, last[-1] if last else ""))
            return
        changed = False
        for b in blocks:
            m = re.search(r"╭─\[ (?:%s/)?(src/[^:]+):(\d+):(\d+) \]" % re.escape(tree), b)
            if not m:
                print("round %d: error without a location: %s" % (it, b[:200].replace("\n", " ")))
                continue
            path, line = m.group(1), int(m.group(2))
            fp = os.path.join(tree, path)
            lines = open(fp).read().split("\n")
            k = line - 1
            while k >= 0 and not TYPE_HEAD.match(lines[k]):
                if CODE_HEAD.match(lines[k]):
                    k = -1
                    break
                k -= 1
            if k > 0 and lines[k - 1].startswith("#derive(") and trait in lines[k - 1]:
                print("round %d: removed from %s:%d %s (its field at line %d: %s)"
                      % (it, path, k + 1, lines[k].strip()[:60], line, lines[line - 1].strip()[:70]))
                lines[k - 1] = strip(lines[k - 1], trait)
                open(fp, "w").write("\n".join(lines))
                changed = True
            else:
                print("round %d: USE %s:%d: %s" % (it, path, line, lines[line - 1].strip()[:150]))
        if not changed:
            print("round %d: stopped, the errors left are uses" % it)
            return


print("# rev %s" % subprocess.run(["git", "rev-parse", "--short", REV], capture_output=True, text=True).stdout.strip())
for t in ["Eq", "Debug"]:
    run(t)
