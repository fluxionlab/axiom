#!/usr/bin/env python3
# One-off: list every public symbol in the non-internal pkg.generated.mbti files whose signature
# mentions a handle type, and mark the ones that hand a handle out to code outside the kernel.
# Not a gate, not maintained. Run from the repository root: python3 -B <this> [--all] [--derived]
import re, sys, glob
import os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import handle_types
# Handle types: the base types closed over public wrapper types (handle_types.py; design contract 1).
# --derived: the derived handle-type set of M-02 step 4 (handle_types.py --derived; population.md (x)).
H = '(' + '|'.join(handle_types.derived_fixpoint() if '--derived' in sys.argv else handle_types.fixpoint()) + ')'
HRE = re.compile(r'(?<![A-Za-z0-9_])(@[a-z_]+\.)?&?' + H + r'\b')
files = ['src/pkg.generated.mbti'] + sorted(f for f in glob.glob('src/*/pkg.generated.mbti') if '/internal/' not in f)
show_all = '--all' in sys.argv

def split_top(s):
    # split a parameter list on top-level commas
    out, depth, cur = [], 0, ''
    for ch in s:
        if ch in '([{': depth += 1
        if ch in ')]}': depth -= 1
        if ch == ',' and depth == 0:
            out.append(cur.strip()); cur = ''
        else:
            cur += ch
    if cur.strip(): out.append(cur.strip())
    return out

def fn_parts(sig):
    # returns (params-string, return-string) for 'fn name(params) -> ret raise E'
    i = sig.index('(')
    depth = 0
    for j in range(i, len(sig)):
        if sig[j] == '(': depth += 1
        elif sig[j] == ')':
            depth -= 1
            if depth == 0:
                break
    params = sig[i + 1:j]
    rest = sig[j + 1:]
    m = re.match(r'\s*->\s*(.*?)(\s+raise\b.*)?$', rest)
    ret = m.group(1) if m else ''
    return params, ret

def classify_fn(sig, receiver_is_handle=False):
    params, ret = fn_parts(sig)
    reasons = []
    if HRE.search(ret):
        reasons.append('returns')
    for p in split_top(params):
        ty = p.split(':', 1)[1] if re.match(r'^[a-z_]+[~?]?\s*:', p) else p
        if '->' in ty and HRE.search(ty.split('->')[0]):
            reasons.append('callback-param')
    return reasons

rows = []
for f in files:
    lines = open(f, encoding='utf-8').read().split('\n')
    container = None  # (kind, name)
    for n, line in enumerate(lines, 1):
        s = line.strip()
        m = re.match(r'^(pub(\([a-z]+\))?\s+)(struct|enum|trait)\s+(\w+)', line)
        if m:
            container = (m.group(3), m.group(4), m.group(1).strip())
            continue
        if line.startswith('}'):
            container = None
            continue
        if not HRE.search(line):
            if re.match(r'^pub (async )?fn(\[[^\]]*\])? ' + H + r'::\w+\(.*\)\s*->\s*Self\b', line):
                pass
            else:
                continue
        if container and line.startswith('  '):
            kind, name, vis = container
            if kind == 'struct':
                fm = re.match(r'\s*(mut\s+)?(\w+)\s*:\s*(.*)$', line)
                if fm:
                    ty = fm.group(3)
                    reasons = []
                    if '->' in ty:
                        if HRE.search(ty.split('->')[0]): reasons.append('field-callback-param')
                        if HRE.search(ty.split('->', 1)[1]): reasons.append('field-callback-returns')
                    else:
                        reasons.append('public-field')
                    rows.append((f, n, f'{name}.{fm.group(2)}', ','.join(reasons) or 'mentions', s))
                    continue
            if kind == 'trait':
                tm = re.match(r'\s*(async\s+)?fn\s+(\w+)', line)
                if tm:
                    reasons = []
                    if vis.startswith('pub(open)'):
                        params, ret = fn_parts(s)
                        if any(HRE.search(p) for p in split_top(params)[1:]):
                            reasons.append('open-trait-method-param')
                        if HRE.search(ret): reasons.append('returns')
                    rows.append((f, n, f'trait {name}::{tm.group(2)}', ','.join(reasons) or 'mentions', s))
                    continue
            rows.append((f, n, f'{kind} {name} member', 'mentions', s))
            continue
        m = re.match(r'^pub (async )?fn(\[[^\]]*\])? ([\w:]+)', line)
        if not m and re.match(r'^pub (async )?fn(\[[^\]]*\])? ' + H + r'::', line):
            m = re.match(r'^pub (async )?fn(\[[^\]]*\])? ([\w:]+)', line)
        if m:
            tyname = m.group(3).split('::')[0] if '::' in m.group(3) else ''
            # A method signature spells its own type as Self. Resolve every Self outside the receiver
            # (callback parameters, callback returns, the return value) to the receiver type before
            # classifying, so that `async (Self) -> T` on a handle type counts as handing the handle out
            # (cycle 9 card 3). The receiver itself is never a hand-out: classify_fn only looks at
            # callback parameters and the return value.
            resolved = line
            if tyname:
                head, sep, tail = line.partition('(')
                tail = re.sub(r'^Self(?=[,)])', '\x00', tail)
                resolved = head + sep + re.sub(r'(?<![A-Za-z0-9_])Self(?![A-Za-z0-9_])', tyname, tail).replace('\x00', 'Self')
            reasons = classify_fn(resolved)
            if re.fullmatch(H, tyname) and re.search(r'->\s*(Self|' + H + r')\b', fn_parts(line)[1] and '-> ' + fn_parts(line)[1] or '') and 'returns' not in reasons:
                reasons.append('returns')
            rows.append((f, n, m.group(3), ','.join(reasons) or 'takes-or-receiver', s))
            continue
        m = re.match(r'^pub type (\w+)\s*=\s*(.*)$', line)
        if m:
            ty = m.group(2)
            reasons = []
            if '->' in ty and HRE.search(ty.split('->')[0]): reasons.append('callback-type-param')
            rows.append((f, n, f'type {m.group(1)}', ','.join(reasons) or 'mentions', s))
            continue
        m = re.match(r'^pub using (@\w+) \{(type|trait) (\w+)\}', line)
        if m:
            rows.append((f, n, f'using {m.group(1)}.{m.group(3)}', 're-export', s))
            continue
        m = re.match(r'^pub impl', line)
        if m:
            rows.append((f, n, s, 'impl', s))
            continue
        rows.append((f, n, s[:60], 'mentions', s))

handout = lambda r: any(k in r[3] for k in ('returns', 'callback', 'public-field', 'open-trait-method-param'))
for r in rows:
    if show_all or handout(r):
        print(f"{r[0]}:{r[1]}\t{r[2]}\t{r[3]}")
print(f"#total-mentioning {len(rows)} hands-out {sum(1 for r in rows if handout(r))}", file=sys.stderr)
