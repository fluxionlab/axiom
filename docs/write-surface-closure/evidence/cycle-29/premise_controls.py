#!/usr/bin/env python3
# Positive and negative controls for condition (5) of carry.py (command and file premises; cycle 29). One-off
# evidence tool, not a gate.
#
# pc-positions (positive, on the target): every non-test `.mbt` file under src/ outside src/internal/ gets a padding
#   declaration before its first `///|`, and every `pkg.generated.mbti` gets two comment lines after its first line.
#   Every later line moves; no line that a premise reads changes. Files that are whole-file premises of the
#   population are left alone (a whole file has no positions). Expected: verdicts and the state of every premise
#   equal to the main run. Contrast: the same tree with --carry-positions off must differ from the main run.
# The two negative controls edit a copy of the base tree and compare with a run of the base against itself
#   (base-vs-base), where every adjudicated row without a premise step carries. The expected flips are computed
#   here from the population text alone (the 依据 cell and the cited `(viii)-N` paragraphs), not with carry.py:
# pc-import-line (negative): one import line added to the import block of src/driver/pkg.generated.mbti and of
#   src/driver/moon.pkg. Expected: the carried rows whose cited text quotes `sed -n '/^import {/,/^}/p'` on that
#   interface file or names either file without a line.
# pc-grep-line (negative): one comment line naming `hnsw_iterative_scan_sql` added inside a new padding declaration
#   of src/storage/er_storage.mbt (no declaration that any row cites changes). Expected: the carried rows whose
#   cited text quotes a command that searches for `hnsw_iterative_scan_sql`.
#
# Usage (repository root): python3 -I premise_controls.py <carry.py> <pop rev> <base rev> <target rev> <main out dir>
#                          <work> <out>
import os, re, subprocess, sys

carry, poprev, base, target, main_out, work, out = sys.argv[1:8]
POP = 'docs/write-surface-closure/population.md'
os.makedirs(out, exist_ok=True)
os.makedirs(work, exist_ok=True)


def sh(*cmd):
    return subprocess.run(cmd, capture_output=True, text=True, check=True).stdout


def verdicts(d):
    v = {}
    for l in open(os.path.join(d, 'rows.tsv'), encoding='utf-8').read().split('\n')[1:]:
        if l:
            c = l.split('\t')
            v[c[0]] = c[1]
    return v


def premise_states(d):
    """{premise text prefix as listed in summary.txt: state}"""
    s = open(os.path.join(d, 'summary.txt'), encoding='utf-8').read()
    return dict((m.group(3), m.group(2)) for m in re.finditer(r'^  ([CF][0-9]+)\t(\S+)\tquoted in [^\t]*\t(.*)$', s, re.M))


# ---- population, read independently of carry.py
POPTEXT = sh('git', 'show', f'{poprev}:{POP}')
rows = {}
for l in POPTEXT.split('\n'):
    if re.match(r'^\| [A-Z]{2}-[0-9]+ \|', l):
        c = [x.strip() for x in l.split('|')]
        rows[c[1]] = '|'.join(c[7:-1]).strip()
_sec = POPTEXT[POPTEXT.index('### (viii)'):]
_sec = _sec[:_sec.index('\n### ', 1)]
PARAS = dict(re.findall(r'\*\*(\(viii\)-\d+)(.*?)(?=\n\*\*\(viii\)-\d+|\Z)', _sec, flags=re.S))


def cited_text(rid):
    basis = rows[rid]
    return basis + '\n'.join(PARAS.get(s, '') for s in sorted(set(re.findall(r'\(viii\)-\d+', basis))))


def raw_copy(rev, name):
    d = os.path.join(work, name)
    subprocess.run(['rm', '-rf', d], check=True)
    os.makedirs(d)
    subprocess.run(f'git archive {rev} | tar -x -C "{d}"', shell=True, check=True)
    return d


def run(name, tree, *extra):
    o = os.path.join(out, name)
    subprocess.run(['python3', '-I', carry, '--pop', f'{poprev}:{POP}', '--base', base, '--target-dir', tree,
                    '--work', os.path.join(work, 'carry-work'), '--out', o, *extra], capture_output=True, text=True, check=True)
    return o


def report(name, ref_name, ref, o, expected, check_states=False):
    v, r = verdicts(o), verdicts(ref)
    flips = sorted(k for k in v if r[k] == '沿用' and v[k] == '重裁')
    back = sorted(k for k in v if r[k] == '重裁' and v[k] == '沿用')
    lines = [f'## {name}', f'compared with: {ref_name}',
             f'沿用 {sum(1 for x in v.values() if x == "沿用")} ({ref_name}: {sum(1 for x in r.values() if x == "沿用")})',
             f'沿用 -> 重裁: {len(flips)}: {" ".join(flips) or "-"}', f'重裁 -> 沿用: {len(back)}: {" ".join(back) or "-"}',
             f'expected 沿用 -> 重裁 (from the population text): {len(expected)}: {" ".join(sorted(expected)) or "-"}']
    ok = flips == sorted(expected) and not back
    if check_states:
        ps, rs = premise_states(o), premise_states(ref)
        diff = sorted(k for k in set(ps) | set(rs) if ps.get(k) != rs.get(k))
        lines.append(f'premises whose state differs from {ref_name}: {len(diff)}')
        lines += [f'  {rs.get(k)} -> {ps.get(k)}\t{k}' for k in diff]
        ok = ok and not diff
    for k in flips:
        reasons = [l.split('\t')[2] for l in open(os.path.join(o, 'rows.tsv'), encoding='utf-8') if l.startswith(k + '\t')][0]
        lines.append(f'  {k}\t{reasons}')
    lines.append('RESULT: ' + ('as expected' if ok else 'NOT AS EXPECTED'))
    txt = '\n'.join(lines) + '\n\n'
    print(txt, end='')
    return txt


def whole_file_premises():
    s = open(os.path.join(main_out, 'premises.txt'), encoding='utf-8').read()
    return set(re.findall(r'^## F[0-9]+ \S+\n(?:.*\n){2}text: (\S+)$', s, re.M))


report_txt = []

# ---- pc-positions, on the target
t = raw_copy(target, 'pc-positions')
skip = whole_file_premises()
padded = [0, 0]
for dp, dn, fn in os.walk(os.path.join(t, 'src')):
    rel = os.path.relpath(dp, t)
    if rel == 'src/internal' or rel.startswith('src/internal/'):
        continue
    for f in fn:
        p, rp = os.path.join(dp, f), os.path.join(rel, f)
        if rp in skip:
            continue
        if f.endswith('.mbt') and not f.endswith(('_test.mbt', '_wbtest.mbt')):
            s = open(p, encoding='utf-8').read()
            if '///|' in s:
                i = s.index('///|')
                open(p, 'w', encoding='utf-8').write(
                    s[:i] + '///|\nfn control_position_padding() -> Unit {\n  ()\n}\n\n' + s[i:])
                padded[0] += 1
        elif f == 'pkg.generated.mbti':
            L = open(p, encoding='utf-8').read().split('\n')
            L[1:1] = ['// control: position padding', '// control: position padding']
            open(p, 'w', encoding='utf-8').write('\n'.join(L))
            padded[1] += 1
o = run('pc-positions', t)
report_txt.append(f'# pc-positions: padding declarations in {padded[0]} source files, two comment lines in {padded[1]} '
                  f'interface files; whole-file premises left alone: {" ".join(sorted(skip))}\n')
report_txt.append(report('pc-positions', 'main run', main_out, o, set(), check_states=True))
moved = re.search(r'^command premises whose raw standard output differs.*$', open(os.path.join(o, 'summary.txt'), encoding='utf-8').read(), re.M)
report_txt.append(f'# pc-positions, from its summary.txt: {moved.group(0)}\n\n')
# the same tree without carrying the base positions to the target: the control must then fail (it discriminates)
o2 = run('pc-positions-uncarried', t, '--carry-positions', 'off')
txt = report('pc-positions-uncarried', 'main run', main_out, o2, set(), check_states=True)
txt = txt.replace('RESULT: NOT AS EXPECTED', 'RESULT: fails, as it must without carrying (contrast; the control discriminates)')
txt = txt.replace('RESULT: as expected', 'RESULT: CONTRAST DID NOT FAIL (the positive control would not discriminate)')
report_txt.append('# pc-positions-uncarried: the same tree, run with --carry-positions off\n' + txt)

# ---- base against itself
b = raw_copy(base, 'pc-base-self')
ob = run('base-vs-base', b)
CARRIED_B = {k for k, x in verdicts(ob).items() if x == '沿用'}
report_txt.append(f'# base-vs-base: target = a raw copy of {base}; 沿用 {len(CARRIED_B)}\n\n')

# ---- pc-import-line, on the base
t = raw_copy(base, 'pc-import-line')
for rp in ['src/driver/pkg.generated.mbti', 'src/driver/moon.pkg']:
    p = os.path.join(t, rp)
    s = open(p, encoding='utf-8').read()
    m = re.search(r'^import \{\n', s, re.M)
    assert m, rp
    open(p, 'w', encoding='utf-8').write(s[:m.end()] + '  "moonbitlang/core/json",\n' + s[m.end():])
o = run('pc-import-line', t)
pat = re.compile(r"sed -n '/\^import \{/,/\^\}/p' src/driver/pkg\.generated\.mbti|`src/driver/pkg\.generated\.mbti`|`src/driver/moon\.pkg`")
exp = {k for k in CARRIED_B if pat.search(cited_text(k))}
report_txt.append(report('pc-import-line', 'base-vs-base', ob, o, exp))

# ---- pc-grep-line, on the base
t = raw_copy(base, 'pc-grep-line')
p = os.path.join(t, 'src/storage/er_storage.mbt')
s = open(p, encoding='utf-8').read()
i = s.index('///|')
open(p, 'w', encoding='utf-8').write(
    s[:i] + '///|\nfn control_grep_padding() -> Unit {\n  // control: hnsw_iterative_scan_sql\n  ()\n}\n\n' + s[i:])
o = run('pc-grep-line', t)
pat = re.compile(r"grep [^`]*hnsw_iterative_scan_sql")
exp = {k for k in CARRIED_B if pat.search(cited_text(k))}
report_txt.append(report('pc-grep-line', 'base-vs-base', ob, o, exp))

open(os.path.join(out, 'premise-controls.txt'), 'w', encoding='utf-8').write(''.join(report_txt))
