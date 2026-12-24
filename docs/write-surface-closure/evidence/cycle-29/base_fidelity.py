#!/usr/bin/env python3
# One-off check (cycle 29), not a gate: does the base run of each command premise reproduce what the population
# text records after it? For every command quoted in the population (carry.premise_commands), the text that follows
# the span up to the next backtick is searched for a stated result `→ [**]N[**]`; the base run's standard-output
# line count, exit status, standard error and the number of `MISSING` / `NO-MATCH` tokens are printed next to it.
# Usage (repository root): python3 -I base_fidelity.py <pop rev> <base rev> <work> > 10-base-fidelity.txt
import os, re, sys
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import carry

poprev, base, work = sys.argv[1:4]
repo = os.path.abspath('.')
log = []
rows, steps, paras = carry.read_pop(repo, f'{poprev}:{carry.POP_PATH}')
sha, braw, bnorm = carry.materialise(repo, base, work, 'full', log)
prem = carry.Premises(repo, poprev, work, log)
tree = prem.premise_tree(bnorm.root, 'fidelity-' + sha)
seen = {}
sources = [(k, p, False) for k, p in paras.items()] + [(rid + ' cell', r['basis'], True) for rid, r in rows.items()]
for where, text, in_cell in sources:
    for cmd in carry.premise_commands(text, in_cell):
        if cmd in seen:
            seen[cmd][0].append(where)
            continue
        raw = cmd.replace('|', '\\|') if in_cell else cmd
        i = text.find(raw)
        after = text[i + len(raw):] if i >= 0 else ''
        after = after.lstrip(' `')
        m = re.match(r'[^`]{0,40}?→\s*\**\s*([0-9]+)', after)
        seen[cmd] = ([where], m.group(1) if m else '-', after[:80].replace('\n', ' '))
print(f'# base {sha}; population {poprev}; one line per distinct command, in order of first appearance')
print('# stated\tbase_lines\tEND_lines\tsingle-line output\texit\tMISSING\tNO-MATCH\tstderr\twhere\tcommand (first 90 chars)\ttext after the span (first 80 chars)')
for cmd, (where, stated, after) in seen.items():
    e, o, err = prem.run(tree, cmd)
    n = len(o.splitlines())
    print('\t'.join([stated, str(n), str(len(re.findall(r': END ', o))), o.strip() if n == 1 else '-', str(e),
                     str(o.count('MISSING')), str(o.count('NO-MATCH')),
                     'none' if not err.strip() else err.strip().replace('\n', ' | ')[:80],
                     ','.join(where[:3]) + (f' +{len(where) - 3}' if len(where) > 3 else ''), cmd[:90], after]))
