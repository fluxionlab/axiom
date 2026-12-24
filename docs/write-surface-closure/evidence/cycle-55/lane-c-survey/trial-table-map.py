# Tries the closing method of N-195 on a clone: the field is private, the map is given out by a method that asks for a Cap.
import re,glob,collections,os
n=collections.Counter()
f='src/storage/er_storage.mbt'; s=open(f).read()
s=s.replace("  table_map : EntityToTableMap\n  dialect","  priv table_map : EntityToTableMap\n  dialect",1)
s+='''
///|
/// The map the kernel writes by, for the kernel only: it can be changed in place.
pub fn ERStorage::table_map(self : ERStorage, _cap : @kernel.Cap) -> EntityToTableMap {
  self.table_map
}
'''
open(f,'w').write(s)
f='src/runtime/protocol.mbt'; s=open(f).read()
s=s.replace("""pub fn ComputationContext::table_map(
  self : ComputationContext,
)""","""pub fn ComputationContext::table_map(
  self : ComputationContext,
  _cap : @kernel.Cap,
)""",1)
open(f,'w').write(s)
for f in glob.glob('src/**/*.mbt',recursive=True):
    d=os.path.basename(os.path.dirname(f)); t=bool(re.search(r'_(wb)?test\.mbt$',f))
    s=open(f).read(); o=s
    s,a=re.subn(r'(\bctx\w*\s*)\.table_map\(\)',r'\1.table_map(@kernel.Cap::mint())',s)
    b=0
    if d!='storage' or t:
        # A field read of a storage; the fields of the handles of the computations (self.table_map) stay.
        def r(m):
            # EngineSchema, the handles and a helper of a test have maps of their own.
            if m.group(1)=='self' and (d in ('computations','async_computations') or t): return m.group(0)
            if m.group(1)=='bijection': return m.group(0)
            c[0]+=1
            return m.group(1)+m.group(2)+'.table_map(@kernel.Cap::mint())'
        c=[0]
        s=re.sub(r'([\w)]+)(\s*)\.table_map\b(?!\s*\()',r,s)
        b=c[0]
    if s!=o: open(f,'w').write(s); n[(d,'test' if t else 'src','call')]+=a; n[(d,'test' if t else 'src','field')]+=b
for k in sorted(n): print(k,n[k])
