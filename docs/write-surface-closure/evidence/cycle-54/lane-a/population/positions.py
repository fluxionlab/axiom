#!/usr/bin/env python3
# Lists every `file:line` written in the basis cell of the rows adjudicated in step (8) (from the marker on), with the line it names on
# the commit the marker names. A bare `:n` continues the last src/ path written before it, population.md's convention.
# Errors: a line past the end of the file, an empty line, a comment-only line.
# usage (repository root): python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/population/positions.py
import re, subprocess, sys
MARK = re.compile(r'裁定：第 (?:5[4-9]|[6-9]\d) 圈，位置取自 ([0-9a-f]{7})')   # step (8) began in cycle 54
files = {}
def lines(rev, path):
    if (rev, path) not in files:
        files[rev, path] = subprocess.run(['git', 'show', f'{rev}:{path}'], capture_output=True, text=True, check=True).stdout.split('\n')
    return files[rev, path]
bad = n = 0
for p in ('docs/write-surface-closure/population.md', 'docs/write-surface-closure/population-additions.md'):
    for line in open(p, encoding='utf-8'):
        m = re.match(r'^\| ((?:TR|HX|SC|OV|AD|SW|SN)-\d+) \|', line)
        mark = list(MARK.finditer(line))
        if not m or not mark:
            continue
        n += 1
        rev = mark[-1].group(1)
        print(f'## {m.group(1)} on {rev}')
        last = None
        for q in re.finditer(r'`((?:src)/[^`:]+)(?::(\d+))?`|`:(\d+)`', line[mark[-1].start():]):
            last = q.group(1) or last
            k = q.group(2) or q.group(3)
            if not k:
                continue
            L = lines(rev, last)
            t = L[int(k) - 1].strip() if int(k) <= len(L) else 'PAST THE END'
            if t in ('', 'PAST THE END') or t.startswith('///'):
                bad += 1
                t = 'ERROR ' + t
            print(f'{last}:{k}\t{t[:140]}')
print(f'rows {n} errors {bad}')
sys.exit(bad > 0)
