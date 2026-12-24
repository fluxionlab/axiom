#!/usr/bin/env python3
# One-off helper for the population derivation of docs/write-surface-closure (M-02 step 1).
# Not a gate and not maintained: it only attributes "path:line" locations to the nearest
# preceding column-0 top-level declaration of a MoonBit source file, and prints them.
#
# usage:
#   python3 wsc_pop.py enclose <repo-root>   < lines "path:line[:...]"   -> path:line<TAB>decl<TAB>vis<TAB>kind<TAB>declline
#   python3 wsc_pop.py decls   <repo-root> path...                       -> every declaration of the files
import re, sys, os

FN = re.compile(r'^(?P<pub>pub(\([a-z]+\))?\s+)?(priv\s+)?(async\s+)?fn(\[[^\]]*\])?\s+(?P<name>[A-Za-z0-9_:]+)')
IMPL = re.compile(r'^(?P<pub>pub\s+)?impl(\[[^\]]*\])?\s+(?P<trait>[@A-Za-z0-9_.]+)(\[[^\]]*\])?(\s+for\s+(?P<ty>[@A-Za-z0-9_.]+)(\[[^\]]*\])?)?\s+with\s+(async\s+)?(fn\s+)?(?P<m>[A-Za-z0-9_]+)')
IMPL_BARE = re.compile(r'^(?P<pub>pub\s+)?impl(\[[^\]]*\])?\s+(?P<trait>[@A-Za-z0-9_.]+)(\[[^\]]*\])?\s+for\s+(?P<ty>[@A-Za-z0-9_.]+)')
OTHER = re.compile(r'^(?P<pub>pub(\([a-z]+\))?\s+)?(priv\s+)?(?P<kw>struct|enum|trait|type|suberror|typealias|let|const|extern|test|fnalias|using|traitalias)\b\s*(?P<name>"[^"]*"|[A-Za-z0-9_@.]+)?')

def decls(path):
    out = []
    with open(path, encoding='utf-8') as f:
        lines = f.read().split('\n')
    for i, line in enumerate(lines, 1):
        if not line or line[0] in ' \t}/#)]':
            continue
        m = FN.match(line)
        if m:
            out.append((i, m.group('name'), 'pub' if m.group('pub') else 'priv', 'fn'))
            continue
        m = IMPL.match(line)
        if m:
            ty = m.group('ty') or m.group('trait')
            out.append((i, f"impl {m.group('trait')} for {ty} :: {m.group('m')}", 'pub' if m.group('pub') else 'priv', 'impl-method'))
            continue
        m = IMPL_BARE.match(line)
        if m:
            out.append((i, f"impl {m.group('trait')} for {m.group('ty')}", 'pub' if m.group('pub') else 'priv', 'impl'))
            continue
        m = OTHER.match(line)
        if m:
            out.append((i, f"{m.group('kw')} {m.group('name') or ''}".strip(), 'pub' if m.group('pub') else 'priv', m.group('kw')))
            continue
        out.append((i, '?? ' + line[:60], '?', 'unknown'))
    return out

def enclose(root, loc_lines):
    cache = {}
    for raw in loc_lines:
        raw = raw.rstrip('\n')
        if not raw:
            continue
        parts = raw.split(':')
        path, ln = parts[0], int(parts[1])
        if path not in cache:
            cache[path] = decls(os.path.join(root, path))
        best = None
        for d in cache[path]:
            if d[0] <= ln:
                best = d
            else:
                break
        if best is None:
            print(f"{path}:{ln}\t<top>\t?\t?\t0")
        else:
            print(f"{path}:{ln}\t{best[1]}\t{best[2]}\t{best[3]}\t{best[0]}")

if __name__ == '__main__':
    mode, root = sys.argv[1], sys.argv[2]
    if mode == 'enclose':
        enclose(root, sys.stdin)
    elif mode == 'decls':
        for p in sys.argv[3:]:
            for d in decls(os.path.join(root, p)):
                print(f"{p}:{d[0]}\t{d[1]}\t{d[2]}\t{d[3]}")
