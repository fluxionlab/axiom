#!/usr/bin/env python3
# M-04 end, design contract 1 C 「里程碑末的重裁」: which locked rows with a non-closing disposition must be adjudicated again
# on M4. One-off evidence tool; it reuses the functions of evidence/cycle-29/carry.py and changes one reading.
#
# carry.py resolves every location of a row on ONE base tree. A basis written in several cycles has positions of several
# trees: the text before the first marker 「裁定：第 <n> 圈，位置取自 <commit>」 and the 位置 column are positions of 0a81e35, the
# text after a marker those of its commit. With one base either part resolves to a neighbouring declaration (cycle 34,
# proposal item 10). Here:
#   * each part of a basis is resolved on its own tree (cycle 30's rows, whose marker is worded differently, on 7a7b9b8);
#   * every declaration found is compared between the tree of the row's LAST adjudication and M4, both normalised by
#     carry.py; a declaration that is not on the tree of the last adjudication is reported as such;
#   * the own declaration of a cited row comes from its 位置 on 0a81e35;
#   * a quoted command or file premise is carried by carry.py's line map from the tree it was written on to the tree of the
#     last adjudication and to M4, run on both, and the two outputs are compared with line numbers masked;
#   * a location in a moon.pkg or in the import block of a .mbti, which names no declaration, is compared as the whole
#     moon.pkg or the whole import block.
# A row is 重裁 when a declaration or a premise differs or cannot be resolved, 沿用 otherwise.
#
# After these rows come the rows of population-additions.md that have a class (ledger N-243 (2)), closing ones included. All their positions are of
# one commit, that of 「位置取自 <commit>」 in the row, which is also the one of the last adjudication; a population row they cite is read as above,
# a row of population-additions.md on its own commit. A row of which something cannot be read, and nothing that was read has changed, is
# 读不出: it is to be read by hand, it is not carried. A row asked for that neither file has is reported.
#
# usage (repository root):
#   python3 -B carry_segments.py <pop-rev> <bases.tsv> <target> <work dir> [row,row,...]
# Without a list: the rows locked before step (8) on <pop-rev>, with a disposition that is not a closing one and no premise left to land;
# a row is compared from its last marker, one without a marker from the commit <bases.tsv> gives it. Rows of step (8) are left out: they are given by a list.
# With a list of rows: those rows, whatever their disposition (the calibration rows, whose tree is that of their marker).
import importlib.util, os, re, sys
E = 'docs/write-surface-closure/evidence'
spec = importlib.util.spec_from_file_location('carry', f'{E}/cycle-29/carry.py')
c = importlib.util.module_from_spec(spec)
spec.loader.exec_module(c)
poprev, basesf, target, work = sys.argv[1:5]
only = sys.argv[5].split(',') if len(sys.argv) > 5 else None
os.makedirs(work, exist_ok=True)
repo = os.getcwd()
rows, steps, paras = c.read_pop(repo, f'{poprev}:{c.POP_PATH}')
adds = {k: v for k, v in c.read_pop(repo, f'{poprev}:docs/write-surface-closure/population-additions.md')[0].items() if v['cls'] != '未归类'}
last = {l.split('\t')[0]: l.split('\t')[1] for l in open(basesf, encoding='utf-8') if l.strip()}
log, trees = [], {}


def tree(rev):
    if rev not in trees:
        trees[rev] = c.materialise(repo, rev, work, 'full', log)
    return trees[rev]


P = c.Premises(repo, poprev, work, log)


def premise_states(cell, rev, base, where, in_cell):
    """Reasons for the quoted commands and file premises of one cell written on `rev`, between `base` and the target."""
    out = []
    w, b, t = tree(rev), tree(base), tree(target)

    def at(x, cmd):
        if x[0] == w[0]:
            return P.run(P.premise_tree(w[2].root, w[0]), cmd)
        P.command(w[2].root, x[2].root, w[0], x[0], cmd)
        return P.outputs[('cmd', w[2].root, x[2].root, cmd)]['target']

    for cmd in c.premise_commands(cell, in_cell=in_cell):
        (e1, o1, r1), (e2, o2, r2) = at(b, cmd), at(t, cmd)
        bad = [l for l in (r1 + r2).split('\n') if l and not c.DIAGNOSTIC_STDERR.match(l)]
        if e1 < 0 or e2 < 0 or e1 >= 126 or e2 >= 126 or bad:
            out.append(f'premise-unknown[{where}]:{cmd[:90]}')
        elif e1 != e2 or c.mask_positions(o1) != c.mask_positions(o2):
            out.append(f'premise-differs[{where}]:{cmd[:90]}')
    for path in c.bare_src_paths(cell):
        if os.path.isdir(os.path.join(w[1].root, path)):
            continue
        if not os.path.isfile(os.path.join(b[2].root, path)):
            out.append(f'premise-unknown[{where}]:{path}')
        elif P.file(b[2].root, t[2].root, path) != 'same':
            out.append(f'premise-differs[{where}]:{path}')
    return out


def undeclared(path, base):
    """'same' or 'differs' for a location that names no declaration, None when it is not such a location."""
    def part(x):
        s = '\n'.join(tree(x)[2].lines(path) or [])
        if path.endswith('moon.pkg'):
            return s
        m = re.search(r'^import \{.*?^\}', s, re.S | re.M)
        return m.group(0) if m else None
    x, y = part(base), part(target)
    return None if x is None or y is None else 'same' if x == y else 'differs'


MARK = re.compile(r'裁定：第 \d+ 圈，位置取自 ([0-9a-f]{7})')
STEP8 = re.compile(r'裁定：第 (?:5[4-9]|[6-9]\d) 圈，位置取自 [0-9a-f]{7}')   # adjudicated in step (8), which began in cycle 54
OLD, FIRST = '0a81e35', '7a7b9b8'


def segments(rid, basis):
    cuts = [(m.start(), m.group(1)) for m in MARK.finditer(basis)]
    out, pos, rev = [], 0, FIRST if '第 30 圈；本段的位置取自裁定提交' in basis else OLD
    for at, r in cuts:
        if basis[pos:at].strip():
            out.append((rev, basis[pos:at]))
        pos, rev = at, r
    out.append((rev, basis[pos:]))
    return out


ADD_MARK = re.compile(r'位置取自 (?:M-05 第 \(5\) 步提交 )?([0-9a-f]{7})')


def written_on(rid):
    """The commit of the positions of a row of population-additions.md; None when it names none or several."""
    found = set(ADD_MARK.findall(adds[rid]['pos'] + adds[rid]['basis']))
    return found.pop() if len(found) == 1 else None


def own_position(rid):
    """(tree, path, line) of the 位置 of a row; None when it has none that can be read."""
    if rid in rows:
        f, l = rows[rid]['pos'].rsplit(':', 1)
        return tree(OLD)[1], f, int(l)
    m = re.match(r'(src/[^`:]+):(\d+)', adds[rid]['pos'])
    return (tree(written_on(rid))[1], m[1], int(m[2])) if m and written_on(rid) else None


t_norm = tree(target)[2]
o_raw = tree(OLD)[1]


def judge(rid, r, base, segs, cited):
    """What of a row changed between `base` and the target, or cannot be read."""
    b_norm = tree(base)[2]
    ids, why = [], []
    own = own_position(rid)
    f = own and own[1]
    x, err = c.resolve(own[0], f, own[2], own[2]) if own else (None, 'no position: ' + r['pos'][:60])
    ids += [('own', y) for y in x] if not err else []
    if err:
        why.append('unresolved-own:' + err)
    for rev, text in segs:
        raw = tree(rev)[1]
        cells = [('cite', text, f)] + [('sec ' + s, paras[s], None) for s in sorted(set(c.SEC_RE.findall(text))) if s in paras]
        for role, cell, own in cells:
            on = raw if role == 'cite' else o_raw
            why += premise_states(cell, rev if role == 'cite' else OLD, base, role, role == 'cite')
            for cands, lo, hi in c.cited_locations(cell, own, 'all')[0]:
                if not cands:
                    if role == 'cite':
                        why.append(f'unresolved-cite:bare :{lo}')
                    continue
                res = [c.resolve(on, p, lo, hi, lenient=len(cands) > 1) for p in cands]
                ok = [y for y, e in res if not e]
                if not ok:
                    st = undeclared(cands[0], base) if cands[0].endswith(('moon.pkg', '.mbti')) else None
                    if st == 'same':
                        continue
                    why.append('unresolved-' + role + ':' + res[0][1])
                for y in ok:
                    ids += [(role, z) for z in y]
        for cid in c.expand_ids(text):
            if cid != rid and cid in cited:
                at = own_position(cid)
                y, e = c.resolve(at[0], at[1], at[2], at[2]) if at else (None, 'no position')
                ids += [('row ' + cid, z) for z in y] if not e else []
                if e:
                    why.append(f'unresolved-row:{cid}:{e}')
    seen = set()
    for role, i in ids:
        if i in seen:
            continue
        seen.add(i)
        bt, e1 = c.text_of(b_norm, i)
        tt, e2 = c.text_of(t_norm, i)
        if e1 and e2:
            continue                     # gone before the last adjudication and still gone
        if e1 or e2 or bt != tt:
            st = 'not-on-base' if e1 else 'gone' if e2 else 'differs'
            why.append(f'{st}[{role}]:{c.show(i)}')
    return list(dict.fromkeys(why))


n = {'重裁': [], '沿用': []}
print('id\tverdict\tdisposition\tstep\tlast adjudicated on\tparts\treasons')
for rid, r in rows.items():
    disp, step = steps[rid]['disp'], steps[rid]['step']
    if only is not None and rid not in only:
        continue
    if only is None and (r['cls'] == '未归类' or disp not in ('不关闭', '保留', '不适用') or step != '不再裁定' or STEP8.search(r['basis'])):
        continue
    marks = MARK.findall(r['basis'])
    base = marks[-1] if marks else last.get(rid, OLD)
    segs = segments(rid, r['basis'])
    why = judge(rid, r, base, segs, rows)
    n['重裁' if why else '沿用'].append(rid)
    print('\t'.join([rid, '重裁' if why else '沿用', disp, step, base, ','.join(s[0] for s in segs), ' ; '.join(why) or '-']))
for k, v in n.items():
    print(f'# {k} {len(v)}: {" ".join(v)}')

n = {'重裁': [], '沿用': [], '读不出': []}
asked = [rid for rid in adds if only is None or rid in only]
if asked:
    print('# population-additions.md\nid\tverdict\tclass\tstep\tlast adjudicated on\tparts\treasons')
for rid in asked:
    base = written_on(rid)
    why = judge(rid, adds[rid], base, [(base, adds[rid]['basis'])], {**rows, **adds}) if base else ['no one commit the positions are of']
    verdict = '重裁' if any(w.startswith(('differs', 'gone', 'not-on-base', 'premise-differs')) for w in why) else '读不出' if why else '沿用'
    n[verdict].append(rid)
    print('\t'.join([rid, verdict, adds[rid]['cls'], '-', base or '-', base or '-', ' ; '.join(why) or '-']))
if asked:
    for k, v in n.items():
        print(f'# {k} {len(v)}: {" ".join(v)}')
missing = [rid for rid in only or [] if rid not in rows and rid not in adds]
if missing:
    sys.exit('no such row with a class: ' + ' '.join(missing))
