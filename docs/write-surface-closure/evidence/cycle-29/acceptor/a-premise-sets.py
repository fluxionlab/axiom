# acceptor: (1) set comparison of the command spans found by a-spans.py (02-command-spans.tsv, column 3) with the
# command premises carry.py lists (premises.txt, `text:` of the C entries); (2) independent enumeration of backticked
# src/ paths without a `:line` in the row cells and the (viii)-N paragraphs, against carry.py's file premises F01-F04
# and the directories, with the rows whose cited text (cell + cited (viii)-N paragraphs) names each path.
# usage: python3 -I a-premise-sets.py <02-command-spans.tsv> <premises.txt> <population.md> <rows.tsv> <tree root>
import re, sys, os
spans_f, prem_f, pop_f, rows_f, root = sys.argv[1:6]
mine = {l.split('\t', 2)[2] for l in open(spans_f, encoding='utf-8').read().splitlines() if l}
s = open(prem_f, encoding='utf-8').read()
theirs = set(re.findall(r'^## C[0-9]+ \S+\n(?:.*\n)*?text: (.*)$', s, re.M))
print('command spans (acceptor):', len(mine), '; command premises (carry.py):', len(theirs))
print('only acceptor:', sorted(mine - theirs) or 'none'); print('only carry.py:', sorted(theirs - mine) or 'none')
files = dict(re.findall(r'^## (F[0-9]+) \S+\n(?:.*\n)*?text: (.*)$', s, re.M))
pop = open(pop_f, encoding='utf-8').read().split('\n')
verdict = {l.split('\t')[0]: l.split('\t')[1] for l in open(rows_f, encoding='utf-8').read().split('\n')[1:] if l}
cells, paras, cur = {}, {}, None
for line in pop:
    m = re.match(r'^\*\*\((viii)\)-([0-9]+)', line)
    if m: cur = f'(viii)-{m.group(2)}'
    elif line.startswith('#'): cur = None
    rm = re.match(r'^\| ([A-Z]{2}-[0-9]+) \|', line)
    if rm: cells[rm.group(1)] = '|'.join(line.split('|')[7:])
    elif cur: paras[cur] = paras.get(cur, '') + '\n' + line
def cited(r):
    b = cells[r]; return b + ''.join(paras.get(x, '') for x in sorted(set(re.findall(r'\(viii\)-\d+', b))))
PATH = re.compile(r'`(src/[A-Za-z0-9_./-]+)`')
found = {}
for r in cells:
    for p in PATH.findall(cited(r)):
        found.setdefault(p, set()).add(r)
print('\nbackticked src/ paths without a line, in row cells and cited (viii)-N paragraphs:', len(found))
for p in sorted(found):
    kind = 'dir' if os.path.isdir(os.path.join(root, p)) else ('file' if os.path.isfile(os.path.join(root, p)) else 'absent')
    fid = [k for k, v in files.items() if v == p]
    carried = sorted(r for r in found[p] if verdict.get(r) == '沿用')
    print(f'{p}\t{kind}\t{",".join(fid) or "-"}\tcarried rows citing it: {" ".join(carried) or "-"}')
# the two sets compared again after one normalisation of the Markdown escape: '\|' -> '|' and the spaces around '|'
# removed on both sides (a-spans.py unescapes '\|' everywhere; carry.py only inside table cells, where it is the escape)
n = lambda x: re.sub(r'\s*\|\s*', '|', x.replace('\\|', '|'))
nm, nt = {n(x) for x in mine}, {n(x) for x in theirs}
print('\nafter escape normalisation: acceptor', len(nm), '; carry.py', len(nt), '; only acceptor', len(nm - nt), '; only carry.py', len(nt - nm))
