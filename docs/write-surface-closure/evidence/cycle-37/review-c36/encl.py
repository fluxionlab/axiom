# For every test/README site containing 'Cap::mint()' in a given git tree dir,
# report the enclosing top-level item header (line at column 0 that starts an item)
# and whether that item is an impl (trait method implemented by the test) or a fn
# whose parameter list mentions a callback/handle context type.
import sys, os, re
root = sys.argv[1]
ITEM = re.compile(r'^(pub\s+|priv\s+)?(async\s+)?(test|fn|impl|let|struct|enum|trait|type|suberror|fnalias|using)\b')
CTX = re.compile(r'ComputationContext|PostCommitContext|ERStorage|TransactionConn|HookContext|AuditContext|MigrationHandlerContext')
rows=[]
for dp,dn,fn in os.walk(os.path.join(root,'src')):
    for f in fn:
        if not (f.endswith('_test.mbt') or f.endswith('_wbtest.mbt')): continue
        p=os.path.join(dp,f); rel=os.path.relpath(p,root)
        lines=open(p,encoding='utf-8').read().split('\n')
        hdr=None; hdr_ln=0; sig=''
        for i,l in enumerate(lines,1):
            if ITEM.match(l):
                hdr=l.strip(); hdr_ln=i
                # signature: up to 6 lines
                sig=' '.join(x.strip() for x in lines[i-1:i+8])
            if 'Cap::mint()' in l:
                kind='impl' if hdr and re.match(r'^(pub\s+)?impl\b',hdr) else ('test' if hdr and re.match(r'^(async\s+)?test\b',hdr) else 'fn')
                cb = 'ctxparam' if kind=='fn' and CTX.search(sig.split('{')[0]) else ''
                pkg = os.path.dirname(rel)
                rows.append((rel,i,pkg,kind,cb,hdr_ln,(hdr or '')[:90]))
for r in rows: print('\t'.join(map(str,r)))
