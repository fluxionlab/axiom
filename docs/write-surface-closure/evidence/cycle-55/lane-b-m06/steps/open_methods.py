#!/usr/bin/env python3
# The public methods of a type that the module's users can call without a capability, each with its row and whether that row is locked.
# HX-082 and HX-083 (Controller) and HX-087 (ManagedRuntime) state what those rows say, so they wait for the open ones (design D-05, contract 1 C).
# Methods are read from the interface files of the working tree, rows from population.md and population-additions.md.
# A method with a row reaches a write sink or gives out a handle (column 5); one without a row was left out by the sink trace (its writes: none).
# usage (repository root): python3 -I open_methods.py <type> [open]      with `open`, exit 1 while a row is not locked
import glob, re, sys
T, W = sys.argv[1], 'docs/write-surface-closure/'
split = lambda l: [x.strip() for x in re.split(r'(?<!\\)\|', l)[1:-1]]
rows, step = {}, {}
for f in ('population.md', 'population-additions.md'):
    for l in open(W + f, encoding='utf-8'):
        if re.match(r'^\| (TR|HX|SC|OV|AD)-\d+ \|', l):
            c = split(l)
            m = re.match(r'`(?:trait )?([\w:.]+)`', c[2])
            if m:
                rows.setdefault(m.group(1).replace('.', '::'), []).append((c[0], c[4], c[5]))
        elif re.match(r'^\| `(TR|HX|SC|OV|AD)-\d+` \|', l):
            c = split(l); step[c[0].strip('`')] = c[5]
seen, open_, none = {}, [], []
for f in sorted(p for p in glob.glob('src/**/pkg.generated.mbti', recursive=True) if '/internal/' not in p):
    for l in open(f, encoding='utf-8'):
        m = re.match(r'pub (?:async )?fn(?:\[[^\]]*\])? ' + T + r'::(\w+)\((.*)', l)
        if not m:
            continue
        if re.search(r'@(kernel\.Cap|test_support\.TestCap)', l):
            seen[m.group(1)] = 'gated'; continue
        seen[m.group(1)] = 'open'
        r = rows.get(f'{T}::{m.group(1)}', [])
        if not r:
            none.append(m.group(1))
        for i, reach, cls in r:
            print(i, m.group(1), 'NOT LOCKED' if cls == '未归类' else 'locked', step.get(i, 'additions'), reach[:70], sep='\t')
            if cls == '未归类':
                open_.append(i)
fields = [(i, k) for k, v in rows.items() if k.startswith(T + '::') and k.split('::')[1] not in seen for i, _, cls in v if cls == '未归类']
print(f'# {T}: {len(seen)} public methods, {sum(v == "gated" for v in seen.values())} with a capability; without one and without a row {len(none)}: {" ".join(none)}')
print(f'# without a capability, row not locked: {len(open_)}: {" ".join(open_)}')
print('# not locked, and not a public method (public fields, and symbols that are gone): ' + (' '.join(f'{i} {k}' for i, k in fields) or 'none'))
sys.exit(len(sys.argv) > 2 and bool(open_))
