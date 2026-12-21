import sys, os, json, re
D = sys.argv[1]
sys.path.insert(0, D)
import classified as c
os.makedirs(os.path.join(D, 'classified.d'), exist_ok=True)
steps = []
for g in c.GROUPS:
    if g[0] not in steps: steps.append(g[0])
# shard key: step, except M-03 step (4) split by batch prefix of the group key
def shard_of(g):
    if g[0] == 'M-03 第 (4) 步':
        return 'm03-4-' + ('cal' if g[1] == '首批校准' else g[1][0].lower())
    return 'm02-' + re.sub(r'\D', '', g[0].split('第')[1])
order = []
sh = {}
for g in c.GROUPS:
    k = shard_of(g)
    if k not in sh: sh[k] = {'groups': [], 'rows': {}}; order.append(k)
    sh[k]['groups'].append(list(g))
gkey = {g[1]: shard_of(g) for g in c.GROUPS}
for rid, v in c.ROWS.items():
    sh[gkey[v[0]]]['rows'][rid] = list(v)
for i, k in enumerate(order):
    json.dump(sh[k], open(os.path.join(D, 'classified.d', f'{i:02d}-{k}.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
    print(f'{i:02d}-{k}', len(sh[k]['groups']), 'groups', len(sh[k]['rows']), 'rows')
