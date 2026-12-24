#!/usr/bin/env python3
"""Contract 3, "established by the reverse replacement" for M-04 step (5b): puts the removed event payloads back.

usage (repository root): python3 -I restore_payloads.py <base> <step>        the test files the step changed
                         python3 -I restore_payloads.py --control <file>     classify the units of one file

restore   Rules, applied to the text of the step's file and nowhere else than where a computation hands its result over:
            M  a bare marker `ComputationOutput::Mutations`, `AsyncReturnApplyResult::Mutations` or
               `AsyncComputeOutcome::SyncMutations` gets `(V)`, V the event array declared empty in the enclosing block;
            S  inside `register_state_mutation(..)`: the return type `Unit` becomes the event array, the last line of the
               block that declares V becomes `V` (unless the block ends by raising), and `_ => ()` becomes `_ => []`.
          The result must equal the base file byte for byte: everything else in the file, every assertion included, is
          then unchanged by the step.
classify  Run on the base text. A payload is `plain` when it is the name of an array declared empty in the enclosing block
          and used in between only as an argument handed, next to a context, to a call that writes through that context.
          Then the marker says the same thing (the events of the writes just made). Any other payload (a literal, an array
          that is changed, copied or filled by hand) is `SEPARATE`: its unit may assert what the payload did, so it is not
          covered by this command and goes to the second class.
"""
import re, subprocess, sys
MARK = r"(?:ComputationOutput::Mutations|AsyncReturnApplyResult::Mutations|AsyncComputeOutcome::SyncMutations)"
DECL = re.compile(r"^( *)let (\w+) : Array\[@\w+\.RecordMutationEvent\] = \[\]$")
ind = lambda l: len(l) - len(l.lstrip())

def show(rev, path):
    return subprocess.run(["git", "show", f"{rev}:{path}"], capture_output=True, text=True, check=True).stdout

def declared(lines, at, k):
    """The event array declared in a block that encloses line `at` (indentation k): (line, name) or None."""
    low = k
    for i in range(at - 1, -1, -1):
        l = lines[i]
        if not l.strip(): continue
        low = min(low, ind(l))
        m = DECL.match(l)
        if m and len(m.group(1)) <= low: return i, m.group(2)
        if l.startswith("///|"): return None
    return None

def regions(lines):
    """Line ranges of the `register_state_mutation(..)` calls."""
    out = []
    for i, l in enumerate(lines):
        if re.search(r"\.register_state_mutation\(", l):
            j = next(j for j in range(i + 1, len(lines)) if ind(lines[j]) == ind(l) and lines[j].strip().startswith("}"))
            out.append((i, j))
    return out

def restore(text):
    lines, touched = text.split("\n"), []
    for i, l in enumerate(lines):
        m = re.search(MARK + r"(?!\()\b", l)
        if not m: continue
        if l.startswith("///"): v = "emitted"        # two doc comments name the variable of the mock below them
        else:
            d = declared(lines, i, ind(l)); assert d, (i, l)
            v = d[1]
        lines[i] = l[:m.end()] + f"({v})" + l[m.end():]; touched.append((i, "M"))
    for a, b in reversed(regions(lines)):
        ins = []
        for i in range(a, b + 1):
            l = lines[i]
            if re.match(r"^ *\) -> Unit raise @\w+\.RuntimeError \{$", l):
                lines[i] = l.replace("-> Unit raise", "-> Array[@storage.RecordMutationEvent] raise"); touched.append((i, "S"))
            elif re.match(r"^ *_ => \(\)$", l):
                lines[i] = l.replace("()", "[]"); touched.append((i, "S"))
            m = DECL.match(l)
            if m:
                e = next(j for j in range(i + 1, b + 1) if lines[j].strip() and ind(lines[j]) < ind(l))
                last = next(x for x in reversed(lines[i:e]) if ind(x) == ind(l) and re.match(r"\w", x.strip()))
                if not last.strip().startswith("raise "): ins.append((e, m.group(1) + m.group(2)))
        for e, t in sorted(ins, reverse=True):
            lines.insert(e, t); touched.append((e, "S"))
    return "\n".join(lines), touched

def calls_around(src, pos):
    """Callee and arguments of the innermost call around `pos`."""
    d, i = 0, pos
    while i > 0:
        i -= 1
        c = src[i]
        if c in ")]}": d += 1
        elif c in "([{":
            if d == 0: break
            d -= 1
    if src[i] != "(": return "", ""
    callee = re.search(r"[\w.@:]*$", src[:i]).group(0)
    j, d = i + 1, 1
    while d:
        if src[j] in "([{": d += 1
        elif src[j] in ")]}": d -= 1
        j += 1
    return callee, src[i + 1:j - 1]

def plain(lines, at, name):
    d = declared(lines, at, ind(lines[at]))
    if not d or d[1] != name: return "the payload is not an array declared empty here"
    src = "\n".join(lines[d[0] + 1:at])
    for m in re.finditer(rf"\b{name}\b", src):
        callee, args = calls_around(src, m.start())
        first = args.split(",")[0].strip()
        if re.search(MARK + "$", callee) and args.strip() == name: continue      # handed over earlier, in another branch
        if not (re.search(r"(^|\.)(comp_)?ctx\.\w+$", callee) or re.fullmatch(r"(\w+\.)*(comp_)?ctx", first)):
            return f"`{name}` is used outside a write through the context: {src[m.start()-20:m.end()+15].strip()!r}"
    return None

def unit(lines, at):
    for i in range(at, -1, -1):
        if lines[i].startswith("///|"):
            return next(l for l in lines[i + 1:] if not l.startswith("///"))[:110]

def tails(lines, a, b, k):
    """(line, expression) in result position of the block of indentation k in lines [a, b)."""
    i = max((x for x in range(a, b) if ind(lines[x]) == k and re.match(r"[\w\[]", lines[x].strip())), default=None)
    if i is None: return []
    e = lines[i].strip()
    if not e.startswith("match "): return [(i, e)]
    out, end = [], next(j for j in range(i + 1, b + 1) if ind(lines[j]) == k and lines[j].strip() == "}")
    arms = [x for x in range(i + 1, end) if ind(lines[x]) == k + 2 and "=>" in lines[x]]
    for x, nxt in zip(arms, arms[1:] + [end]):
        r = lines[x].split("=>", 1)[1].strip()
        if r and r != "{": out.append((x, r))
        else: out += tails(lines, x + 1, nxt, k + 4)
    return out

def classify(text):
    lines, out = text.split("\n"), []
    regs = regions(lines)
    for i, l in enumerate(lines):
        if l.lstrip().startswith("//"): continue
        m = re.search(MARK + r"\(", l)
        if m:
            arg = re.match(r"(\w+)\)", l[m.end():])
            out.append((i, plain(lines, i, arg.group(1)) if arg else "the payload is not a variable"))
    for a, b in regs:
        for i, e in tails(lines, a + 1, b, ind(lines[b]) + 2):
            if e == "[]" or e.startswith("raise "): why = None
            elif re.fullmatch(r"\w+", e): why = plain(lines, i, e)
            else: why = f"the callback returns `{e}`, not the array of its writes' events"
            out.append((i, why))
    return [(i, unit(lines, i), why) for i, why in out]

if sys.argv[1] == "--control":
    for i, u, why in classify(open(sys.argv[2], encoding="utf-8").read()):
        print(f"{'SEPARATE' if why else 'plain   '} line {i + 1}: {u}" + (f"\n            {why}" if why else ""))
    sys.exit()
base, step = sys.argv[1:3]
files = subprocess.run(["git", "diff", "--name-only", "--diff-filter=M", base, step, "--", "*_test.mbt", "*_wbtest.mbt", "*.mbt.md"],
                       capture_output=True, text=True, check=True).stdout.split()
bad = total = sep = 0
for f in files:
    b, s = show(base, f), show(step, f)
    r, touched = restore(s)
    c = classify(b)
    total += len(c); sep += sum(1 for x in c if x[2])
    same = r == b; bad += not same
    print(f"{'same   ' if same else 'DIFFERS'} {f}: {len(touched)} places restored (M {sum(1 for t in touched if t[1] == 'M')}, S {sum(1 for t in touched if t[1] == 'S')}); payloads {len(c)}, separated {sum(1 for x in c if x[2])}")
    for i, u, why in c:
        if why: print(f"    SEPARATE line {i + 1}: {u}\n        {why}")
print(f"files {len(files)}, not equal to {base} after restoring {bad}; payloads {total}, separated {sep}")
