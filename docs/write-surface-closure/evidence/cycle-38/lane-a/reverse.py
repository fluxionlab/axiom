# Reverse substitution for contract 3 class B from M-05 on (design contract 3 class B, rules 1-5).
# Rules 1-3 are evidence/cycle-27/gate/05-reverse.py unchanged; rules 4 and 5 are added here (M-05 step (1a)).
#   1. `.<ACCESSOR>(@kernel.Cap::mint())` -> `.storage`   (newlines and a trailing comma inside the parentheses allowed)
#   2. drop every `@kernel.Cap::mint()` argument together with the comma and whitespace that follow it
#   3. only in the three root test files that used the facade re-export at the baseline:
#      `@driver.with_transaction(` -> `@axiom.with_transaction(`
#   4. test-support writer -> Controller: `.test_writer(@test_support.TestCap::mint()).<M>(` -> `.<M>(`
#      for M one of the seven direct-write method names (whitespace and newlines between the tokens allowed).
#   5. ManagedRuntime receivers, only in the files of MR_FILES (the baseline test files that call a ManagedRuntime
#      direct-write forward): `.controller.test_writer(@test_support.TestCap::mint()).<M>(` -> `.<M>(`.
#      Rule 5 runs before rule 4, so in these files rule 4 never sees this form.
#      Preconditions (checked by rule5-preconditions.sh): MR_FILES is disjoint from the baseline test files that
#      contain `.controller.<M>(`, and `.controller.test_writer(` / `.test_writer(` occur 0 times in the baseline.
# Nothing else is rewritten. Paths are taken relative to the current directory.
# Usage: python3 -I reverse.py [--no-rule5 | --rule5-everywhere] FILE...
#   (the two flags exist only for the negative controls of M-05 step (1a))
import re, sys

ACCESSOR = 'storage'
FACADE_FILES = {
    'src/facade_test.mbt',
    'src/mesh_reference_archetype_test.mbt',
    'src/v2_routing_realtime_hierarchy_e2e_test.mbt',
}
MR_FILES = {
    'src/chained_external_process_test.mbt',
    'src/external_process_coownership_facade_test.mbt',
    'src/facade_test.mbt',
    'src/v21_codec_and_rich_read_facade_test.mbt',
    'src/v21_erase_subject_rsm_ep_test.mbt',
    'src/v21_record_reader_and_policy_test.mbt',
    'README.mbt.md',
}
METHODS = r'(?=(?:create_fact|create_facts_batch|update_fact|delete_fact|create_relation|update_relation|delete_relation)\s*\()'
WRITER = r'\.\s*test_writer\(\s*@test_support\.TestCap::mint\(\),?\s*\)\s*\.\s*'

args = sys.argv[1:]
mode = 'normal'
if args and args[0] in ('--no-rule5', '--rule5-everywhere'):
    mode = args.pop(0)

for p in args:
    s = open(p).read()
    t = re.sub(r'\.' + re.escape(ACCESSOR) + r'\(\s*@kernel\.Cap::mint\(\),?\s*\)', '.storage', s)
    t = re.sub(r'@kernel\.Cap::mint\(\),\s*', '', t)
    t = re.sub(r'@kernel\.Cap::mint\(\)', '', t)
    if p in FACADE_FILES:
        t = t.replace('@driver.with_transaction(', '@axiom.with_transaction(')
    if (p in MR_FILES and mode == 'normal') or mode == '--rule5-everywhere':
        t = re.sub(r'\.\s*controller\s*' + WRITER + METHODS, '.', t)
    t = re.sub(WRITER + METHODS, '.', t)
    if t != s:
        open(p, 'w').write(t)
