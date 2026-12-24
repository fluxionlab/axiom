# acceptor: enumerate every backtick span in population.md (all rows + all (viii)-N paragraphs) whose text looks
# like a shell command by a broad rule; print origin, line, span.
import re, sys
pop = open(sys.argv[1], encoding='utf-8').read().split('\n')
def spans(s):
    s = s.replace('\\|', '|')
    return [(m.group(1) or m.group(2)).strip() for m in re.finditer(r'``\s?(.+?)\s?``|`([^`]+)`', s)]
broad = re.compile(r'^([a-z][a-z0-9_.-]*|[A-Z]+=\S+;|\{|\()\s')
sig = re.compile(r"\||\s-[A-Za-z]|/|'|\"|\$|<\(")
cur = None
for i, line in enumerate(pop, 1):
    m = re.match(r'^\*\*\(viii\)-([0-9]+)', line)
    if m: cur = f'(viii)-{m.group(1)}'
    elif line.startswith('#'): cur = None
    rm = re.match(r'^\| ([A-Z]{2}-[0-9]+) \|', line)
    origin = rm.group(1) if rm else cur
    if origin is None: continue
    for sp in spans(line):
        if broad.match(sp) and sig.search(sp):
            print(f'{origin}\t{i}\t{sp}')
