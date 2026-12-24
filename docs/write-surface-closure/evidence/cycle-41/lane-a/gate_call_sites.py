#!/usr/bin/env python3
"""Insert the kernel capability as the first argument of every call to
Controller::register_computation and ComputationRegistry::register_handle in
test files (*_test.mbt, *_wbtest.mbt) under src/. Prints one line per call."""
import pathlib, re, sys
root = pathlib.Path(sys.argv[1])
pat = re.compile(r'\.register_(computation|handle)\(')
total = 0
for f in sorted(root.glob('src/**/*.mbt')):
    if not (f.name.endswith('_test.mbt') or f.name.endswith('_wbtest.mbt')):
        continue
    text = f.read_text()
    lines = text.split('\n')
    hits = [i + 1 for i, l in enumerate(lines) if pat.search(l)]
    if not hits:
        continue
    new = pat.sub(lambda m: '.register_' + m.group(1) + '(@kernel.Cap::mint(), ', text)
    f.write_text(new)
    for h in hits:
        print(f"{f.relative_to(root)}:{h}")
    total += len(hits)
print(f"total {total}", file=sys.stderr)
