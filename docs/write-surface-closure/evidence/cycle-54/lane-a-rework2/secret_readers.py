#!/usr/bin/env python3
"""Checks the population of rule_sites.py (review c54) from the other end: which functions read a fact about secrecy or an approval at all.

usage: secret_readers.py <root of a checkout> <rule-sites.tsv>
A fact about secrecy is read where the text is `redacted_secret_columns`, `redacted_payload_items` (both compiled from the declared
sensitivity), `is_secret(`, `FieldSensitivity::Secret`, `.sensitivity` or `pii_target(`. Prints per reading function: group, function,
file, lines, and what it is to the table: `rule` (its name is one rule_sites.py looks for), `row` (it has a row, whichever way it got there), else `NEITHER` with
the functions that call it. Group approval: the functions of src/migration whose name has `approved` or that call one of those, with the
arguments they are called with.
"""
import re, sys, pathlib
root = pathlib.Path(sys.argv[1]); table = {(l.split('\t')[0].split('（')[0], *l.split('\t')[1:3]) for l in open(sys.argv[2])}
RULE = re.compile(r'collect_\w*secret\w*|append_record_secret_values|redact_equi_join_lookups|redact_related_record|redact_secret_columns_from_records|'
                  r'redact_single_record_secrets|redact_mutation_events|redact_interaction_context_secrets|is_property_path_secret')
FACT = re.compile(r'\bredacted_secret_columns\b|\bredacted_payload_items\b|\bis_secret\(|FieldSensitivity::Secret|\.sensitivity\b|\bpii_target\(')
DEF = re.compile(r'^\s*(?:pub(?:\([a-z]+\))? )?(?:impl .*? with )?(?:async )?fn(?:\[[^\]]*\])? ?([\w:]+)')
facts, calls, bodies = {}, {}, {}
for f in sorted((root / 'src').rglob('*.mbt')):
    if f.name.endswith(('_test.mbt', '_wbtest.mbt')) or 'write_model_prototype' in f.parts: continue
    fn, p = None, str(f.relative_to(root))
    for n, line in enumerate(f.read_text().split('\n'), 1):
        code = re.sub(r'"(?:[^"\\]|\\.)*"', '""', line.split('//')[0])
        if line.startswith('///|'): fn = None
        m = DEF.match(code) if not line.startswith(' ') else None
        if m: fn = m.group(1); code = code[m.end():]
        if fn is None: continue
        if FACT.search(code): facts.setdefault((fn, p), []).append(n)
        for c in set(re.findall(r'([a-z_]\w*)\(', code)): calls.setdefault(c, {}).setdefault((fn, p), []).append(n)
for (fn, p), ls in sorted(facts.items(), key=lambda x: (x[0][1], x[1][0])):
    last = fn.split('::')[-1]
    what = 'rule' if RULE.fullmatch(last) else 'row' if ('secret', fn, p) in table else 'NEITHER\t' + ' '.join(
        sorted(f'{q.split("/")[-1]}:{g}:{",".join(map(str, l))}' for (g, q), l in calls.get(last, {}).items() if (g, q) != (fn, p)))
    print('\t'.join(['secret', fn, p, ','.join(map(str, ls)), what]))
for c in sorted(calls):
    if 'approved' not in c: continue
    for (g, q), l in sorted(calls[c].items(), key=lambda x: (x[0][1], x[1][0])):
        text = (root / q).read_text().split('\n')
        for n in l:
            t = ' '.join(x.strip() for x in text[n - 1:n + 14]); i = t.index(c + '('); d = 0
            for j in range(i + len(c), len(t)):
                d += t[j] in '([{'; d -= t[j] in ')]}'
                if d == 0: break
            print('\t'.join(['approval', c, q, f'{n} in {g}', t[i + len(c):j + 1]]))
