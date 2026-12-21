# Acceptor's own controls for carry.py condition (5), cycle 29. Targets are raw copies of d8989bb with edits;
# reference is the main run on d8989bb. Expected flips are computed from the population text only.
import os, re, subprocess, sys
carry, repo, main_out, work, out = sys.argv[1:6]
POP = 'docs/write-surface-closure/population.md'
os.makedirs(out, exist_ok=True); os.makedirs(work, exist_ok=True)
def sh(cmd, cwd=None): return subprocess.run(cmd, cwd=cwd, shell=True, capture_output=True, text=True, check=True).stdout
POPTEXT = sh(f'git -C {repo} show d8989bb:{POP}')
rows = {}
for l in POPTEXT.split('\n'):
    if re.match(r'^\| [A-Z]{2}-[0-9]+ \|', l):
        c = [x.strip() for x in l.split('|')]; rows[c[1]] = '|'.join(c[7:-1])
sec = POPTEXT[POPTEXT.index('### (viii)'):]; sec = sec[:sec.index('\n### ', 1)]
paras = {}
for m in re.finditer(r'^\*\*(\(viii\)-\d+)', sec, re.M):
    s = m.start(); n = re.search(r'^\*\*\(viii\)-\d+|\Z', sec[m.end():], re.M)
    paras[m.group(1)] = sec[s:m.end() + n.start()]
def cited(rid):
    b = rows[rid]; return b + '\n'.join(paras.get(x, '') for x in sorted(set(re.findall(r'\(viii\)-\d+', b))))
def verdicts(d):
    v = {}
    for l in open(os.path.join(d, 'rows.tsv'), encoding='utf-8').read().split('\n')[1:]:
        if l: c = l.split('\t'); v[c[0]] = (c[1], c[2])
    return v
def states(d):
    s = open(os.path.join(d, 'summary.txt'), encoding='utf-8').read()
    return dict((m.group(1), m.group(2)) for m in re.finditer(r'^  ([CF][0-9]+)\t(\S+)\tquoted in', s, re.M))
MAIN = verdicts(main_out); MS = states(main_out)
CARRIED = {k for k, (v, _) in MAIN.items() if v == '沿用'}
def copy(name):
    d = os.path.join(work, name); sh(f'rm -rf "{d}"; mkdir -p "{d}"; git -C {repo} archive d8989bb | tar -x -C "{d}"'); return d
def insert_before_block(path, k_frac, text):
    s = open(path, encoding='utf-8').read()
    idx = [m.start() for m in re.finditer(r'^///\|', s, re.M)]
    i = idx[int(len(idx) * k_frac)]
    open(path, 'w', encoding='utf-8').write(s[:i] + text + s[i:])
def run(name, tree):
    o = os.path.join(out, name)
    subprocess.run(['python3', '-I', carry, '--pop', f'd8989bb:{POP}', '--base', '0a81e35', '--target-dir', tree,
                    '--work', os.path.join(work, 'cw'), '--out', o], cwd=repo, capture_output=True, text=True, check=True)
    return o
rep = []
def report(name, o, expected):
    v, st = verdicts(o), states(o)
    flips = sorted(k for k in v if MAIN[k][0] == '沿用' and v[k][0] == '重裁')
    back = sorted(k for k in v if MAIN[k][0] == '重裁' and v[k][0] == '沿用')
    sd = sorted(k for k in set(st) | set(MS) if st.get(k) != MS.get(k))
    ok = flips == sorted(expected) and not back
    rep.append(f'## {name}\n沿用 {sum(1 for x in v.values() if x[0]=="沿用")} (main 36)\n'
               f'flips 沿用->重裁: {" ".join(flips) or "-"}\nflips 重裁->沿用: {" ".join(back) or "-"}\n'
               f'expected flips (population text): {" ".join(sorted(expected)) or "-"}\n'
               f'premise states differing from main: {" ".join(f"{k}:{MS.get(k)}->{st.get(k)}" for k in sd) or "-"}\n'
               + ''.join(f'  {k}\t{v[k][1]}\n' for k in flips) + f'RESULT: {"as expected" if ok else "NOT AS EXPECTED"}\n\n')
# ac-mid-move (positive): padding declarations in the MIDDLE of files whose lines premises read by line address or grep,
# and two comment lines between items in the middle of three .mbti files (no content read by any premise changes)
t = copy('ac-mid-move')
pad = '///|\nfn acceptor_mid_padding() -> Unit {\n  ()\n}\n\n'
for f, k in [('src/runtime/protocol.mbt', 0.2), ('src/runtime/controller.mbt', 0.5), ('src/storage/er_storage.mbt', 0.5),
             ('src/runtime/retention.mbt', 0.3), ('src/async_computations/engine.mbt', 0.5), ('src/storage/sql_compiler.mbt', 0.5)]:
    insert_before_block(os.path.join(t, f), k, pad)
for f in ['src/runtime/pkg.generated.mbti', 'src/storage/pkg.generated.mbti', 'src/pkg.generated.mbti']:
    p = os.path.join(t, f); L = open(p, encoding='utf-8').read().split('\n')
    mid = len(L) // 2
    while L[mid] != '': mid += 1
    L[mid:mid] = ['', '// acceptor: mid padding']
    open(p, 'w', encoding='utf-8').write('\n'.join(L))
o = run('ac-mid-move', t); report('ac-mid-move (positive: positions move in the middle of files)', o, set())
mm = re.search(r'^command premises whose raw standard output differs.*$', open(os.path.join(o, 'summary.txt'), encoding='utf-8').read(), re.M)
rep.append('# ac-mid-move summary: ' + (mm.group(0) if mm else 'n/a') + '\n\n')
# ac-ctx-new (negative): a comment naming `ComputationContext::new(` in a new padding declaration of a migration file
t = copy('ac-ctx-new')
insert_before_block(os.path.join(t, 'src/migration/keyset_batch.mbt'), 0.5,
                    '///|\nfn acceptor_ctx_padding() -> Unit {\n  // acceptor: ComputationContext::new(\n  ()\n}\n\n')
exp = {k for k in CARRIED if re.search(r'ComputationContext::new\\\(', cited(k))}
o = run('ac-ctx-new', t); report('ac-ctx-new (negative: one more ComputationContext::new( call site in the grep)', o, exp)
# ac-retry-site (negative): a comment naming `.run_in_retryable_framework_transaction(` in computations
t = copy('ac-retry-site')
insert_before_block(os.path.join(t, 'src/computations/scoped_sequence.mbt'), 0.5,
                    '///|\nfn acceptor_retry_padding() -> Unit {\n  // acceptor: x.run_in_retryable_framework_transaction(\n  ()\n}\n\n')
exp = {k for k in CARRIED if re.search(r'run_in_retryable_framework_transaction\\\(', cited(k))}
o = run('ac-retry-site', t); report('ac-retry-site (negative: one more framework-transaction call site)', o, exp)
open(os.path.join(out, 'acceptor-controls.txt'), 'w', encoding='utf-8').write(''.join(rep))
print(''.join(rep))
