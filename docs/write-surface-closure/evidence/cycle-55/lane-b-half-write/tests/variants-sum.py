"""How many blocks each variant turns red, by target; those that turn none.  usage: variants-sum.py < variants.txt"""
import re, sys
red, odd = {}, []
for l in sys.stdin:
    m = re.match(r'== (\S+) (native|js) (\S+): (.*)', l)
    if m:
        f = re.search(r'failed: (\d+)', m[4]); d = red.setdefault(m[1], {'native': 0, 'js': 0})
        if f and 'Total tests: 0,' not in m[4]: d[m[2]] += int(f[1])
        else: odd.append(l.strip())
    elif l.strip() and not l.startswith(('     ', '#')): odd.append(l.strip())
print(f'variants {len(red) - 1}; red on both {sum(1 for v in red.values() if v["native"] and v["js"])}')
print('red on neither or on one only:', {k: v for k, v in red.items() if not (v['native'] and v['js'])})
print('\n'.join(odd))
