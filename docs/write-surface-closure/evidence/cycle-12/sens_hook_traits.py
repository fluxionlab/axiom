# One-off sensitivity: add the five hook traits (and their public impls) to the derived base set, rerun handout.
import sys, os, runpy
D = sys.argv[1]
sys.path.insert(0, D)
import handle_types as ht
HOOKS = ['AsyncTaskLifecycleHook', 'ComputationHandle', 'PiiErasureHook', 'RuntimeHook', 'SetupAcceptanceHook']
saved = ht.WRITE_CAPABLE_TRAITS
ht.WRITE_CAPABLE_TRAITS = saved + HOOKS
ext = ht.derived_fixpoint()
ht.WRITE_CAPABLE_TRAITS = saved
orig = ht.derived_fixpoint()
print('#types', len(orig), '->', len(ext), 'added:', ' '.join(t for t in ext if t not in orig), file=sys.stderr)
ht.derived_fixpoint = lambda *a, **k: ext
sys.argv = [os.path.join(D, 'handout.py'), '--derived']
runpy.run_path(os.path.join(D, 'handout.py'), run_name='__main__')
