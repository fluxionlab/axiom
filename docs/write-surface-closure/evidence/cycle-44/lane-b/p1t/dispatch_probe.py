#!/usr/bin/env python3
# M-04 step (2a) third batch (cycle 44 lane B): the trait-dispatch call sites of src/, found by the compiler.
# One-off evidence tool, not a gate, not maintained.
#
# usage (repository root): python3 -B dispatch_probe.py <rev> <scratch-dir> <out-dir>
#
# Method. The tree of <rev> is extracted twice under <scratch-dir> (pristine/ and work/). In work/, every method M of
# every trait T declared in non-test src/ (except DatabaseDriver and TransactionConn, see below) is renamed to
# M__wsc__T in the trait declaration and in every `impl ... T ... with M(` declaration of the tree (src/**.mbt, tests
# and .mbt.md included). Then `moon check --output-json` runs, and every compile error "Type X has no method M" at a
# use site is answered by renaming that one token to M__wsc__T, where T is the trait X resolves to; this repeats
# until the check has no error, first on --target native, then on --target js. Each renamed use site is a place where
# the compiler resolves a call (or a method value) to the trait method T::M: through a trait object, a type parameter,
# or a concrete type's impl. The final check of both targets with no error is the completeness argument: a use of
# T::M that was not renamed would not compile.
# DatabaseDriver and TransactionConn are not probed: their execute/query call sites are the S3/S4 write sinks
# themselves (population.md section 1), and their implementations are the drivers below the sink layer.
#
# Output (out-dir):
#   traits.tsv  : <trait> TAB <method> TAB <trait decl path:line>
#   impls.tsv   : <trait> TAB <method> TAB <impl decl path:line> TAB <decl name as wsc_pop names it> TAB <self type or -> TAB test|src
#   sites.tsv   : <path:line:col> TAB <trait> TAB <method> TAB <receiver type from the message> TAB
#                 <enclosing decl path:line> TAB <enclosing decl name> TAB <vis> TAB <kind> TAB test|src TAB <round:target>
#   log.txt     : per round: target, number of errors, number renamed, unexpected errors
import collections, json, os, re, shutil, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', '..', 'cycle-6', 'derive'))
import wsc_pop  # noqa: E402

rev, scratch, out = sys.argv[1], os.path.abspath(sys.argv[2]), os.path.abspath(sys.argv[3])
os.makedirs(out, exist_ok=True)
ENV = dict(os.environ)
ENV['PATH'] = (os.path.expanduser('~/.moon/bin') + ':/Users/camus/.nvm/versions/node/v26.11.1/bin:'
               '/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:' + ENV.get('PATH', ''))
SKIP = {'DatabaseDriver', 'TransactionConn'}
pristine, work = os.path.join(scratch, 'pristine'), os.path.join(scratch, 'work')
for d in (pristine, work):
    shutil.rmtree(d, ignore_errors=True)
    os.makedirs(d)
    subprocess.run(f'git archive {rev} | tar -x -C {d}', shell=True, check=True)

def files(root):
    for dp, _, fs in os.walk(os.path.join(root, 'src')):
        for f in fs:
            if f.endswith('.mbt') or f.endswith('.mbt.md'):
                yield os.path.relpath(os.path.join(dp, f), root)

def is_test(p):
    return p.endswith('_test.mbt') or p.endswith('_wbtest.mbt') or p.endswith('.mbt.md')

# 1. traits and their methods (non-test src)
traits = collections.OrderedDict()   # T -> {M: decl path:line}
for p in sorted(files(pristine)):
    if is_test(p):
        continue
    L = open(os.path.join(pristine, p), encoding='utf-8').read().split('\n')
    i = 0
    while i < len(L):
        m = re.match(r'^(pub(\([a-z]+\))?\s+)?trait\s+(\w+)', L[i])
        if m:
            t = m.group(3); ms = collections.OrderedDict(); j = i + 1
            while j < len(L) and not L[j].startswith('}'):
                mm = re.match(r'^\s+(async\s+)?fn\s+(\w+)\(', L[j])
                if mm:
                    ms[mm.group(2)] = f'{p}:{j + 1}'
                j += 1
            if t not in SKIP:
                traits[t] = ms
            i = j
        i += 1
with open(os.path.join(out, 'traits.tsv'), 'w', encoding='utf-8') as f:
    for t, ms in traits.items():
        for m, at in ms.items():
            f.write(f'{t}\t{m}\t{at}\n')

def impl_re(t, m):
    return re.compile(r'^((pub\s+)?impl(\[[^\]]*\])?\s+(@[\w/]+\.)?' + t + r'(\[[^\]]*\])?(\s+for\s+(?P<ty>[^\s]+))?'
                      r'\s+with\s+(async\s+)?(fn\s+)?)' + m + r'\(')

# 2. impls in the pristine tree, and the renaming of trait declarations and impls in the work tree
impls = []
decl_cache = {}
def encl(root, p, ln):
    k = (root, p)
    if k not in decl_cache:
        decl_cache[k] = wsc_pop.decls(os.path.join(root, p))
    best = None
    for d in decl_cache[k]:
        if d[0] <= ln:
            best = d
        else:
            break
    return best
pats = [(t, m, impl_re(t, m)) for t, ms in traits.items() for m in ms]
type_impls = collections.defaultdict(set)   # self type -> {(T, M)}
for p in sorted(files(pristine)):
    src = open(os.path.join(pristine, p), encoding='utf-8').read().split('\n')
    changed = False
    for i, line in enumerate(src):
        if not line.lstrip().startswith(('impl', 'pub impl')):
            continue
        for t, m, rx in pats:
            mm = rx.match(line)
            if mm:
                ty = mm.group('ty') or '-'
                d = encl(pristine, p, i + 1)
                impls.append((t, m, f'{p}:{i + 1}', d[1], ty, 'test' if is_test(p) else 'src'))
                type_impls[re.sub(r'^@[\w/]+\.', '', ty)].add((t, m))
                src[i] = rx.sub(lambda g: g.group(1) + f'{m}__wsc__{t}(', line, count=1)
                changed = True
    if changed:
        open(os.path.join(work, p), 'w', encoding='utf-8').write('\n'.join(src))
for t, ms in traits.items():
    for m, at in ms.items():
        p, ln = at.rsplit(':', 1); ln = int(ln)
        fp = os.path.join(work, p)
        src = open(fp, encoding='utf-8').read().split('\n')
        new = re.sub(r'\bfn\s+' + m + r'\(', f'fn {m}__wsc__{t}(', src[ln - 1], count=1)
        assert new != src[ln - 1], at
        src[ln - 1] = new
        open(fp, 'w', encoding='utf-8').write('\n'.join(src))
with open(os.path.join(out, 'impls.tsv'), 'w', encoding='utf-8') as f:
    for r in impls:
        f.write('\t'.join(r) + '\n')

# 3. rounds of moon check
by_method = collections.defaultdict(list)
for t, ms in traits.items():
    for m in ms:
        by_method[m].append(t)
def resolve(typ, m, path, ln):
    cands = by_method.get(m, [])
    base = re.sub(r'^&', '', typ)
    base = re.sub(r'^@[\w/]+\.', '', base)
    base = re.sub(r'\[.*$', '', base)
    if base in cands:
        return base
    own = [t for t in cands if (t, m) in type_impls.get(base, set())]
    if len(own) == 1:
        return own[0]
    # a type parameter: the bound written on the enclosing declaration's line, e.g. `fn[R : RecordReader] f(`
    d = encl(pristine, path, ln)
    if d is not None:
        head = open(os.path.join(pristine, path), encoding='utf-8').read().split('\n')[d[0] - 1]
        mm = re.search(r'\b' + re.escape(base) + r'\s*:\s*(@[\w/]+\.)?(\w+)', head)
        if mm and mm.group(2) in cands:
            return mm.group(2)
    if len(cands) == 1:
        return cands[0]
    return None
sites = []
log = open(os.path.join(out, 'log.txt'), 'w', encoding='utf-8')
renamed = set()
for target in ('native', 'js'):
    for rnd in range(1, 30):
        r = subprocess.run(['moon', 'check', '--target', target, '--output-json'], cwd=work, env=ENV,
                           capture_output=True, text=True)
        errs, todo, other = [], [], []
        for line in (r.stdout + '\n' + r.stderr).split('\n'):
            line = line.strip()
            if not line.startswith('{'):
                continue
            try:
                d = json.loads(line)
            except Exception:
                continue
            if d.get('$message_type') != 'diagnostic' or d.get('level') != 'error':
                continue
            errs.append(d)
            msg = d.get('message', '')
            path = os.path.relpath(os.path.realpath(d['path']), os.path.realpath(work))
            mm = re.match(r'Type (.+) has no method (\w+)\.', msg)
            mt = re.match(r'There is no method (\w+) in trait (\S+)', msg)
            if mm and mm.group(2) in by_method:
                todo.append((path, d['loc'], mm.group(1), mm.group(2), None))
            elif mt and mt.group(1) in by_method and mt.group(2).split('.')[-1] in by_method[mt.group(1)]:
                # an explicit trait call `@pkg.T::M(x, ...)`: the trait is named in the message
                todo.append((path, d['loc'], 'trait ' + mt.group(2).split('.')[-1], mt.group(1), mt.group(2).split('.')[-1]))
            else:
                other.append(f"{path}:{d.get('loc')}\t{msg[:160]}")
        n = 0
        # right to left on each line, so that a renaming does not move the columns of the tokens still to rename
        todo.sort(key=lambda x: (x[0], int(x[1].split(':')[0]), -int(x[1].split('-')[0].split(':')[1])))
        for path, loc, typ, m, named in todo:
            a, b = loc.split('-')
            ln, c1 = map(int, a.split(':'))
            c2 = int(b.split(':')[1]) if ':' in b else c1 + len(m)
            t = named or resolve(typ, m, path, ln)
            if t is None:
                other.append(f'{path}:{loc}\tunresolved receiver {typ} for {m}')
                continue
            fp = os.path.join(work, path)
            src = open(fp, encoding='utf-8').read().split('\n')
            line = src[ln - 1]
            pos = None
            # the token M inside the reported span (the span is the method name, or the whole `T::M` path)
            for mo in re.finditer(r'(?<![\w])' + m + r'(?![\w])', line):
                if c1 - 2 <= mo.start() <= c2:
                    pos = mo.start(); break
            if pos is None:
                other.append(f'{path}:{loc}\tmethod token not found at the reported column')
                continue
            # column in the unmodified file: earlier renamings on this line added `__wsc__<T>` before pos
            shift = sum(len('__wsc__' + g.group(1)) for g in re.finditer(r'\w__wsc__(\w+?)(?=\()', line[:pos]))
            key = (path, ln, pos - shift)
            src[ln - 1] = line[:pos] + f'{m}__wsc__{t}' + line[pos + len(m):]
            open(fp, 'w', encoding='utf-8').write('\n'.join(src))
            renamed.add(key)
            dd = encl(pristine, path, ln)
            sites.append((f'{path}:{ln}:{pos - shift + 1}', t, m, typ, f'{path}:{dd[0]}', dd[1], dd[2], dd[3],
                          'test' if is_test(path) else 'src', f'{rnd}:{target}'))
            n += 1
        log.write(f'round {rnd} target {target}: errors {len(errs)} renamed {n} other {len(other)} exit {r.returncode}\n')
        for o in other:
            log.write('  OTHER\t' + o + '\n')
        log.flush()
        if not errs:
            log.write(f'target {target}: moon check clean after round {rnd}\n')
            break
        if n == 0:
            log.write(f'target {target}: no progress, stopping\n')
            sys.exit(2)
with open(os.path.join(out, 'sites.tsv'), 'w', encoding='utf-8') as f:
    for s in sorted(sites):
        f.write('\t'.join(s) + '\n')
log.write(f'sites {len(sites)} (src {sum(1 for s in sites if s[8] == "src")}), impls {len(impls)} '
          f'(src {sum(1 for i in impls if i[5] == "src")}), traits {len(traits)}, methods {sum(len(v) for v in traits.values())}\n')
log.close()
print(open(os.path.join(out, 'log.txt'), encoding='utf-8').read())
