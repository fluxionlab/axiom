#!/usr/bin/env python3
# One-off (cycle 44 lane B): for the trait-dispatch points the cycle-41 acceptor found reached by the D-19 P1 entries
# (evidence/cycle-41/lane-b/acceptor/07-trait-dispatch-reached.txt, section 1, the 8 seeds marked reached or REPORT),
# every implementation the dispatch edges connect to, and, for each implementation whose descent holds a write sink,
# the sink-enclosing declarations below it with the status the P1 union gives them (REPORT, GUARDED, EXCLUDED).
# Descent and stop rule are P1's: a declaration whose body calls one of the checks is a stop and is not descended
# through. Not a gate, not maintained.
# usage (repository root): python3 -I dispatch_reach.py <tables-dir> <p1t-output-with-exclusions> <check-name>...
import collections, sys

D, p1out, checks = sys.argv[1], sys.argv[2], sys.argv[3:]
SEEDS = ['run_batched_short_tx_phase2', 'run_migration_recomputations_in_tx', 'Controller::propagate_mutations_in_tx',
         'Controller::notify_before_commit_in_tx', 'ComputationContext::schedule_timer', 'resolve_target_hosts',
         'apply_computation_output', 'Scheduler::propagate_with_insert_clock']
down = collections.defaultdict(set); names = {}; disp = collections.defaultdict(lambda: collections.defaultdict(set))
for line in open(D + '/all-edges2.tsv', encoding='utf-8'):
    f = line.rstrip('\n').split('\t')
    down[f[2]].add(f[0]); names[f[0]] = f[1]; names[f[2]] = f[3]
    if len(f) > 7 and f[7].startswith('dispatch '):
        disp[f[2]][f[7][len('dispatch '):]].add(f[0])
sinks = set()
for line in open(D + '/sink-encl.tsv', encoding='utf-8'):
    f = line.rstrip('\n').split('\t'); k = f[0] + ':' + f[1]; sinks.add(k); names.setdefault(k, f[2])
status = {}
sec = None
for l in open(p1out, encoding='utf-8'):
    if l.startswith('== union'): sec = 'u'; continue
    if l.startswith('== ') and sec == 'u': break
    if sec == 'u' and l.split('\t')[0] in ('REPORT', 'GUARDED', 'EXCLUDED'):
        f = l.rstrip('\n').split('\t'); status[f[1]] = f[0]
def body(key):
    p, ln = key.rsplit(':', 1); L = open(p, encoding='utf-8').read().split('\n'); out = [L[int(ln) - 1]]
    for l in L[int(ln):]:
        if l.startswith('///|'): break
        out.append(l)
    return '\n'.join(out)
gcache = {}
def guarded(k):
    if k not in gcache: gcache[k] = any(c in body(k) for c in checks)
    return gcache[k]
def below(start):
    seen, st, hit = set(), [start], set()
    while st:
        x = st.pop()
        if x in seen: continue
        seen.add(x)
        if guarded(x): hit.add(x); continue
        if x in sinks: hit.add(x)
        st.extend(down.get(x, ()))
    return hit
bad = 0
for s in SEEDS:
    callers = [k for k, n in names.items() if n == s]
    for c in sorted(callers):
        print(f'## {s} @ {c}')
        if not disp[c]: print('  (no dispatch edges from this declaration)')
        for tm in sorted(disp[c]):
            impls = sorted(disp[c][tm])
            with_sinks = [(i, sorted(below(i))) for i in impls]
            with_sinks = [(i, h) for i, h in with_sinks if h]
            print(f'  {tm}: {len(impls)} implementations, {len(with_sinks)} with a write sink below')
            for i, h in with_sinks:
                print(f'    {names[i]} @ {i}')
                for k in h:
                    st = status.get(k, 'NOT-IN-P1-OUTPUT')
                    if st == 'NOT-IN-P1-OUTPUT': bad += 1
                    print(f'      {st}\t{names[k]} @ {k}')
print('sink declarations below a dispatched implementation without a P1 status:', bad)
sys.exit(1 if bad else 0)
