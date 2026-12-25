#!/usr/bin/env python3
"""Takes each bound out of the declarations of src/model, one at a time, in a copy, and runs
scripts/must-not-compile.sh there: some line that has to be refused must then compile. A bound no
line needs is told, and fails. A bound the package itself needs to compile is no matter here."""
import os
import queue
import re
import shutil
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
COPIES = 6


def copy_to(where):
    os.makedirs(where)
    shutil.copy(f"{ROOT}/moon.mod", where)
    for package in ("model", "internal/code", "internal/kernel", "internal/plan", "internal/text"):
        shutil.copytree(f"{ROOT}/src/{package}", f"{where}/src/{package}",
                        ignore=shutil.ignore_patterns("*test.mbt"))
    os.makedirs(f"{where}/scripts")
    shutil.copy(f"{ROOT}/scripts/must-not-compile.sh", f"{where}/scripts")
    for module in ("must-not-compile", "must-not-import"):
        shutil.copytree(f"{ROOT}/scripts/{module}", f"{where}/scripts/{module}",
                        ignore=shutil.ignore_patterns("_build"))


def bounds():
    for file in sorted(os.listdir(f"{ROOT}/src/model")):
        if not file.endswith(".mbt") or file.endswith("test.mbt"):
            continue
        text = open(f"{ROOT}/src/model/{file}").read()
        for fn in re.finditer(r"pub fn\[([^\]]*)\] ([\w:]+)\(", text):
            for bound in re.finditer(r"(\w+) : \w+", fn[1]):
                start = fn.start(1) + bound.start()
                without = text[:start] + bound[1] + text[start + len(bound[0]):]
                yield file, f"{fn[2]}, {bound[0]}", text, without


with tempfile.TemporaryDirectory() as temp:
    free = queue.Queue()
    for i in range(COPIES):
        copy_to(f"{temp}/{i}")
        free.put(f"{temp}/{i}")

    def refuses(job):
        file, name, text, without = job
        where = free.get()
        try:
            open(f"{where}/src/model/{file}", "w").write(without)
            run = subprocess.run(["bash", "scripts/must-not-compile.sh"], cwd=where,
                                 capture_output=True, text=True)
            return name, run.returncode, run.stdout + run.stderr
        finally:
            open(f"{where}/src/model/{file}", "w").write(text)
            free.put(where)

    with ThreadPoolExecutor(COPIES) as pool:
        results = list(pool.map(refuses, bounds()))

if not results:
    sys.exit("no bound was found: nothing was checked")
wrong = False
for name, code, said in results:
    if code == 0:
        wrong = True
        print(f"no line of must-not-compile needs this bound: {name}")
    elif "do not do what they are marked with" not in said:
        wrong = True
        print(f"without {name} the check itself failed:\n{said}")
if wrong:
    sys.exit(1)
print(f"each of the {len(results)} bounds of src/model is needed")
