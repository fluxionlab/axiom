#!/usr/bin/env python3
# N-206 (A): population.md between two revisions differs in the rows SC-018 and SC-019 only, and in each only by the words struck out.
# usage (repository root): python3 -B strike_check.py <before> <after | WORKTREE>
import subprocess, sys
P = 'docs/write-surface-closure/population.md'
WORDS = '，所以这类参数只在属主的目标与这个计算自己的内部状态、计时器之内，决定写哪一列、给什么值'
get = lambda r: (open(P, encoding='utf-8').read() if r == 'WORKTREE' else subprocess.run(['git', 'show', f'{r}:{P}'], capture_output=True, text=True, check=True).stdout).split('\n')
a, b = get(sys.argv[1]), get(sys.argv[2])
assert len(a) == len(b), 'the number of lines changed'
diff = [(x, y) for x, y in zip(a, b) if x != y]
ids = [x.split('|')[1].strip() for x, _ in diff]
exact = [x.count(WORDS) == 1 and x.replace(WORDS, '') == y for x, y in diff]
print('rows changed:', *ids, '; each differs by the struck words only:', *exact, '; words left in the file:', sum(WORDS in x for x in b))
sys.exit(not (ids == ['SC-018', 'SC-019'] and all(exact)))
