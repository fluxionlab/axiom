#!/usr/bin/env python3
# The acceptor's own variants of the rule that a mapping owns all its parts.  usage (repository root): variant2.py <name>
import sys
T = 'src/storage/table_map.mbt'
V = {
 'B1-values-of-in-shallow': [('        In(values) => In(values.map(own_json))', '        In(values) => In(values.copy())')],
 'B2-values-of-not-in': [('        NotIn(values) => NotIn(values.map(own_json))', '        NotIn(_) => op')],
 'B3-under-not': [('    Not(inner) => Not(own_bool_exp(inner))', '    Not(_) => exp')],
 'B4-branches-of-if': [('        then_expr=own_scalar_expr(then_expr),\n        else_expr=own_scalar_expr(else_expr),', '        then_expr~,\n        else_expr~,')],
 'B5-inside-an-object': [('        own.set(name, own_json(field))', '        own.set(name, field)')],
 'B6-made-twice-the-same': [('  for i, spec in indexes {\n    indexes[i] =', '  for i, spec in indexes {\n    if i > 0 { continue }\n    indexes[i] =')],
 'B7-coalesce-shallow': [('    Coalesce(items) => Coalesce(items.map(own_scalar_expr))', '    Coalesce(items) => Coalesce(items.copy())')],
 'B8-value-of-ne': [('        Ne(value) => Ne(own_json(value))', '        Ne(_) => op')],
}
s = open(T).read()
for a, b in V[sys.argv[1]]:
    if s.count(a) != 1: sys.exit(f'{sys.argv[1]}: {s.count(a)} places')
    s = s.replace(a, b)
open(T, 'w').write(s)
