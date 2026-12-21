# acceptor: for every command premise judged 'same', rerun it on the target premise tree that carry.py built and
# count LINE_GONE (99999999) in its standard output. mask_positions turns that number into '#' like any position, so
# a premise whose output only echoes a carried position (without reading the line) cannot see that the line is gone.
# usage: python3 -I a-line-gone.py <premises.txt> <target premise tree>
import re, subprocess, os, sys
s = open(sys.argv[1], encoding='utf-8').read()
cmds = re.findall(r'^## (C[0-9]+) (\S+)\n(?:.*\n)*?text: (.*)$', s, re.M)
env = dict(os.environ, LC_ALL='C', D='docs/write-surface-closure/evidence/cycle-6/derive')
n_same = 0
for cid, st, txt in cmds:
    if st != 'same': continue
    n_same += 1
    r = subprocess.run(['bash', '-c', txt], cwd=sys.argv[2], stdin=subprocess.DEVNULL, capture_output=True, text=True, env=env, timeout=120)
    hits = [l[:200] for l in r.stdout.split('\n') if '99999999' in l]
    if hits: print(cid, 'same, LINE_GONE in stdout:', len(hits), '|', ' || '.join(hits))
print('same premises rerun:', n_same)
