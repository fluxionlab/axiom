"""Takes one copy of a target at a time out of a clone of the fix and runs the tests of it.

usage: python3 -B variants.py <clone of the fix> [native|js ...]     (for js, NODE_PATH names the node_modules of the original)
A test that failed because it could not connect does not count: the variant is printed as RUN AGAIN.
"""
import re, subprocess, sys
CLONE, TARGETS = sys.argv[1], sys.argv[2:] or ['native', 'js']
TESTS = ['src/async_target_handed_out_test.mbt', 'src/async_computations/async_declared_target_test.mbt']
H, G = 'src/async_computations/handle.mbt', 'src/async_computations/engine.mbt'
NEW = (H, '{ def: { ..def, target: def.target.owned_copy(), }, }', '{ def, }')
OUT = (H, '  self.def.target.owned_copy()\n', '  self.def.target\n')
REG = (G, 'let def = { ..def, target: def.target.owned_copy(), }', 'let def = def')
V = [
    ('nothing is copied when a handle is made', [NEW]),
    ('nothing is copied when a handle is asked', [OUT]),
    ('neither (the code before the fix)', [NEW, OUT]),
    ('the engine keeps the array of the definition it is given', [REG]),
]

OC=('src/runtime/protocol.mbt','ComputationTarget::Properties(record~, properties=properties.copy())','ComputationTarget::Properties(record~, properties~)')
AT=(G,'AsyncComputationHandle::new({ ..entry.def, id, })','AsyncComputationHandle::{ def: { ..entry.def, id, }, }')
V=[('own: a copy of a target is the target itself',[OC]),
 ('own: attach hands the entry over without a copy, and a handle gives out its array',[AT,OUT]),
 ('own: attach hands the entry over without a copy',[AT])]
missed = 0
def failures(out):
    parts = re.split(r'(?m)^(?=\[fluxionlab/axiom\] test )', out)
    named = [(m.group(1), p) for p in parts if (m := re.search(r'\("([^"]*)"\) failed', p))]
    return [n for n, p in named if 'ConnectionFailed' not in p], [n for n, p in named if 'ConnectionFailed' in p]
for name, edits in [('the fix', [])] + V:
    kept = {f: open(f'{CLONE}/{f}').read() for f in {e[0] for e in edits}}
    for f, old, new in edits:
        s = open(f'{CLONE}/{f}').read()
        assert s.count(old) == 1, (name, s.count(old))
        open(f'{CLONE}/{f}', 'w').write(s.replace(old, new))
    try:
        for t in TARGETS:
            failed, lost, totals = [], [], []
            for tests in TESTS:
                r = subprocess.run(['lockf','-k','/private/tmp/claude-501/s/189661908435/scratchpad/variants.lock','moon', 'test', '--target', t, tests], cwd=CLONE, capture_output=True, text=True)
                total = re.search(r'Total tests: .*', r.stdout + r.stderr)
                totals.append(total.group(0) if total else 'DOES NOT COMPILE')
                a, b = failures(r.stdout + r.stderr)
                failed += a; lost += b
            bad = 'DOES NOT COMPILE' in totals or bool(failed) == (name == 'the fix') or bool(lost and not failed)
            missed += bad
            print(f"{name}\t{t}\t{'RUN AGAIN' if lost and not failed else 'WRONG' if bad else 'caught' if failed else 'green'}\t{' | '.join(totals)}")
            for f in sorted(set(failed)): print('\t' + f)
            sys.stdout.flush()
    finally:
        for f, s in kept.items(): open(f'{CLONE}/{f}', 'w').write(s)
print(f'# {len(V)} variants on {" and ".join(TARGETS)}, not caught or not compiled: {missed}')
