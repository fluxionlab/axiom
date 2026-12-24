#!/usr/bin/env python3
"""Compare the public interface of two commits, and look its symbols up in documents.

usage (repository root):
  interface.py diff <old> <new>             one line per changed public member
  interface.py docs <old> <new> <file>...   public members the files name, with their state
Reads `git show <commit>:src/**/pkg.generated.mbti`; writes nothing.
"""
import re, subprocess, sys

PKGS = ["", "core", "driver", "storage", "runtime", "computations", "async_computations", "migration"]

def git(*a):
    return subprocess.run(["git", *a], capture_output=True, text=True, check=True).stdout

def members(commit):
    """{(package, member): declaration}"""
    out = {}
    for p in PKGS:
        path = "src/%spkg.generated.mbti" % (p + "/" if p else "")
        owner = None
        for line in git("show", "%s:%s" % (commit, path)).splitlines():
            s = line.strip()
            if not s or line == "}" and not owner or s.startswith(("//", "#", "package", "import", '"')):
                continue
            if owner and line.startswith("}"):
                owner = None
                continue
            if owner and line.startswith("  "):
                s = re.sub(r" = _$", "", s)
                m = re.match(r"(?:(?:async )?fn(?:\[[^\]]*\])? )?(?:mut )?(\w+)", s)
                if m:
                    out[(p, owner + "." + m.group(1))] = s
                continue
            m = re.match(r"pub impl(?:\[[^\]]*\])? (.*)$", s)
            if m:
                out[(p, "impl " + m.group(1))] = s
                continue
            m = re.match(r"pub (?:async )?fn(?:\[[^\]]*\])? ([\w:]+)", s) or re.match(r"pub (?:let|const) (\w+)", s)
            if m:
                out[(p, m.group(1))] = s
                continue
            m = re.match(r"pub using @\w+ \{(?:type |trait )?(?:\w+ as )?(\w+)\}", s)
            if m:
                out[(p, m.group(1))] = s
                continue
            m = re.match(r"(?:pub(?:\((?:all|open)\))? )?(?:struct|enum|suberror|(?:trait|type)) (\w+)", s)
            if m:
                out[(p, m.group(1))] = s
                if s.endswith("{"):
                    owner = m.group(1)
                continue
            sys.exit("not understood in %s: %s" % (path, line))
    return out

def state(old, new):
    if new is None:
        return "removed"
    if old is None:
        return "added, capability" if "Cap," in new or "Cap)" in new else "added"
    if old == new:
        return "same"
    if "Cap" in new and "Cap" not in old:
        return "capability added"
    return "changed"

def main():
    old, new = members(sys.argv[2]), members(sys.argv[3])
    keys = sorted(set(old) | set(new))
    st = {k: state(old.get(k), new.get(k)) for k in keys}
    if sys.argv[1] == "diff":
        for k in keys:
            if st[k] != "same":
                print("%s\t%s\t%s" % (k[0] or "axiom", k[1], st[k]))
        return
    # a member is named by its own last word; the package is added when two packages differ
    by_word = {}
    for k in keys:
        if not k[1].startswith("impl "):
            by_word.setdefault(re.split(r"::|\.", k[1])[-1], []).append(k)
    for f in sys.argv[4:]:
        text = open(f, encoding="utf-8").read().splitlines()
        seen = {}
        for n, line in enumerate(text, 1):
            for w in re.findall(r"[A-Za-z_]\w*", line):
                if w in by_word:
                    seen.setdefault(w, []).append(n)
        for w in sorted(seen):
            ks = by_word[w]
            states = sorted({st[k] for k in ks})
            if states == ["same"]:
                print("%s\t%s\tsame\t%d" % (f, w, len(seen[w])))
            else:
                det = "; ".join("%s%s=%s" % (k[0] + ":" if k[0] else "", k[1], st[k]) for k in ks if st[k] != "same")
                print("%s\t%s\tCHANGED\t%s\t%s" % (f, w, ",".join(map(str, sorted(set(seen[w])))), det))

main()
