#!/usr/bin/env python3
"""Acceptor's own check (cycle 40 lane A): the seven TestWriter method bodies
at the step commit vs the deleted Controller method bodies at the start commit.

usage: body_cmp.py <repo> <start-commit> <step-commit>
Each item is the text from the `///|` marker before `pub async fn <T>::<m>(`
to the next `///|` (or EOF). Normalisation: `Controller::<m>` -> `TestWriter::<m>`,
`self : Controller` -> `self : TestWriter`, and the single line
`  let self = self.controller` is dropped. Prints a unified diff per method.
"""
import difflib
import re
import subprocess
import sys

METHODS = ["create_fact", "create_facts_batch", "update_fact", "delete_fact",
           "create_relation", "update_relation", "delete_relation"]


def show(repo, rev, path):
    return subprocess.run(["git", "-C", repo, "show", f"{rev}:{path}"],
                          check=True, capture_output=True, text=True).stdout


def items(text):
    parts = text.split("///|\n")
    return ["///|\n" + p for p in parts[1:]]


def find(text, typ, m):
    hits = [it for it in items(text)
            if re.search(rf"^pub async fn {typ}::{m}\(", it, re.M)]
    return hits


def main():
    repo, start, step = sys.argv[1:4]
    ctl = show(repo, start, "src/runtime/controller.mbt")
    tw = show(repo, step, "src/runtime/test_writer.mbt")
    ctl_after = show(repo, step, "src/runtime/controller.mbt")
    total = 0
    for m in METHODS:
        a = find(ctl, "Controller", m)
        b = find(tw, "TestWriter", m)
        gone = find(ctl_after, "Controller", m)
        print(f"== {m}: Controller items at start {len(a)}, TestWriter items at step {len(b)}, Controller items at step {len(gone)}")
        if len(a) != 1 or len(b) != 1:
            print("   UNKNOWN (item count)")
            total += 1
            continue
        na = a[0].replace(f"Controller::{m}(", f"TestWriter::{m}(").replace(
            "self : Controller", "self : TestWriter")
        nb = "".join(l for l in b[0].splitlines(keepends=True)
                     if l != "  let self = self.controller\n")
        d = list(difflib.unified_diff(na.splitlines(keepends=True),
                                      nb.splitlines(keepends=True),
                                      "controller@start", "test_writer@step", n=0))
        if d:
            total += 1
            print("".join(d))
        else:
            print("   identical after normalisation (lines: %d)" % len(na.splitlines()))
    print(f"methods differing or unknown: {total}")


if __name__ == "__main__":
    main()
