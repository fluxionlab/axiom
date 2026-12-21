#!/usr/bin/env python3
"""Acceptor's own application of contract 3 R1-R4 (literal R2) to the census.
usage: classify_own.py <repo> <m05-sites.tsv> <m05-units.tsv> <m06-units.tsv> <out.tsv>
Per site, R2 facts: assertion-arg (enclosing call named assert*/inspect*),
try (inside try{...} block or operand of try?/try!), postfix catch (with or
without an assertion in the branch). R1 on file/unit name. R3 = unit also in
the M-06 census. R4 named units are added by hand from the design (D-11 F-10
fixtures, D-13 (i), D-14) and printed for comparison only.
"""
import csv, os, re, sys

repo, sites_p, units_p, m06_p, out = sys.argv[1:6]
DELETED = ["create_fact", "create_facts_batch", "update_fact", "delete_fact", "create_relation",
           "update_relation", "delete_relation", "run_in_storage_transaction",
           "atomic_increment", "atomic_compare_and_set"]
WORDS = ["direct write", "direct create", "direct update", "direct delete", "insert path",
         "batch create", "storage transaction", "audit callback"] + [d.replace("_", " ") for d in DELETED]

def norm(s):
    return re.sub(r"[\s_\-]+", " ", s.lower())

def r1(f, name):
    hits = []
    for w in WORDS:
        if w in norm(os.path.basename(f)):
            hits.append("file:" + w)
        if w in norm(name):
            hits.append("name:" + w)
    return hits

ITEM0 = re.compile(r'^(?:///\||(?:pub(?:\([a-z]+\))?\s+|priv\s+)?(?:async\s+)?(?:test|fn|let|const|struct|enum|type|trait|impl|suberror|typealias|fnalias)\b|```)')

def unit_span(lines, start):
    end = len(lines)
    for i in range(start, len(lines)):  # lines is 0-based; start is 1-based header line
        if ITEM0.match(lines[i]):
            end = i
            break
    return start, end  # 1-based inclusive start, end = last line number

def strip_strings(text):
    # blank out string literals and comments, keeping offsets
    out = list(text)
    i, n = 0, len(text)
    while i < n:
        c = text[i]
        if text.startswith("//", i):
            j = text.find("\n", i)
            j = n if j < 0 else j
            for k in range(i, j):
                out[k] = " "
            i = j
        elif c == '"':
            j = i + 1
            while j < n and text[j] != '"':
                if text[j] == "\\":
                    j += 1
                j += 1
            for k in range(i + 1, min(j, n)):
                if out[k] != "\n":
                    out[k] = " "
            i = j + 1
        elif c == "#" and text.startswith("#|", i):
            j = text.find("\n", i)
            j = n if j < 0 else j
            for k in range(i, j):
                out[k] = " "
            i = j
        else:
            i += 1
    return "".join(out)

def match_close(t, i):
    # t[i] is an opener; return index of its matching closer
    pairs = {"(": ")", "[": "]", "{": "}"}
    stack = [pairs[t[i]]]
    j = i + 1
    while j < len(t) and stack:
        if t[j] in pairs:
            stack.append(pairs[t[j]])
        elif t[j] in ")]}":
            stack.pop()
        j += 1
    return j - 1

ASSERT = re.compile(r"(assert\w*|inspect|debug_inspect|assert_eq|assert_true|assert_false|assert_not_eq)$")

def site_facts(t, off):
    facts = set()
    # enclosing openers
    depth_stack = []
    i = off
    closers = 0
    k = off - 1
    stack = []
    while k >= 0:
        ch = t[k]
        if ch in ")]}":
            stack.append(ch)
        elif ch in "([{":
            if stack:
                stack.pop()
            else:
                pre = t[:k].rstrip()
                m = re.search(r"([\w@:.?!]+)$", pre)
                tok = m.group(1) if m else ""
                if ch == "(" and ASSERT.search(tok.split(".")[-1].split("::")[-1]):
                    facts.add("assert-arg:" + tok)
                if ch == "{" and re.search(r"\btry[?!]?$", pre):
                    facts.add("try-block")
        k -= 1
    # try?/try! operand: walk back over the receiver chain on the same expression
    pre = t[:off]
    m = re.search(r"try[?!]\s*(?:\(\s*)?[\w@.:()\[\]\"\s]*$", pre[-200:])
    if m and not re.search(r"[;{}=]", m.group(0)[4:]):
        facts.add("try-operand")
    # postfix catch: find the call's '(' after the method name, its close, then 'catch'
    p = t.find("(", off)
    if p >= 0:
        c = match_close(t, p)
        rest = t[c + 1:]
        m2 = re.match(r"\s*catch\s*\{", rest)
        if m2:
            b0 = c + 1 + m2.end() - 1
            b1 = match_close(t, b0)
            body = t[b0:b1 + 1]
            if re.search(r"\b(assert\w*|inspect|fail)\s*\(|\bpanic\(", body):
                facts.add("catch-with-assert")
            else:
                facts.add("catch-no-assert")
    return facts

units = list(csv.DictReader(open(units_p), delimiter="\t"))
m06 = {(r["file"], r["start"]) for r in csv.DictReader(open(m06_p), delimiter="\t")}
sites = [r for r in csv.reader((l for l in open(sites_p) if not l.startswith("#")), delimiter="\t") if r[0] != "round"]
by_unit_sites = {}
cache = {}
for u in units:
    f, s = u["file"], int(u["start"])
    if f not in cache:
        cache[f] = open(os.path.join(repo, f), encoding="utf-8").read().split("\n")
with open(out, "w") as fh:
    fh.write("file\tstart\tend\tname\tnsites\tR1\tR2\tR3(m06)\tclass\tsite_facts\n")
    for u in units:
        f, s = u["file"], int(u["start"])
        lines = cache[f]
        a, b = unit_span(lines, s)
        text = "\n".join(lines[a - 1:b])
        st = strip_strings(text)
        starts = [0]
        for l in lines[a - 1:b]:
            starts.append(starts[-1] + len(l) + 1)
        r2 = []
        allf = []
        for r in sites:
            if r[1] == f and a <= int(r[2]) <= b:
                off = starts[int(r[2]) - a] + int(r[3]) - 1
                fa = site_facts(st, off)
                allf.append(f"{r[2]}:{r[5]}:{'/'.join(sorted(fa)) or '-'}")
                if fa & {"try-block", "try-operand", "catch-with-assert"} or any(x.startswith("assert-arg") for x in fa):
                    r2.append(r[2])
        h1 = r1(f, u["name"])
        r3 = (f, u["start"]) in m06
        cls = 2 if (h1 or r2 or r3) else 1
        fh.write("\t".join([f, str(a), str(b), u["name"][:90], u["nsites"], ";".join(h1), ",".join(r2),
                            "R3" if r3 else "", str(cls), " ".join(allf)]) + "\n")
