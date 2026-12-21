#!/usr/bin/env python3
"""One-off for M-05 step (5) (cycle 40, lane A): design D-07 "the bodies are moved in unchanged".

Usage (repository root): python3 -I move_compare.py <old-rev> <new-rev|WORKTREE> [--mutate]

For each of the seven direct-write methods, takes the block (from its `///|` line to the closing `}`) of
`Controller::<M>` in src/runtime/controller.mbt at <old-rev> and the block of `TestWriter::<M>` in
src/runtime/test_writer.mbt at <new-rev> (or the working tree), prints `diff -u` of the two, and classifies
every changed line. The only allowed changes are the ones needed to obtain the receiver:
  - `pub async fn Controller::<M>(`  ->  `pub async fn TestWriter::<M>(`
  - `  self : Controller,`             ->  `  self : TestWriter,`
  - one added line `  let self = self.controller` as the first body line.
Anything else is reported as OTHER and makes the exit status 1. It also checks that <new-rev> no longer defines
any `Controller::<M>` in src/runtime/*.mbt.
--mutate is a negative control: before comparing, the first body line after `let self = self.controller` of
TestWriter::update_fact is dropped (in memory only).
"""
import difflib, glob, re, subprocess, sys

old, new = sys.argv[1:3]
mutate = '--mutate' in sys.argv[3:]
NAMES = ['create_fact', 'create_facts_batch', 'update_fact', 'delete_fact', 'create_relation', 'update_relation',
         'delete_relation']


def show(rev, path):
    if rev == 'WORKTREE':
        return open(path).read()
    return subprocess.run(['git', 'show', f'{rev}:{path}'], capture_output=True, text=True, check=True).stdout


def block(text, recv, name):
    d = text.index(f'pub async fn {recv}::{name}(\n')
    s = text.rindex('///|\n', 0, d)
    e = text.index('\n}\n', d) + 3
    return text[s:e]


old_text = show(old, 'src/runtime/controller.mbt')
new_text = show(new, 'src/runtime/test_writer.mbt')
allowed = {
    '-': lambda l, n: l == f'pub async fn Controller::{n}(' or l == '  self : Controller,',
    '+': lambda l, n: l in (f'pub async fn TestWriter::{n}(', '  self : TestWriter,', '  let self = self.controller'),
}
other = 0
tally = {'-': 0, '+': 0}
for n in NAMES:
    a = block(old_text, 'Controller', n).split('\n')
    b = block(new_text, 'TestWriter', n).split('\n')
    if mutate and n == 'update_fact':
        i = b.index('  let self = self.controller')
        del b[i + 1]
    print(f'## {n}: Controller::{n} at {old} vs TestWriter::{n} at {new} ({len(a) - 1} / {len(b) - 1} lines)')
    for l in difflib.unified_diff(a, b, lineterm='', n=0):
        print(l)
        if l.startswith(('---', '+++', '@@')):
            continue
        k = l[0]
        if allowed[k](l[1:], n):
            tally[k] += 1
        else:
            other += 1
            print(f'OTHER: {l}')
    print()
left = []
for p in sorted(glob.glob('src/runtime/*.mbt')):
    t = show(new, p) if new != 'WORKTREE' else open(p).read()
    for n in NAMES:
        if re.search(rf'fn Controller::{n}\(', t):
            left.append(f'{p}: Controller::{n}')
print(f'allowed removed lines {tally["-"]}, allowed added lines {tally["+"]}, OTHER {other}')
print(f'Controller definitions of the seven methods left at {new}: {len(left)}', *left, sep='\n')
sys.exit(1 if other or left else 0)
