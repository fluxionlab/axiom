#!/usr/bin/env python3
"""Call sites of the functions that ask one of the five rules of D-19 (review c54, N-140).

usage: rule_sites.py <root of a checkout>
Prints: group, enclosing function, file, line numbers, rule functions called there. One row per enclosing function.
Listed are the functions where a rule reads its input. What only passes on a finished set of secret values
(sanitize_*, redact_json_*) is not: its set comes from one of the functions listed, or from the caller. Of the public
functions only OutboxEngine::fail_outbox stores text cleaned with a set the caller gives, and it is listed for its own call;
the public sanitize_* are synchronous and return what they clean. A call from one rule function
to another is left out, the outer one has its own row. Test files are left out.
"""
import re, sys, pathlib
RULES = [
  ('derived-guard', r'\bcheck_(action_create|action_update|write|delete|relation_write|relation_delete)'),
  ('write-owner', r'\b(authorize_computation_write|authorize_write|authorize_output_write|authorize_rebuild_write|own_state_key)'),
  # refusals written out in place, not through a function of the rule
  ('write-owner', r'\braise (@runtime\.)?RuntimeError::DerivedFieldWriteForbidden'),
  ('approval', r'\b(validate_approved_diff|validate_approved_diff_pure|resolve_setup_acceptance)'),
  ('sequence', r'\bof_sequence'),
  ('secret', r'\b(collect_\w*secret\w*|append_record_secret_values|redact_equi_join_lookups|redact_related_record|'
             r'redact_secret_columns_from_records|redact_single_record_secrets|redact_mutation_events|'
             r'redact_interaction_context_secrets|is_property_path_secret)'),
]
DEF = re.compile(r'^\s*(?:pub(?:\([a-z]+\))? )?(?:impl .*? with )?(?:async )?fn(?:\[[^\]]*\])? ?([\w:]+)')
root = pathlib.Path(sys.argv[1]) / 'src'
rows = {}
for f in sorted(root.rglob('*.mbt')):
    if f.name.endswith(('_test.mbt', '_wbtest.mbt')) or 'write_model_prototype' in f.parts: continue
    fn = '?'
    for n, line in enumerate(f.read_text().split('\n'), 1):
        code = line.split('//')[0]
        m = DEF.match(code) if not line.startswith(' ') else None
        if m: fn = m.group(1); code = code[m.end():]
        if any(re.fullmatch(r.replace(r'\b', ''), fn.split('::')[-1]) for _, r in RULES): continue
        for g, r in RULES:
            for c in re.finditer(r + r'\(', code):
                k = (g, fn, str(f.relative_to(root.parent)))
                rows.setdefault(k, ([], set())); rows[k][0].append(n); rows[k][1].add(c.group(0)[:-1])
order = list(dict.fromkeys(g for g, _ in RULES))
for (g, fn, p), (ls, cs) in sorted(rows.items(), key=lambda x: (order.index(x[0][0]), x[0][2], x[1][0][0])):
    print('\t'.join([g, fn, p, ','.join(map(str, ls)), ' '.join(sorted(cs))]))
