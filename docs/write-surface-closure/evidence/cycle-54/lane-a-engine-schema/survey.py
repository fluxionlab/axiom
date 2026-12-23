"""The types of src/ that keep a schema, something made from one, a controller or an engine, and the functions that bring one together
with a controller. The conclusions are in proposal.md, section 6.

usage (repository root): python3 -B survey.py COMMIT
"""
import re, subprocess, sys
def git(*a): return subprocess.run(['git', *a], capture_output=True, text=True, check=True).stdout
rev = sys.argv[1]
KEEP = r'\b(Schema|CompiledSchemaPlan|EntityToTableMap|ERStorage|DerivedFieldGuard|Scheduler|ComputationRegistry|DeclaredTables|EngineSchema|Controller|OutboxEngine|ScheduledTriggerEngine|ExternalProcessEngine|AsyncComputationEngine)\b'
src = {p: git('show', f'{rev}:{p}') for p in git('ls-tree', '-r', '--name-only', rev, 'src/').split() if p.endswith('.mbt') and not re.search(r'test\.mbt$', p)}
def line(s, i): return s.count('\n', 0, i) + 1
n = 0
print('# types that keep one')
for p, s in src.items():
    for m in re.finditer(r'^((?:pub(?:\(\w+\))? |priv )?)(struct|enum) (\w+)[^\n{]*\{(.*?)^\}', s, re.M | re.S):
        own = [re.sub(r'\s+', ' ', l.strip()) for l in m.group(4).split('\n') if not l.strip().startswith('//') and re.search((r':.*' if m.group(2) == 'struct' else r'\(.*') + KEEP, l)]
        if own: n += 1; print(f"  {p}:{line(s, m.start())} {m.group(1)}{m.group(2)} {m.group(3)} | " + ' ; '.join(own))
print(f'# {n} types')
print('# implementations of the traits a controller takes hooks through')
for p, s in src.items():
    seen = {}
    for m in re.finditer(r'^(?:pub )?impl (?:@runtime\.)?(RuntimeHook|AsyncTaskLifecycleHook|PiiErasureHook|SetupAcceptanceHook|ComputationHandle) for (\w+)', s, re.M): seen[(m.group(1), m.group(2))] = seen.get((m.group(1), m.group(2)), 0) + 1
    for (t, e) in seen: print(f'  {p} {t} for {e}')
print('# functions given a schema (or an engine of the three) together with a controller, and functions that make a registry from a schema')
for p, s in src.items():
    for m in re.finditer(r'^((?:pub(?:\(\w+\))? |priv )?(?:impl .*?with )?(?:async )?fn(?:\[[^\]]*\])? [\w:]+)\((.*?)\)([^{]*)\{', s, re.M | re.S):
        a, r = m.group(2), m.group(3)
        schema = re.search(r'\w+~? : (@core\.)?Schema\b', a); ctl = re.search(r': (@runtime\.)?Controller\b', a)
        engine = re.search(r': (@async_computations\.)?(OutboxEngine|ScheduledTriggerEngine|ExternalProcessEngine|ManagedWorker)\b', a)
        if (ctl and (schema or engine)) or (schema and 'ComputationRegistry' in a + r): print(f'  {p}:{line(s, m.start())} {m.group(1)}')
