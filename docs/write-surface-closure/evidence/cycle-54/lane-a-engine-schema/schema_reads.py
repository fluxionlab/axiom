"""Where src/async_computations takes declarations from the schema an engine was built from.

usage (repository root): python3 -B schema_reads.py COMMIT ...
For each commit: every line outside the tests that reads a field of an engine which is a schema or holds one, on any receiver
(`self`, `engine`, `eng`, `self.outbox` ...), with the function it is in. The fields are taken from the struct declarations, and
so are the types that keep a schema. Nothing is judged here; the conclusions are in the proposal.
"""
import re, subprocess, sys
PKG = 'src/async_computations/'
HOLD = re.compile(r':\s*(?:Array\[)?(@core\.Schema|@storage\.EntityToTableMap|@storage\.ERStorage\??|EngineSchema)\b')
def git(*a): return subprocess.run(['git', *a], capture_output=True, text=True, check=True).stdout
for rev in sys.argv[1:]:
    files = [p for p in git('ls-tree', '-r', '--name-only', rev, PKG).split() if p.endswith('.mbt') and not p.endswith('test.mbt')]
    src = {p: git('show', f'{rev}:{p}') for p in files}
    fields, holders = set(), []
    for p, s in src.items():
        for m in re.finditer(r'^(?:pub(?:\(\w+\))? |priv )?struct (\w+)[^\n{]*\{(.*?)^\}', s, re.M | re.S):
            own = [re.sub(r'\s+', ' ', l.strip()) for l in m.group(2).split('\n') if HOLD.search(l) and not l.strip().startswith('//')]
            if own:
                holders.append(f"{m.group(1)} ({p[len(PKG):]}): " + '; '.join(own))
                if m.group(1).endswith('Engine') or m.group(1) == 'EngineSchema':
                    fields |= {re.sub(r'^(priv |mut )+', '', re.sub(r'^priv ', '', f)).split(' :')[0].strip() for f in own}
    print(f'# {rev}: types of the package that keep a schema, a table map or a storage')
    for h in sorted(holders): print('  ' + h)
    read = re.compile(r'\b[\w.]*\w\.(%s)\b(?!\s*\()' % '|'.join(sorted(fields)))
    print(f'# {rev}: reads of the fields {sorted(fields)}')
    n = {}
    for p, s in src.items():
        where, at = '', 0
        for i, l in enumerate(s.split('\n'), 1):
            m = re.match(r'(?:pub )?(?:impl (?:@\w+\.)?(\w+) for (\w+) with )?(?:async )?fn(?:\[\w+[^\]]*\])? ([\w:]+)', l)
            if m: where = (f'{m.group(2)} as {m.group(1)}: ' if m.group(1) else '') + m.group(3)
            if l.strip().startswith('//'): continue
            for r in re.finditer(read, l):
                recv = r.group(0)[:-len(r.group(1)) - 1]
                if re.search(r'(^|\.)(controller|ctx|ctrl|storage)$', recv): continue
                n.setdefault((p[len(PKG):], where), []).append(f'{i}:{r.group(0)}')
    for (p, w), hits in sorted(n.items()): print(f'  {p}\t{w}\t{len(hits)}\t' + ' '.join(hits))
    print(f'# {rev}: {len(n)} functions, {sum(map(len, n.values()))} reads')
