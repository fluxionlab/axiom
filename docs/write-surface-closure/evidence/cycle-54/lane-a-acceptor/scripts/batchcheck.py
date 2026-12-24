# Own recount: the rows left, taken from my own reading of the tables (pop.py's rule), against batches.tsv.
import re,subprocess,collections,sys
R,O=sys.argv[1:3]
split=lambda l:[c.strip() for c in re.split(r'(?<!\\)\|',l)[1:-1]]
sh=lambda r,p: subprocess.run(['git','-C',R,'show',f'{r}:{p}'],capture_output=True,text=True,check=True).stdout.split('\n')
D='docs/write-surface-closure/'
app={};
for l in sh('5e219b3',D+'population.md'):
    if re.match(r'^\| `(TR|HX|SC|OV|AD|SW|SN)-\d+` \|',l):
        x=split(l); app[x[0].strip('`')]=x
a={i for i,x in app.items() if x[5]=='M-04 末'}
gate={i for i in a if app[i][2]=='加闸'}
add={split(l)[0]:split(l)[5] for l in sh('d67ace4',D+'population-additions.md') if re.match(r'^\| HX-\d+ \|',l)}
b={i for i,k in add.items() if k=='未归类'}
c={l.split('\t')[0] for l in open(f'{R}/{O}/population/carry-segments.txt') if l.split('\t')[1:2]==['重裁']}
cal={'TR-032','TR-054','TR-071','TR-148','OV-002','SC-015'}
left=(a|b|c)-gate-cal
print('a',len(a),'gated',len(gate),'b',len(b),'c',len(c),'overlap',len(a&b)+len(a&c)+len(b&c),'initial',len((a|b|c)-gate),'left',len(left))
n=collections.Counter(); 
for l in open(f'{R}/{O}/population/batches.tsv'):
    f=l.rstrip('\n').split('\t')
    if len(f)==7 and f[0]!='batch': n.update(f[6].split())
print('in batches',len(n),'twice',[i for i,k in n.items() if k>1],'missing',sorted(left-set(n)),'extra',sorted(set(n)-left))
print('c rows',' '.join(sorted(c)))
