#!/usr/bin/env python3
# One-off derivation for docs/write-surface-closure (M-02 step 8). Not a gate and not maintained.
# It derives the disposition list (处置清单) of population.md: one disposition and one adjudication
# step per population row, by fixed rules over the row id, symbol, location, the .mbti line, the
# locked 归类 / 依据 text, and the named sets of the design's decisions.
#
# usage (repo root):
#   python3 -B $D/disposition.py named   docs/write-surface-closure/write-surface-closure.md docs/write-surface-closure/population.md
#       -> every decision clause, the tokens it names, the rows each token matches
#   python3 -B $D/disposition.py check   docs/write-surface-closure/write-surface-closure.md docs/write-surface-closure/population.md
#       -> recomputes the list from section 3 and compares it with appendix H; checks coverage, value sets,
#          and that every unlocked row with a closing disposition is in the named set of the decision it cites
#   (gen_population.py imports this module and prints appendix H with table(rows, design_path).)
#
# Readings that the step text leaves open are parameters below (READINGS); each is printed with the
# alternative reading by `named` and written in population.md section 1 (xv).
import re, sys, os, collections

READINGS = {
    # Q1: D-04 "已知成员". 'both' = the sentence 「立项时已知的成员：…」 and the sentence 「本提交上已知的有：…由本条加闸」;
    #     'first' = only the first sentence.
    'Q1_d04_sentences': 'both',
    # Q1: rows that are a position inside a function (symbol column is a place, not a declaration) are matched
    #     only by an explicit row id in the decision text, never by a symbol token. Alternative: 'by-enclosing'
    #     (match the enclosing declaration's name written in the position row).
    'Q1_position_rows': 'id-only',
}
# Q2 and the other rows a location rule cannot decide: explicit list, each with its reason.
STEP_OVERRIDE = {
    'TR-100': ('M-06 末', 'Q2：H-3 的处置（P-7 (a)）在 M-06 第 (7) 步落地；本行是该处置所改的事务内派发'),
    'TR-101': ('M-06 末', 'Q2：同 TR-100'),
    'TR-111': ('M-06 末', 'Q2：交给回调的作用域在 M-06 失去写方法（D-06，TR-102–TR-108）'),
    # Cycle 55: HX-082, HX-083 and HX-087 were 'M-06 末' (Q2). Q2 took the adjudication of the methods to come first ('M-03 末'); the last of
    # them are adjudicated in M-04 step (8), after the end of M-06. The reason names the rule and not the rows still open: that list was out of date
    # as soon as one of them was adjudicated. Once HX-087 is adjudicated as 非人口成员, rule L5 gives its step.
    'HX-082': ('M-04 末', '设计 D-05 与契约 1 C 类「前提随结论」：结论陈述 `Controller` 每个不带能力参数、到达写汇点的公开方法所在行的状态，取其中最晚的一步，即 M-04 第 (8) 步裁定的各行'),
    'HX-083': ('M-04 末', '同 HX-082'),
    'HX-087': ('M-04 末', '契约 1 C 类「交出对象剩下的写分属两类以上」：取 `ManagedRuntime` 的写方法所在各行最晚的一步，即 M-04 第 (8) 步裁定的各行；它的字段 `controller` 是 HX-082，同一步'),
    # Cycle 55 (N-227 (3), N-228 (4), N-229 (3), N-230 (4)): TR-006, TR-127 and HX-088 to HX-091 removed. Each was 'M-04 末' because the rows it
    # rests on were still to be adjudicated in step (8); all six are adjudicated now, without a premise, and rule L1 gives their step.
    # M-03 step (4), cycle 30: HX-078 was ('M-03 末', '已锁定；依据（不是归类栏）带前提「D-03 落地后」，复评 c20 计入 19 行'),
    # then ('M-04 末', '已锁定；依据（不是归类栏）带前提：「D-03 落地后」已成立，M-03 第 (4) 步补的 HX-052、TR-165–TR-168 加闸（D-04）未成立').
    # M-03 step (4) batch A, cycle 32: removed; rule L4 gives the same step (design contract 1 C 「落进附录 H」).
}
# milestone in which each decision lands (design section 6)
DEC_MS = {'D-03': 'M-03', 'D-15': 'M-03', 'D-16': 'M-03', 'D-17': 'M-03',
          'D-04': 'M-04', 'D-11': 'M-04', 'D-12': 'M-04', 'D-13': 'M-04', 'D-19': 'M-04'}
CLASSES = ['本项关闭', '交互之内的写', '由声明驱动的框架写', '内核跨包管道', '范围外并已登记']
STEPS = ['不再裁定', 'M-03 末', 'M-04 末', 'M-06 末']
DISPS = ['删除', '改为私有', '加闸', '保留', '不关闭', '暂定', '不适用']

# ------------------------------------------------------------------ decision clauses and named sets
def para(text, did):
    m = re.search(r'^- \*\*' + did + r' .*?(?=^- \*\*D-\d\d |^## )', text, re.S | re.M)
    assert m, did
    return m.group(0)
def sentence(p, anchor, end='。'):
    i = p.index(anchor)
    j = p.index(end, i)
    return p[i:j + 1]
def clauses(design_text):
    """(label, decision, disposition, text) for each clause whose named set is used."""
    d03, d04, d06, d11 = para(design_text, 'D-03'), para(design_text, 'D-04'), para(design_text, 'D-06'), para(design_text, 'D-11')
    d15, d16, d17 = para(design_text, 'D-15'), para(design_text, 'D-16'), para(design_text, 'D-17')
    out = [
        ('D-03', 'D-03', '加闸', sentence(d03, 'P-4 (a) 点名的另外三个符号')),
        ('D-04 已知成员', 'D-04', '加闸', sentence(d04, '立项时已知的成员')),
    ]
    if READINGS['Q1_d04_sentences'] == 'both':
        # only the part 「由本条加闸」: the sentence up to 「；」 (the rest is pinned by D-11/D-12, not named)
        out.append(('D-04 本提交上已知', 'D-04', '加闸', sentence(d04, '本提交上已知的有', '；')))
    out += [
        # the deletion list up to its first 「。」 after the title; the sentences after it name what is kept
        ('D-06', 'D-06', '删除', sentence(d06, '`Controller` 的九个方法')),
        ('D-11 (i)', 'D-11', '加闸', d11[d11.index('(i) 没有声明的注册入口'):d11.index('(ii) 调度器的 handle')]),
        ('D-11 (iv)', 'D-11', '加闸', sentence(d11, '**TR-158 的处置。**', '\n')),
        ('D-15', 'D-15', '加闸', d15.split('\n')[0][:d15.index('**', 4) + 2]),
        ('D-16 (ii)', 'D-16', '加闸', sentence(d16, '(ii) 经内核对象拿到存储的三个访问器')),
        ('D-17 (i)', 'D-17', '删除', sentence(d17, '(i) `Controller::set_blob_store`', '删除')),  # the constructors named after 「删除」 are kept
    ]
    return out
# D-03 names `Controller.storage` as 「改为私有字段」 in the same sentence; per-token override
TOKEN_DISP = {('D-03', 'Controller.storage'): '改为私有'}
# D-04 names four methods of `Scheduler`; two of them were made private to the package instead of gated (N-253 (2)). Read only while the row is
# unlocked: the class column gives it afterwards.
ROW_DISP = {'TR-165': ('改为私有', '账本 N-253 (2)'), 'TR-167': ('改为私有', '账本 N-253 (2)')}

def norm_tok(t):
    t = re.sub(r'\(.*\)$', '', t)          # `Controller::driver()`, `ComputationContext::new(..., active_owner~)`
    t = re.sub(r'^@[a-z_]+\.', '', t)       # `@driver.with_transaction`
    return t
def tokens(text):
    """backtick tokens with type context: `T` 的 `m` -> T::m"""
    toks, ctx = [], None
    ms = list(re.finditer(r'`([^`]+)`', text))
    for i, m in enumerate(ms):
        t = norm_tok(m.group(1))
        after = text[m.end(): ms[i + 1].start() if i + 1 < len(ms) else len(text)]
        if re.fullmatch(r'[A-Z][A-Za-z0-9_]*', t):
            ctx = t if after.lstrip().startswith('的') else None
            continue
        if '/' in t:
            pass                               # a file path, not a symbol
        elif '::' in t or '.' in t:
            ctx = None
            toks.append(t)
        elif re.fullmatch(r'[a-z_][a-z0-9_]*\*?', t):
            assert ctx or not t.endswith('*'), ('a wildcard is expanded only on a named receiver', t)
            toks.append(f'{ctx}::{t}' if ctx else t)
        if re.search(r'[；。]', after):
            ctx = None
    return toks
def is_position(sym):
    return bool(re.search(r'（|内的|位置|来源|^type |^trait |^impl ', sym))
def tok_match(tok, sym):
    if is_position(sym):
        return False
    s = sym
    if tok.endswith('*'):
        return s.startswith(tok[:-1])          # always receiver-qualified (see tokens())
    if '::' in tok or '.' in tok:
        return s == tok
    return s == tok or bool(re.fullmatch(r'[A-Za-z0-9_]+::' + re.escape(tok), s))
NUM = {'两': 2, '三': 3, '四': 4, '五': 5, '六': 6, '七': 7, '八': 8, '九': 9}
def count_members(text, toks, rows):
    """D-06 writes some members as a count on a receiver. 「`T` 的同名N个」 = the methods listed before it
    (`Controller` 的九个方法（…）) on receiver T; 「`T` 的N个」 = the methods of T among those same names.
    「同名N个」 is checked against the number of listed names; 「N个」 against the rows it matches.
    The explicit list 「`Controller` 的九个方法（…）」 is matched by its tokens, not here."""
    listed = [t.split('::', 1)[1] for t in toks if t.startswith('Controller::') and t != 'Controller::run_in_storage_transaction']
    assert len(listed) == 9, listed
    out = []
    for m in re.finditer(r'`([A-Z][A-Za-z0-9_]*)` 的(同名)?([两三四五六七八九])个(?!方法（)', text):
        recv, n = m.group(1), NUM[m.group(3)]
        names = [f'{recv}::{x}' for x in listed]
        ids = [r['id'] for r in rows if r['sym'] in names and not is_position(r['sym'])]
        if m.group(2):
            assert n == len(listed), m.group(0)
        else:
            assert len(ids) == n, (m.group(0), ids)
        out.append((m.group(0), ids))
    return out
def named_sets(design_text, rows):
    res = []
    for label, dec, disp, text in clauses(design_text):
        hits = []
        for t in tokens(text):
            hits.append((t, [r['id'] for r in rows if tok_match(t, r['sym'])]))
        for rid in sorted(set(re.findall(r'\b(?:TR|HX|SC|OV|AD|SW|SN)-\d{3}\b', text))):
            if any(r['id'] == rid for r in rows):
                hits.append((rid, [rid]))
        if label == 'D-06':   # counted members: 「`T` 的同名九个」, 「`T` 的两个」 (see count_members)
            hits += count_members(text, tokens(text), rows)
        if label == 'D-03':   # (vi)-4: the write methods of section 3.6 are the derived list D-03 names
            hits.append(('(vi)-4（3.6 的行）', [r['id'] for r in rows if r['id'].startswith('SW-')]))
        res.append((label, dec, disp, text, hits))
    return res

# ------------------------------------------------------------------ rules
def is_locked(r):
    return r['cls'] != '未归类'
NONMEMBER = '非人口成员'   # design contract 1 B (5) 「只因 B (5) 成行的行」 and C 「交出对象剩下的写分属两类以上」 (M-03 step (4) batch B, cycle 34)
def locked_disp(r):
    if r['cls'] == NONMEMBER:
        return '不适用', '照抄归类栏（非人口成员）'
    m = re.search(r'处置：(删除|改为私有|加闸|保留)', r['cls'])
    if m:
        return m.group(1), '照抄归类栏'
    if r['cls'] == '内核跨包管道' and re.search(r'处置：[^。]*加能力参数', r['basis']):
        return '加闸', '照抄依据栏的处置（加能力参数）'
    # 「不关闭」: the row is not closed by this item (its class is not 本项关闭). It does not say the symbol
    # stays unchanged: decided changes (e.g. D-13 (iv), D-14, D-19) still apply to some of these rows.
    return '不关闭', '照抄归类栏（不关闭）'
def locked_step(r):
    if r['id'] in STEP_OVERRIDE:
        return STEP_OVERRIDE[r['id']][0], 'L3 显式清单：' + STEP_OVERRIDE[r['id']][1]
    m = re.search(r'前提：([^）]*)', r['cls'])
    if not m:
        return '不再裁定', 'L1 已锁定，归类栏不带前提'
    prem = m.group(1)
    ms = re.findall(r'M-0\d', prem) or [DEC_MS[d] for d in re.findall(r'D-\d\d', prem) if d in DEC_MS]
    assert ms, r['id']
    return max(ms) + ' 末', 'L2 归类栏的前提落在 ' + max(ms)
def tentative(r):
    s, reach, loc = r['sym'], r['reach'], r['loc']
    if s.startswith('trait '):
        return '范围外并已登记', 'C1 开放 trait 的方法参数交出（P-4 (c)）'
    if re.search(r'^ActionWriteContext::|::dispatch(_internal)?$|::run_in_business_transaction$', s):
        return '交互之内的写', 'C2 交互派发与处理器内的写'
    if r['id'].startswith('HX-') and 'callback' in reach:
        return '范围外并已登记', 'C3 交出句柄的行，经回调参数交出（P-4 (c)）'
    if r['id'] in ('HX-082', 'HX-083'):
        return '本项关闭', 'C4 P-4 (d) 点名的字段'
    if 'FaultInjecting' in s or s == 'InMemoryBlobStore::new':
        return '范围外并已登记', 'C5 应用自带的 driver 或存储（OOS-05、OOS-12）'
    if re.fullmatch(r'Controller::\w+_in_tx', s) or s.startswith('ComputationContext::'):
        return '内核跨包管道', 'C6 交出事务或可写上下文的跨包管道'
    return '由声明驱动的框架写', 'C7 其余'
def mbti_line(loc):
    p, n = loc.split(':')
    if not p.endswith('.mbti'):
        return ''
    return open(p, encoding='utf-8').read().split('\n')[int(n) - 1]
FAMILY_PATH = re.compile(r'^src/(computations|async_computations|migration)/|^src/runtime/(protocol|scheduler)\.mbt$')
def unlocked_step(r, disp_dec, tcls):
    if r['id'] in STEP_OVERRIDE:
        return STEP_OVERRIDE[r['id']][0], 'U1 显式清单：' + STEP_OVERRIDE[r['id']][1]
    if disp_dec and any(DEC_MS.get(d) == 'M-04' for d in disp_dec):
        return 'M-04 末', 'U2 处置所依的决定在 M-04 落地'
    if r['id'][:2] in ('SC', 'OV', 'AD'):
        return 'M-04 末', 'U3 3.3–3.5 的行（D-11、D-12、D-13 的对象）'
    if tcls == '内核跨包管道':
        return 'M-04 末', 'U4 暂定为内核跨包管道，加闸在 M-04（D-04）'
    if re.search(r'\b(ComputationContext|ComputationHandle|Scheduler|AsyncReturnContext)\b', mbti_line(r['loc'])):
        return 'M-04 末', 'U5 .mbti 行交出或接收计算上下文、handle 或调度器（D-04、D-11）'
    p = r['loc'].split(':')[0]
    if FAMILY_PATH.search(p) or re.match(r'^src/(computations|async_computations|migration)/pkg\.generated\.mbti$', p):
        return 'M-04 末', 'U6 位置在计算族的包或文件'
    return 'M-03 末', 'U7 其余'

# ------------------------------------------------------------------ rule L4 / U8 (M-03 step (4) batch A, cycle 32)
# Design contract 1 C 「前提随结论」, handle rows, and 「落进附录 H」 (review c30, N-44 (1)): a row of section 3.2 whose
# .mbti line hands out a storage-handle type and whose disposition is not a closing one states that no write is left
# through the handle; every ungated consumer of the type is then a premise, and the row's step is the latest step at
# which a consumer is gated (closing consumer: the milestone its decision lands in) or adjudicated (other consumer:
# its own step). A locked row of the classes 由声明驱动的框架写 and 交互之内的写 does not state that: it names the writes that
# are left through the handle and why the declaration or the interaction decides them, so the rule does not apply to it and
# L1 or L2 gives its step (N-259 (4), HX-005). The consumer list is an input saved under $D (storage-consumers.tsv, derived by
# evidence/cycle-32/consumers.py on the adjudication commit). The rule only moves a step later.
HANDLE_TYPES = r'@storage\.ERStorage|\bERStorage\b|AsyncCleanupHookContext|AsyncReturnContext'
CLOSING = ('删除', '改为私有', '加闸')
def consumers():
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'storage-consumers.tsv')
    return [l.split('\t')[0] for l in open(path, encoding='utf-8').read().split('\n') if l and not l.startswith('#')]
def consumer_rule(out, rows, member):
    by_id = {o['id']: o for o in out}
    src = {r['id']: r for r in rows}
    cons = consumers()
    def cstep(cid):
        o = by_id[cid]
        if o['disp'] in CLOSING:
            ms = [DEC_MS[dec] for label, dec, disp in member.get(cid, []) if dec in DEC_MS]
            assert ms, ('closing consumer without a named decision', cid)
            return max(ms) + ' 末'
        return o['step']
    steps = {c: cstep(c) for c in cons}
    for o in out:
        r = src[o['id']]
        if r['src'] != '(ii)' or o['disp'] in CLOSING or o['id'] in STEP_OVERRIDE or r['cls'].startswith(('由声明驱动的框架写', '交互之内的写')):
            continue
        if not re.search(HANDLE_TYPES, mbti_line(r['loc'])):
            continue
        late = max(steps.values(), key=STEPS.index)
        if STEPS.index(late) > STEPS.index(o['step']):
            first = [c for c in cons if steps[c] == late]
            code = 'L4' if o['lock'] != '未锁定' else 'U8'
            o['step'] = late
            o['rule'] = (f'{code} .mbti 行交出存储句柄类型、结论为经它不剩写：取消费者（$D/storage-consumers.tsv）加闸或裁定的最晚一步，'
                         f'即 {"、".join(first)} 的 {late}')

# ------------------------------------------------------------------ rule L5 (M-03 step (4) batch B, cycle 34)
# Design contract 1 C 「交出对象剩下的写分属两类以上」 (review c32): a row whose class is 非人口成员 because the type T it
# hands out is excluded from the handle base set takes, as its step, the latest step among the rows of T's write
# methods (condition 3 states their state; they are its premises). T is read from the row's .mbti line (the callback
# parameter type, the return type or the field type that is in the handle base set); T's write-method rows are the
# population rows whose symbol is `T::…`. A non-member row of contract 1 B (5) is not in section 3 (it is in
# population-additions.md), so it does not reach this rule.
HANDOUT_T = re.compile(r'async \((\w+)\)|-> (\w+)$|: (\w+)$')
def nonmember_rule(out, rows):
    by_id = {o['id']: o for o in out}
    for r in rows:
        if r['cls'] != NONMEMBER:
            continue
        line = mbti_line(r['loc'])
        m = HANDOUT_T.search(line.split(' raise ')[0])
        assert m, ('non-member row without a handed-out type', r['id'], line)
        t = next(g for g in m.groups() if g)
        prem = [x['id'] for x in rows if x['sym'].startswith(t + '::')]
        assert prem and all(by_id[i]['lock'] != '未锁定' for i in prem), (r['id'], t, prem)
        late = max((by_id[i]['step'] for i in prem), key=STEPS.index)
        o = by_id[r['id']]
        o['step'] = late
        o['rule'] = f'L5 非人口成员（交出 `{t}`，契约 1 C 类「交出对象剩下的写分属两类以上」）：取 {t} 的写方法所在行 {"、".join(prem)} 的最晚一步'

def derive(rows, design_text):
    ns = named_sets(design_text, rows)
    member = collections.defaultdict(list)   # row id -> [(label, dec, disp)]
    for label, dec, disp, text, hits in ns:
        for t, ids in hits:
            for i in ids:
                d = TOKEN_DISP.get((dec, t), disp)
                if (label, dec, d) not in member[i]:
                    member[i].append((label, dec, d))
    out = []
    for r in rows:
        if is_locked(r):
            d, src = locked_disp(r)
            st, rule = locked_step(r)
            out.append(dict(id=r['id'], lock=r['cls'], disp=d, src=src, tcls='—', step=st, rule=rule))
            continue
        m = member.get(r['id'])
        if m:
            ds = sorted(set(x[2] for x in m))
            assert len(ds) == 1, (r['id'], m)
            decs = sorted(set(x[1] for x in m))
            st, rule = unlocked_step(r, decs, None)
            named, src = '、'.join(x[0] for x in m), None
            if r['id'] in ROW_DISP:
                ds, src = [ROW_DISP[r['id']][0]], f"{named}、{ROW_DISP[r['id']][1]}"
            out.append(dict(id=r['id'], lock='未锁定', disp=ds[0], src=src or named, tcls='—', step=st, rule=rule))
        else:
            tc, crule = tentative(r)
            st, rule = unlocked_step(r, None, tc)
            out.append(dict(id=r['id'], lock='未锁定', disp='暂定', src=crule, tcls=tc, step=st, rule=rule))
    consumer_rule(out, rows, member)
    nonmember_rule(out, rows)
    return out, ns

def short(t):
    # rule codes only; the explicit-list rules keep their reason (rows a rule cannot decide, with the reason)
    m = re.match(r'^([CLU]\d) ', t)
    if not m:
        return t
    return t if re.match(r'^(U1|L3) ', t) else '规则 ' + m.group(1)
def table(rows, design_path):
    out, ns = derive(rows, open(design_path, encoding='utf-8').read())
    lines = ['| 编号 | 锁定（已锁定的照抄归类栏） | 处置 | 处置出处 | 暂定类别 | 裁定步 | 裁定步的规则 |', '|---|---|---|---|---|---|---|']
    for o in out:
        lines.append(f"| `{o['id']}` | {o['lock']} | {o['disp']} | {short(o['src'])} | {o['tcls']} | {o['step']} | {short(o['rule'])} |")
    return out, lines

# ------------------------------------------------------------------ standalone: parse population.md
def split_row(line):
    cells = re.split(r'(?<!\\)\|', line)[1:-1]
    return [c.strip().replace('\\|', '|') for c in cells]
def parse_population(path):
    rows = []
    for line in open(path, encoding='utf-8'):
        if re.match(r'^\| (TR|HX|SC|OV|AD|SW|SN)-\d+ ', line):
            c = split_row(line.rstrip('\n'))
            rows.append(dict(id=c[0], src=c[1], sym=c[2].strip('`'), loc=c[3].strip('`'), reach=c[4], cls=c[5], basis=c[6]))
    return rows
def parse_appendix(path):
    h = {}
    for line in open(path, encoding='utf-8'):
        if re.match(r'^\| `(TR|HX|SC|OV|AD|SW|SN)-\d+` \|', line):
            c = split_row(line.rstrip('\n'))
            h[c[0].strip('`')] = c
    return h

if __name__ == '__main__':
    mode, design_path, pop_path = sys.argv[1], sys.argv[2], sys.argv[3]
    rows = parse_population(pop_path)
    design_text = open(design_path, encoding='utf-8').read()
    if mode == 'named':
        print('readings:', ', '.join(f'{k}={v}' for k, v in READINGS.items()))
        print('alternatives: Q1_d04_sentences=first (only 「立项时已知的成员」); Q1_position_rows=by-enclosing')
        for label, dec, disp, text, hits in named_sets(design_text, rows):
            print(f'== {label} ({dec}) disposition={disp}')
            print('   text: ' + text.replace('\n', ' ')[:400])
            for t, ids in hits:
                print(f'   {t}\t-> {",".join(ids) if ids else "(no row)"}')
        sys.exit(0)
    assert mode == 'check', mode
    out, ns = derive(rows, design_text)
    app = parse_appendix(pop_path)
    bad = []
    if len(rows) != 416: bad.append(f'rows {len(rows)} != 416')
    for o in out:
        a = app.get(o['id'])
        exp = [f"`{o['id']}`", o['lock'], o['disp'], short(o['src']), o['tcls'], o['step'], short(o['rule'])]
        if a != exp: bad.append(f"appendix H differs at {o['id']}")
        if o['disp'] not in DISPS: bad.append(f"{o['id']} disposition {o['disp']}")
        if o['step'] not in STEPS: bad.append(f"{o['id']} step {o['step']}")
        if o['lock'] == '未锁定' and o['step'] == '不再裁定': bad.append(f"{o['id']} unlocked but 不再裁定")
        if o['disp'] == '暂定' and o['tcls'] not in CLASSES: bad.append(f"{o['id']} tentative class {o['tcls']}")
        if (o['lock'] == NONMEMBER) != (o['disp'] == '不适用'): bad.append(f"{o['id']} 非人口成员 and 不适用 go together")
        if o['lock'] == '未锁定' and o['disp'] in ('删除', '改为私有', '加闸'):
            inset = [lab for lab, dec, disp, text, hits in ns if any(o['id'] in ids for t, ids in hits) and lab in o['src'].split('、')]
            if not inset: bad.append(f"{o['id']} {o['disp']} not in the named set of {o['src']}")
    extra = set(app) - set(o['id'] for o in out)
    if extra: bad.append('appendix H rows not in population: ' + ','.join(sorted(extra)))
    print('rows', len(out), 'appendix-H', len(app), 'locked', sum(o['lock'] != '未锁定' for o in out), 'unlocked', sum(o['lock'] == '未锁定' for o in out))
    print('missing disposition', sum(1 for o in out if not o['disp']), 'missing step', sum(1 for o in out if not o['step']))
    print('by disposition:', dict(collections.Counter(o['disp'] for o in out)))
    print('by step:', dict(collections.Counter(o['step'] for o in out)))
    print('unlocked closing rows:', ' '.join(f"{o['id']}={o['disp']}({o['src']})" for o in out if o['lock'] == '未锁定' and o['disp'] != '暂定'))
    print('violations', len(bad))
    for b in bad: print('  ' + b)
