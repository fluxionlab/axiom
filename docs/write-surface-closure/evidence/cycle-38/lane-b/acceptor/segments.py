# One-off (acceptor, cycle 38 lane B): per-segment exit status of the 01-rerun.sh logs written by chain.sh.
# usage: python3 -I segments.py <rerun.log of 0a81e35> <rerun.log of the step tree> [<label>]
import re, sys
def segs(p):
    return [(s.split('\n', 1)[0], (re.findall(r'^exit=(\d+)', s, re.M) or ['?'])[-1], 'Traceback' in s)
            for s in open(p, encoding='utf-8').read().split('\n$ ')[1:]]
a, b = segs(sys.argv[1]), segs(sys.argv[2])
print(f'# {sys.argv[3] if len(sys.argv) > 3 else ""}: segments {len(a)} / {len(b)} (0a81e35 / step)')
for i, (x, y) in enumerate(zip(a, b), 1):
    print(f'{i}\t0a81e35 exit={x[1]}{" TRACEBACK" if x[2] else ""}\tstep exit={y[1]}{" TRACEBACK" if y[2] else ""}\t{y[0][:110]}')
