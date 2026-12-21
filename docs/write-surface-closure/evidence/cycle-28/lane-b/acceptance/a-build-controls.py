# Builds the acceptor's control trees from a raw tree of d8989bb (git archive of the whole revision).
# Usage: python3 -I a-build-controls.py <raw-d8989bb> <out-dir>; then `moon fmt` in each tree and
#        carry.py --pop d8989bb:docs/write-surface-closure/population.md --base 0a81e35 --target-dir <tree> ...
import os, re, shutil, sys
raw, out = sys.argv[1], sys.argv[2]
def mk(name):
    d = os.path.join(out, name)
    if os.path.isdir(d): shutil.rmtree(d)
    shutil.copytree(raw, d, symlinks=True); return d
def edit(d, rel, old, new, count=1):
    p = os.path.join(d, rel); s = open(p, encoding='utf-8').read()
    assert s.count(old) >= 1, (rel, old[:60]); open(p, 'w', encoding='utf-8').write(s.replace(old, new, count))
def nontest(d):
    for dp, dn, fn in os.walk(os.path.join(d, 'src')):
        for f in fn:
            if f.endswith('.mbt') and not f.endswith(('_test.mbt', '_wbtest.mbt')): yield os.path.join(dp, f)
# na: one statement in ERStorage::new
d = mk('na'); edit(d, 'src/storage/er_storage.mbt', '  let registry = match property_types {', '  let _probe = 1\n  let registry = match property_types {')
# nb: one statement in ERStorage::blob_store
d = mk('nb'); edit(d, 'src/storage/er_storage.mbt', 'pub fn ERStorage::blob_store(self : ERStorage) -> &ExternalBlobStore? {\n  self.blob_store',
                   'pub fn ERStorage::blob_store(self : ERStorage) -> &ExternalBlobStore? {\n  let _probe = 1\n  self.blob_store')
# nc: interface only, one method dropped from trait DatabaseDriver in the driver .mbti
d = mk('nc'); edit(d, 'src/driver/pkg.generated.mbti', '  async fn close(Self) -> Unit raise DriverError\n', '')
# pa: capability parameter on ERStorage::blob_store, minted at its non-test callers
def gate_blob_store(d):
    edit(d, 'src/storage/er_storage.mbt', 'pub fn ERStorage::blob_store(self : ERStorage) -> &ExternalBlobStore? {',
         'pub fn ERStorage::blob_store(\n  self : ERStorage,\n  _cap : @kernel.Cap,\n) -> &ExternalBlobStore? {')
    for p in nontest(d):
        s = open(p, encoding='utf-8').read(); t = s.replace('.blob_store()', '.blob_store(@kernel.Cap::mint())')
        if t != s: open(p, 'w', encoding='utf-8').write(t)
    edit(d, 'src/storage/pkg.generated.mbti', 'pub fn ERStorage::blob_store(Self) ->', 'pub fn ERStorage::blob_store(Self, @kernel.Cap) ->')
d = mk('pa'); gate_blob_store(d)
# a3: a stand-in for lane A's step (3) as far as the population cites it: the three accessors gated (callers mint),
#     both set_blob_store deleted (source blocks and .mbti lines), a new read-only method added; doc comments untouched
d = mk('a3'); gate_blob_store(d)
edit(d, 'src/storage/blob_store.mbt', 'pub fn ERStorage::ensure_blob_store(self : ERStorage) -> &ExternalBlobStore {',
     'pub fn ERStorage::ensure_blob_store(\n  self : ERStorage,\n  _cap : @kernel.Cap,\n) -> &ExternalBlobStore {')
for p in nontest(d):
    s = open(p, encoding='utf-8').read(); t = s.replace('.ensure_blob_store()', '.ensure_blob_store(@kernel.Cap::mint())')
    if t != s: open(p, 'w', encoding='utf-8').write(t)
edit(d, 'src/storage/pkg.generated.mbti', 'pub fn ERStorage::ensure_blob_store(Self) ->', 'pub fn ERStorage::ensure_blob_store(Self, @kernel.Cap) ->')
edit(d, 'src/runtime/controller.mbt', 'pub fn Controller::blob_store(\n  self : Controller,\n', 'pub fn Controller::blob_store(\n  self : Controller,\n  _cap : @kernel.Cap,\n')
edit(d, 'src/runtime/pkg.generated.mbti', 'pub fn Controller::blob_store(Self) ->', 'pub fn Controller::blob_store(Self, @kernel.Cap) ->')
for rel, name in [('src/runtime/controller.mbt', 'Controller::set_blob_store'), ('src/storage/er_storage.mbt', 'ERStorage::set_blob_store')]:
    p = os.path.join(d, rel); L = open(p, encoding='utf-8').read().split('\n')
    i = next(k for k, l in enumerate(L) if l.startswith(f'pub fn {name}('))
    a = i
    while not L[a].startswith('///|'): a -= 1
    b = i + 1
    while not L[b].startswith('///|'): b += 1
    open(p, 'w', encoding='utf-8').write('\n'.join(L[:a] + L[b:]))
for rel in ['src/runtime/pkg.generated.mbti', 'src/storage/pkg.generated.mbti']:
    p = os.path.join(d, rel); s = open(p, encoding='utf-8').read()
    open(p, 'w', encoding='utf-8').write('\n'.join(l for l in s.split('\n') if '::set_blob_store(' not in l))
edit(d, 'src/storage/er_storage.mbt', '///|\n/// Returns the currently bound `ExternalBlobStore`, if any.',
     '///|\npub fn ERStorage::read_external_blob_probe(self : ERStorage) -> Bool {\n  self.blob_store is Some(_)\n}\n\n///|\n/// Returns the currently bound `ExternalBlobStore`, if any.')
