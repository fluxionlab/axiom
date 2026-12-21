#!/usr/bin/env python3
"""Static (textual) census of whole-record owners and property owners per source file.

Finds, per file:
  whole owners:  Entity::new("X", ..., computation=<not None>)      -> Entity(X)
                 Relation::new(..., name=Some("R"), ..., computation=<not None>) -> Relation(R)
                 BindingTarget::Entity("X") / BindingTarget::Relation("R") (any use)
  prop owners:   Property::*("p", ..., computation=<not None>) nested inside Entity::new("X", ...) / Relation::new(name=Some("R"))
                 BindingTarget::Property(record="X", ...) / BindingTarget::Properties(record="X", ...)
Reports files where the same record name has both kinds. Name literals only; anything built from variables,
helpers or format strings is listed separately as 'non-literal' so it can be checked by hand.
usage: static_scan.py <root> [files...]
"""
import os, re, sys

def strip(src):
    """Blank out comments and string contents (keep quotes) so paren matching works; keep offsets."""
    out = list(src)
    i, n = 0, len(src)
    while i < n:
        c = src[i]
        if src.startswith('//', i):
            j = src.find('\n', i)
            j = n if j < 0 else j
            for k in range(i, j):
                out[k] = ' '
            i = j
        elif src.startswith('#|', i) or src.startswith('$|', i):
            j = src.find('\n', i)
            j = n if j < 0 else j
            for k in range(i, j):
                out[k] = ' '
            i = j
        elif c == '"':
            j = i + 1
            while j < n and src[j] != '"':
                if src[j] == '\\':
                    j += 1
                j += 1
            for k in range(i + 1, min(j, n)):
                out[k] = 'x' if src[k] != '\n' else '\n'
            i = j + 1
        elif c == "'" and i + 2 < n and (src[i + 2] == "'" or src[i + 1] == '\\'):
            j = src.find("'", i + 2 if src[i + 1] == '\\' else i + 1)
            i = j + 1 if j > 0 else i + 1
        else:
            i += 1
    return ''.join(out)

def match_paren(s, open_idx):
    d = 0
    for k in range(open_idx, len(s)):
        if s[k] in '([{':
            d += 1
        elif s[k] in ')]}':
            d -= 1
            if d == 0:
                return k
    return len(s) - 1

def top_level_args(s, a, b):
    """Split s[a+1:b] at depth-0 commas; return list of (start, end)."""
    parts, d, st = [], 0, a + 1
    for k in range(a + 1, b):
        ch = s[k]
        if ch in '([{':
            d += 1
        elif ch in ')]}':
            d -= 1
        elif ch == ',' and d == 0:
            parts.append((st, k)); st = k + 1
    parts.append((st, b))
    return parts

COMP_RE = re.compile(r'^\s*computation\s*=\s*(.*)$', re.S)

def has_comp(raw, s, args):
    for (x, y) in args:
        m = COMP_RE.match(s[x:y])
        if m:
            val = raw[x:y].split('=', 1)[1].strip()
            if val != 'None':
                return val
        if s[x:y].strip() == 'computation~':
            return 'computation~ (punned variable)'
    return None

def lit(raw, x, y):
    m = re.match(r'\s*"([^"]*)"\s*$', raw[x:y])
    return m.group(1) if m else None

def scan(path):
    raw = open(path, encoding='utf-8').read()
    s = strip(raw)
    line = lambda off: raw.count('\n', 0, off) + 1
    whole, props, nonlit = [], [], []
    for m in re.finditer(r'Entity::new\(', s):
        a = m.end() - 1; b = match_paren(s, a)
        args = top_level_args(s, a, b)
        name = lit(raw, *args[0]) if args else None
        comp = has_comp(raw, s, args)
        if comp:
            (whole if name else nonlit).append(('Entity', name or raw[args[0][0]:args[0][1]].strip(), line(m.start()), comp[:60]))
        # inline property computations inside this entity
        for pm in re.finditer(r'Property::\w+\(', s[a:b]):
            pa = a + pm.end() - 1; pb = match_paren(s, pa)
            pargs = top_level_args(s, pa, pb)
            pc = has_comp(raw, s, pargs)
            if pc:
                pname = lit(raw, *pargs[0]) if pargs else None
                rec = name or ('<nonlit:' + raw[args[0][0]:args[0][1]].strip() + '>')
                props.append((rec, pname or '<nonlit>', line(a + pm.start()), pc[:60]))
    for m in re.finditer(r'Relation::new\(', s):
        a = m.end() - 1; b = match_paren(s, a)
        args = top_level_args(s, a, b)
        name = None
        for (x, y) in args:
            mm = re.match(r'\s*name\s*=\s*Some\(\s*"([^"]*)"\s*\)\s*$', raw[x:y])
            if mm:
                name = mm.group(1)
        comp = has_comp(raw, s, args)
        if comp:
            (whole if name else nonlit).append(('Relation', name or '<default-name>', line(m.start()), comp[:60]))
        for pm in re.finditer(r'Property::\w+\(', s[a:b]):
            pa = a + pm.end() - 1; pb = match_paren(s, pa)
            pargs = top_level_args(s, pa, pb)
            pc = has_comp(raw, s, pargs)
            if pc:
                pname = lit(raw, *pargs[0]) if pargs else None
                props.append((name or '<rel-default-name>', pname or '<nonlit>', line(a + pm.start()), pc[:60]))
    for m in re.finditer(r'BindingTarget::(Entity|Relation)\(', s):
        a = m.end() - 1; b = match_paren(s, a)
        nm = lit(raw, a + 1, b)
        if nm:
            whole.append((m.group(1) + '(binding)', nm, line(m.start()), ''))
        else:
            nonlit.append((m.group(1) + '(binding)', raw[a + 1:b].strip(), line(m.start()), ''))
    for m in re.finditer(r'BindingTarget::(Property|Properties)\(', s):
        a = m.end() - 1; b = match_paren(s, a)
        body = raw[a + 1:b]
        mm = re.search(r'record\s*=\s*"([^"]*)"', body)
        pp = re.search(r'propert(?:y|ies)\s*=\s*(.*)', body, re.S)
        if mm:
            props.append((mm.group(1), (pp.group(1).strip()[:40] if pp else '?'), line(m.start()), 'binding'))
        else:
            props.append(('<nonlit:' + body.strip()[:40].replace('\n', ' ') + '>', '?', line(m.start()), 'binding'))
    return whole, props, nonlit

def main():
    root = sys.argv[1]
    files = sys.argv[2:]
    if not files:
        for dp, dn, fn in os.walk(os.path.join(root, 'src')):
            for f in fn:
                if f.endswith('.mbt') or f.endswith('.mbt.md'):
                    p = os.path.join(dp, f)
                    if not os.path.islink(p):
                        files.append(p)
        files.append(os.path.join(root, 'README.mbt.md'))
    files.sort()
    total_hits = 0
    for p in files:
        whole, props, nonlit = scan(p)
        rel = os.path.relpath(p, root)
        wnames = {}
        for w in whole:
            wnames.setdefault(w[1], []).append(w)
        hits = [(w, pr) for pr in props for w in wnames.get(pr[0], [])]
        if hits:
            total_hits += 1
            print('== HIT', rel)
            seen = set()
            for w, pr in hits:
                k = (w, pr)
                if k in seen:
                    continue
                seen.add(k)
                print('   whole %s %s @%d %s | prop %s.%s @%d %s' % (w[0], w[1], w[2], w[3], pr[0], pr[1], pr[2], pr[3]))
        nl_props = [pr for pr in props if pr[0].startswith('<')]
        if (nonlit or nl_props) and (whole or props):
            print('-- NONLIT', rel)
            for x in nonlit:
                print('   whole-nonlit', x)
            for x in nl_props:
                print('   prop-nonlit', x)
    print('files with literal-name hits:', total_hits)

main()
