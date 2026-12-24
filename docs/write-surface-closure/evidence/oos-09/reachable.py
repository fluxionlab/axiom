#!/usr/bin/env python3
"""What an application reaches through the public interface from the values it shares with the kernel, and could change in place.

usage: reachable.py <repo> [--plant | --covered | --wide]

Read from the generated interfaces (pkg.generated.mbti), with the parser of cycle-55/lane-c-survey/positions.py.

The rule is a list of what is allowed, not of what is forbidden: from the ROOTS every public field and enum payload is followed, and a
type is reported unless it is
  - a leaf that cannot be changed: Bool, Int32, Int64, Double, String, BigInt;
  - a read-only container, whose elements are followed in turn: ReadOnlyArray, immut/sorted_map.SortedMap, Option, a tuple;
  - a public struct or enum of this repository, whose members are followed in turn.
So Array, Map, Set, Ref, FixedArray, MutArrayView, ArrayView (a view of an array somebody else may change), Bytes, BytesView, Json, a type
nobody thought of: each is reported as `container`. Reported besides:
  mut       a `mut` field;
  private   a type whose fields the interface does not show: nothing here can vouch for it, see REVIEWED;
  function  a function or an open trait object: what it reads when it runs is not in the types.
A second part lists the functions an application can call that take such a value and give out something of a kind reported above
(`result`): whether that is a copy is not in the types either; see REVIEWED.

--covered asks that every constructor of a declaration that takes a container, and every result, has its row in a test, or a reason in REVIEWED.
--wide starts from everything else an application gets as well (controllers, storages, contexts, engines, registries, computations), with the
methods of the open trait ComputationHandle: what the kernel worked out from the schema and keeps. Each has a row in a test or a reason in WIDE.
Not among them: ComputationSourceMap and EntityToTableMap. An application gets one only by making its own (ledger entry of the mapping and the graph).
--plant proves that nothing slips through: each planted line is put into a copy of the interfaces, and has to be reported."""
import sys, re, os, io, contextlib, shutil, tempfile

ROOTS = ['core.Schema', 'core.SchemaModule', 'async_computations.AsyncComputationDef', 'runtime.ComputationTarget', 'computations.LookupHandle']
LEAF = {'Unit', 'Bool', 'Int32', 'Int64', 'Double', 'String', 'bigint.BigInt'}
HOLDS = {'ReadOnlyArray', 'immut/sorted_map.SortedMap', 'Option'}

PKGS = ['async_computations', 'computations', 'core', 'driver', 'migration', 'runtime', 'storage', '']

TESTS = ['src/derived_answers_changed_test.mbt', 'src/core/declarations_keep_their_own_test.mbt', 'src/schema_given_arrays_changed_test.mbt', 'src/core/json_literal_test.mbt']
REVIEWED = {
    'core.Schema': 'its private fields are caches; the functions that give one out copy it (rows of the test)',
    'core.JsonLiteral': 'copies the JSON it takes and the JSON it gives (rows of the test)',
    'computations.LookupHandle': 'its private fields are given out by no function',
    'computations.ExecutionTrace': 'three counters for tests and tools; the kernel decides nothing by them',
    'resolve_schema_handles': 'a new array; the handles in it are the registry\'s and list what they declare read-only',
    'decode_entity_patch_json': 'a new map of the JSON given', 'decode_entity_fields_json': 'a new map of the JSON given',
    'decode_interaction_payload_json': 'a new map of the JSON given', 'decode_interaction_payload_fields_json': 'a new map of the JSON given',
    'encode_record_json': 'new JSON of the record given', 'canonical_json_stringify': 'gives text', 'sha256_canonical_json': 'gives text',
    'JsonLiteral::to_json': 'json_literal_test.mbt', 'JsonLiteral::equals_json': 'json_literal_test.mbt: gives a Bool and keeps nothing',
    'async_computations.AsyncComputationDef': 'its functions belong to the application: upgrade notes, section 11',
}

ROWS = 'made for the call or the dispatch, not worked out from the schema (survey of cycle 55, N-196; the payload is OOS-38)'
WIDE = {t: ROWS for t in ['storage.Record', 'storage.RelatedRecord', 'storage.HydratedNode', 'storage.HydratedNodeLinks', 'storage.HydratedRelation', 'storage.AggregateRow',
    'storage.RecordMutationEvent', 'storage.DispatchIdempotencyRow', 'driver.SqlValue', 'Bytes', 'T', 'runtime.InteractionContext', 'runtime.PostCommitContext',
    'runtime.AfterDispatchContext', 'runtime.TransactionalAuditContext', 'runtime.AuditRecordDelta', 'runtime.PiiErasureHookContext', 'runtime.PiiErasureSnapshot',
    'async_computations.AsyncTaskRecord', 'async_computations.AsyncCleanupHookContext', 'async_computations.OutboxEntry', 'async_computations.ScheduledTriggerEntry',
    'async_computations.DrainTriggerOutcome', 'async_computations.AsyncCleanupTableReport', 'json.Json']}
WIDE.update({
    'runtime.HandlerClosureViolation': 'a new array for each call', 'compile_outbox_ddl': 'new text for each call', 'compile_scheduled_trigger_ddl': 'new text for each call',
    'AsyncComputationEngine::registered_computation_ids': 'a new array of names for each call', 'ComputationSourceMap::route_candidates_for_event': 'a new array for each call; the graph itself is given to nobody',
    'Controller::resolved_handles': 'resolve_schema_handles', 'Controller::last_routed_computation_ids': 'a copy, and only told', 'Scheduler::last_routed_computation_ids': 'a copy, and only told',
    'ERStorage::compile_find_sql': 'new text and values for each call', 'ERStorage::find_beyond_cap_ids_in_tx': 'ids read for the call',
    'RecordStateMachineHandle::allowed_properties': 'a copy', 'ComputationHandle::resolve_target_ids': 'ids found for the call'})

def load(repo):
    here = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'cycle-55', 'lane-c-survey', 'positions.py')
    code = open(here).read().split('\nmut = {}')[0].replace("'Iter2', 'Set'}", "'Iter2', 'Set', 'ReadOnlyArray', 'MutArrayView'}")
    argv, g = sys.argv, {}
    with tempfile.TemporaryDirectory() as d:  # a package is printed by its last name: @sorted_map is the mutable or the immutable one
        for pkg in PKGS:
            text = open(os.path.join(repo, 'src', pkg, 'pkg.generated.mbti')).read()
            for name in re.findall(r'"moonbitlang/core/immut/(\w+)"', text): text = re.sub(r'@' + name + r'\.', '@immut/' + name + '.', text)
            os.makedirs(os.path.join(d, pkg), exist_ok=True); open(os.path.join(d, pkg, 'pkg.generated.mbti'), 'w').write(text)
        sys.argv = ['positions.py', d]
        try: exec(code, g)
        finally: sys.argv = argv
    private = set()
    for pkg in PKGS:
        text = open(os.path.join(repo, 'src', pkg, 'pkg.generated.mbti')).read()
        private |= {(pkg or 'axiom') + '.' + m for m in re.findall(r'(?m)^pub(?:\(\w+\))? struct (\w+)[^\n]*\{\n(?:[^}\n]*\n)*?  // private fields', text)}
    load.traits = g['traits']
    return g['types'], g['alias'], g['funcs'], private

def show(t):
    if t[0] == 'tup': return '(' + ', '.join(map(show, t[1])) + ')'
    if t[0] == 'fn': return '(' + ', '.join(map(show, t[1])) + ') -> ' + show(t[2])
    if t[0] == 'dyn': return '&' + t[1]
    return t[1] + ('[' + ', '.join(map(show, t[2])) + ']' if t[2] else '')

def report(repo):
    types, alias, funcs, private = load(repo)
    seen, out = set(), []
    def walk(t, at, whole, visit=True):
        if t[0] == 'tup':
            for x in t[1]: walk(x, at, whole, visit)
        elif t[0] in ('fn', 'dyn'): out.append((*at, show(whole), 'function'))
        else:
            n = t[1]
            if n in alias: walk(alias[n][1], at, whole, visit)
            elif n in types:
                if n in private or types[n][0] == 'opaque': out.append((*at, show(whole), 'private ' + n))
                if visit: member_walk(n)
            elif n not in LEAF and n not in HOLDS: out.append((*at, show(whole), 'container ' + n))
            for a in t[2]: walk(a, at, whole, visit)
    def member_walk(n):
        if n in seen: return
        seen.add(n)
        for _, m, t, mu in types[n][2]:
            if mu: out.append((n, m, show(t), 'mut'))
            walk(t, (n, m), t)
    for r in ROOTS:
        if r in private: out.append((r, '', r, 'private ' + r))
        member_walk(r)
    fields = list(dict.fromkeys(out)); out.clear()
    def takes(t):
        if t[0] == 'n': return t[1] in seen or any(map(takes, t[2]))
        return t[0] == 'tup' and any(map(takes, t[1]))
    results = []
    for _, _, _, name, ps, r, capped in funcs:
        if capped or not any(takes(t) for _, t in ps): continue
        out.clear(); walk(r, (name, ''), r, visit=False)
        kinds = [k for *_, k in dict.fromkeys(out) if k.startswith('container')]
        if kinds: results.append((name, '', show(r), 'result ' + ' '.join(k.split()[1] for k in kinds)))
    return len(seen), fields, results

PLANTS = [  # file, after which line, the line, what has to be reported
    ('core', 'pub(all) struct Entity {', f'  planted : {t}', 'planted', k) for t, k in [
        ('Array[String]', 'container Array'), ('Map[String, Int32]', 'container Map'), ('Set[String]', 'container Set'),
        ('Ref[Int32]', 'container Ref'), ('FixedArray[Int32]', 'container FixedArray'), ('MutArrayView[Int32]', 'container MutArrayView'),
        ('ArrayView[Int32]', 'container ArrayView'), ('Bytes', 'container Bytes'), ('BytesView', 'container BytesView'),
        ('@json.Json', 'container json.Json'), ('@buffer.Buffer', 'container buffer.Buffer'), ('@deque.Deque[Int32]', 'container deque.Deque'),
        ('(Int32, ReadOnlyArray[Map[String, Int32]]?)', 'container Map'), ('@immut/sorted_map.SortedMap[String, Array[Int32]]', 'container Array'),
        ('() -> Int32', 'function'), ('&Hidden', 'function')]
] + [('core', 'pub(all) struct Entity {', '  mut planted : Int32', 'planted', 'mut'),
     ('async_computations', 'pub struct AsyncComputationDef {', '  planted : @hashmap.HashMap[String, Int32]', 'planted', 'container hashmap.HashMap'),
     ('core', 'pub(all) enum MatchOp {', '  Planted(Array[String])', 'Planted', 'container Array'),
     ('core', 'pub(all) enum MatchOp {', '  Planted(JsonLiteral)', 'Planted', 'private core.JsonLiteral'),
     ('core', 'pub fn Schema::entity_names(Self) -> Array[String]', 'pub fn Schema::planted(Self) -> Map[String, Entity]', 'Schema::planted', 'result Map'),
     ('storage', None, 'pub fn planted(@core.Entity) -> Set[String]', 'planted', 'result Set')]

if __name__ == '__main__':
    repo = sys.argv[1]
    if '--wide' in sys.argv:
        text = ''.join(open(os.path.join(repo, t)).read() for t in TESTS); narrow = report(repo); types, _, _, _ = load(repo)
        ends = ('Context', 'Engine', 'Registry', 'Handle', 'Scheduler', 'Scope', 'Controller', 'ERStorage', 'Guard', 'Runtime')
        ROOTS += [n for n in types if n.endswith(ends) and n not in ROOTS]
        n, fields, results = report(repo); missing = []; rows = []; count = [0, 0]
        for m in load.traits['runtime.ComputationHandle']:
            if show(m[3]).startswith('Array['): results.append(('ComputationHandle::' + m[1], '', show(m[3]), 'result Array'))
        items = [o for o in fields if o not in narrow[1] and o[3].split()[0] in ('container', 'mut')] + [o for o in dict.fromkeys(results) if o not in narrow[2]]
        for o in items:
            name = f'{o[0]}' ; method = '.' + name.split('::')[-1] + '('
            if any(re.search(r'(?<![\w.])' + re.escape(t) + r'(?![\w.])', o[2]) for t in WIDE): count[1] += 1
            elif '::' in name and method in text: count[0] += 1; rows.append(name)
            elif name in WIDE or name in REVIEWED or name.split('::')[-1] in REVIEWED: count[1] += 1
            else: missing.append(' '.join(x for x in o if x))
        print(f'{len(ROOTS)} roots, {n} types; {len(items)} members and results besides: {count[0]} with a row in a test, {count[1]} with a reason; without either: {missing or "none"}')
        print('rows:', ' '.join(rows))
        sys.exit(bool(missing))
    if '--covered' in sys.argv:
        text = ''.join(open(os.path.join(repo, t)).read() for t in TESTS); _, fields, results = report(repo); missing = []
        _, _, funcs, _ = load(repo)
        def holds(t): return t[0] == 'n' and (t[1] in ('ArrayView', 'Array', 'Map', 'json.Json') or any(map(holds, t[2])))
        takes = [n for pkg, _, _, n, ps, r, capped in funcs if not capped and (pkg == 'core' or n.startswith('AsyncComputationDef::')) and any(holds(t) for _, t in ps)]
        need = list(dict.fromkeys(takes + [o[0] for o in results])); rows, why = 0, []
        for n in need:
            if f'"{n}"' in text or n == 'AsyncComputationDef::new' and n in text: rows += 1
            elif n in REVIEWED or n.split('::')[-1] in REVIEWED: why.append(n)
            else: missing.append(n)
        for o in fields:
            k = o[3].split()
            if (k[1] if k[0] == 'private' else o[0]) not in REVIEWED: missing.append(' '.join(o))
        print(f'{len(need)} functions: {rows} with a row in a test, {len(why)} with a reason ({", ".join(why)}); {len(fields)} members reviewed; without either: {missing or "none"}')
        sys.exit(bool(missing))
    if '--plant' not in sys.argv:
        n, fields, results = report(repo)
        for o in fields + results: print('\t'.join(o))
        held = [o for o in fields if o[3].split()[0] in ('container', 'mut')]
        print(f'{n} types; {len({o[:2] for o in held})} members that can be changed in place; {len(fields) - len(held)} to review by hand (private, function); {len(results)} results to review')
        sys.exit(0)
    base = report(repo); missed = 0
    for pkg, after, line, what, kind in PLANTS:
        d = tempfile.mkdtemp()
        for p in PKGS:
            os.makedirs(os.path.join(d, 'src', p), exist_ok=True)
            shutil.copy(os.path.join(repo, 'src', p, 'pkg.generated.mbti'), os.path.join(d, 'src', p))
        f = os.path.join(d, 'src', pkg, 'pkg.generated.mbti'); s = open(f).read()
        if after is None: s += '\n' + line + '\n'
        else:
            assert s.count('\n' + after + '\n') == 1, after
            s = s.replace('\n' + after + '\n', '\n' + after + '\n' + line + '\n')
        open(f, 'w').write(s); _, fi, re_ = report(d); shutil.rmtree(d)
        new = [o for o in fi + re_ if o not in base[1] + base[2]]
        ok = any(what in (o[0], o[1]) and o[3].startswith(kind) for o in new); missed += not ok
        print(('reported ' if ok else 'MISSED   ') + f'{line.strip()}  ->  ' + '; '.join(' '.join(x for x in o if x) for o in new)[:150])
    print(f'{len(PLANTS)} planted, {missed} missed'); sys.exit(missed > 0)
