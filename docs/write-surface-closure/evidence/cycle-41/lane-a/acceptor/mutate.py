# usage: python3 -I mutate.py <file> <old> <new>  (exact, must occur once)
import sys
f, old, new = sys.argv[1], sys.argv[2], sys.argv[3]
s = open(f).read()
n = s.count(old)
if n != 1:
    sys.exit(f'occurrences {n} != 1 for {old!r}')
open(f, 'w').write(s.replace(old, new))
