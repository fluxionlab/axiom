"""REQ-09: every public line of the interface files that is gone or changed between e225a67 and <rev>, one a line, with whether upgrade-notes.md names it and the rows of the two
population files that do. New lines are the work of cycle-28/lane-a/06-new-pub-lines.sh. usage (repository root): python3 -I interface_diff.py [<rev>]"""
import re,subprocess,sys,collections
rev=sys.argv[1] if len(sys.argv)>1 else 'HEAD'
D='docs/write-surface-closure/'
rd=lambda f: open(D+f,encoding='utf-8').read()
notes=rd('upgrade-notes.md'); rows=[(m[1],m[2]) for m in re.finditer(r'^\| ([A-Z]{2}-\d+) \|[^|]*\| ([^|]*)\|',rd('population.md')+rd('population-additions.md'),re.M)]
show=lambda r,f: [l for l in subprocess.run(['git','show',f'{r}:{f}'],capture_output=True,text=True).stdout.split('\n') if l.startswith('pub')]
def name(l):
    m=re.search(r'^pub(?:\([a-z]+\))? (?:async )?(?:fn(?:\[[^\]]*\])? ([\w:]+)|(?:struct|enum|suberror|trait|type|let) (\w+)|using @\w+ \{(?:type|trait)? ?(\w+)|impl (.*))',l)
    return next(x for x in m.groups() if x) if m else l
c=collections.Counter()
for f in subprocess.run(['git','ls-tree','-r','--name-only',rev,'src'],capture_output=True,text=True).stdout.split():
    if not f.endswith('pkg.generated.mbti') or '/internal/' in f: continue
    new=show(rev,f); by={name(l):l for l in new}; new=set(new)
    for l in show('e225a67',f):
        if l in new: continue
        k=name(l); t=by.get(k)
        what='gone' if t is None else 'Cap added' if 'kernel.Cap' in t and 'kernel.Cap' not in l else 'changed'
        c[what]+=1
        print('\t'.join([what,f.split('/')[-2],k,'notes' if k.split('::')[-1] in notes else '-',','.join(dict.fromkeys(i for i,s in rows if f'`{k}`' in s or f'`{k}`（' in s)) or '-']))
print('#',dict(c))
print('# lines inside a public type that are gone or changed (fields, variants, methods of a trait)')
def inside(r,f):
    o='';out=[]
    for l in subprocess.run(['git','show',f'{r}:{f}'],capture_output=True,text=True).stdout.split('\n'):
        if l.startswith('pub'): o=name(l)
        elif l.startswith('  ') and l.strip() and not l.strip().startswith('//'): out.append((o,l.strip()))
    return out
n=0
for f in subprocess.run(['git','ls-tree','-r','--name-only',rev,'src'],capture_output=True,text=True).stdout.split():
    if not f.endswith('pkg.generated.mbti') or '/internal/' in f: continue
    new=set(inside(rev,f)); old=inside('e225a67',f)
    for o,l in old:
        if (o,l) not in new: n+=1; print('\t'.join(['inside',f.split('/')[-2],o,l]))
print('#',n)
