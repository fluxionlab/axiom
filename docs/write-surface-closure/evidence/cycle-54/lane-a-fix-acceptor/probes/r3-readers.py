"""The acceptor's own reverse check of the population of rule-sites.tsv: which functions read the data the rules decide by, other than secrecy.
usage: python3 -I r3-readers.py <checkout root> <rule-sites.tsv>"""
import re, sys, pathlib
DEF = re.compile(r'^(?:pub(?:\([a-z]+\))? )?(?:impl .*? with )?(?:async )?fn(?:\[[^\]]*\])? ?([\w:]+)')
FACT = {'guard data': r'\.(derived_entities|derived_relations|derived_fields|co_owned_guard_cols)\b', 'guard calls': r'\bcheck_(action_create|action_update|write|delete|relation_write|relation_delete)\(',
        'personal data': r'\bpii_bindings\b|\bpii_bindings_for_subject\(|\bbuild_subject_pii_maps\(', 'approval': r'\b(approved_diff|accept_model_hashes)\b', 'sequence': r'\bof_sequence\('}
table = {}
for l in open(sys.argv[2]):
    c = l.split('\t')
    if len(c) > 3: table.setdefault(c[1], set()).add(c[0])
root = pathlib.Path(sys.argv[1]); out = {}
for f in sorted((root / 'src').rglob('*.mbt')):
    if f.name.endswith(('_test.mbt', '_wbtest.mbt')) or 'write_model_prototype' in f.parts: continue
    fn = '?'
    for n, line in enumerate(f.read_text().split('\n'), 1):
        code = line.split('//')[0]; m = DEF.match(code)
        if m: fn = m.group(1); code = code[m.end():]
        for g, r in FACT.items():
            if re.search(r, code): out.setdefault((g, fn, str(f.relative_to(root))), []).append(n)
for (g, fn, p), ls in sorted(out.items()): print(g, fn, f'{p}:{",".join(map(str, ls[:6]))}', 'in the table' if fn in table else '-', sep='\t')
