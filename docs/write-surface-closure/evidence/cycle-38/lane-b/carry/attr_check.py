#!/usr/bin/env python3
# M-04 step (2a0): does carry.py attribute each row to the right declaration? One-off check, not a gate.
# "No unresolved-* reason" cannot tell a right attribution from a wrong one that resolves: a line read on the wrong tree
# lands in a neighbouring declaration, compares `same`, and gives 沿用. Two checks, both by name, not by line:
#   (1) for every row of a carry.py rows.tsv: each `own=` identity names the row's symbol (population.md at 9043118).
#       A field `T.f` and a trait method `trait T::m` are attributed to the declaration of T, an enum variant `E::V` to
#       E. Rows whose symbol is a described position (the scheduler-source and owner-position rows, the variants
#       written with their payload) are listed as NAMED and not checked.
#   (2) every row of population-additions.md that a row can cite: the identity carry.py gives it (location of the
#       位置 cell, on the commit it names or else the commit that last wrote the row) is the row's symbol.
# usage (from the repository root): python3 -I attr_check.py <carry work dir> <rows.tsv>...
import importlib.util, os, re, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
work, paths = sys.argv[1], sys.argv[2:]
pop = subprocess.run(['git', 'show', '9043118:docs/write-surface-closure/population.md'],
                     capture_output=True, text=True).stdout
sym = {}
for l in pop.split('\n'):
    m = re.match(r'^\| ([A-Z]{2}-\d{3}) \|', l)
    if m:
        c = [x.strip() for x in l.split('|')]
        sym[m.group(1)] = re.sub(r'（.*$', '', c[3]).strip('`').strip()
TRAITS = {m.group(1) for s in sym.values() for m in [re.match(r'^trait (\w+)::', s)] if m}


def expected(s):
    s = re.sub(r'^(trait|type) ', '', s)
    if '.' in s and '::' not in s.split('.')[0]:
        return s.split('.')[0]
    if re.match(r'^[A-Z]\w*::\w+$', s) and s.split('::')[0] in TRAITS:
        return s.split('::')[0]
    return s


print('# (1) own identities against the row symbol')
for path in paths:
    rows = [l.rstrip('\n').split('\t') for l in open(path, encoding='utf-8')]
    ci = rows[0].index('compared')
    bad, named, n = [], [], 0
    for r in rows[1:]:
        owns = [x.strip()[4:] for x in r[ci].split(' ; ') if x.strip().startswith('own=')]
        if not owns:
            continue
        n += 1
        s = sym[r[0]]
        e = expected(s)
        keys = [re.search(r'[\[{](.*)[\]}]=', o).group(1) for o in owns]
        if not re.match(r'^[A-Za-z_@][\w:. @]*$', s) or ' ' in re.sub(r'^(trait |type |impl .*)', '', s):
            named.append((r[0], r[1], s, keys))
            continue

        def ok(k):
            m = re.match(r'^impl \S+ for (\S+) :: (\w+)$', s)
            if m:
                return re.search(r'for @?(?:\w+\.)?' + re.escape(m.group(1)) + r' :: ' + re.escape(m.group(2)) + '$',
                                 k) is not None
            k2 = re.sub(r'^(fn|type|trait|let|const|struct|enum|using \S+ ::) ', '', k)
            return (k2 == e or k2.split(' :: ')[-1] == e
                    or (re.match(r'^[A-Z]\w*::[A-Z]\w*$', e) is not None and k2 == e.split('::')[0]))
        if not all(ok(k) for k in keys):
            bad.append((r[0], r[1], s, keys))
    print(f'## {path}: rows with an own identity {n}; checked {n - len(named)}; own identity not the row symbol '
          f'{len(bad)}; described positions (listed, not checked) {len(named)}')
    for b in bad:
        print('MISMATCH\t' + b[0] + '\t' + b[1] + '\t' + b[2] + '\t' + ' | '.join(b[3]))
    for b in named:
        print('NAMED\t' + b[0] + '\t' + b[1] + '\t' + b[2] + '\t' + ' | '.join(b[3]))

print('# (2) population-additions.md rows as carry.py attributes them')
spec = importlib.util.spec_from_file_location('carry', os.path.join(HERE, 'carry.py'))
c = importlib.util.module_from_spec(spec)
argv, sys.argv = sys.argv, ['carry.py']
spec.loader.exec_module(c)
sys.argv = argv
add_rows = {}
for l in subprocess.run(['git', 'show', '9043118:docs/write-surface-closure/population-additions.md'],
                        capture_output=True, text=True).stdout.split('\n'):
    m = re.match(r'^\| ([A-Z]{2}-\d{3}) \|', l)
    if m:
        add_rows[m.group(1)] = [x.strip() for x in l.split('|')][3].strip('`')
for rid, (loc, commit) in c.read_additions('.', '9043118').items():
    sha = c.sh(['git', 'rev-parse', '--short', commit + '^{commit}'], cwd='.').strip()
    raw = os.path.join(work, 'raw-' + sha)
    if not os.path.isdir(raw):
        print(f'{rid}\t{loc}\ton {sha}\ttree not materialised in {work}')
        continue
    f, n = loc.rsplit(':', 1)
    ids, err = c.resolve(c.Tree(raw), f, int(n), int(n))
    got = sorted({i[2] for i in ids or []})
    okay = all(g.split(' ', 1)[-1] == add_rows[rid] for g in got) and bool(got)
    print(f'{rid}\t{add_rows[rid]}\t{loc} on {sha}\t{" | ".join(got) or err}\t{"same symbol" if okay else "DIFFERENT"}')
