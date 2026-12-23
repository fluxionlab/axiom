#!/usr/bin/env python3
# The public functions the climb of contract 1 B (7) reported without a population row: what each reaches going down, by the text of src/ as checked out.
# Down: from the body of a declaration to every declaration a call in it can name: `f(` in its package, `@p.f(` in that one, `T::f(` and `.f(` as a
# method of any type of any package outside src/storage and src/driver (the receiver's type is not looked at, so too much is followed, not too little).
# Printed for each: the capability sites reached going down and to whom each hands it; statements sent without the storage (`.execute(`, `.query(`) and
# calls of a blob store; what is called that has no body here (a parameter or a field that is a function, a method of an open trait).
# A write of the storage needs the capability (gates/ungated-storage-symbols.txt: 0 of 44 without), so it would be one of the sites.
# The functions are those of the run of the climb named in FROM, before they had rows. What was read besides is in proposal.md of this directory.
# usage (repository root, src/ that of the target): python3 -B no_write.py > no_write.txt      exit 1: a function that fits none of the groups
import collections, glob, re, subprocess, sys
FROM = ('d568527e', 'docs/write-surface-closure/evidence/cycle-54/lane-a/b7/run.txt')
DECL = re.compile(r'^(?:pub(?:\([a-z]+\))? )?(?:(?:async )?fn(?:\[[^\]]*\])? (?:(\w+)::)?(\w+)|impl(?:\[[^\]]*\])? (?:@\w+\.)?(\w+) for (\w+)(?:\[[^\]]*\])? with (?:async )?fn(?:\[[^\]]*\])? (\w+))\s*(?:\[|\()')
D, by_free, by_method, typed = {}, collections.defaultdict(list), collections.defaultdict(list), collections.defaultdict(list)
for f in sorted(glob.glob('src/**/*.mbt', recursive=True)):
    if re.search(r'_w?b?test\.mbt$', f) or f.startswith(('src/internal/', 'src/write_model_prototype/')):
        continue
    pkg, line = f.rsplit('/', 1)[0], 1
    for block in re.split(r'(?m)^(?=///\|)', open(f, encoding='utf-8').read()):
        ls = block.split('\n')
        for i, l in enumerate(ls):
            m = DECL.match(l)
            if m:
                k = f'{f}:{line + i}'
                ty, n = (m[1], m[2]) if m[2] else (m[4], m[5])
                text = '\n'.join(re.sub(r'"(?:[^"\\]|\\.)*"', '""', re.sub(r'(?<!:)//.*', '', x)) if not x.lstrip().startswith(('#|', '$|')) else '' for x in ls[i:])
                D[k] = dict(raw='\n'.join(ls[i:]), pkg=pkg, ty=ty, n=n, impl=m[3], text=text, line=line + i)
                if ty is None:
                    by_free[(pkg, n)].append(k)
                else:
                    typed[(ty, n)].append(k)
                    by_method[n].append(k)
                break
        line += block.count('\n')
OUT = ('src/storage', 'src/driver')
# a package can call methods of its own types and of the packages it imports; a method of a trait implemented elsewhere is not followed (printed instead)
SEES = {p: {p} | {q for q in {v['pkg'] for v in D.values()} if re.search(r'"[^"]*/' + re.escape(q[4:]) + r'"', open(p + '/moon.pkg', encoding='utf-8').read())} for p in {v['pkg'] for v in D.values()} if p != 'src'}
SEES['src'] = {v['pkg'] for v in D.values()}
CALL = re.compile(r'(?:@(\w+)\.)?(?:(\w+)::)?(?<![\w])([a-z_]\w*)\(')


def callees(k):
    d, t = D[k], D[k]['text']
    body = t[t.index('{') if '{' in t else 0:]
    res = set()
    for m in CALL.finditer(body):
        p, ty, n = m.groups()
        dot = not p and not ty and body[m.start() - 1:m.start()] == '.'
        if ty:
            res |= set(typed[(ty, n)])
        elif p:
            res |= {x for q in {v['pkg'] for v in D.values()} if q.endswith('/' + p) for x in by_free[(q, n)]}
        elif dot:
            res |= {x for x in by_method[n] if D[x]['pkg'] in SEES[d['pkg']]}
        else:
            res |= set(by_free[(d['pkg'], n)])
    return {x for x in res if D[x]['pkg'] not in OUT}


def handed(t, i):
    depth = 0
    for j in range(i - 1, -1, -1):
        if t[j] in ')]}':
            depth += 1
        elif t[j] in '([{':
            if depth == 0:
                n = re.search(r'([\w@]*)$', t[:j])[1]
                return handed(t, j - 4) if n == 'Some' else n
            depth -= 1


def args(t, i):    # the text of the argument list whose last part ends at i is not needed; from the opening bracket before i to its close
    depth = 0
    for j in range(i - 1, -1, -1):
        if t[j] in ')]}':
            depth += 1
        elif t[j] in '([{':
            if depth == 0:
                break
            depth -= 1
    e, depth = j, 0
    for e in range(j, len(t)):
        depth += (t[e] in '([{') - (t[e] in ')]}')
        if depth == 0:
            break
    return j, e


def part(rest):
    """what is asked of the map in the text that follows it: a method, or a field and the method called on that"""
    m = re.match(r'~?\s*\.\s*(\w+)(\(?)', rest)
    if not m:
        return None
    if m[2]:
        return 'method ' + m[1]
    n = re.match(r'\s*\.\s*(\w+)\(', rest[m.end():])
    return 'field ' + m[1] + ('.' + n[1] if n else '')


def use_of_map(k, i):
    """What becomes of the map obtained at offset i of the body of k: a method called on it, a local name, an argument of a call."""
    t = D[k]['text']
    j, e = args(t, i)
    if part(t[e + 1:]):
        return part(t[e + 1:])
    m = re.search(r'let (\w+)\s*=\s*[\w.\s]*$', t[:j])
    if m:
        body = t[e + 1:]
        uses = set()
        for u in re.finditer(r'(?<![\w.])' + m[1] + r'\b(?!\s*:)', body):
            r = part(body[u.end():])
            uses.add(r if r else 'given to ' + (handed(body, u.start()) or '?'))
        return 'local; ' + ', '.join(sorted(uses))
    return 'given to ' + (handed(t, j) or '?')


name = lambda k: (D[k]['ty'] + '::' if D[k]['ty'] else '') + D[k]['n']


def signature(k):
    d = D[k]
    if not d['impl']:
        return ' '.join(re.sub(r'(?m)^pub(\([a-z]+\))? ', '', d['text'][:d['text'].index('{')]).split())
    for f in sorted(glob.glob('src/**/pkg.generated.mbti', recursive=True)):
        m = re.search(r'trait ' + d['impl'] + r' \{(.*?)\n\}', open(f, encoding='utf-8').read(), re.S)
        m = m and re.search(r'(?m)^  ((?:async )?fn ' + d['n'] + r'\(.*)$', m[1])
        if m:
            return m[1].replace(' = _', '')


def reach(at):
    seen, st = {at: None}, [at]
    while st:
        k = st.pop(0)
        for x in sorted(callees(k)):
            if x not in seen:
                seen[x] = k
                st.append(x)
    return seen


OPEN = {}    # method of an open trait or field that is a function -> where: what is called without a body here
for f in sorted(glob.glob('src/**/pkg.generated.mbti', recursive=True)):
    for m in re.finditer(r'pub\(open\) trait (\w+)[^{]*\{(.*?)\n\}', open(f, encoding='utf-8').read(), re.S):
        for n in re.findall(r'fn (\w+)\(', m[2]):
            OPEN[n] = m[1]
SQL = re.compile(r'(\w+)\.(execute|query|put|delete)\(')


def rows():
    src = subprocess.run(['git', 'show', ':'.join(FROM)], capture_output=True, text=True, check=True).stdout
    return [tuple(l.split('\t')[1:3]) for l in src.split('\n') if l.startswith('  not-a-row\t')]


def climbed():
    """(name, declaration) -> the mint sites the climb came to it from"""
    res = collections.defaultdict(set)
    for l in subprocess.run(['git', 'show', FROM[0] + ':' + FROM[1].replace('run.txt', 'trace.tsv')], capture_output=True, text=True, check=True).stdout.split('\n'):
        p = l.split('\t')
        if len(p) > 3 and p[0][0] != '#':
            res[p[3], p[2]].add(p[0])
    return res


def around(site):
    f, l = site.rsplit(':', 1)
    return max((k for k in D if k.startswith(f + ':') and D[k]['line'] <= int(l)), key=lambda k: D[k]['line'])


def main():
    want, every, bad = rows(), {}, 0
    up = climbed()
    miss = [(w[0], s) for w in want for s in sorted(up[w]) if around(s) not in reach(w[1])]
    print(f'== 0 mint sites the climb came from that going down does not reach: {len(miss)} {miss or ""}')
    bad += len(miss)
    print('== 1 per function: signature; capability sites reached going down, by the callee the capability is handed to; statements sent without the storage')
    for sym, at in want:
        seen = reach(at)
        caps, raw = collections.defaultdict(set), []
        for k in seen:
            every[k] = 1
            t = D[k]['text']
            for m in re.finditer(r'@kernel\.Cap::mint\(\)', t):
                caps[handed(t, m.start()) or '?'].add(k)
            raw += [f'{k}|{m[0][:-1]}' for m in SQL.finditer(t)]
        sig = signature(at)
        flag = ''
        if set(caps) - {'table_map', 'lend', 'register_engine_hook', 'authorize_computation_write'} or re.search(r'EntityToTableMap|ERStorage\b.*->.*ERStorage|-> .*(Context|Controller|Storage|Handle)\b', sig.split('->')[-1]):
            flag, bad = '\tNOT IN A GROUP', bad + 1
        print(f'{sym}\t{at}\treached {len(seen)}\t{"; ".join(f"{c} x{len(v)}" for c, v in sorted(caps.items()))}\tstatements {len(raw)}\t{sig}{flag}')
    print(f'functions {len(want)}, not in a group {bad}')
    print('== 2 every place reached that obtains the map of the kernel, and what becomes of it; a private function it is given to is in turn listed under 3')
    given = set()
    for k in sorted(every):
        for m in re.finditer(r'@kernel\.Cap::mint\(\)', D[k]['text']):
            if handed(D[k]['text'], m.start()) == 'table_map':
                u = use_of_map(k, m.start())
                given |= set(re.findall(r'given to (\w+)', u))
                print(f'{k}\t{name(k)}\t{u}')
    print('== 3 the functions the map is given to: public or not, their return type, and what they do with their parameter')
    done = set()
    while given - done:
        g = sorted(given - done)[0]
        done.add(g)
        ks = [k for k in every if D[k]['n'] == g and 'EntityToTableMap' in signature(k)]
        if not ks:
            print(f'{g}\tno declaration reached takes the map under this name')
        for k in ks:
            t, sig = D[k]['text'], signature(k)
            p = re.search(r'(\w+)[~?]? : (?:@storage\.)?EntityToTableMap', sig)
            b = t[t.index('{'):]
            uses = set()
            for u in re.finditer(r'(?<![\w.])' + p[1] + r'\b(?!\s*:)', b):
                r = part(b[u.end():])
                uses.add(r if r else 'given to ' + (handed(b, u.start()) or '?'))
            given |= {x[9:] for x in uses if x.startswith('given to ') and x[9:] != '?'}
            print(f'{k}\t{name(k)}\t{"PUBLIC" if t.startswith("pub") else "private"}\t-> {sig.split("->")[-1].strip()}\t{", ".join(sorted(uses))}')
    print('== 4 every place reached that hands the capability to lend, and the body around it')
    for k in sorted(every):
        for m in re.finditer(r'@kernel\.Cap::mint\(\)', D[k]['text']):
            if handed(D[k]['text'], m.start()) == 'lend':
                print(f'{k}\t{name(k)}\t' + ' '.join(D[k]['text'][D[k]['text'].index('{'):].split()))
    print('== 5 statements reached that do not go through the storage')
    for k in sorted(every):
        for m in SQL.finditer(D[k]['text']):
            print(f'{k}\t{name(k)}\t{m[0][:-1]}')
    verbs = collections.Counter()
    for k in sorted(every):
        for m in re.finditer(r'(?:"|#\|\s*)(SELECT|WITH|PRAGMA|INSERT|UPDATE|DELETE|CREATE|DROP|ALTER|TRUNCATE|MERGE|REPLACE|SET|LOCK)\b', D[k]['raw']):
            verbs[D[k]['pkg'], m[1]] += 1
    print('first words of the statements written in what is reached: ' + (', '.join(f'{p} {v} x{n}' for (p, v), n in sorted(verbs.items())) or 'none'))
    print('== 5b what is reached that sets a field of its receiver')
    for k in sorted(every):
        u = sorted(set(re.findall(r'\bself\.(\w+(?:\.\w+)?)\s*=[^=]', D[k]['text'])))
        if u:
            print(f'{k}\t{name(k)}\t{", ".join(u)}')
    print('== 5c a function kept in a value, called: what is given to it')
    for k in sorted(every):
        for m in re.finditer(r'\((\w+\.\w+)\)(\([^()]*\))|(?<![\w.:@])(handler|f|callback|method_|value_fn|next_fn|nf|pf|cf|body)(\([^()]*\))', D[k]['text']):
            print(f'{k}\t{name(k)}\t{m[1] or m[3]}{" ".join((m[2] or m[4]).split())}')
    print('== 6 methods of open traits called in what is reached (their bodies may be the application\'s)')
    who = collections.defaultdict(set)
    for k in every:
        for m in re.finditer(r'\.(\w+)\(', D[k]['text']):
            if m[1] in OPEN and m[1] not in ('query', 'execute'):
                who[OPEN[m[1]] + '::' + m[1]].add(k)
    for w, ks in sorted(who.items()):
        print(f'{w}\t{len(ks)}\t{" ".join(sorted(ks)[:4])}')
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
