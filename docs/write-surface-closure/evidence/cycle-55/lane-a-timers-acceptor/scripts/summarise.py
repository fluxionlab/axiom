# The lines of the probes, one for each case, with how many runs saw it.
import sys,re
for path in sys.argv[1:]:
    txt=open(path,errors='replace').read(); d={}
    for run in re.split(r'^\$ ',txt,flags=re.M)[1:]:
        print('$',run.split('\n')[0]); print(' ',*re.findall(r'^(?:Total tests.*|exit \d+)$',run,flags=re.M))
        for m in re.finditer(r'^ZZ\| (.*?) \| (.*?) \| (.*?)(?=^ZZ\||^Total tests|\Z)',run,flags=re.M|re.S):
            d.setdefault(m[1],{}).setdefault(' '.join(m[3].split()),[]).append(('js' if '--target js' in run.split('\n')[0] else 'native')+', '+m[2])
    for k,v in d.items():
        for seen,where in v.items():
            print(f'{k} | {len(where)} runs{"" if len(v)==1 else ": "+"; ".join(where)} | {seen}')
