#!/usr/bin/env python3
"""The declarations of src/ outside tests that differ between two commits, and the rows of the population that name them or stand in them.
A declaration is what stands between two `///|`. usage (repository root): python3 -I changed_declarations.py <commit> <commit>"""
import re, subprocess, sys
git = lambda *a: subprocess.run(['git', *a], capture_output=True, text=True).stdout
A, B = sys.argv[1:3]
HEAD = re.compile(r'^(?:#.*\n)*(?:pub(?:\(\w+\))? )?(?:priv )?(?:extern "\w+" )?((?:async )?(?:fn|struct|enum|trait|impl|let|type|suberror|const|typealias|using)\b.*)', re.M)

def decls(rev, path):
    out = {}
    for part in re.split(r'^///\|.*\n', git('show', f'{rev}:{path}'), flags=re.M):
        code = '\n'.join(l for l in part.split('\n') if not l.lstrip().startswith('//')).strip()
        m = HEAD.search(code)
        if not m: continue
        h = m[1]
        n = re.match(r'(?:async )?fn(?:\[[^\]]*\])? ([\w:]+)', h) or re.match(r'(impl .*? for \w+(?: with (?:async )?fn(?:\[[^\]]*\])? \w+)?)', h) or re.match(r'(?:struct|enum|trait|let|type|suberror|const) (\w+)', h)
        out[n[1] if n else h[:60]] = (part.strip(), code, bool(re.search(r'^(?:#.*\n)*pub', code, re.M)))
    return out

rows = []
for p in ('population.md', 'population-additions.md'):
    for l in open('docs/write-surface-closure/' + p, encoding='utf-8'):
        m = re.match(r'^\| ((?:TR|HX|SC|OV|AD|SW|SN)-\d+) \|', l)
        if m: rows.append((m[1], l, '裁定：第' in l))
n = 0
for path in git('diff', '--name-only', A, B, '--', 'src/*.mbt', ':!*_test.mbt', ':!*_wbtest.mbt').split():
    a, b = decls(A, path), decls(B, path)
    print(f'## {path}')
    for k in [k for k in b if k not in a or a[k][0] != b[k][0]] + [k for k in a if k not in b]:
        what = 'new' if k not in a else 'gone' if k not in b else 'comment only' if a[k][1] == b[k][1] else 'changed'
        n += 1
        own = [r + ('' if d else ' (not adjudicated)') for r, l, d in rows if '`' + k + '`' in '|'.join(l.split('|')[2:5])]
        cited = [r for r, l, d in rows if d and re.search(r'(?<![\w:])' + re.escape(k) + r'(?![\w:])', l[l.rfind('裁定：第'):]) and r not in own] if '::' in k or k.count('_') > 1 or '_' in k else []
        print(f'{what}\t{"public" if (b.get(k) or a[k])[2] else "private"}\t{k}\trow: {", ".join(own) or "-"}\tnamed in the basis of: {", ".join(cited) or "-"}')
print(f'# declarations {n}; interface files that differ: {git("diff", "--name-only", A, B, "--", "src/**/*.mbti", "src/*.mbti").split() or "none"}')
