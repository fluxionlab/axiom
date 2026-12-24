# one-off independent derivation of hand-out positions over a given type set (verifier, cycle 12; not maintained)
import re, sys, glob

ROOT = sys.argv[1]
files = sorted(glob.glob(ROOT + '/src/*/pkg.generated.mbti')) + [ROOT + '/src/pkg.generated.mbti']
files = [f for f in files if '/internal/' not in f]

TRAITS = ['DatabaseDriver', 'TransactionConn', 'AsyncTaskLifecycleHook', 'ComputationHandle', 'PiiErasureHook',
          'RuntimeHook', 'SetupAcceptanceHook', 'ExternalBlobStore']
IMPLS = ['AsyncComputationEngine', 'AnyHandle', 'AsyncComputationHandle', 'AverageHandle', 'CountHandle', 'CustomHandle',
         'EveryHandle', 'KeyedProjectionHandle', 'LatestByHandle', 'LookupHandle', 'MaxHandle', 'MinHandle',
         'RealDictionaryHandle', 'RealTimeHandle', 'RecordStateMachineHandle', 'ScopedSequenceHandle', 'StateMachineHandle',
         'SummationHandle', 'TransformHandle', 'WeightedSummationHandle', 'FaultInjectingDriver', 'PostgresDriver',
         'SqliteDriver', 'InMemoryBlobStore', 'OutboxEngine', 'ExternalProcessEngine', 'ScheduledTriggerEngine',
         'MigrationSetupHook']
RECV = ['ActionWriteContext', 'BusinessTransactionScope', 'ComputationContext', 'ManagedRuntime', 'ManagedWorker',
        'MigrationEngine', 'PostCommitContext', 'Scheduler', 'ERStorage', 'TransactionalAuditContext',
        'StorageTransactionScope']
S = set(TRAITS + IMPLS + RECV)


def mentions(s, types):
    for t in types:
        if re.search(r'(?<![\w])(?:&?@\w+\.)?&?' + t + r'(?![\w])', s):
            return True
    return False


def strip_fn_types(s):
    # remove function types "(...) -> X" (approximate: parenthesised group followed by ->)
    out = s
    for _ in range(10):
        new = re.sub(r'(?:async )?\([^()]*\)\s*->\s*[\w@.&\[\], ?]+?(?=[,)\]]|$|\s+raise)', 'FN', out)
        if new == out:
            break
        out = new
    return out


def split_top(params):
    depth = 0; cur = ''; parts = []
    for ch in params:
        if ch in '([{':
            depth += 1
        elif ch in ')]}':
            depth -= 1
        if ch == ',' and depth == 0:
            parts.append(cur); cur = ''
        else:
            cur += ch
    if cur.strip():
        parts.append(cur)
    return parts


def scan(types):
    rows = []
    for f in files:
        lines = open(f).read().split('\n')
        block = None  # ('struct', name) / ('enum', name) / ('trait', name)
        for i, l in enumerate(lines, 1):
            s = l.strip()
            m = re.match(r'pub(?:\(\w+\))? (struct|enum|trait) (\w+)', s)
            if m and s.endswith('{'):
                block = (m.group(1), m.group(2), s.startswith('pub(open) trait') or s.startswith('pub(all)') or True)
                continue
            if s == '}':
                block = None
                continue
            if block and block[0] in ('struct', 'enum'):
                if s.startswith('//') or not s:
                    continue
                if block[0] == 'struct':
                    m2 = re.match(r'(?:mut )?(\w+) : (.*)', s)
                    if m2 and mentions(strip_fn_types(m2.group(2)), types):
                        rows.append((f, i, block[1] + '.' + m2.group(1), 'public-field'))
                    elif m2 and mentions(m2.group(2), types):
                        rows.append((f, i, block[1] + '.' + m2.group(1), 'field-fn-type'))
                else:
                    if mentions(strip_fn_types(s), types):
                        rows.append((f, i, block[1] + '::' + s, 'variant'))
                continue
            if block and block[0] == 'trait':
                m3 = re.match(r'(?:async )?fn (\w+)\((.*)\)\s*->\s*(.*?)(?: raise.*)?(?: = _)?$', s)
                if m3:
                    ps = [p for p in split_top(m3.group(2)) if p.strip() != 'Self']
                    if any(mentions(p, types) for p in ps):
                        rows.append((f, i, 'trait ' + block[1] + '::' + m3.group(1), 'open-trait-method-param'))
                    if mentions(m3.group(3), types):
                        rows.append((f, i, 'trait ' + block[1] + '::' + m3.group(1), 'trait-returns'))
                continue
            m5 = re.match(r'pub type (\w+) = (?:async )?\((.*)\)\s*->', s)
            if m5 and mentions(m5.group(2), types):
                rows.append((f, i, 'type ' + m5.group(1), 'callback-type-param'))
                continue
            m4 = re.match(r'pub (?:async )?fn(?:\[[^\]]*\])? (?:(\w+)::)?(\w+)\((.*)\)\s*->\s*(.*?)(?: raise.*)?$', s)
            if m4:
                recv, name, params, ret = m4.groups()
                sym = (recv + '::' if recv else '') + name
                ps = split_top(params)
                if recv and ps and re.match(r'\s*(?:self : )?Self\b', ps[0]):
                    ps = ps[1:]
                if recv:
                    ret = re.sub(r'\bSelf\b', recv, ret)
                    ps = [re.sub(r'\bSelf\b', recv, p) for p in ps]
                if mentions(ret, types):
                    rows.append((f, i, sym, 'returns'))
                # callback params: function types inside params mentioning set types
                for p in ps:
                    for fm in re.finditer(r'\(([^()]*)\)\s*->', p):
                        if mentions(fm.group(1), types):
                            rows.append((f, i, sym, 'callback-param'))
                            break
                    else:
                        continue
                    break
    return rows


# closure over wrapper types (public readable field / variant payload in value position)
types = set(S)
while True:
    added = set()
    for f, i, sym, kind in scan(types):
        if kind in ('public-field', 'variant'):
            owner = re.split(r'[.:]', sym)[0]
            if owner not in types and owner != 'Controller':
                added.add(owner)
    if not added:
        break
    types |= added
print('TYPES', len(types), sorted(types - S), file=sys.stderr)
for f, i, sym, kind in sorted(set(scan(types))):
    print(f.replace(ROOT + '/', '') + ':' + str(i), sym, kind, sep='\t')
