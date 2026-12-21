# Copy of evidence/cycle-40/lane-b/p1/p1x.py (cycle 44 lane B, M-04 step (2a) third batch) with one change, P-22
# supplementary conclusion 5 (e): the base group's entries are the implementations of ComputationHandle written either as
# `impl @runtime.ComputationHandle for` (outside the runtime package) or `impl ComputationHandle for` (inside it, e.g.
# PinnedHandle in src/runtime/protocol.mbt); p1x.py matched the first form only. On a table without dispatch edges no
# in-package implementation is a node, so the output is byte-identical to p1x.py's (p1t/run.sh checks this).
#
# Copy of evidence/cycle-22/p1.py (cycle 40 lane B, M-04 step (2a) first batch) with two options added; with
# neither option the output is byte-identical to p1.py's (p1/run.sh checks this). Descent, stop rule and report
# rule are unchanged.
#   --exclude <tsv> : the D-19 exclusion table, a fixed input. One row per declaration:
#                     <declaration name as P1 prints it> TAB <where the fact table gives the reason>.
#                     Lines starting with '#' and empty lines are ignored. A listed name must be the name of exactly
#                     one declaration that the union reports, otherwise the command prints why and exits 3 (no
#                     exclusion by name pattern or by file). Excluded declarations are still descended through;
#                     they leave the REPORT lines and are printed as EXCLUDED lines with the reason's location.
#   --focus <file>  : one declaration name per line; after the union, prints for each the status it has in each
#                     group and in the union (REPORT, GUARDED, EXCLUDED, reached-not-a-sink, not-reached).
# Options go before the positional arguments.
#
# Original header of p1.py:
# One-off run of design D-19 P1 on the current commit (M-02 step 8). Not a gate and not maintained.
# It extends evidence/cycle-21/review-c20/p1_backtest.py with the entry groups D-19 P1 names; the
# descent, the stop rule and the report rule are the same.
#
# usage (repo root): python3 -I p1.py <derive-dir> <groups> <check-name>...
#   <groups>: comma-separated subset of base,async,migration,fence,app  (or "all")
#   base      : every `impl @runtime.ComputationHandle for ...` declaration and the scheduler's
#               `apply_computation_output` (F-18; with base alone the output is the c20 backtest format)
#   async     : the async engine applying a result: AsyncComputationEngine::handle_async_return (SC-006 inside)
#   migration : migration giving a context its owner: run_batched_short_tx_phase2 (SC-007, SC-008 inside),
#               run_migration_recomputations_in_tx (SC-009 inside)
#   fence     : the external process engine advancing the fence: the RuntimeHook implementation
#               after_propagation_before_finalize of ExternalProcessEngine (calls advance_external_process_fence)
#   app       : application handles (review c20 follow-up): every public ComputationContext method listed in
#               src/runtime/pkg.generated.mbti, resolved to its declaration line in src/runtime/*.mbt
# The call edges are those of all-edges2.tsv (the upward closure from every sink-enclosing declaration), so a
# declaration that reaches a write sink along static call edges is a node of it; an entry that is not a node
# reaches no write sink along call edges and is listed as such. There are no trait-dispatch edges from a caller
# to an implementation (only implementation seeds), so an entry reaches its static callees only.
import sys, re, collections, subprocess
argv = sys.argv[1:]; excl_path = focus_path = None
while argv and argv[0].startswith('--'):
    opt = argv.pop(0)
    if opt == '--exclude': excl_path = argv.pop(0)
    elif opt == '--focus': focus_path = argv.pop(0)
    else: sys.exit('unknown option ' + opt)
excl = {}
if excl_path:
    for l in open(excl_path, encoding='utf-8'):
        l = l.rstrip('\n')
        if not l.strip() or l.startswith('#'): continue
        n, why = l.split('\t', 1); excl[n] = why
focus = [l.strip() for l in open(focus_path, encoding='utf-8') if l.strip() and not l.startswith('#')] if focus_path else []
D = argv[0]; groups = argv[1].split(','); checks = argv[2:]
if groups == ['all']:
    groups = ['base', 'async', 'migration', 'fence', 'app']
down = collections.defaultdict(set); names = {}
for line in open(D + '/all-edges2.tsv', encoding='utf-8'):
    f = line.rstrip('\n').split('\t')
    if len(f) < 6: continue
    down[f[2]].add(f[0]); names[f[0]] = f[1]; names[f[2]] = f[3]
sinks = {}
for line in open(D + '/sink-encl.tsv', encoding='utf-8'):
    f = line.rstrip('\n').split('\t'); k = f[0] + ':' + f[1]; sinks[k] = f[2]; names.setdefault(k, f[2])
def body(key):
    p, ln = key.rsplit(':', 1); ln = int(ln)
    L = open(p, encoding='utf-8').read().split('\n')
    out = [L[ln - 1]]
    for l in L[ln:]:
        if l.startswith('///|'): break
        out.append(l)
    return '\n'.join(out)
def guarded(key):
    b = body(key); return [c for c in checks if c in b]
def decl_line(path, pattern):
    L = open(path, encoding='utf-8').read().split('\n')
    hits = [i + 1 for i, l in enumerate(L) if re.match(pattern, l)]
    assert len(hits) == 1, (path, pattern, hits)
    return f'{path}:{hits[0]}'
FIXED = {
    'async': [decl_line('src/async_computations/engine.mbt', r'^pub async fn AsyncComputationEngine::handle_async_return\(')],
    'migration': [decl_line('src/migration/keyset_batch.mbt', r'^(async )?fn run_batched_short_tx_phase2\b'),
                  decl_line('src/migration/recompute_executor.mbt', r'^(async )?fn run_migration_recomputations_in_tx\b')],
    'fence': [decl_line('src/async_computations/external_process.mbt',
                        r'^pub impl @runtime\.RuntimeHook for ExternalProcessEngine with (async )?(fn )?after_propagation_before_finalize\b')],
}
def app_entries():
    meths = [re.search(r'ComputationContext::([a-z_0-9]+)\(', l).group(1) for l in open('src/runtime/pkg.generated.mbti', encoding='utf-8')
             if re.match(r'^pub (async )?fn ComputationContext::', l)]
    src = subprocess.run(['git', 'grep', '-nE', r'^pub (async )?fn ComputationContext::', '--', 'src/runtime/*.mbt',
                          ':!*_test.mbt', ':!*_wbtest.mbt'], capture_output=True, text=True, check=True).stdout.split('\n')
    keys = {}
    for l in filter(None, src):
        p, n, rest = l.split(':', 2)
        keys[re.search(r'ComputationContext::([a-z_0-9]+)\(', rest).group(1)] = f'{p}:{n}'
    assert len(meths) == len(keys) and set(meths) == set(keys), (len(meths), len(keys))
    return [keys[m] for m in meths]
def entries_of(g):
    if g == 'base':
        return [k for k, n in names.items() if re.match(r'impl (@runtime\.)?ComputationHandle for ', n) or n == 'apply_computation_output']
    if g == 'app':
        return app_entries()
    return FIXED[g]
def run(entries):
    seen, st, rep, grd = set(), list(entries), [], []
    while st:
        x = st.pop()
        if x in seen: continue
        seen.add(x)
        g = guarded(x)
        if g:
            grd.append((x, g)); continue
        if x in sinks: rep.append(x)
        st.extend(down.get(x, ()))
    return seen, rep, grd
def show(seen, rep, grd, n_entries):
    kept = [k for k in rep if names.get(k, '?') not in excl]
    gone = [k for k in rep if names.get(k, '?') in excl]
    head = f'entries {n_entries} reached {len(seen)} guarded-stops {len(grd)} unguarded write declarations {len(kept)}'
    print(head + (f' excluded {len(gone)}' if excl_path else ''))
    for k, g in sorted(grd): print('GUARDED\t' + k + '\t' + names.get(k, '?') + '\t' + ','.join(g))
    for k in sorted(kept): print('REPORT\t' + k + '\t' + names.get(k, '?'))
    for k in sorted(gone): print('EXCLUDED\t' + k + '\t' + names[k] + '\t' + excl[names[k]])
status = collections.defaultdict(dict)
def note(label, seen, rep, grd):
    for k in seen:
        n = names.get(k, '?')
        st = 'EXCLUDED' if (k in rep and n in excl) else 'REPORT' if k in rep else \
             'GUARDED' if any(k == x for x, _ in grd) else 'reached-not-a-sink'
        status[n][label] = st + '@' + k
print('checks:', ' '.join(checks) if checks else '(none)')
if groups == ['base']:
    e = entries_of('base'); show(*run(e), len(e)); sys.exit(0)
union = []
for g in groups:
    e = entries_of(g)
    print(f'== group {g}')
    for k in e:
        tag = 'node' if (k in names) else 'not-a-node (reaches no write sink along call edges)'
        nm = names.get(k) or re.sub(r'^pub (async )?fn ([A-Za-z_:0-9]+).*', r'\2', open(k.rsplit(':', 1)[0], encoding='utf-8').read().split('\n')[int(k.rsplit(':', 1)[1]) - 1])
        if g != 'base': print(f'ENTRY\t{k}\t{nm}\t{tag}')
    r = run(e); show(*r, len(e)); note(g, *r)
    union += e
print('== union of the groups ' + ','.join(groups))
r = run(union); show(*r, len(set(union))); note('union', *r)
bad = 0
if excl_path:
    print('== exclusion table ' + excl_path + f' ({len(excl)} rows)')
    reported = collections.Counter(names.get(k, '?') for k in r[1])
    for n in excl:
        if reported[n] != 1:
            print(f'EXCLUSION-NOT-APPLIED\t{n}\treported by the union {reported[n]} times (must be exactly 1)'); bad = 1
if focus:
    print('== focus')
    for n in focus:
        cols = [f'{g}={status[n].get(g, "not-reached")}' for g in groups + ['union']]
        print('FOCUS\t' + n + '\t' + '\t'.join(cols))
sys.exit(3 if bad else 0)
