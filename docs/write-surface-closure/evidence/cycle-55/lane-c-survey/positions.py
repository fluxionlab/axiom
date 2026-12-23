#!/usr/bin/env python3
"""Every place where a pkg.generated.mbti lets code outside the module get a value that is, or contains, a mutable container.

usage: positions.py <src-dir> [out.tsv]

A type is mutable when it is Map, Array, Ref, FixedArray, ArrayView or Json (Json.Object holds a Map, Json.Array an Array), or a public
struct with a `mut` field, or when a public field, enum payload or alias of it is mutable, level by level.
Places: R result of a function or method; F public field; E payload of a public enum or error; C argument of a callback type that a
function takes, a field holds or an alias names; T argument the kernel passes to a method of an open trait; U result of a trait method.
A function that takes @kernel.Cap or @test_support.TestCap is left out (outside code cannot make either). A type whose fields are private counts
by its public fields only; what its methods hand out is listed by the methods."""
import re, sys, collections, os
src = sys.argv[1]
PK = ['async_computations', 'computations', 'core', 'driver', 'migration', 'runtime', 'storage', '']
ROOT = {'Map', 'Array', 'Ref', 'FixedArray', 'ArrayView', 'json.Json', 'json.JsonValue'}
TOK = re.compile(r'->|[A-Za-z_@][A-Za-z0-9_@./]*|[~?:=()\[\],&+]|\S')

class P:
    def __init__(s, text, pkg, own): s.t = TOK.findall(text); s.i = 0; s.pkg = pkg; s.own = own
    def pk(s, k=0): return s.t[s.i + k] if s.i + k < len(s.t) else ''
    def eat(s, x):
        assert s.pk() == x, (x, s.t, s.i); s.i += 1
    def name(s, n):
        if n == 'Self' and s.own: return s.own
        if n.startswith('@'): return n[1:]
        prim = {'Map', 'Array', 'Ref', 'FixedArray', 'ArrayView', 'String', 'Int', 'Int32', 'Int64', 'Double', 'Bool', 'Unit', 'Bytes', 'Error', 'UInt', 'UInt64', 'Float', 'Char', 'Byte', 'T', 'R', 'BytesView', 'StringView', 'Iter', 'Iter2', 'Set'}
        return n if n in prim else s.pkg + '.' + n
    def ty(s):
        if s.pk() == 'async': s.i += 1
        if s.pk() == '(':
            s.i += 1; xs = []
            while s.pk() != ')':
                if s.pk(1) in ('~', '?') and s.pk(2) == ':': s.i += 3
                xs.append(s.ty())
                if s.pk() == ',': s.i += 1
            s.eat(')')
            if s.pk() == '->':
                s.i += 1; r = s.ty()
                if s.pk() == 'raise':
                    s.i += 1
                    if s.pk() and s.pk() not in (')', ',', ']', '?'): s.ty()
                elif s.pk() == 'noraise': s.i += 1
                t = ('fn', xs, r)
            else: t = xs[0] if len(xs) == 1 else ('tup', xs)
        elif s.pk() == '&': s.i += 1; n = s.name(s.pk()); s.i += 1; t = ('dyn', n)
        else:
            n = s.name(s.pk()); s.i += 1; a = []
            if s.pk() == '[':
                s.i += 1
                while s.pk() != ']':
                    a.append(s.ty())
                    if s.pk() == ',': s.i += 1
                s.eat(']')
            t = ('n', n, a)
        while s.pk() == '?': s.i += 1; t = ('n', 'Option', [t])
        return t
    def params(s):
        s.eat('('); out = []
        while s.pk() != ')':
            nm = ''
            if s.pk(1) in ('~', '?') and s.pk(2) == ':': nm = s.pk(); s.i += 3
            out.append((nm, s.ty()))
            if s.pk() == ',': s.i += 1
        s.eat(')'); return out

types = {}   # name -> (kind, vis, [(member, type, mut)])
alias = {}
funcs = []   # pkg, file line, owner, name, params, ret, capped
traits = {}  # name -> [(line, method, params, ret)]
for pkg in PK:
    path = os.path.join(src, pkg, 'pkg.generated.mbti'); L = open(path).read().split('\n'); pn = pkg or 'axiom'; i = 0
    while i < len(L):
        l = L[i]; n = i + 1
        m = re.match(r'pub (?:async )?fn(?:\[[^\]]*\])? ([A-Za-z0-9_:]+)(\(.*)$', l)
        if m:
            nm = m.group(1); own = None
            if '::' in nm: own = pn + '.' + nm.split('::')[0]
            p = P(m.group(2), pn, own); ps = p.params(); p.eat('->'); r = p.ty()
            capped = bool(re.search(r'@(kernel|test_support)\.(Test)?Cap\b', l)); funcs.append((pkg, n, own, nm, ps, r, capped)); i += 1; continue
        m = re.match(r'(pub(?:\(\w+\))?) (struct|enum|suberror|\(open\) trait|trait) (\w+)(?:\[\w+\])? *(\{|\()?', l) or re.match(r'(pub\(open\)) (trait) (\w+) *(\{)', l)
        if m:
            vis, kind, nm, br = m.groups(); q = pn + '.' + nm; mem = []
            if br == '{' and '}' not in l:
                i += 1
                while L[i] != '}':
                    b = L[i].strip(); k = i + 1
                    if kind == 'trait':
                        mm = re.match(r'(?:async )?fn (\w+)(\(.*?)(?: = _)?$', b); p = P(mm.group(2), pn, None); ps = p.params(); p.eat('->')
                        traits.setdefault(q, []).append((k, mm.group(1), ps, p.ty()))
                    elif kind == 'struct':
                        if b and not b.startswith('//'):
                            mm = re.match(r'(mut )?(\w+) : (.*)$', b); mem.append((k, mm.group(2), P(mm.group(3), pn, None).ty(), bool(mm.group(1))))
                    elif '(' in b:
                        mm = re.match(r'(\w+)(\(.*\))', b)
                        for a, t in P(mm.group(2), pn, None).params(): mem.append((k, mm.group(1) + ('.' + a if a else ''), t, False))
                    i += 1
            elif br == '(' and kind != 'trait':
                mem = [(n, '0', P(l[l.index('('):], pn, None).params()[0][1], False)]
            if kind != 'trait': types[q] = (kind, vis, mem)
            i += 1; continue
        m = re.match(r'pub type (\w+)(?:\[\w+\])? = (.*)$', l)
        if m: alias[pn + '.' + m.group(1)] = (n, P(m.group(2), pn, None).ty())
        elif re.match(r'(pub )?type ', l): types[pn + '.' + l.split()[-1]] = ('opaque', '', [])
        elif re.match(r'pub (let|const)', l): alias_let = None
        elif l and not re.match(r'(pub using|pub impl|import|package|//|\}|  |#)', l): print('unparsed', path, n, l, file=sys.stderr)
        i += 1

mut = {}
def why(t, memo_only=True):
    k = t[0]
    if k == 'fn' or k == 'dyn': return None
    if k == 'tup':
        for x in t[1]:
            w = why(x)
            if w: return w
        return None
    n = t[1]
    if n in ROOT: return n
    for a in t[2]:
        w = why(a)
        if w: return n + '[' + w + ']' if n not in ('Option',) else w
    return mut.get(n)
ch = True
while ch:
    ch = False
    for n, (k, v, mem) in types.items():
        if n in mut: continue
        for _, f, t, m in mem:
            w = 'mut' if m else why(t)
            if w: mut[n] = f'{n}.{f}:{w}'[:160]; ch = True; break
    for n, (_, t) in alias.items():
        if n not in mut and why(t): mut[n] = why(t); ch = True

def show(t):
    if t[0] == 'fn': return '(' + ', '.join(map(show, t[1])) + ') -> ' + show(t[2])
    if t[0] == 'tup': return '(' + ', '.join(map(show, t[1])) + ')'
    if t[0] == 'dyn': return '&' + t[1]
    if t[1] == 'Option': return show(t[2][0]) + '?'
    return t[1] + ('[' + ', '.join(map(show, t[2])) + ']' if t[2] else '')
def fns(t):          # callback types inside t
    if t[0] == 'n' and t[1] in alias: yield from fns(alias[t[1]][1])
    elif t[0] == 'fn': yield t
    elif t[0] in ('tup',):
        for x in t[1]: yield from fns(x)
    elif t[0] == 'n':
        for x in t[2]: yield from fns(x)
rows = []
def add(kind, pkg, line, name, t):
    w = why(t)
    if w: rows.append((kind, pkg or 'axiom', line, name, show(t), w))
def cb(pkg, line, name, t):
    for f in fns(t):
        for j, a in enumerate(f[1]): add('C', pkg, line, f'{name} <- arg {j + 1}', a)
cap = 0
for pkg, n, own, nm, ps, r, c in funcs:
    if c: cap += 1; continue
    add('R', pkg, n, nm, r)
    for a, t in ps: cb(pkg, n, f'{nm}({a})', t)
for q, (k, v, mem) in types.items():
    pkg, nm = q.split('.')
    for ln, f, t, m in mem:
        add('F' if k == 'struct' else 'E', pkg, ln, f'{nm}.{f}', t); cb(pkg, ln, f'{nm}.{f}', t)
for q, (ln, t) in alias.items():
    pkg, nm = q.split('.')
    if pkg != 'axiom': cb(pkg, ln, nm, t)
for q, ms in traits.items():
    pkg, nm = q.split('.')
    for ln, f, ps, r in ms:
        for j, (a, t) in enumerate(ps[1:]): add('T', pkg, ln, f'{nm}::{f} <- {a or "arg " + str(j + 1)}', t)
        add('U', pkg, ln, f'{nm}::{f}', r)
rows.sort(key=lambda r: (r[1], r[2], r[0], r[3]))
out = open(sys.argv[2], 'w') if len(sys.argv) > 2 else None
if out:
    print('kind\tpackage\tline\tplace\ttype\tmutable by', file=out)
    for r in rows: print('\t'.join(map(str, r)), file=out)
print('functions and methods', len(funcs), 'with a capability', cap, 'without', len(funcs) - cap)
print('public types', len(types), 'mutable', sum(1 for t in types if t in mut), 'with a mut public field', sum(1 for k, v, m in types.values() for x in m if x[3]))
print('open traits', len(traits), 'methods', sum(map(len, traits.values())))
print('places', len(rows), dict(collections.Counter(r[0] for r in rows)))
for p in PK: print(' ', p or 'axiom', dict(collections.Counter(r[0] for r in rows if r[1] == (p or 'axiom'))))
