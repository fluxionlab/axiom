# Acceptor c44 lane B, one-off: non-test write-sink sites that sit inside an anonymous function (closure) body.
# A closure is `fn(`/`async fn(` not followed by a name, or a `=>` lambda whose body is a `{` block; brace matching
# on the declaration text with string literals and // comments skipped. usage (checkout root): closures.py <tables>
import sys, re, os
sys.path.insert(0, 'docs/write-surface-closure/evidence/cycle-6/derive'); import wsc_pop
T = sys.argv[1]
sites = []
for f in ['sites-s12.tsv', 'sites-s3.tsv', 'sites-s4.tsv', 'sites-s5.tsv']:
    for l in open(T + '/' + f, encoding='utf-8'):
        a = l.rstrip('\n').split('\t')
        if a[1] == 'S4:query-read': continue
        p, ln = a[0].rsplit(':', 1); sites.append((p, int(ln), a[1]))
def closure_spans(text):
    # returns list of (start_offset, end_offset) of closure bodies
    spans, stack, i, n = [], [], 0, len(text)
    pending = False
    while i < n:
        c = text[i]
        if text.startswith('//', i):
            j = text.find('\n', i); i = n if j < 0 else j; continue
        if c == '"':
            j = i + 1
            while j < n and text[j] != '"':
                j += 2 if text[j] == '\\' else 1
            i = j + 1; continue
        if c == "'" and i + 2 < n and (text[i+2] == "'" or (text[i+1] == '\\' and i + 3 < n and text[i+3] == "'")):
            i += 3 if text[i+2] == "'" else 4; continue
        m = re.match(r'(async\s+)?fn\s*\(', text[i:i+20])
        if m and (i == 0 or not (text[i-1].isalnum() or text[i-1] == '_')):
            pending = True
        if text.startswith('=>', i):
            k = i + 2
            while k < n and text[k] in ' \t\n': k += 1
            pass  # arrow lambdas: checked separately
        if c == '{':
            stack.append((i, bool(pending))); pending = False
        elif c == '}':
            if stack:
                s, isc = stack.pop()
                if isc: spans.append((s, i))
        i += 1
    return spans
by_file = {}
for p, ln, lab in sites: by_file.setdefault(p, []).append((ln, lab))
for p in sorted(by_file):
    if p.endswith('_test.mbt') or p.endswith('_wbtest.mbt'): continue
    L = open(p, encoding='utf-8').read()
    offs = [0]
    for line in L.split('\n'): offs.append(offs[-1] + len(line) + 1)
    ds = wsc_pop.decls(p)
    for ln, lab in sorted(by_file[p]):
        d = None; nxt = None
        for k, dd in enumerate(ds):
            if dd[0] <= ln: d = dd; nxt = ds[k + 1][0] if k + 1 < len(ds) else None
        a = offs[d[0] - 1]; b = offs[nxt - 1] if nxt else len(L)
        sp = closure_spans(L[a:b]); pos = offs[ln - 1] - a
        inside = [s for s in sp if s[0] <= pos <= s[1]]
        if inside:
            s = min(inside, key=lambda x: x[1] - x[0])
            open_line = L[:a + s[0]].count('\n') + 1
            print(f'{p}:{ln}\t{lab}\t{p}:{d[0]}\t{d[1]}\tclosure-opens-at {p}:{open_line}\t{L.split(chr(10))[open_line-1].strip()[:90]}')
