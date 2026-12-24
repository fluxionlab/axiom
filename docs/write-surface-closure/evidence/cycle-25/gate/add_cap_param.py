# One-off: add `_cap : @kernel.Cap,` after `self : ERStorage,` in the definition of each method
# named in argv[1] (one `ERStorage::<name>` per line, second whitespace field), under src/storage.
import re, sys, glob
names = [l.split()[1].split('::')[1] for l in open(sys.argv[1]) if l.strip()]
files = [f for f in glob.glob('src/storage/*.mbt') if not f.endswith(('_test.mbt', '_wbtest.mbt'))]
done = {}
for f in files:
    lines = open(f).read().split('\n')
    changed = False
    for i, line in enumerate(lines):
        m = re.match(r'^pub (async )?fn ERStorage::([a-z_0-9]+)\($', line)
        if m and m.group(2) in names:
            assert lines[i + 1] == '  self : ERStorage,', (f, i, lines[i + 1])
            lines[i + 1] = '  self : ERStorage,\n  _cap : @kernel.Cap,'
            done[m.group(2)] = f'{f}:{i + 1}'
            changed = True
    if changed:
        open(f, 'w').write('\n'.join(lines))
missing = [n for n in names if n not in done]
print(len(done), 'definitions patched; missing', missing)
for n in names:
    print(n, done.get(n))
