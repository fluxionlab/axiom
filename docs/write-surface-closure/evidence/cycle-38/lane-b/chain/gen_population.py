#!/usr/bin/env python3
# One-off generator for docs/write-surface-closure/population.md (M-02 step 1). Not a gate, not maintained.
# M-04 step (2a0) copy (evidence/cycle-38/lane-b/chain/): run on a tree other than 0a81e35 with OLD_ROOT set, it carries
# every 0a81e35 position constant (storage-site judgements, the two scheduler-source rows, OWNER_ATTACH, the row-id pins
# of row-ids.tsv) to the tree by poslib.PosMap; a row id pins by (symbol, carried position) and else by symbol when the
# symbol is unique among the pins. With NEWTREE=1 it skips the locked classifications (calibration.py, classified.py:
# keyed to the population rows) and reports instead of asserting: ids of row-ids.tsv without a row (#gone-id) and
# rows without a pinned id (#new-row). Only --view is meaningful then. Without OLD_ROOT the map is the identity.
# Inputs are the raw outputs of the derivation commands listed in the document (section 1); it only
# joins them, numbers the rows and writes the tables. Run from the repository root:
#   python3 -B gen_population.py <data-dir> > docs/write-surface-closure/population.md
#   python3 -B gen_population.py <data-dir> --view > <file>   (row tables without the 归类 / 依据 columns)
import sys, os, re, subprocess, collections
DATA = sys.argv[1]
VIEW = '--view' in sys.argv[2:]
sys.path.insert(0, os.environ.get('ARCH_DERIVE', 'docs/write-surface-closure/evidence/cycle-6/derive'))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import wsc_pop
import handle_types
NEWTREE = os.environ.get('NEWTREE') == '1'
if os.environ.get('OLD_ROOT'):
    import poslib
    _PM = poslib.PosMap(os.environ['OLD_ROOT'], '.')
    def P(loc):
        p, n = loc.rsplit(':', 1)
        r, why = _PM.map(p, int(n))
        if r is None:
            print(f'#position-not-carried {loc} ({why})', file=sys.stderr)
            return loc + '?'
        return f'{p}:{r}'
else:
    def P(loc):
        return loc

def rd(name):
    return [l.rstrip('\n').split('\t') for l in open(os.path.join(DATA, name), encoding='utf-8') if l.strip() and not l.startswith('#')]

def gg(pattern, *paths):
    out = subprocess.run(['git', 'grep', '-n', '-E', pattern, 'HEAD', '--'] + list(paths), capture_output=True, text=True).stdout
    return [l[len('HEAD:'):] for l in out.split('\n') if l]

NT = [':!*_test.mbt', ':!*_wbtest.mbt']
dcache = {}
def encl(path, ln):
    if path not in dcache:
        dcache[path] = wsc_pop.decls(path)
    best = None
    for d in dcache[path]:
        if d[0] <= ln: best = d
        else: break
    return best

def pkg_of(path):
    parts = path.split('/')
    return parts[1] if len(parts) > 2 else '(root)'

# ---------------------------------------------------------------- storage sites (vi)
NONDML_EXEC = {'src/storage/er_storage.mbt:559': 'DDL', 'src/storage/er_storage.mbt:569': 'DDL', 'src/storage/er_storage.mbt:581': 'DDL',
               'src/storage/er_storage.mbt:596': 'DDL', 'src/storage/er_storage.mbt:612': 'DDL（CREATE SEQUENCE）',
               'src/storage/global_state.mbt:37': 'DDL', 'src/storage/idempotency.mbt:81': 'DDL',
               'src/storage/er_storage.mbt:2534': '会话设置（hnsw 迭代扫描）', 'src/storage/rich_queries.mbt:1621': '会话设置（hnsw 迭代扫描）'}
DML_QUERY_ST = set('src/storage/atomic.mbt:228 src/storage/atomic.mbt:303 src/storage/atomic.mbt:383 src/storage/atomic.mbt:555 src/storage/atomic.mbt:620 src/storage/atomic.mbt:667 src/storage/concurrency_primitives.mbt:247 src/storage/concurrency_primitives.mbt:387 src/storage/concurrency_primitives.mbt:698 src/storage/concurrency_primitives.mbt:1060 src/storage/concurrency_primitives.mbt:1405 src/storage/concurrency_primitives.mbt:1725 src/storage/concurrency_primitives.mbt:1840 src/storage/er_storage.mbt:2900 src/storage/er_storage.mbt:3084 src/storage/er_storage.mbt:3966'.split())
SEQ_QUERY_ST = {'src/storage/er_storage.mbt:269': '序列 nextval', 'src/storage/er_storage.mbt:320': '序列 nextval',
                'src/storage/er_storage.mbt:378': '序列 setval（转发闭包）', 'src/storage/er_storage.mbt:621': '序列 setval（转发闭包）'}
NONDML_EXEC = {P(k): v for k, v in NONDML_EXEC.items()}
DML_QUERY_ST = {P(k) for k in DML_QUERY_ST}
SEQ_QUERY_ST = {P(k): v for k, v in SEQ_QUERY_ST.items()}
st_exec = gg(r'\.execute\(|::execute\(', 'src/storage/*.mbt', ':!src/storage/*_test.mbt', ':!src/storage/*_wbtest.mbt')
st_query = gg(r'\.query\(|::query\(', 'src/storage/*.mbt', ':!src/storage/*_test.mbt', ':!src/storage/*_wbtest.mbt')
st_sites = []
for l in st_exec:
    p, n = l.split(':')[:2]; k = f'{p}:{n}'
    st_sites.append((k, 'execute', NONDML_EXEC.get(k, 'DML')))
for l in st_query:
    p, n = l.split(':')[:2]; k = f'{p}:{n}'
    v = 'DML（… RETURNING）' if k in DML_QUERY_ST else SEQ_QUERY_ST.get(k, '读')
    st_sites.append((k, 'query', v))

W = set()
for e in rd('storage-edges.tsv'):
    if e[2].startswith('src/storage/') and e[4] == 'pub':
        W.add((e[2], e[3]))
for s in rd('storage-seeds.tsv'):
    d = encl(s[0], int(s[1]))
    if d[2] == 'pub':
        W.add((f'{s[0]}:{s[1]}', s[2]))
W = sorted(W, key=lambda x: x[1])
Wnames = set(n for _, n in W)
nondml_pub = set()
for e in rd('storage-nondml-edges.tsv'):
    if e[2].startswith('src/storage/') and e[4] == 'pub' and e[3] not in Wnames:
        nondml_pub.add((e[2], e[3]))
for s in rd('storage-nondml-seeds.tsv'):
    d = encl(s[0], int(s[1]))
    if d[2] == 'pub' and s[2] not in Wnames:
        nondml_pub.add((f'{s[0]}:{s[1]}', s[2]))
nondml_pub = sorted(nondml_pub, key=lambda x: x[1])

# ---------------------------------------------------------------- sink sites outside storage (i)
s12 = rd('sites-s12.tsv')
s3 = rd('sites-s3.tsv')
s4 = rd('sites-s4.tsv')
out_sites = [(a, b) for a, b in s12] + [(a, b) for a, b in s3] + [(a, b) for a, b in s4]

# ---------------------------------------------------------------- graph
nodes = {}
for s in rd('sink-encl.tsv'):
    nodes[f'{s[0]}:{s[1]}'] = {'name': s[2], 'vis': s[3], 'kind': s[4], 'how': 'sink'}
for s in rd('trait-seeds.tsv'):
    k = f'{s[0]}:{s[1]}'
    if k not in nodes:
        d = encl(s[0], int(s[1]))
        nodes[k] = {'name': d[1], 'vis': d[2], 'kind': d[3], 'how': 'trait-dispatch'}
callers = collections.defaultdict(set)
callees = collections.defaultdict(set)
for e in rd('all-edges2.tsv'):
    if e[2] not in nodes:
        nodes[e[2]] = {'name': e[3], 'vis': e[4], 'kind': e[5], 'how': 'caller'}
    if e[2] != e[0]:
        callers[e[0]].add(e[2]); callees[e[2]].add(e[0])
# direct sink labels per node
direct = collections.defaultdict(list)
for site, kind in out_sites:
    if kind.startswith('S4:query-read'):
        continue
    p, n = site.split(':')[:2]
    d = encl(p, int(n))
    direct[f'{p}:{d[0]}'].append(kind.split(':', 1)[1])
trait_inv = collections.defaultdict(set)
for s in rd('trait-seeds-raw.tsv'):
    trait_inv[f'{s[0]}:{s[1]}'].add('trait dispatch')

def is_terminal(k):
    v = nodes[k]
    return v['vis'] == 'pub' or v['kind'] in ('impl-method', 'using')

# root re-exports
reexp = collections.defaultdict(list)
for k, v in nodes.items():
    if v['kind'] == 'using':
        for c in callees[k]:
            reexp[c].append(k)

def reach_summary(k):
    labels = collections.Counter()
    seen = set(); stack = [k]
    while stack:
        x = stack.pop()
        if x in seen: continue
        seen.add(x)
        for lab in direct.get(x, []): labels[lab] += 1
        if x in trait_inv: labels['trait dispatch'] += 1
        stack.extend(callees.get(x, ()))
    return labels

def short(lbls):
    items = sorted(lbls.items(), key=lambda t: (-t[1], t[0]))
    s = ', '.join(f'{a}×{b}' for a, b in items[:4])
    if len(items) > 4: s += f' …(+{len(items)-4})'
    return s

TR = [k for k in nodes if is_terminal(k) and nodes[k]['kind'] != 'using']
TR.sort(key=lambda k: (pkg_of(k.split(':')[0]), k.split(':')[0], int(k.split(':')[1])))

def tr_symbol(k):
    v = nodes[k]
    return v['name']

# ---------------------------------------------------------------- hand-out (ii)
hx = rd('handout.tsv')
_ctl = subprocess.run("grep -nE '^[[:space:]]+[[:alnum:]_]+ : @?(runtime\\.)?Controller\\??$' src/pkg.generated.mbti src/*/pkg.generated.mbti", shell=True, capture_output=True, text=True).stdout.strip().split('\n')
for _l in _ctl:
    _f, _n, _t = _l.split(':', 2)
    _owner = None
    for _i, _x in enumerate(open(_f, encoding='utf-8').read().split('\n')[:int(_n)], 1):
        _m = re.match(r'^pub(\([a-z]+\))?\s+struct\s+(\w+)', _x)
        if _m: _owner = _m.group(2)
    hx.append([f'{_f}:{_n}', f'{_owner}.{_t.strip().split(" ")[0]}', 'public-field (Controller, P-4 (d))'])

def norm_sym(s):
    s = s.replace('trait ', '')
    return s

tr_names = collections.defaultdict(list)
for k in TR:
    tr_names[nodes[k]['name']].append(k)

# fold root-package duplicates of symbols that exist in another package
nonroot_hx = set(r[1] for r in hx if not r[0].startswith('src/pkg.generated.mbti'))
hx_rows, hx_folded = [], collections.defaultdict(list)
for r in hx:
    loc, sym, why = r[0], r[1], r[2]
    if loc.startswith('src/pkg.generated.mbti') and sym in nonroot_hx:
        hx_folded[sym].append(loc)
        continue
    hx_rows.append((loc, sym, why))

# ---------------------------------------------------------------- (iii)
iii_sched = gg(r'Scheduler::(new|build|from)[a-z_]*\(', 'src/*.mbt', *NT)
iii_reg = gg(r'\.register_computation\(|\.register_handle\(', 'src/*.mbt', *NT)
iii_mint = gg(r'Cap::mint\(\)', 'src/*.mbt', *NT)
iii_owner_raw = gg(r'active_owner[[:space:]]*=|active_owner~|with_owner_scope\(|active_owner[[:space:]]*:|^[[:space:]]*active_owner,', 'src/*.mbt', *NT)
iii_owner = [l for l in iii_owner_raw if not re.match(r'^[^:]+:[0-9]+:[ \t]*//', l)]
iii_handle_sig = subprocess.run("grep -nE '&(@runtime\\.)?ComputationHandle' src/pkg.generated.mbti src/*/pkg.generated.mbti", shell=True, capture_output=True, text=True).stdout.strip().split('\n')
iii_sched_pub = subprocess.run("grep -HnE '^pub (async )?fn Scheduler::' src/runtime/pkg.generated.mbti", shell=True, capture_output=True, text=True).stdout.strip().split('\n')

# ---------------------------------------------------------------- (iv)
variants = []
for enum, f in [('ComputationOutput', 'src/runtime/pkg.generated.mbti'), ('AsyncComputeOutcome', 'src/async_computations/pkg.generated.mbti'), ('AsyncReturnApplyResult', 'src/async_computations/pkg.generated.mbti')]:
    lines = open(f).read().split('\n'); inside = False
    for i, l in enumerate(lines, 1):
        if re.match(r'^pub\(all\) enum ' + enum + r' \{', l): inside = True; continue
        if inside and l.startswith('}'): inside = False; continue
        if inside: variants.append((f'{f}:{i}', enum, l.strip()))

# ---------------------------------------------------------------- (v)
v_lines = gg(r'def\.id([^a-z_]|$)|resolve_task_table_name\(|\.require_entry\(', 'src/async_computations/*.mbt', *NT)
v_groups = collections.OrderedDict()
for l in v_lines:
    p, n = l.split(':')[:2]
    d = encl(p, int(n))
    v_groups.setdefault((p, d[0], d[1], d[2], d[3]), []).append(int(n))

# ================================================================ assemble rows
rows = []  # dict(id, src, sym, loc, reach, cls, basis)
by_sym = {}
CAL = {}  # filled below by calibration

# Row ids are stable: a row keeps the id it had at the step commit (row-ids.tsv, keyed by symbol and location);
# a row without a pinned id takes the next number after the highest id of its section.
PINNED = {}
for _p in rd('row-ids.tsv'):
    PINNED[(_p[1], P(_p[2]))] = _p[0]
_PIN_SYM = collections.defaultdict(list)
for (_s, _l), _i in PINNED.items():
    _PIN_SYM[_s].append(_i)
_NEW_ROWS = []
def next_id(prefix):
    used = [int(r['id'].split('-')[1]) for r in rows if r['id'].startswith(prefix + '-')]
    used += [int(v.split('-')[1]) for v in PINNED.values() if v.startswith(prefix + '-')]
    return f'{prefix}-{max(used + [0]) + 1:03d}'
def add(prefix, src, sym, loc, reach, key=None):
    rid = PINNED.get((sym, loc))
    if rid is None and len(_PIN_SYM.get(sym, [])) == 1 and _PIN_SYM[sym][0] not in {x['id'] for x in rows}:
        rid = _PIN_SYM[sym][0]
    if rid is None or not rid.startswith(prefix + '-'):
        _NEW_ROWS.append((prefix, sym, loc))
    if rid is None or not rid.startswith(prefix + '-'):
        rid = next_id(prefix)
    r = {'id': rid, 'src': src, 'sym': sym, 'loc': loc, 'reach': reach, 'cls': '未归类', 'basis': ''}
    rows.append(r)
    by_sym[key or sym] = r
    return r

for k in TR:
    v = nodes[k]
    sym = v['name']
    lab = reach_summary(k)
    re_ = ''
    if k in reexp:
        re_ = '；根门面重导出（' + ', '.join(reexp[k]) + '）'
    how = {'sink': '直接含汇点', 'trait-dispatch': '经 trait 派发', 'caller': '经调用'}[v['how']]
    vis = '' if v['vis'] == 'pub' else '（非 pub 的 impl，经 trait 可达）'
    add('TR', '(i)', sym + vis, k, f'{how}；{short(lab)}{re_}')

def find_tr(sym):
    for r in rows:
        if r['id'].startswith('TR-') and r['sym'].split('（')[0] == sym:
            return r
    return None

hx_in_tr, hx_new = [], []
for loc, sym, why in hx_rows:
    r = find_tr(norm_sym(sym))
    fold = hx_folded.get(sym, [])
    note = ('；根门面同名重导出 ' + ', '.join(fold)) if fold else ''
    if r:
        r['reach'] += f'；交出句柄：{why}（{loc}）{note}'
        hx_in_tr.append((loc, sym, r['id']))
    else:
        rr = add('HX', '(ii)', sym, loc, f'交出句柄：{why}{note}')
        hx_new.append((loc, sym, rr['id']))

# (iii)
sc_new, sc_xref = [], []
def sc(loc, sym, what):
    r = find_tr(sym) or by_sym.get(sym)
    if r and r['id'].split('-')[0] in ('TR', 'HX'):
        r['reach'] += f'；(iii) {what}'
        sc_xref.append((loc, sym, r['id']))
        return r
    for rr in rows:
        if rr['id'].startswith('SC-') and rr['loc'] == loc:
            rr['reach'] += f'；{what}'
            return rr
    rr = add('SC', '(iii)', sym, loc, what)
    sc_new.append((loc, sym, rr['id']))
    return rr
for l in iii_sched:
    p, n = l.split(':')[:2]; d = encl(p, int(n))
    if l.split(':', 2)[2].lstrip().startswith('pub fn'):
        continue  # declarations, listed with the Scheduler methods below
    sc(f'{p}:{n}', f'调度器构造点（{d[1]} 内）', '调度器 handle 来源：唯一的非测试构造点，handle 列表来自 ComputationRegistry::resolve_schema_handles')
sc(P('src/runtime/protocol.mbt:1337'), 'resolve_schema_handles 第 1 个来源（self.handles）', '调度器 handle 来源：直接注册的 handle（ComputationRegistry::register_handle），属主取 handle 自报 target()')
sc(P('src/runtime/protocol.mbt:1352'), 'resolve_schema_handles 第 2 个来源（build_handle_from_binding）', '调度器 handle 来源：工厂按 schema 绑定构造，属主取 handle 自报 target()')
for l in iii_reg:
    p, n = l.split(':')[:2]; d = encl(p, int(n))
    sc(f'{p}:{n}', f'{d[1]} 内的注册调用', '直接注册入口的非测试调用点：' + l.split(':', 2)[2].strip())
# A hit without its own pinned row is marked on the row of the same enclosing declaration; the private field
# declaration of active_owner is marked on the constructor row (it declares the field and sets nothing).
OWNER_ATTACH = {P('src/runtime/protocol.mbt:131'): (P('src/runtime/protocol.mbt:143'), '私有字段 `active_owner` 的声明，不是定属主的位置；字段私有，包外不可写，包内写它的位置是本节各行')}
owner_att = []
def _pinned_first(l):
    p, n = l.split(':')[:2]; d = encl(p, int(n))
    return 0 if (f'定属主位置（{d[1]}）', f'{p}:{n}') in PINNED else 1
for l in sorted(iii_owner, key=_pinned_first):
    p, n = l.split(':')[:2]; d = encl(p, int(n))
    loc, sym = f'{p}:{n}', f'定属主位置（{d[1]}）'
    text = '给计算上下文定属主：' + l.split(':', 2)[2].strip()
    if (sym, loc) not in PINNED:
        target = OWNER_ATTACH.get(loc, (None, None))[0]
        host = None
        for rr in rows:
            if rr['id'].startswith('SC-') and (rr['loc'] == target or (target is None and rr['sym'] == sym)):
                host = rr
                break
        if host is not None:
            note = OWNER_ATTACH.get(loc, (None, '同一声明内的另一处命中'))[1]
            host['reach'] += f'；另含 `{loc}`：{note}'
            owner_att.append((loc, host['id']))
            continue
    sc(loc, sym, text)
for l in iii_handle_sig:
    f, n, rest = l.split(':', 2)
    m = re.match(r'^pub (async )?fn(\[[^\]]*\])? ([\w:]+)|^pub type (\w+)', rest)
    sym = (m.group(3) or 'type ' + m.group(4)) if m else rest[:40]
    if f == 'src/pkg.generated.mbti':
        # root re-exports of computations/runtime symbols
        other = [x for x in iii_handle_sig if not x.startswith('src/pkg.generated.mbti') and (sym.replace('type ', '') in x)]
        if other:
            continue
    sc(f'{f}:{n}', sym, '签名含 &ComputationHandle（D-11）')
for l in iii_sched_pub:
    f, n, rest = l.split(':', 2)
    sym = re.match(r'^pub (async )?fn ([\w:]+)', rest).group(2)
    sc(f'{f}:{n}', sym, 'Scheduler 的公开方法（D-11）')

# (iv)
for loc, enum, var in variants:
    add('OV', '(iv)', f'{enum}::{var}', loc, '计算交给内核应用的输出变体（D-13、R-10）')

# (v)
ad_new, ad_xref = [], []
for (p, dl, name, vis, kind), lines in v_groups.items():
    what = '异步定义的 id / 任务表名使用点：' + ', '.join(f'{p}:{x}' for x in lines)
    r = find_tr(name)
    if r:
        r['reach'] += f'；(v) {what}'
        ad_xref.append((name, r['id']))
        continue
    if vis != 'pub' and kind == 'fn':
        rr = add('AD', '(v)', f'{name}（非 pub）', f'{p}:{dl}', what)
        ad_new.append((name, rr['id']))
        continue
    rr = add('AD', '(v)', name, f'{p}:{dl}', what)
    ad_new.append((name, rr['id']))

# (vi)
for loc, name in W:
    add('SW', '(vi)', name, loc, '存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query）')
for loc, name in nondml_pub:
    add('SN', '(vi) 旁注', name, loc, 'storage 包内只到达非 DML 的 execute（DDL 或会话设置）')

# ================================================================ M-02 step 4: derived sink and handle sets (section 0, 1 (ix)(x))
# Additive: the rows above keep their ids and their first five columns; a position of the second pass that is
# already a row (same location, or the same symbol) is listed in section 1 (x) and appendix D, never written
# into that row.
s5 = rd('sites-s5.tsv')
s5_sinks = [(a, b) for a, b in s5 if b in ('S5:put', 'S5:delete')]
s5_seeds = rd('s5-seeds.tsv')
s5_nodes, s5_term = {}, {}
for e in rd('s5-edges.tsv'):
    s5_nodes[e[2]] = (e[3], e[4], e[5])
for sd in s5_seeds:
    d = encl(sd[0], int(sd[1]))
    s5_nodes.setdefault(f'{sd[0]}:{sd[1]}', (d[1], d[2], d[3]))
row_by_loc = {r['loc']: r for r in rows}
for k, (name, vis, kind) in s5_nodes.items():
    if kind == 'using' or not (vis == 'pub' or kind == 'impl-method'):
        continue
    s5_term[k] = (name, kind, row_by_loc[k]['id'] if k in row_by_loc else None)
s5_using = sorted(k for k, v in s5_nodes.items() if v[2] == 'using')
s5_impl_methods = sorted(set(v[0].split(' :: ')[1] for v in s5_term.values() if v[1] == 'impl-method'))
hxd = rd('handout-derived.tsv')
old_lines = set(tuple(r) for r in rd('handout.tsv'))
hxd_new = [r for r in hxd if tuple(r) not in old_lines]
hxd_missing_old = [r for r in old_lines if list(r) not in hxd]
nonroot_hxd = set(r[1] for r in hxd_new if not r[0].startswith('src/pkg.generated.mbti'))
def row_of_sym(sym):
    for rr in rows:
        if rr['sym'].split('（')[0] == sym:
            return rr
    return None
x_rows, x_xref, x_fold = [], [], []
for loc, sym, why in hxd_new:
    if loc.startswith('src/pkg.generated.mbti') and sym in nonroot_hxd:
        x_fold.append((loc, sym))
        continue
    hit = row_by_loc.get(loc) or row_of_sym(norm_sym(sym))
    if hit is not None:
        x_xref.append((loc, sym, why, hit['id']))
        continue
    rr = add('HX', '(x)', sym, loc, f'交出句柄：{why}（按派生的句柄基础集，第 1 节 (x)）')
    x_rows.append((loc, sym, why, rr['id']))
    row_by_loc[loc] = rr
# hand-out rows that hand a blob store out (the accessors named by design D-16)
blob_rows = [r for r in x_rows if re.search(r'-> &(@storage\.)?ExternalBlobStore', open(r[0].split(':')[0], encoding='utf-8').read().split('\n')[int(r[0].split(':')[1]) - 1])]

# ================================================================ review c10 follow-up: rebinding (section 1 (xii); contract 1 改绑)
# Additive, like (x): a node of the rebinding closure that is already a row is listed in appendix E, never written into it.
rb_sites = rd('rebind-sites.tsv')
rb_seeds = rd('rebind-seeds.tsv')
rb_edges = rd('rebind-edges.tsv')
rb_reach = collections.defaultdict(set)          # declaration loc -> rebinding sites it reaches
for site, kind, why in rb_sites:
    if kind.startswith('REBIND:'):
        d = encl(site.split(':')[0], int(site.split(':')[1]))
        rb_reach[f"{site.split(':')[0]}:{d[0]}"].add((site, kind.split(':')[1]))
rb_nodes = {}
for sd in rb_seeds:
    d = encl(sd[0], int(sd[1]))
    rb_nodes[f'{sd[0]}:{sd[1]}'] = (d[1], d[2], d[3])
changed = True
while changed:
    changed = False
    for e in rb_edges:
        rb_nodes.setdefault(e[2], (e[3], e[4], e[5]))
        before = len(rb_reach[e[2]])
        rb_reach[e[2]] |= rb_reach[e[0]]
        changed |= len(rb_reach[e[2]]) != before
rb_rows, rb_xref = [], []
for k in sorted(rb_nodes, key=lambda k: (k.split(':')[0], int(k.split(':')[1]))):
    name, vis, kind = rb_nodes[k]
    if kind == 'using' or not (vis == 'pub' or kind == 'impl-method'):
        continue
    if k in row_by_loc:
        rb_xref.append((k, name, row_by_loc[k]['id']))
        continue
    reach = '改绑：' + '；'.join(f'字段 `{f}`（`{st}`）' for st, f in sorted(rb_reach[k])) + '（第 1 节 (xii)）'
    rr = add('HX', '(xii)', name, k, reach)
    rb_rows.append((k, name, rr['id']))
    row_by_loc[k] = rr
# trait dispatch into the two impl-method seeds (on_setup): enclosing declarations of the non-test dispatch sites
# ($D/rebind-dispatch.tsv); they are (i)-6 trait seeds, so their upward closure is the 3.1 closure (all-edges2.tsv).
rb_dispatch = rd('rebind-dispatch.tsv')
for site, name, vis, kind, dl in rb_dispatch:
    k = f"{site.split(':')[0]}:{dl}"
    if k in row_by_loc and all(x[0] != k for x in rb_xref):
        rb_xref.append((k, name, row_by_loc[k]['id']))
rb_dispatch_missing = [d for d in rb_dispatch if f"{d[0].split(':')[0]}:{d[4]}" not in row_by_loc]
if NEWTREE:
    for _d in rb_dispatch_missing:
        print('#rebind-dispatch-without-row ' + '\t'.join(_d), file=sys.stderr)
else:
    assert not rb_dispatch_missing, rb_dispatch_missing

# ================================================================ calibration (set by caller module)
import calibration
if not NEWTREE:
    calibration.apply(rows)
# rows classified by the group steps (M-02 step 2 onward), keyed by row id
import classified
if not NEWTREE:
    classified.apply(rows)

# ================================================================ output
def esc(s):
    return s.replace('|', '\\|')

total = len(rows)
uncl = sum(1 for r in rows if r['cls'] == '未归类')
counts = collections.Counter(r['id'].split('-')[0] for r in rows)
ORDER = ['TR', 'HX', 'SC', 'OV', 'AD', 'SW', 'SN']
rows.sort(key=lambda r: (ORDER.index(r['id'].split('-')[0]), int(r['id'].split('-')[1])))
missing = set(PINNED.values()) - set(r['id'] for r in rows)
if NEWTREE:
    for _m in sorted(missing):
        print('#gone-id ' + _m + '\t' + next(s for (s, l), i in PINNED.items() if i == _m), file=sys.stderr)
    for _x in _NEW_ROWS:
        print('#new-row ' + '\t'.join(_x), file=sys.stderr)
    for _i, _c in collections.Counter(r['id'] for r in rows).items():
        if _c > 1:
            print(f'#duplicate-id {_i} x{_c}', file=sys.stderr)
else:
    assert not missing, sorted(missing)
cur = None
SEC = {'TR': '### 3.1 (i) 汇点追踪到的公开符号', 'HX': '### 3.2 (ii) 交出句柄、且不在 3.1 的公开符号（两路差集补行）', 'SC': '### 3.3 (iii) 调度器 handle 来源、定属主位置、签名含 handle 的符号与 Scheduler 公开方法中不在前两节的', 'OV': '### 3.4 (iv) 计算输出变体', 'AD': '### 3.5 (v) 异步定义的 id 与任务表名使用点中不在前几节的', 'SW': '### 3.6 (vi) 存储写方法（机械派生的一组）', 'SN': '### 3.7 (vi) 旁注：storage 包内只到达非 DML execute 的公开方法'}
def tables(view):
    cur = None
    for r in rows:
        p = r['id'].split('-')[0]
        if p != cur:
            cur = p
            print('\n' + SEC[p] + '\n')
            if view:
                print('| 编号 | 来源 | 符号 | 位置 | 到达的汇点 / 交出的句柄 |')
                print('|---|---|---|---|---|')
            else:
                print('| 编号 | 来源 | 符号 | 位置 | 到达的汇点 / 交出的句柄 | 归类 | 依据 |')
                print('|---|---|---|---|---|---|---|')
        if view:
            print(f"| {r['id']} | {r['src']} | `{esc(r['sym'])}` | `{r['loc']}` | {esc(r['reach'])} |")
        else:
            print(f"| {r['id']} | {r['src']} | `{esc(r['sym'])}` | `{r['loc']}` | {esc(r['reach'])} | {r['cls']} | {esc(r['basis'])} |")
if VIEW:
    print('# 写入口人口：无归类视图（REQ-01）\n')
    print('由 `python3 -B docs/write-surface-closure/evidence/cycle-6/derive/gen_population.py docs/write-surface-closure/evidence/cycle-6/derive --view` 生成。'
          '行、编号、位置与「到达的汇点 / 交出的句柄」与 `docs/write-surface-closure/population.md` 第 3 节相同，不含「归类」「依据」两栏；'
          '派生命令、计数与附录见 `population.md`。供验收者先写下自己的裁定。\n')
    print(f'共 {len(rows)} 行。\n')
    print('## 3. 行表')
    tables(True)
    sys.exit(0)
print(open(os.path.join(os.environ.get('ARCH_DERIVE', 'docs/write-surface-closure/evidence/cycle-6/derive'), 'population-head.tmpl'), encoding='utf-8').read().format(
    total=total, uncl=uncl, cal=total - uncl, n_nonmem=sum(1 for r in rows if r['cls'] == '非人口成员'), n_cal=total - uncl - len(classified.ids()), n_grp=len(classified.ids()),
    n_tr=counts['TR'], n_hx=counts['HX'], n_sc=counts['SC'], n_ov=counts['OV'], n_ad=counts['AD'], n_sw=counts['SW'], n_sn=counts['SN'],
    n_st_exec=len(st_exec), n_st_query=len(st_query), n_s12=len(s12), n_s3=len(s3), n_s4=len(s4),
    n_s4_dml=sum(1 for a, b in s4 if b.endswith('DML')), n_s4_pass=sum(1 for a, b in s4 if b.endswith('passthrough')), n_s4_read=sum(1 for a, b in s4 if b.endswith('read')),
    n_nodes=len(nodes), n_tr_pub=sum(1 for k in TR if nodes[k]['vis'] == 'pub'),
    n_hx_all=len(hx), n_hx_rows=len(hx_rows), n_hx_fold=sum(len(v) for v in hx_folded.values()), n_hx_in_tr=len(hx_in_tr), n_hx_new=len(hx_new),
    n_sched=len(iii_sched), n_reg=len(iii_reg), n_mint=len(iii_mint), n_owner=len(iii_owner), n_hsig=len(iii_handle_sig), n_spub=len(iii_sched_pub),
    n_sc_xref=len(sc_xref), n_owner_raw=len(iii_owner_raw), n_htypes=len(handle_types.fixpoint()), htypes_added='、'.join(f'`{t}`' for t in handle_types.fixpoint()[12:]), n_owner_att=len(owner_att), owner_att=', '.join(f'`{a}`→{b}' for a, b in owner_att), n_var=len(variants), n_v=len(v_lines), n_v_groups=len(v_groups), n_ad_xref=len(ad_xref),
    n_w=len(W), n_nondml=len(nondml_pub),
    n_a=len(TR), a_minus_b=len(TR) - len(hx_in_tr),
    n_s5_raw=len(s5), n_s5=len(s5_sinks), n_s5_put=sum(1 for a, b in s5_sinks if b == 'S5:put'), n_s5_del=sum(1 for a, b in s5_sinks if b == 'S5:delete'),
    n_s5_seeds=len(s5_seeds), n_s5_nodes=len(s5_nodes), n_s5_term=len(s5_term), n_s5_new=sum(1 for v in s5_term.values() if v[2] is None), n_s5_using=len(s5_using),
    s5_impl_methods='、'.join(f'`{m}`' for m in s5_impl_methods),
    n_dtypes=len(handle_types.derived_fixpoint()), n_hxd=len(hxd), n_hxd_new=len(hxd_new), n_hxd_missing=len(hxd_missing_old),
    n_x_rows=len(x_rows), n_x_xref=len(x_xref), n_x_fold=len(x_fold), x_first=(x_rows[0][3] if x_rows else '-'), x_last=(x_rows[-1][3] if x_rows else '-'),
    x_xref='、'.join(f'`{l}` `{s_}`→{i}' for l, s_, w, i in x_xref) or '无',
    blob_rows='、'.join(f'{i} `{s_}`' for l, s_, w, i in blob_rows),
    n_rb_sites=len(rb_sites), n_rb=sum(1 for a in rb_sites if a[1].startswith('REBIND:')), n_rb_not=sum(1 for a in rb_sites if a[1].startswith('NOT-REBIND:')),
    n_rb_seeds=len(rb_seeds), n_rb_disp=len(rb_dispatch), n_rb_disp_decl=len(set(f"{d[0].split(':')[0]}:{d[4]}" for d in rb_dispatch)), n_rb_edges=len(rb_edges), n_rb_rows=len(rb_rows), n_rb_xref=len(rb_xref),
    rb_rows='、'.join(f'{i} `{n}`' for k, n, i in rb_rows), rb_xref='、'.join(f'{i} `{n}`' for k, n, i in rb_xref) or '无',
    hx_new_total=len(x_rows) + len(rb_rows), hx_last=sorted([r['id'] for r in rows if r['id'].startswith('HX-')])[-1],
    erst_set_blob=next(i for k, n, i in rb_rows if n == 'ERStorage::set_blob_store'),
))
print('## 3. 行表\n')
print('字段：编号；来源类别；符号或位置；到达的汇点或交出的句柄；归类；依据。归类取 REQ-01 的五类之一、「非人口成员」（设计契约 1 B (5)、C 类；处置「不适用」，不计入未归类数）或「未归类」。\n')
tables(False)

print()
print(open(os.path.join(os.environ.get('ARCH_DERIVE', 'docs/write-surface-closure/evidence/cycle-6/derive'), 'population-tail.tmpl'), encoding='utf-8').read().format(
    cal_ids='、'.join(f"{r['id']}（`{r['sym']}`，{r['cls']}）" for r in rows if r['cls'] != '未归类' and r['id'] not in classified.ids()),
    grp_summary=classified.summary(), n_grp=len(classified.ids()), uncl=uncl))
# appendix: call sites
print('\n## 附录 A. 汇点调用点逐条登记\n')
print('每条：位置；类别；判定；所在声明。storage 包之外的行属于 (i)，storage 包之内的行属于 (vi)。所在声明到公开符号的边在证据 `evidence/cycle-6/derive/all-edges2.tsv`。\n')
print(f'### A.1 storage 包之外（{len(out_sites)} 条 = S1/S2 {len(s12)} + S3 {len(s3)} + S4 {len(s4)}）\n')
print('| 位置 | 类别 | 判定 | 所在声明 |')
print('|---|---|---|---|')
for site, kind in out_sites:
    p, n = site.split(':')[:2]
    d = encl(p, int(n))
    cat, ver = kind.split(':', 1)
    if cat == 'S1S2':
        cat = 'S2 助手' if not ver.startswith('ERStorage::') else 'S1 存储写方法'
        ver = ver
    elif cat == 'S3':
        ver = '汇点'
    else:
        ver = {'query-DML': '汇点（DML … RETURNING）', 'query-passthrough': '汇点（转发调用方的 SQL）', 'query-read': '非汇点（读）'}[ver]
    print(f'| `{p}:{n}` | {cat} | {ver} | `{d[1]}` |')
print(f'\n### A.2 storage 包之内（{len(st_sites)} 条 = execute {len(st_exec)} + query {len(st_query)}）\n')
print('| 位置 | 调用 | 判定 | 所在声明 |')
print('|---|---|---|---|')
for k, c, v in st_sites:
    p, n = k.split(':')
    d = encl(p, int(n))
    print(f'| `{k}` | {c} | {v} | `{d[1]}` |')

print(f'\n### A.3 大对象存储汇点 S5（{len(s5)} 条原始输出 = 汇点 {len(s5_sinks)} + 非汇点 {len(s5) - len(s5_sinks)}）\n')
print('第 1 节 (ix)-1 的命令的每一行。判定读该处的接收者：汇点的接收者都是经 `ensure_blob_store()` 或 `blob_store()` 取得的 `&ExternalBlobStore`。\n')
print('| 位置 | 类别 | 判定 | 所在声明 |')
print('|---|---|---|---|')
_S5V = {'S5:put': '汇点（`ExternalBlobStore::put`）', 'S5:delete': '汇点（`ExternalBlobStore::delete`）', 'S5:not-sink-definition': '非汇点（同名函数的定义行）',
        'S5:not-sink-other-receiver': '非汇点（接收者是 `AdmissionSnapshotView`，内存快照）', 'S5:not-sink-js-string': '非汇点（JS 源码字符串里的 `Set.delete`）'}
for site, kind in s5:
    p, n = site.split(':')[:2]
    d = encl(p, int(n))
    print(f'| `{p}:{n}` | S5 | {_S5V[kind]} | `{d[1]}` |')
print(f'\n## 附录 B. 两路对照的明细\n')
print(f'(ii) 的 {len(hx)} 行中，{sum(len(v) for v in hx_folded.values())} 行是根门面对他包同名符号的重导出，并入原行；其余 {len(hx_rows)} 行：{len(hx_in_tr)} 行同时在 3.1（B∩A，标在该行「交出句柄」处），{len(hx_new)} 行不在 3.1（B\\A，补成 3.2 的行）。')
print(f'3.1 的 {len(TR)} 行中 {len(TR) - len(hx_in_tr)} 行不在 (ii)（A\\B）：签名不交出句柄、经汇点追踪到达写汇点，留在 3.1。\n')
print('B∩A：' + '；'.join(f'`{s}`→{i}' for _, s, i in hx_in_tr) + '\n')

print(f'\n## 附录 C. S5 闭包里成行的声明\n')
print(f'第 1 节 (ix)-3 的闭包（`$D/s5-edges.tsv`）里公开声明与 impl 方法共 {len(s5_term)} 个，每个的位置都已是第 3 节某一行的位置；另有根门面 `pub using` {len(s5_using)} 个（{", ".join("`" + u + "`" for u in s5_using)}），按 (i) 的规则不另成行。本附录只列对应关系，不改这些行的任何一栏。\n')
print('| 位置 | 声明 | 行 |')
print('|---|---|---|')
for k in sorted(s5_term, key=lambda k: (ORDER.index(s5_term[k][2].split('-')[0]) if s5_term[k][2] else 99, int(s5_term[k][2].split('-')[1]) if s5_term[k][2] else 0)):
    name, kind, rid = s5_term[k]
    print(f'| `{k}` | `{esc(name)}` | {rid or "（无，新行）"} |')
print(f'\n## 附录 D. (x) 新增的交出位置\n')
print(f'`python3 -B $D/handout.py --derived` 的 {len(hxd)} 行里，不在 `$D/handout.tsv` 的 {len(hxd_new)} 行逐条如下；`handout.tsv` 的 {len(old_lines)} 行都在其中（缺 {len(hxd_missing_old)} 行）。\n')
print('| 位置 | 符号 | 交出 | 去向 |')
print('|---|---|---|---|')
for loc, sym, why in hxd_new:
    dest = [f'新行 {i}' for l, s_, w, i in x_rows if l == loc] + [f'已是 {i}，不改该行' for l, s_, w, i in x_xref if l == loc] + ['根门面重导出，并入原行' for l, s_ in x_fold if l == loc]
    print(f'| `{loc}` | `{esc(sym)}` | {why} | {dest[0]} |')
print(f'\n## 附录 E. (xii) 改绑点与闭包\n')
print(f'第 1 节 (xii)-2 的 {len(rb_sites)} 处赋值逐条如下（`$D/rebind-sites.tsv`）。\n')
print('| 位置 | 判定 | 字段 | 所在声明 | 理由 |')
print('|---|---|---|---|---|')
for site, kind, why in rb_sites:
    p_, n_ = site.split(':')
    d = encl(p_, int(n_))
    verdict = '改绑点' if kind.startswith('REBIND:') else '不是改绑点'
    print(f'| `{site}` | {verdict} | `{kind.split(":")[1]}` | `{esc(d[1])}` | {why} |')
print(f'\n闭包里成行的声明（公开声明或 impl 方法）：\n')
print('| 位置 | 声明 | 行 |')
print('|---|---|---|')
for k, n, i in rb_xref:
    print(f'| `{k}` | `{esc(n)}` | 已是 {i}，不改该行 |')
for k, n, i in rb_rows:
    print(f'| `{k}` | `{esc(n)}` | 新行 {i} |')
# appendix F: write-set table (M-02 step 7 rework, contract 1 C). The reach column is derived from
# storage-edges.tsv and writeset-edges.tsv; the object columns come from writeset.py.
import writeset
ws_down = collections.defaultdict(set)
for fn_ in ('storage-edges.tsv', 'writeset-edges.tsv'):
    for f_ in rd(fn_):
        if f_[2].startswith('src/storage/'):
            ws_down[f_[2]].add(f_[0])
ws_seed = {}
for fn_ in ('storage-seeds.tsv', 'writeset-seeds.tsv'):
    for p_, l_, n_ in (x[:3] for x in rd(fn_)):
        ws_seed[f'{p_}:{l_}'] = n_.replace('ERStorage::', '')
def ws_reach(loc):
    st, seen = [loc], {loc}
    while st:
        x = st.pop()
        for y in ws_down.get(x, ()):
            if y not in seen:
                seen.add(y)
                st.append(y)
    return sorted(ws_seed[s] for s in seen if s in ws_seed)
sw_rows = [r for r in rows if r['id'].startswith('SW-')]
ws_keys = [(r['sym'], r['id'], r['loc']) for r in sw_rows] + [(n_, 'S2', l_) for l_, n_ in writeset.S2]
assert sorted(k for k, _, _ in ws_keys) == sorted(writeset.W), sorted(set(writeset.W) ^ set(k for k, _, _ in ws_keys))
sw_loc = {r['sym']: r['loc'] for r in sw_rows}
print(f'\n## 附录 F. 写集表（契约 1 C 类，M-02 第 7 步返工）\n')
print(f'人口 3.6 的 {len(sw_rows)} 个存储写方法与 S2 的 {len(writeset.S2)} 个助手各一行，共 {len(ws_keys)} 行。派生方法与对象种类 K1–K13 见第 1 节 (xiii)。'
      '「到达的写声明」一栏由生成脚本从 `$D/storage-edges.tsv` 与 `$D/writeset-edges.tsv` 算出：DML 种子（(vi)-3）与 (xiii)-1 的四个非 DML 标记中，本方法经 storage 包内调用可达的那些；S2 助手取它所调用的存储方法的可达集。'
      '其余各栏写自源码。本表是派生，不是归类。\n')
print('| 方法 | 行 | 位置 | 到达的写声明（派生） | 点名的记录 | 除点名记录之外还写的对象 | 由谁决定 | 出处 |')
print('|---|---|---|---|---|---|---|---|')
for k_, i_, l_ in ws_keys:
    reach_ = ws_reach(sw_loc[writeset.S2_CALLS[k_]] if i_ == 'S2' else l_)
    named_, other_, by_, src_ = writeset.W[k_]
    print(f"| `{esc(k_)}` | {i_} | `{l_}` | {esc(', '.join(reach_))} | {esc(named_)} | {esc(other_)} | {esc(by_)} | {esc(src_)} |")
# appendix G: reverse check of source (B) (M-02 step 7 second rework, contract 1 C 「对象一栏怎样算穷尽」).
ws_sites = [(k, v) for k, c, v in st_sites if v.startswith('DML') or v.startswith('序列')]
assert set(k for k, v in ws_sites) == set(writeset.SITE), sorted(set(k for k, v in ws_sites) ^ set(writeset.SITE))
ws_site_decl = {}
for k_, v_ in ws_sites:
    p_, n_ = k_.split(':')
    ws_site_decl[k_] = f'{p_}:{encl(p_, int(n_))[0]}'
def ws_reach_locs(loc):
    st, seen = [loc], {loc}
    while st:
        x = st.pop()
        for y in ws_down.get(x, ()):
            if y not in seen:
                seen.add(y)
                st.append(y)
    return seen
def ws_text(k_, depth=0):
    named_, other_, by_, src_ = writeset.W[k_]
    t = named_ + ' ' + other_
    for ref in re.findall(r'(?:同|以及) `([^`]+)`', named_ + ' ' + other_):
        for cand in (ref, 'ERStorage::' + ref):
            if cand in writeset.W and cand != k_ and depth < 3:
                t += ' ' + ws_text(cand, depth + 1)
    return t
ws_n_pairs = ws_n_bad = 0
ws_g_rows = []
for k_, i_, l_ in ws_keys:
    base = sw_loc[writeset.S2_CALLS[k_]] if i_ == 'S2' else l_
    sym_ = writeset.S2_CALLS[k_] if i_ == 'S2' else k_
    seen_ = ws_reach_locs(base)
    sites_ = sorted((s for s in writeset.SITE if ws_site_decl[s] in seen_), key=lambda s: (s.split(':')[0], int(s.split(':')[1])))
    text_ = ws_text(k_)
    cells, missing_ = [], []
    for s in sites_:
        a_ = writeset.attribute(sym_, s)
        ws_n_pairs += 1
        if not a_.startswith('不经'):
            for code in a_.split():
                if code != '点名' and not re.search(code + r'(?!\d)', text_):
                    missing_.append(f'{s} {code}')
        p_, n_ = s.split(':')
        cells.append(f'`{p_.replace("src/storage/", "")}:{n_}` {a_}')
    ws_n_bad += len(missing_)
    ws_g_rows.append((k_, i_, cells, missing_))
assert (len(ws_g_rows), ws_n_pairs, ws_n_bad) == (49, 194, 0), (len(ws_g_rows), ws_n_pairs, ws_n_bad)
ws_unreached = sorted(set(writeset.SITE) - {s for k_, i_, l_ in ws_keys for s in writeset.SITE if ws_site_decl[s] in ws_reach_locs(sw_loc[writeset.S2_CALLS[k_]] if i_ == 'S2' else l_)})
assert ws_unreached == ['src/storage/er_storage.mbt:621'], ws_unreached
print(f'\n## 附录 G. 写集表的反向核对（第 1 节 (xiii)-7）\n')
print(f'附录 F 每行可达的每个 DML 或序列调用点（附录 A.2 中判定为 DML 或序列的 {len(ws_sites)} 条；可达按附录 F 同一张边表求，S2 取所转调的行），'
      f'逐个归到点名的记录或对象种类。归属写在 `$D/writeset.py` 的 `SITE` 与按行的 `CTX`；「未归到」一栏由生成脚本核对：归属里的每个 K 编号都须出现在该行（含「同」「以及」所引的行）的点名记录或对象一栏里。'
      f'共 {len(ws_g_rows)} 行、{ws_n_pairs} 个（行，调用点）对，未归到 {ws_n_bad} 处。\n')
print('| 方法 | 行 | 可达的调用点与归属 | 未归到 |')
print('|---|---|---|---|')
for k_, i_, cells, missing_ in ws_g_rows:
    print(f"| `{esc(k_)}` | {i_} | {esc('；'.join(cells))} | {esc('；'.join(missing_)) or '无'} |")

# appendix H: disposition list (M-02 step 8, contract 1 C 「裁定时点与处置清单」); rules in disposition.py
import disposition
dp_out, dp_lines = disposition.table(rows, 'docs/write-surface-closure/write-surface-closure.md')
dp_c = collections.Counter(o['disp'] for o in dp_out)
dp_s = collections.Counter(o['step'] for o in dp_out)
print(f'\n## 附录 H. 处置清单（M-02 第 8 步）\n')
print(f'第 3 节 {len(dp_out)} 行各一行，由 `$D/disposition.py` 的规则从第 3 节与设计的决定原文派生，规则、读法与核对命令见第 1 节 (xv)。'
      '本表是计划，不是归类：「暂定类别」不约束任何角色，裁定步上照常独立裁定（设计契约 1 C 类）。已锁定的行照抄归类栏。'
      '编号写在反引号里，第 3 节行表的检索式 `^\\| [A-Z]{2}-[0-9]+ ` 不会匹配本表。\n')
print('处置：' + '，'.join(f'{k} {dp_c[k]}' for k in disposition.DISPS if dp_c[k]) + f'，合计 {sum(dp_c.values())}。'
      '裁定步：' + '，'.join(f'{k} {dp_s[k]}' for k in disposition.STEPS if dp_s[k]) + f'，合计 {sum(dp_s.values())}。\n')
print('\n'.join(dp_lines))
