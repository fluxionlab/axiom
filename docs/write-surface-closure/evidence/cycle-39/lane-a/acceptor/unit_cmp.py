# usage: unit_cmp.py <reversed-tree> <baseline-tree> <file> <unit-name>
# extract the top-level unit (test "<name>" or fn <name>) from header to the first column-0 "}" and compare
import re,sys
def unit(path,name):
    L=open(path).read().split('\n')
    pat=re.compile(r'^(pub\s+)?(async\s+)?(test\s+"'+re.escape(name)+r'"|fn(\[[^\]]*\])?\s+'+re.escape(name)+r'\b)')
    hits=[i for i,l in enumerate(L) if pat.match(l)]
    if len(hits)!=1: return None,len(hits)
    i=hits[0]; j=i
    while L[j]!='}': j+=1
    return '\n'.join(L[i:j+1]),(i+1,j+1)
r,b,f,n=sys.argv[1:5]
a,ra=unit(f'{r}/{f}',n); c,rc=unit(f'{b}/{f}',n)
if a is None or c is None: print('UNKNOWN',ra,rc); sys.exit(2)
print('SAME' if a==c else 'DIFF', 'rev',ra,'base',rc)
