# what is to be deleted from SC-002 at fc230679: the string occurs once in the row; prints the sentence that is left (▮ marks the cut) and every row
# that names the same two functions and says that the migration does not run its handles. Changes nothing. usage: python3 -B delete.py
import subprocess,re
CUT='，迁移的 `write_computation_columns_in_tx` 与 `write_migration_scalar_value_in_tx`'
for f in ('population.md','population-additions.md'):
    t=subprocess.run(['git','show','fc230679:docs/write-surface-closure/'+f],capture_output=True,text=True,check=True).stdout
    for l in t.split('\n'):
        m=re.match(r'\| ([A-Z]{2}-\d+) \|',l)
        if m and '`write_migration_scalar_value_in_tx`' in l and '迁移重算不运行' in l: print('names both and says not run:',m[1])
        if m and m[1]=='SC-002':
            assert l.count(CUT)==1; i=l.index(CUT); print('SC-002 |',l[i-60:i]+'▮'+l[i+len(CUT):i+len(CUT)+80])
