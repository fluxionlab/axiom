#!/usr/bin/env python3
# Since the writes of a computation are handed to `ComputationContext::write` as a closure: does each of them ask the rule inside it, before the first call
# that can write, and is there no such call outside it? Read from the text of the checked-out src/runtime/protocol.mbt.
# usage (repository root): python3 -I write_closures.py
import re, sys
CALL = re.compile(r'\w+_in_tx\(|hook\.on_schedule_timer\(')
bad = n = 0
for b in open('src/runtime/protocol.mbt', encoding='utf-8').read().split('///|'):
    m = re.search(r'fn(?:\[\w+\])? ComputationContext::(\w+)\(', b)
    if not m or 'self.write(' not in b:
        continue
    n += 1
    i = b.index('self.write(')
    asks = min(x.start() for x in re.finditer(r'self\.(authorize_write|own_state_key)\(', b)) if re.search(r'self\.(authorize_write|own_state_key)\(', b) else -1
    first = CALL.search(b, i)
    ok = i < asks < first.start() and not CALL.search(b[:i])
    bad += not ok
    print(f'{m[1]}\t{"ok" if ok else "READ IT"}\tfirst call after the rule: {first.group(0)[:-1]}')
print(f'# methods that hand a closure to write: {n}; not as described: {bad}')
sys.exit(bad > 0)
