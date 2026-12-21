#!/usr/bin/env python3
"""Consumer list of the storage-handle types (design contract 1 C 「前提随结论」, handle rows; review c30, N-44 (1)).

Writes the list to $D/storage-consumers.tsv, the input of disposition.py rule L4/U8, and prints the facts of the
second check the clause asks for (kernel public implementations of open-trait methods whose parameters carry the
types). One-off, not a gate. Run from the repository root on the adjudication commit:

    python3 -I docs/write-surface-closure/evidence/cycle-32/consumers.py [<rev>]   (default HEAD; the committed output: run with de04ad1)

Consumer: a `pub fn` / `pub async fn` line of the nine pkg.generated.mbti files (src/**, internal excluded) whose
parameters contain ERStorage, AsyncCleanupHookContext or AsyncReturnContext, without `@kernel.Cap`, not an
`ERStorage::` method, and not one of the functions that carry the types only inside a callback type (those are
hand-out positions: `AsyncComputationDef::new`, `cleanup_async_tasks`; checked below, not assumed).
Each consumer is mapped to its population row by symbol (rows of population.md section 3 whose symbol column
equals the consumer's `Type::method` or bare function name; position rows are excluded).
"""
import re, subprocess, sys
REV = sys.argv[1] if len(sys.argv) > 1 else 'HEAD'
D = 'docs/write-surface-closure/evidence/cycle-6/derive'
POP = 'docs/write-surface-closure/population.md'
STORAGE = r'@storage\.ERStorage|\bERStorage\b|AsyncCleanupHookContext|AsyncReturnContext'
def sh(c): return subprocess.run(c, shell=True, capture_output=True, text=True, check=True).stdout
commit = sh(f'git rev-parse --short {REV}').strip()
files = [f for f in sh(f'git ls-tree -r --name-only {REV} -- src').split('\n')
         if f.endswith('pkg.generated.mbti') and '/internal/' not in f]
print(f'# rev {REV} = {commit}; .mbti files: {len(files)}')
for f in files: print(f'#   {f}')
cand, cons = [], []
for f in files:
    for n, l in enumerate(sh(f'git show {REV}:{f}').split('\n'), 1):
        if not re.match(r'^pub (async )?fn ', l) or not re.search(STORAGE, l) or 'kernel.Cap' in l:
            continue
        if re.match(r'^pub (async )?fn ERStorage::', l):
            continue
        cand.append((f, n, l))
        # parameters outside callback types: drop every `(...) -> ...` callback type, then look again
        params = l[l.index('('):l.rindex(') ->') + 1] if ') ->' in l else l
        flat = params
        for _ in range(5):
            flat = re.sub(r'(async )?\([^()]*\) -> [^,()]*(\([^()]*\))?[^,()]*', 'CALLBACK', flat)
        if re.search(STORAGE, flat):
            cons.append((f, n, l))
print(f'# candidates (types anywhere in the signature, no capability parameter, not ERStorage::): {len(cand)}')
for f, n, l in cand:
    tag = 'consumer' if (f, n, l) in cons else 'hand-out only (types only inside a callback type)'
    print(f'{f}:{n}\t{tag}\t{l[:170]}')
rows = []
for line in open(POP, encoding='utf-8'):
    m = re.match(r'^\| ((?:TR|HX|SC|OV|AD|SW|SN)-\d{3}) \| [^|]+ \| `([^`]+)` \|', line)
    if m: rows.append((m.group(1), m.group(2)))
out = []
for f, n, l in cons:
    sym = re.match(r'^pub (?:async )?fn ([A-Za-z0-9_:]+)\(', l).group(1)
    ids = [rid for rid, s in rows if s == sym]
    assert len(ids) == 1, (sym, ids)
    out.append((ids[0], sym, f))
print(f'# consumers: {len(out)}')
hdr = (f'# Consumers of the storage-handle types (design contract 1 C 「前提随结论」, handle rows), derived on {commit} by\n'
       f'# docs/write-surface-closure/evidence/cycle-32/consumers.py; input of disposition.py rule L4/U8. Columns: row, symbol, .mbti file.\n')
with open(f'{D}/storage-consumers.tsv', 'w', encoding='utf-8') as fh:
    fh.write(hdr + ''.join(f'{r}\t{s}\t{f}\n' for r, s, f in out))
for r, s, f in out: print(f'{r}\t{s}\t{f}')

print('\n# second check: kernel public implementations of open-trait methods whose parameters carry the types')
for f in files:
    body = sh(f'git show {REV}:{f}').split('\n')
    tr = None
    for n, l in enumerate(body, 1):
        m = re.match(r'^pub\(open\) trait (\w+)', l)
        if m: tr = m.group(1); continue
        if l.startswith('}'): tr = None; continue
        if tr and re.search(STORAGE, l):
            meth = re.search(r'fn (\w+)\(', l).group(1)
            print(f'{f}:{n}\topen trait {tr}::{meth}')
            impls = sh(f"git grep -n -E 'impl (@runtime\\.)?{tr} for [A-Za-z]+ with fn {meth}\\(' {REV} -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' || true").strip()
            for i in impls.split('\n') if impls else []:
                print(f'    impl\t{i[len(REV)+1:]}')
                p, s = i[len(REV)+1:].split(':')[:2]
                src = sh(f'git show {REV}:{p}').split('\n')
                k = int(s)
                while k <= len(src):   # the impl body: up to the next top-level item marker or the end of the file
                    if k > int(s) and src[k - 1].startswith('///|'): break
                    if re.search(r'\bstorage\b', src[k - 1]) and k > int(s):
                        print(f'      uses\t{p}:{k}:{src[k - 1].strip()}')
                    k += 1
print('# uses of the handle after the impl returns: fields that keep it, and every read of those fields')
print(sh(f"git grep -n -E 'storage_cache' {REV} -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' || true").replace(REV + ':', ''))
calls = sh(f"git grep -n -E 'resolve_storage_for_tx\\(' {REV} -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' || true").replace(REV + ':', '')
print(calls)
print('# every use of the resolved handle within the 40 lines after each call site (the handle is bound to `storage`)')
for c in calls.strip().split('\n'):
    p, s = c.split(':')[:2]
    if 'fn ' in c: continue
    src = sh(f'git show {REV}:{p}').split('\n')
    for k in range(int(s) + 1, int(s) + 41):
        if re.search(r'\bstorage\b', src[k - 1]) and 'storage_opt' not in src[k - 1]:
            nxt = src[k - 2].strip() if src[k - 1].strip() == 'storage,' else ''
            print(f'{p}:{s}\t{p}:{k}:{src[k - 1].strip()}' + (f'   (argument of: {nxt})' if nxt else ''))

print('\n# third check (cycle-32 advisor review): `Cap::mint` inside every function that receives the handed handle.')
print('# Storage write methods take `@kernel.Cap` on this revision (src/storage/pkg.generated.mbti), so a function that')
print('# receives the handle and mints no capability cannot write through it. Bodies: from the declaration line to the')
print('# next `///|` marker. Functions: the impl bodies above, the functions holding a resolve_storage_for_tx call, and')
print('# every function the handle is passed to as an argument from those bodies (one level, then repeated to closure).')
DECL = re.compile(r'^(pub(\([a-z]+\))? )?(async )?fn |^(pub )?impl ')
def body_of(p, start):
    src = sh(f'git show {REV}:{p}').split('\n')
    k = start
    while k > 1 and not DECL.match(src[k - 1]): k -= 1
    e = k + 1
    while e <= len(src) and not src[e - 1].startswith('///|'): e += 1
    return src, k, e - 1
seeds = []
for f in files:
    body = sh(f'git show {REV}:{f}').split('\n'); tr = None
    for n, l in enumerate(body, 1):
        m = re.match(r'^pub\(open\) trait (\w+)', l)
        if m: tr = m.group(1); continue
        if l.startswith('}'): tr = None; continue
        if tr and re.search(STORAGE, l):
            meth = re.search(r'fn (\w+)\(', l).group(1)
            impls = sh(f"git grep -n -E 'impl (@runtime\\.)?{tr} for [A-Za-z]+ with fn {meth}\\(' {REV} -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' || true").strip()
            for i in impls.split('\n') if impls else []:
                p, s = i[len(REV)+1:].split(':')[:2]; seeds.append((p, int(s)))
for c in calls.strip().split('\n'):
    p, s = c.split(':')[:2]
    if 'fn ' not in c: seeds.append((p, int(s)))
seen, queue = set(), list(seeds)
while queue:
    p, s = queue.pop(0)
    src, a, b = body_of(p, s)
    if (p, a) in seen: continue
    seen.add((p, a))
    mints = [f'{p}:{k}:{src[k - 1].strip()}' for k in range(a, b + 1) if 'Cap::mint' in src[k - 1]]
    print(f'{p}:{a}\t{src[a - 1].strip()[:110]}\tlines {a}-{b}\tCap::mint: {len(mints)}')
    for m in mints: print(f'    {m}')
    for k in range(a + 1, b + 1):   # calls that take the handle (bound to `storage`) as an argument
        l = src[k - 1]
        if re.search(r'\bstorage\b', l) and not re.search(r'\bstorage\.', l) and 'storage_cache' not in l:
            for j in range(k, max(a, k - 4), -1):
                m = re.search(r'([A-Za-z_][A-Za-z0-9_]*)\($', src[j - 1].rstrip()) or re.search(r'([A-Za-z_][A-Za-z0-9_]*)\([^()]*\bstorage\b', src[j - 1])
                if m and m.group(1) not in ('Some', 'fn'):
                    name = m.group(1)
                    d = sh(f"git grep -n -E '^(pub(\\([a-z]+\\))? )?(async )?fn ([A-Za-z]+::)?{name}\\(' {REV} -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' || true").strip()
                    for x in d.split('\n') if d else []:
                        q, t = x[len(REV)+1:].split(':')[:2]
                        print(f'    passes the handle to {name} at {p}:{k} -> {q}:{t}')
                        queue.append((q, int(t)))
                    break
