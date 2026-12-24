#!/usr/bin/env python3
# Checks over every row's current basis: what it cites exists. usage: refs.py <rows.json from rows_here.py> <rev of ledger+evidence>[,<rev>...]
import json,re,sys,subprocess,collections
T=json.load(open(sys.argv[1]));revs=sys.argv[2].split(',')
g=lambda *a:subprocess.run(['git',*a],capture_output=True,text=True,check=True).stdout
files=set()
for r in revs: files|=set(g('ls-tree','-r','--name-only',r,'docs/write-surface-closure').split('\n'))
led=''.join(g('show',f'{r}:docs/write-surface-closure/write-surface-closure-review.md') for r in revs)
oos=set(re.findall(r'^\| (OOS-\d+) \|',led,re.M));nid=set(re.findall(r'^\| (N-\d+) \|',led,re.M))
def cur(b):
    i=b.rfind('裁定：第');return b[i:] if i>=0 else b
bad=collections.defaultdict(list)
for k,r in T.items():
    b=cur(r['basis'])
    for x in set(re.findall(r'\b(?:TR|HX|SC|OV|AD|SN|SW)-\d{3}\b',b)):
        if x not in T: bad['row id unknown'].append((k,x))
    for x in set(re.findall(r'OOS-\d+',b)):
        if x not in oos: bad['OOS unknown'].append((k,x))
    for x in set(re.findall(r'\bN-\d+',b)):
        if x not in nid: bad['N unknown'].append((k,x))
    if r['cls'].startswith('范围外') and not re.search(r'OOS-\d+',b+r['cls']): bad['out of scope without OOS'].append(k)
    for x in set(re.findall(r'evidence/[\w./-]+',b)):
        p='docs/write-surface-closure/'+x.rstrip('.')
        if p.rstrip('/') not in files and not any(f.startswith(p.rstrip('/')+'/') for f in files): bad['evidence path'].append((k,x))
    for w in ('尚未落地','未落地','待复核','未裁','届时'):
        if w in b: bad['a word about something still to come: '+w].append(k)
print('rows',len(T),'reports',sum(map(len,bad.values())))
for a,v in bad.items(): print('==',a,len(v),*[str(x) for x in v[:45]])
