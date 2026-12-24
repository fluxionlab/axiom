# What an application can give the framework that receives a ComputationContext, taken from the
# interface files, against the places tried one by one in variants-places.txt.
# usage (repository root): python3 -B <this file>
import os, re
here = os.path.dirname(os.path.abspath(__file__))
found = set()
def text(p): return open(f'src/{p}/pkg.generated.mbti').read()
C = r'(?:@runtime\.)?ComputationContext'
rt, co, asy = text('runtime'), text('computations'), text('async_computations')
for src in (rt, co, asy):
    for m in re.finditer(r'^pub\(open\) trait (\w+)[^{]*\{(.*?)^\}', src, re.M | re.S):
        for f in re.finditer(r'fn (\w+)\([^\n]*' + C, m[2]):
            found.add({'ComputationHandle': 'handle', 'RuntimeHook': 'hook'}.get(m[1], m[1]) + '.' + f[1])
    for m in re.finditer(r'^pub(?:\(all\))? struct (\w+)[^{]*\{(.*?)^\}', src, re.M | re.S):
        for f in re.finditer(r'^  (?:mut )?(\w+) : [^\n]*' + C, m[2], re.M):
            found.add({'CustomComputationHandlers': 'custom', 'AsyncComputationDef': 'async'}.get(m[1], m[1]) + '.' + f[1])
    for f in re.finditer(r'::register_(\w+)\([^\n]*' + C, src):
        found.add('callback.' + f[1])
# names that differ: the hook's method, and the context async_return receives, which it is
# called with from two places
same = {'hook.after_propagation_before_finalize': ['hook.after_propagation'],
        'AsyncReturnContext.comp_ctx': ['async.return', 'async.return_at_once']}
tried = set(re.findall(r'^== P-(\S+) native: .*failed: [1-9]', open(here + '/variants-places.txt').read(), re.M))
want = {n for f in found for n in same.get(f, [f])}
print('receivers in the interface files:', len(found))
for f in sorted(found): print('  ' + f)
print('receivers without a place tried:', sorted(want - tried))
print('places tried without a receiver:', sorted(tried - want))
