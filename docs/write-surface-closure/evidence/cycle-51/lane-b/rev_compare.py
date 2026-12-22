#!/usr/bin/env python3
"""One-off for M-05 step (6) third batch, part 1 (cycle 51, lane B): a copy of evidence/cycle-40/lane-a/rev_compare.py with
one addition, step 0 below, for revisions that contain M-04 step (5b). Its own header follows.

0. Before anything else, the event payloads removed by M-04 step (5b) are put back in the test files that step changed
   (`git diff --name-only --diff-filter=M b3fda4d 8e161af`), with the `restore` function of
   evidence/cycle-50/lane-a/restore/restore_payloads.py, unchanged. Reported per file: whether the restored text equals the
   file at b3fda4d. A revision without step (5b) skips step 0. --no-restore skips it too (negative control).

One-off for M-05 step (5) (cycle 40, lane A; copied from evidence/cycle-39/lane-a/rev_compare.py with REF changed to the step's dispatch commit aefaae5, whose src/ and README.mbt.md equal 652d219): contract 3 class B with rules 1-5, and the screening table.

Usage (repository root): python3 -I rev_compare.py <rev> <scratch-dir> [--mutate-class2 | --mutate-class1 | --no-restore]
(the reference commit REF below is the step's dispatch commit aefaae5)

1. Exports <rev> with `git archive` into <scratch-dir>/tree, applies evidence/cycle-38/lane-a/reverse.py (design
   contract 3 class B rules 1-5, in that script's order) to every test file and executable document changed or
   added since the baseline e225a67 (`git diff --name-only e225a67 <rev> -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md'
   ':!docs/**'`), runs `moon fmt` there and compares each file byte for byte with its baseline version.
2. Every differing file must be one that holds class-2 units; each remaining hunk (baseline side, `diff -U0`) must
   lie inside the baseline line range of a class-2 unit listed in test-changes.md (the M-05 step (1a) class-2
   table C2-01..C2-66, the M-04 step (2) unit and the M-01 step 4 units W2-A..W2-C); for README.mbt.md (cycle 40
   change) inside the range of one of its class-2 units C2-01..C2-06 or on a line listed in the "executable
   documents" section (baseline lines 314, 322). Anything else is reported as OUTSIDE.
3. Screening table (design section 6 M-05 (1b), contract 3 "scope of 'established by the reverse-substitution
   command'"): for every class-2 unit of C2-01..C2-66 outside README.mbt.md, the unit's text in the reversed file
   (located by kind, name and occurrence index, ranges as in classify.py) is compared byte for byte with the
   unit's text at the baseline (the baseline range in the table).
4. The same files at REF are reversed the same way; each file, and each screened unit, of <rev> is compared with
   its reversed counterpart at REF. This isolates the step's own change from the earlier steps' (M-01's W2-B is
   the class-2 unit C2-11, so it differs from the baseline for a reason older than this step).
--mutate-class2 / --mutate-class1 are negative controls: before reversing, the first `assert_eq(` inside the
class-2 unit C2-07, or inside the class-1 unit C1-004 of the same file, is turned into `assert_not_eq(`.
"""
import collections, os, re, subprocess, sys

rev, S = sys.argv[1:3]
mode = sys.argv[3] if len(sys.argv) > 3 else ''
PAYLOAD_BASE, PAYLOAD_STEP = 'b3fda4d', '8e161af'  # M-04 step (5b): its parent for the test files, and the step
ROOT = os.getcwd()
REV_PY = os.path.join(ROOT, 'docs/write-surface-closure/evidence/cycle-38/lane-a/reverse.py')
TC = os.path.join(ROOT, 'docs/write-surface-closure/test-changes.md')
BASE = 'e225a67'
REF = 'aefaae5'


def sh(*a, **k):
    return subprocess.run(a, capture_output=True, text=True, **k)


# --- units, copied from evidence/cycle-38/lane-a/classify.py (units_of) -----------------------------------
TOP_RE = re.compile(r'^(?:pub(?:\([a-z]+\))?\s+|priv\s+)?(?:async\s+)?'
                    r'(test|fn|impl|let|const|struct|enum|type|trait|typealias|fnalias|suberror|extern|using|traitalias)\b')


def units_of(text, is_md):
    lines = text.split('\n')
    in_code = not is_md
    bounds = []
    for i, l in enumerate(lines, 1):
        if is_md and l.startswith('```'):
            in_code = not in_code
            bounds.append((i, None, None))
            continue
        if not in_code:
            continue
        if l.startswith('///|'):
            bounds.append((i, None, None)); continue
        m = TOP_RE.match(l)
        if m:
            kw = m.group(1)
            if kw == 'test':
                mm = re.match(r'^(?:async\s+)?test\s+"((?:[^"\\]|\\.)*)"', l)
                name = mm.group(1) if mm else '(anonymous test)'
            elif kw == 'fn':
                mm = re.match(r'^(?:pub(?:\([a-z]+\))?\s+|priv\s+)?(?:async\s+)?fn\s*(?:\[[^\]]*\]\s*)?([\w:]+)', l)
                name = mm.group(1) if mm else '(fn?)'
            else:
                name = l.strip()[:60]
            bounds.append((i, kw, name))
    bounds.append((len(lines) + 1, None, None))
    units = []
    for k in range(len(bounds) - 1):
        ln, kw, name = bounds[k]
        if kw is None:
            continue
        end = bounds[k + 1][0] - 1
        while end > ln and lines[end - 1].strip() == '':
            end -= 1
        start = ln
        j = ln - 1
        while j >= 1 and lines[j - 1].startswith('///') and not lines[j - 1].startswith('///|'):
            j -= 1
        if j >= 1 and lines[j - 1].startswith('///|'):
            start = j
        units.append({'kind': 'test' if kw == 'test' else ('fn' if kw == 'fn' else kw),
                      'name': name, 'start': start, 'end': end})
    seen = collections.Counter()
    for u in units:
        key = (u['kind'], u['name'])
        u['occ'] = seen[key]
        seen[key] += 1
    return units


# --- class-2 ranges from the allowed-change list ---------------------------------------------------------
tc = open(TC).read()
ROW = re.compile(r'^\| (C[12]-\d+) \| `([^`]+)` \| `((?:[^`]|``)+)` \| (\d+)–(\d+) \|', re.M)
c2 = []     # (id, path, name, bstart, bend)
c1 = {}
for m in ROW.finditer(tc):
    rid, path, name, a, b = m.group(1), m.group(2), m.group(3), int(m.group(4)), int(m.group(5))
    (c2.append((rid, path, name, a, b)) if rid.startswith('C2') else c1.__setitem__(rid, (path, name, a, b)))
# M-04 step (2) unit (same unit as C2-65) and the M-01 step 4 units W2-A..W2-C (test-changes.md, class-2 section;
# their baseline ranges start at the `fn` line, one line after the separator).
EXTRA = [('M-04(2)', 'src/v2_patch_and_rsm_contracts_test.mbt', 'run_computation_context_encapsulation_negative_suite', 1246, 1564),
         ('W2-A', 'src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt', 'run_atomic_baseline_suite', 647, 1077),
         ('W2-B', 'src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt', 'run_bt_with_savepoint_suite', 1080, 1420),
         ('W2-C', 'src/pg_retention_and_atomic_test.mbt', 'run_real_dict_interop_on_driver', 717, 806)]
README_LINES = {314, 322}  # test-changes.md "executable documents", M-03 step (2)
ranges = collections.defaultdict(list)
for rid, path, name, a, b in c2 + EXTRA:
    ranges[path].append((a, b, rid))
print(f'# rev {sh("git", "rev-parse", "--short", rev).stdout.strip()}; baseline {BASE}')
print(f'class-2 rows read from test-changes.md: {len(c2)} (C2), class-1 rows: {len(c1)}; extra class-2 units: {len(EXTRA)}')

# --- export, optional mutation, reverse, fmt --------------------------------------------------------------
T = os.path.join(S, 'tree')
sh('rm', '-rf', T); os.makedirs(T)
subprocess.run(f'git archive {rev} | tar -x -C {T}', shell=True, check=True)
L = sh('git', 'diff', '--name-only', BASE, rev, '--', '*_test.mbt', '*_wbtest.mbt', '*.mbt.md', ':!docs/**').stdout.split()
print(f'files changed or added since {BASE}: {len(L)}')


def mutate(rid, table):
    path, name = table[rid][0], table[rid][1]
    p = os.path.join(T, path); s = open(p).read()
    u = [x for x in units_of(s, path.endswith('.mbt.md')) if x['name'] == name][0]
    lines = s.split('\n')
    for i in range(u['start'] - 1, u['end']):
        if 'assert_eq(' in lines[i]:
            lines[i] = lines[i].replace('assert_eq(', 'assert_not_eq(', 1)
            open(p, 'w').write('\n'.join(lines))
            print(f'MUTATION {rid} {path}:{i + 1} assert_eq( -> assert_not_eq(')
            return
    sys.exit(f'no assert_eq( in {rid}')


if mode == '--mutate-class2':
    mutate('C2-07', {r[0]: (r[1], r[2]) for r in c2})
elif mode == '--mutate-class1':
    mutate('C1-004', {k: v[:2] for k, v in c1.items()})
# step 0: put the event payloads of M-04 step (5b) back
if mode != '--no-restore' and sh('git', 'merge-base', '--is-ancestor', PAYLOAD_STEP, rev).returncode == 0:
    src = open(os.path.join(ROOT, 'docs/write-surface-closure/evidence/cycle-50/lane-a/restore/restore_payloads.py')).read()
    head, sep, _ = src.partition('\nif sys.argv[1] == "--control":')
    assert sep, 'restore_payloads.py: entry point not found'
    ns = {}
    exec(compile(head, 'restore_payloads.py', 'exec'), ns)
    PF = sh('git', 'diff', '--name-only', '--diff-filter=M', PAYLOAD_BASE, PAYLOAD_STEP, '--', '*_test.mbt', '*_wbtest.mbt', '*.mbt.md').stdout.split()
    eq = 0
    for f in PF:
        p = os.path.join(T, f)
        t, touched = ns['restore'](open(p).read())
        open(p, 'w').write(t)
        ok = t == sh('git', 'show', f'{PAYLOAD_BASE}:{f}').stdout
        eq += ok
        print(f'payloads restored {f}: {len(touched)} place(s); equal to {PAYLOAD_BASE}: {"yes" if ok else "NO"}')
    print(f'payload files restored: {len(PF)}; equal to {PAYLOAD_BASE}: {eq}')
r = sh('python3', '-I', REV_PY, *L, cwd=T)
print(f'reverse.py exit={r.returncode}')
r = sh('moon', 'fmt', cwd=T)
print(f'moon fmt exit={r.returncode}')
RT = os.path.join(S, 'ref')
sh('rm', '-rf', RT); os.makedirs(RT)
subprocess.run(f'git archive {REF} | tar -x -C {RT}', shell=True, check=True)
LR = [f for f in L if os.path.exists(os.path.join(RT, f))]
print(f'reference {REF}: files present {len(LR)} of {len(L)}; reverse.py exit={sh("python3", "-I", REV_PY, *LR, cwd=RT).returncode}; moon fmt exit={sh("moon", "fmt", cwd=RT).returncode}')


def base_text(path):
    p = sh('git', 'show', f'{BASE}:{path}')
    return p.stdout if p.returncode == 0 else None


same = differ = new = outside = 0
for f in L:
    b = base_text(f)
    if b is None:
        print(f'NEW {f}'); new += 1; continue
    t = open(os.path.join(T, f)).read()
    if t == b:
        same += 1; continue
    differ += 1
    d = subprocess.run(['diff', '-U0', '-', os.path.join(T, f)], input=b, capture_output=True, text=True).stdout
    hunks = re.findall(r'^@@ -(\d+)(?:,(\d+))? ', d, re.M)
    bad = []
    for a, n in hunks:
        a = int(a); n = 1 if n == '' else int(n)
        lo, hi = (a, a + n - 1) if n > 0 else (a, a)
        if f == 'README.mbt.md':
            # cycle 40 change: the README units C2-01..C2-06 are this step's class-2 units, so a README hunk may lie
            # inside one of their baseline ranges (test-changes.md class-2 table) or on the registered lines 314, 322
            hit = [rid for (x, y, rid) in ranges.get(f, []) if x <= lo and hi <= y]
            ok = all(x in README_LINES for x in range(lo, hi + 1)) or bool(hit)
            where = ('executable-document lines; ' if all(x in README_LINES for x in range(lo, hi + 1)) else '') + ','.join(hit)
        else:
            hit = [rid for (x, y, rid) in ranges.get(f, []) if x <= lo and hi <= y]
            ok = bool(hit); where = ','.join(hit)
        if not ok:
            bad.append(f'{lo}-{hi}')
        print(f'  hunk {f} baseline {lo}-{hi} (n={n}): ' + (f'inside {where}' if ok else 'OUTSIDE every listed class-2 range'))
    outside += len(bad)
    print(f'DIFFERS {f}: {len(hunks)} hunk(s), outside listed ranges: {len(bad)}')
print(f'identical: {same}; differ: {differ}; new: {new}; hunks outside listed class-2 ranges: {outside}')

# the files changed by this step (REF..rev), split by the comparison with the baseline
LS = set(sh('git', 'diff', '--name-only', REF, rev, '--', '*_test.mbt', '*_wbtest.mbt', '*.mbt.md', ':!docs/**').stdout.split())
sp = collections.Counter()
for f in sorted(LS):
    b = base_text(f)
    k = 'new' if b is None else ('identical' if open(os.path.join(T, f)).read() == b else 'differ')
    sp[k] += 1
    if k != 'identical':
        print(f'  changed by {REF}..{rev} and not identical to the baseline: {k} {f}')
print(f"files changed by {REF}..{rev}: {len(LS)}; identical to the baseline {sp['identical']}, differ {sp['differ']}, new {sp['new']}")

# files with no class-2 unit that differ (must be 0)
c2files = set(ranges) | {'README.mbt.md'}
print('differing files without any class-2 unit: ' + str(sum(1 for f in L if base_text(f) is not None and f not in c2files and open(os.path.join(T, f)).read() != base_text(f))))

# --- reversed <rev> vs reversed REF -----------------------------------------------------------------------
rd = [f for f in L if not os.path.exists(os.path.join(RT, f)) or open(os.path.join(T, f)).read() != open(os.path.join(RT, f)).read()]
for f in rd:
    print(f'DIFFERS-FROM-REVERSED-{REF} {f}')
print(f'files whose reversed text differs from the reversed text at {REF}: {len(rd)} of {len(L)}')

# --- screening table --------------------------------------------------------------------------------------
print('## screening table: class-2 units outside README.mbt.md, unit text after reverse vs baseline')
print(f'| # | file | unit | baseline lines | reversed lines | byte-identical to the baseline | identical to the reversed unit at {REF} |')
print('|---|---|---|---|---|---|---|')
cnt = collections.Counter()
for rid, path, name, a, b in c2:
    if path == 'README.mbt.md':
        continue
    bt = base_text(path)
    bus = [u for u in units_of(bt, False) if u['name'] == name]
    bu = [u for u in bus if u['start'] == a and u['end'] == b]
    if len(bu) != 1:
        print(f'| {rid} | `{path}` | `{name}` | {a}–{b} | ? | UNKNOWN (baseline range not a unit) |'); cnt['unknown'] += 1; continue
    bu = bu[0]
    rt = open(os.path.join(T, path)).read()
    ru = [u for u in units_of(rt, False) if (u['kind'], u['name'], u['occ']) == (bu['kind'], bu['name'], bu['occ'])]
    if len(ru) != 1:
        print(f'| {rid} | `{path}` | `{name}` | {a}–{b} | ? | UNKNOWN (unit not found after reverse) |'); cnt['unknown'] += 1; continue
    ru = ru[0]
    bl = bt.split('\n')[a - 1:b]
    rl = rt.split('\n')[ru['start'] - 1:ru['end']]
    ok = bl == rl
    cnt['yes' if ok else 'no'] += 1
    ft = open(os.path.join(RT, path)).read()
    fu = [u for u in units_of(ft, False) if (u['kind'], u['name'], u['occ']) == (bu['kind'], bu['name'], bu['occ'])]
    same_ref = len(fu) == 1 and ft.split('\n')[fu[0]['start'] - 1:fu[0]['end']] == rl
    cnt['ref-yes' if same_ref else 'ref-no'] += 1
    print(f"| {rid} | `{path}` | `{name}` | {a}–{b} | {ru['start']}–{ru['end']} | {'yes' if ok else 'NO'} | {'yes' if same_ref else 'NO'} |")
print(f"screened: {cnt['yes'] + cnt['no'] + cnt['unknown']}; byte-identical to the baseline: {cnt['yes']}; differ: {cnt['no']}; unknown: {cnt['unknown']}; identical to the reversed unit at {REF}: {cnt['ref-yes']}, not: {cnt['ref-no']}")
