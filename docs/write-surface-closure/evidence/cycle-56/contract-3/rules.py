"""Contract 3 class B: the notations evidence/cycle-38/lane-a/reverse.py does not know, each as a pair of fixed replacements.

`undo(path, text)` turns the notation of today back into the one of the baseline e225a67; `redo(path, text)` is its inverse.
contract3.py checks, for every existing test file, redo(undo(text)) == text up to `moon fmt`. An inverse exists on every text the
rules are used on, so the rules are injective there: no two different texts of today give the same reversed text, and a text of
the baseline's notation that was already in the file (which redo would turn too) would show as a difference.

  M  `.table_map(@kernel.Cap::mint())`                                 <-> `.table_map`            (never followed by `(`)
  K  `@storage.internal_state_key("<owner>", <slot>)`                  <-> the key as it was written out, `"__axiom_<family>__:..."`
  N  `" ... LIKE '" + @storage.internal_state_namespace(SequenceCounter, "kitem_seq") + "%'"`  <-> `LIKE '__axiom_seq__:kitem_seq:%'`
  E  the arm for `StorageError::OlderInternalState` of three exhaustive matches                 <-> nothing (the arms are fixed texts)
  T  the request for a timer, three spellings, each in one file                                 <-> `TimerScheduleRequest::new(trigger_key=.., record_name=.., record_id=.., ..)`
  A  `retry_state_key(<name>)`, one file                               <-> `"__axiom_test_retry_audit:" + <name>`, `"__axiom_test_ssi_budget:" + <name>`
  S  `sub_rt_next(rid)`, one file                                      <-> `sub_rt_next_key(rid)`
"""
import re

STR = r'"((?:[^"\\]|\\.)*)"'
CAP = '@kernel.Cap::mint()'

# --- M (one test keeps a table map of its own in a field of the same name, read as `self.table_map` and `bijection.table_map`)
OWN = {'src/storage/driver_differential_fuzz_test.mbt': r'(?<!\bself)(?<!\bbijection)'}
def undo_m(p, s): return re.sub(OWN.get(p, '') + r'\.table_map\(\s*@kernel\.Cap::mint\(\),?\s*\)', '.table_map', s)
def redo_m(p, s): return re.sub(OWN.get(p, '') + r'\.table_map\b(?!\s*\()', f'.table_map({CAP})', s)

# --- K (the forward direction is `conv` of evidence/cycle-52/lane-a/rewrite.py, by which the change was made)
KEY = re.compile(r'@storage\.internal_state_key\(\s*' + STR + r',\s*(\w+)\(([^()]*(?:\([^()]*\))?[^()]*)\),?\s*\)')
FAM = {'Sum': 'sum', 'Average': 'avg', 'BooleanCounters': 'bool', 'Extremum': 'ext', 'StateMachine': 'sm'}
PART = {'LastTime': 'last', 'NextTime': 'next', 'Generation': 'gen'}
def key(m):
    owner, fam, a = m.groups()
    def host(suffix=''):
        if (x := re.search(r'host_id=Some\(' + STR + r'\)', a)): return f'{x[1]}{suffix}"'
        if (x := re.search(r'host_id=Some\((\w+)\)', a)): return f'" + {x[1]}' + (f' + "{suffix}"' if suffix else '')
        assert 'host_id=None' in a, a
        return f'__global__{suffix}"'
    if fam in FAM: return f'"__axiom_{FAM[fam]}__:{owner}:' + host()
    if fam == 'RealTime': return f'"__axiom_rt__:{owner}:' + host(':' + PART[re.search(r'part=(\w+)', a)[1]])
    if fam == 'TransformSource': return f'"__axiom_tf__:{owner}:" + ' + re.fullmatch(r'\s*source_id=(\w+),?\s*', a)[1]
    if fam == 'ProjectionKey': return f'"__axiom_kp_key__:{owner}:' + re.fullmatch(r'\s*canonical_key=' + STR + r',?\s*', a)[1] + '"'
    if fam == 'ProjectionSource':
        x = re.fullmatch(r'\s*source_alias=' + STR + r',\s*source_id=' + STR + r',?\s*', a)
        return f'"__axiom_kp_src__:{owner}:{x[1]}:{x[2]}"'
    if fam == 'SequenceCounter': return f'"__axiom_seq__:{owner}:' + re.fullmatch(r'\s*scope_json=' + STR + r',?\s*', a)[1] + '"'
    return m[0]                                       # an application's own name has no older notation
def undo_k(p, s): return KEY.sub(key, s)
OLD = re.compile(r'"(__axiom_(?:sum|avg|bool|ext|sm|rt|tf|kp_key|kp_src|seq)__:(?:[^"\\\n]|\\.)*)"(?: \+ (\w+)(?: \+ ":(\w+)")?)?')
FAM_R, PART_R = {v: k for k, v in FAM.items()}, {v: k for k, v in PART.items()}
def conv(m):
    lit, var, tail = m.groups()
    fam, rest = re.match(r'__axiom_(\w+?)__:(.*)$', lit).groups()
    if var: owner, host = rest[:-1], f'Some({var})'
    elif fam == 'rt': rest, _, tail = rest.rpartition(':'); owner, _, host = rest.rpartition(':')
    else: owner, _, host = rest.rpartition(':')
    if not var: host = 'None' if host == '__global__' else f'Some("{host}")'
    if fam in FAM_R: slot = f'{FAM_R[fam]}(host_id={host})'
    elif fam == 'rt': slot = f'RealTime(part={PART_R[tail]}, host_id={host})'
    elif fam == 'tf': slot = f'TransformSource(source_id={var})'
    elif fam == 'kp_key': owner, _, k = rest.rpartition(':'); slot = f'ProjectionKey(canonical_key="{k}")'
    elif fam == 'kp_src': owner, al, src = rest.rsplit(':', 2); slot = f'ProjectionSource(source_alias="{al}", source_id="{src}")'
    else: owner, sc = rest.split(':', 1); slot = f'SequenceCounter(scope_json="{sc}")'
    return f'@storage.internal_state_key("{owner}", {slot})'
def redo_k(p, s): return OLD.sub(conv, s)

# --- N
N_NEW = re.compile(r"""LIKE '" \+\s*@storage\.internal_state_namespace\(SequenceCounter, "kitem_seq"\) \+\s*"%'\"""")
N_OLD = """LIKE '__axiom_seq__:kitem_seq:%'\""""
def undo_n(p, s): return N_NEW.sub(lambda m: N_OLD, s)
def redo_n(p, s): return s.replace(N_OLD, """LIKE '" + @storage.internal_state_namespace(SequenceCounter, "kitem_seq") + "%'\"""")

# --- E: file -> the arms, in the order of the matches; each stands before the arm of InvalidRecord
ARMS = {
    'src/storage/driver_differential_fuzz_test.mbt': [
        '    @storage.StorageError::OlderInternalState(..) => "OlderInternalState"\n',
        '    @storage.StorageError::OlderInternalState(key~, message~) =>\n      "OlderInternalState(" + key + ":" + message + ")"\n'],
    'src/storage/write_path_structural_fuzz_test.mbt': [
        '    @storage.StorageError::OlderInternalState(key~, message~) =>\n      "OlderInternalState(" + key + ": " + message + ")"\n'],
}
NEXT = re.compile(r'^    @storage\.StorageError::InvalidRecord\(\w+\) => "InvalidRecord', re.M)
def undo_e(p, s):
    for a in ARMS.get(p, []): s = s.replace(a, '', 1)
    return s
def redo_e(p, s):
    if p not in ARMS: return s
    at = [m.start() for m in NEXT.finditer(s)]
    if len(at) != len(ARMS[p]): return s + '// an exhaustive match is missing or new\n'
    for x, a in reversed(list(zip(at, ARMS[p]))): s = s[:x] + a + s[x:]
    return s

# --- T
SEQ = 'src/computations/v2_sequence_range_and_realtime_timer_test.mbt'
TRIG = 'src/async_computations/scheduled_trigger_test.mbt'
def close(s, i):
    """Index of the bracket that closes the one opened just before `i` (no bracket stands in a string of these calls but JSON's)."""
    d, q = 1, False
    while d:
        c = s[i]
        if q:
            if c == '\\': i += 1
            elif c == '"': q = False
        elif c == '"': q = True
        elif c in '([{': d += 1
        elif c in ')]}': d -= 1
        i += 1
    return i - 1
def undo_t(p, s):
    if p == SEQ:
        def f(m):
            cid, rec, host = m[1], m[2], m[3]
            tk, rid = (f'"realtime:{cid}:__global__"', '"__global__"') if host is None else (f'"realtime:{cid}:" + {host}', host)
            return f'@runtime.TimerScheduleRequest::new(trigger_key={tk}, record_name="{rec}", record_id={rid},'
        return re.sub(r'(?<!fn )\brt2_timer_request\(\s*' + STR + r',\s*' + STR + r',\s*(?:None|Some\((\w+)\)),', f, s)
    if p == TRIG:
        head, i = 'ctx.schedule_timer(', 0
        pat = re.compile(r'ctx\.schedule_timer\(\s*host_id=Some\((\w+)\),')
        while (m := pat.search(s, i)):
            e = close(s, m.start() + len(head))
            new = f'{head}@runtime.TimerScheduleRequest::new(trigger_key=sub_rt_trigger_key({m[1]}), record_name="Subscription", record_id={m[1]},{s[m.end():e]})'
            s = s[:m.start()] + new + s[e:]
            i = m.start() + len(new)
        return re.sub(r'\bsub_rt_trigger_key\(' + STR + r'\)', r'"realtime:Subscription.stage:\1"', s)
    return s
def redo_t(p, s):
    if p == SEQ:
        def f(m):
            if m[1] is not None: return f'rt2_timer_request("{m[1]}", "{m[2]}", None,'
            return f'rt2_timer_request("{m[3]}", "{m[5]}", Some({m[4]}),'
        s = re.sub(r'@runtime\.TimerScheduleRequest::new\(\s*(?:trigger_key="realtime:([^"]*):__global__",\s*record_name=' + STR + r',\s*record_id="__global__",'
                   r'|trigger_key="realtime:([^"]*):" \+ (\w+),\s*record_name=' + STR + r',\s*record_id=\4,)', f, s)
    if p == TRIG:
        pat, i = re.compile(r'ctx\.schedule_timer\(\s*@runtime\.TimerScheduleRequest::new\(\s*trigger_key=sub_rt_trigger_key\((\w+)\),\s*record_name="Subscription",\s*record_id=\1,'), 0
        while (m := pat.search(s, i)):
            e = close(s, m.end())
            f = close(s, e + 1)
            new = f'ctx.schedule_timer(host_id=Some({m[1]}),{s[m.end():e]})'
            s = s[:m.start()] + new + s[f + 1:]
            i = m.start() + len(new)
        s = re.sub(r'"realtime:Subscription\.stage:([^"]+)"', r'sub_rt_trigger_key("\1")', s)
    return s

# --- A
RETRY = 'src/async_computations/async_concurrency_and_retry_test.mbt'
AUDIT, BUDGET = '__axiom_test_retry_audit:', '__axiom_test_ssi_budget:'
def undo_a(p, s):
    if p != RETRY: return s
    pat, i = re.compile(r'(?<!fn )\bretry_state_key\('), 0
    while (m := pat.search(s, i)):
        e = close(s, m.end())
        arg = s[m.end():e].strip().rstrip(',')
        pre = BUDGET if re.match(r'r\.to_string\(\) \+ ":s\d"$', arg) else AUDIT
        new = f'"{pre}{arg[1:]}' if arg[0] == '"' else f'"{pre}" + {arg}'
        s, i = s[:m.start()] + new + s[e + 1:], m.start() + len(new)
    return s
def redo_a(p, s):
    if p != RETRY: return s
    pat, i = re.compile(f'"(?:{AUDIT}|{BUDGET})'), 0
    while (m := pat.search(s, i)):
        j = e = s.index('"', m.end()) + 1             # past the literal, then to the end of the expression
        while s[e] not in ',)': e = close(s, e + 1) + 1 if s[e] == '(' else e + 1
        arg = '"' + s[m.end():e] if j > m.end() + 1 else s[m.end():e].split('+', 1)[1].strip()
        new = f'retry_state_key({arg.strip()})'
        s, i = s[:m.start()] + new + s[e:], m.start() + len(new)
    return s

# --- S
def undo_s(p, s):
    if p != TRIG: return s
    s = re.sub(r'(?<!fn )\bsub_rt_next\(rid\)', 'sub_rt_next_key(rid)', s)
    return s.replace('ctx.get_internal_state(sub_rt_next_key(rid))', 'ctx.get_global_value(sub_rt_next_key(rid))')
def redo_s(p, s):
    if p != TRIG: return s
    return s.replace('ctx.get_global_value(sub_rt_next_key(rid))', 'ctx.get_internal_state(sub_rt_next(rid))').replace('sub_rt_next_key(rid)', 'sub_rt_next(rid)')

RULES = {'M': (undo_m, redo_m), 'K': (undo_k, redo_k), 'N': (undo_n, redo_n), 'E': (undo_e, redo_e), 'T': (undo_t, redo_t), 'A': (undo_a, redo_a), 'S': (undo_s, redo_s)}

# What a rule introduces must not have been in the baseline, else the rule would also rewrite text that never changed.
NEW = {'M': r'\.table_map\(\s*@kernel', 'K': r'internal_state_key\(', 'N': r'internal_state_namespace', 'E': r'OlderInternalState',
       'T': r'rt2_timer_request|schedule_timer\(\s*host_id|sub_rt_trigger_key\("', 'A': r'retry_state_key', 'S': r'sub_rt_next\('}

# One change of meaning per rule, made in today's text: it must show in the comparison with the baseline.
CONTROL = {
    'M': ('src/storage/merged_views_test.mbt', r'\.table_map(\(\s*@kernel\.Cap::mint\(\),?\s*\))', r'.table_map_other\1'),
    'K': ('src/computations/numeric_agg_contract_test.mbt', r'(internal_state_key\(\s*"[^"]*)"', r'\1x"'),
    'N': ('src/migration/kill_resume_contract_wbtest.mbt', r'(SequenceCounter, "kitem_seq)"', r'\1x"'),
    'E': ('src/storage/write_path_structural_fuzz_test.mbt', r'"OlderInternalState\("', '"InvalidRecord("'),
    'T': (SEQ, r'(rt2_timer_request\(\s*"global:rt2_global_bucket",\s*"rt2_global_bucket",\s*)None', r'\1Some(t1_id)'),
    'A': (RETRY, r'retry_state_key\("upg_case_attempt_1"\)', 'retry_state_key("upg_case_attempt_2")'),
    'S': (TRIG, r'ctx\.get_internal_state\(sub_rt_next\(rid\)\)', 'ctx.get_internal_state(sub_rt_next(rid2))'),
}
