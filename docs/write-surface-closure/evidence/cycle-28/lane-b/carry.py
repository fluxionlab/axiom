#!/usr/bin/env python3
# Carry-over comparison for the population of docs/write-surface-closure (design section 6, M-03 step (3b);
# the command M-07 step (2) runs). One-off evidence tool, not a gate.
#
# For every population row it decides whether the row may carry its last adjudication ("沿用") or must be
# adjudicated again ("重裁"). A row carries iff all of the following hold:
#   (1) the row has an adjudication: its 归类 column is not 「未归类」;
#   (2) its own declaration and every declaration cited by its 依据 column, after normalisation (below), are
#       textually identical on the row's base tree and on the target tree; positions may change;
#   (3) its 依据 carries no premise left unchecked on the base: a row whose 附录 H 裁定步 is not 「不再裁定」
#       carries only if --bases gives it a base adjudicated at exactly that step;
#   (4) every location the row names is attributed to declarations on the base tree and each of them is found
#       on the target tree (unresolved, ambiguous or missing = unknown = fail).
#
# What is compared. Every location below, own or cited, is attributed the same way:
#   * A `.mbt` location is attributed to the `///|` block it falls in (one top-level declaration with its doc
#     comment and attributes), identified by package and declaration name, not by position. A name declared in
#     several files of one package (target-specific variants such as `*_native.mbt` / `*_js.mbt`) is compared as
#     the sorted set of its texts; a name repeated inside one file is ambiguous.
#   * A `.mbti` location is attributed to the interface item it falls in (a column-0 line, its indented body and
#     closing brace) and also to that item's source declaration, found by name in the package of the interface
#     file. A symbol of the root interface that the root package does not declare is a re-export: it is
#     attributed to the declaration in the unique package that declares it and to its own entry in the root
#     package's `pub using @<package> {...}` block (the entry line, not the whole block).
#   * Own declaration: the 位置 column.
#   * Cited declarations (the 依据 column): every backticked `path:line` and `path:line`–`:line` range under
#     src/ (a range is attributed to every declaration it overlaps; for a bare `:line` see cited_locations: by
#     default every plausible file is a candidate and every candidate that names a declaration is compared, a
#     superset of the one meant), and every cited population row id (TR/HX/SC/OV/AD/SW/SN-nnn, ranges such as
#     SW-001–SW-044 expanded), which brings in that row's own declaration (one level).
#   * Cited shared-condition paragraphs (`(viii)-N` of section 1, e.g. 「(viii)-1 的共用条件」): the backticked
#     locations of the paragraph are compared as above (role `sec (viii)-N`, one level).
#   * Not expanded: citations of the other derivation sections and of the appendices (「(vi)-4」, 「附录 C」 ...).
#     They are call-site tables and command outputs. They are listed per row in column `sections_not_expanded`;
#     summary.txt lists the 沿用 rows that cite one.
#   * Backticked paths outside src/ (evidence files, the review ledger) are not declarations; they are counted.
#
# Normalisation (design contract 3 class B rules 1 and 2 in this order, then dropping the capability
# parameter), applied to every `.mbt` file under src/ except src/internal/, followed by `moon fmt` on the tree:
#   rule 1: `.storage(@kernel.Cap::mint())` -> `.storage` (newline and trailing comma inside the parentheses allowed)
#   rule 2: `@kernel.Cap::mint()` is dropped together with the comma and whitespace that follow it
#   param : `_cap : @kernel.Cap` is dropped together with an adjacent comma
#   `.mbti`: `@kernel.Cap` is dropped from parameter lists (`(Self, @kernel.Cap, X)` -> `(Self, X)`)
# The same normalisation is applied to the base and the target tree. Negative controls: --norm none skips it,
# --norm wrong-order applies rule 2 before rule 1.
#
# Usage (repository root):
#   python3 -I carry.py --pop REV:docs/write-surface-closure/population.md --base 0a81e35 --target REV --out DIR
#       [--bases FILE] [--norm full|none|wrong-order] [--target-dir DIR] [--work DIR]
#   --target-dir: compare against an already materialised tree instead of a revision (controls).
#   --bases: lines `id<TAB>revision<TAB>step` (step spelt as in 附录 H, e.g. 「M-03 末」); listed rows use that
#     revision as their base, all others use --base.
# Output: DIR/rows.tsv (one line per row), DIR/summary.txt (counts, both lists, diagnostics).
import argparse, collections, os, re, shutil, subprocess, sys, tempfile

MOON_PATH = os.path.expanduser('~/.moon/bin') + ':/opt/homebrew/bin'
ROW_RE = re.compile(r'^\| ([A-Z]{2}-[0-9]+) \|')
H_RE = re.compile(r'^\| `([A-Z]{2}-[0-9]+)` \|')
ID_RE = re.compile(r'(?<![A-Za-z])(TR|HX|SC|OV|AD|SW|SN)-([0-9]{3})(?:\s*[–—-]\s*(?:(TR|HX|SC|OV|AD|SW|SN)-)?([0-9]{3}))?')
SEC_RE = re.compile(r'\((?:i|ii|iii|iv|v|vi|vii|viii|ix|x|xi|xii|xiii|xiv|xv|xvi)\)-[0-9]+|附录 [A-H]')

FN = re.compile(r'^(pub(\([a-z]+\))?\s+)?(priv\s+)?(async\s+)?fn(\[[^\]]*\])?\s+([A-Za-z0-9_:]+)')
IMPL = re.compile(r'^(pub\s+)?impl(\[[^\]]*\])?\s+([@A-Za-z0-9_.]+)(\[[^\]]*\])?(\s+for\s+([@A-Za-z0-9_.]+)(\[[^\]]*\])?)?\s+with\s+(async\s+)?(fn\s+)?([A-Za-z0-9_]+)')
IMPL_BARE = re.compile(r'^(pub\s+)?impl(\[[^\]]*\])?\s+([@A-Za-z0-9_.]+)(\[[^\]]*\])?\s+for\s+([@A-Za-z0-9_.]+)')
OTHER = re.compile(r'^(pub(\([a-z]+\))?\s+)?(priv\s+)?(struct|enum|trait|type|suberror|typealias|let|const|extern|test|fnalias|using|traitalias)\b\s*("[^"]*"|[A-Za-z0-9_@.]+)?')
TYPE_KW = {'struct', 'enum', 'trait', 'type', 'suberror', 'typealias', 'traitalias'}


def sh(cmd, cwd=None):
    return subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, check=True).stdout


def decl_key(line):
    m = FN.match(line)
    if m:
        return 'fn ' + m.group(6)
    m = IMPL.match(line)
    if m:
        tr = m.group(3).split('.')[-1]
        ty = (m.group(6) or m.group(3)).split('.')[-1]
        return f'impl {tr} for {ty} :: {m.group(10)}'
    m = IMPL_BARE.match(line)
    if m:
        return f'impl {m.group(3).split(".")[-1]} for {m.group(5).split(".")[-1]}'
    m = OTHER.match(line)
    if m:
        kw, name = m.group(4), (m.group(5) or '')
        if kw in TYPE_KW:
            return 'type ' + name
        if kw in ('let', 'const'):
            return 'value ' + name
        return f'{kw} {name}'.strip()
    return None


def mbti_key(line):
    m = re.match(r'^pub(\([a-z]+\))?\s+(async\s+)?fn(\[[^\]]*\])?\s+([A-Za-z0-9_:]+)', line)
    if m:
        return 'fn ' + m.group(4)
    m = re.match(r'^pub(\([a-z]+\))?\s+(struct|enum|trait|type|suberror|typealias|traitalias)\s+([A-Za-z0-9_]+)', line)
    if m:
        return 'type ' + m.group(3)
    m = re.match(r'^(pub\s+)?impl(\[[^\]]*\])?\s+([@A-Za-z0-9_.]+)(\[[^\]]*\])?\s+for\s+([@A-Za-z0-9_.]+)', line)
    if m:
        return f'impl {m.group(3).split(".")[-1]} for {m.group(5).split(".")[-1]}'
    m = re.match(r'^pub using @([a-z_]+) \{(type |trait )?([A-Za-z0-9_]+)\}$', line)
    if m:
        return f'using {m.group(1)} ' + ('type ' if m.group(2) else 'fn ') + m.group(3)
    return None


def is_test(path):
    return path.endswith('_test.mbt') or path.endswith('_wbtest.mbt')


class Tree:
    """A materialised tree: declaration blocks of .mbt files and items of .mbti files."""

    def __init__(self, root):
        self.root = root
        self.cache = {}

    def lines(self, path):
        k = ('lines', path)
        if k not in self.cache:
            p = os.path.join(self.root, path)
            self.cache[k] = open(p, encoding='utf-8').read().split('\n') if os.path.isfile(p) else None
        return self.cache[k]

    def mbt_blocks(self, path):
        """[(first, last, key, text)], 1-based inclusive, one per `///|` block."""
        k = ('blocks', path)
        if k in self.cache:
            return self.cache[k]
        L = self.lines(path)
        out = []
        if L is not None:
            marks = [i for i, l in enumerate(L) if l.startswith('///|')] + [len(L)]
            for a, b in zip(marks, marks[1:]):
                keys = [decl_key(L[j]) for j in range(a + 1, b) if L[j] and L[j][0] not in ' \t}/#)]']
                keys = [x for x in keys if x]
                body = L[a:b]
                while body and not body[-1].strip():
                    body.pop()
                key = keys[0] if len(keys) == 1 else ('AMBIGUOUS-BLOCK ' + ' | '.join(keys) if keys else None)
                out.append((a + 1, a + len(body), key, '\n'.join(body)))
        self.cache[k] = out
        return out

    def mbti_items(self, path):
        k = ('items', path)
        if k in self.cache:
            return self.cache[k]
        L = self.lines(path)
        out = []
        if L is not None:
            i = 0
            while i < len(L):
                l = L[i]
                if l and l[0] not in ' \t}/' and not l.startswith(('import', 'package')):
                    j = i + 1
                    while j < len(L) and L[j] and L[j][0] in ' \t':
                        j += 1
                    if j < len(L) and L[j].startswith('}'):
                        j += 1
                    out.append((i + 1, j, mbti_key(l), '\n'.join(L[i:j])))
                    i = j
                else:
                    i += 1
        self.cache[k] = out
        return out

    def package_files(self, pkg):
        d = os.path.join(self.root, pkg)
        if not os.path.isdir(d):
            return []
        return sorted(os.path.join(pkg, f) for f in os.listdir(d)
                      if f.endswith('.mbt') and os.path.isfile(os.path.join(d, f)))

    def all_packages(self):
        out = []
        for dp, dn, fn in os.walk(os.path.join(self.root, 'src')):
            if any(f.endswith('.mbt') for f in fn):
                out.append(os.path.relpath(dp, self.root))
        return sorted(out)

    def find_decl(self, pkg, key, tests=False):
        hits = []
        for f in self.package_files(pkg):
            if is_test(f) != tests:
                continue
            hits += [(f, b) for b in self.mbt_blocks(f) if b[2] == key]
        return hits

    def find_item(self, path, key):
        return [it for it in self.mbti_items(path) if it[2] == key]


def pkg_of(path):
    return os.path.dirname(path)


# ------------------------------------------------------------------------------------------- normalisation
def rule1(s):
    return re.sub(r'\.storage\(\s*@kernel\.Cap::mint\(\),?\s*\)', '.storage', s)


def rule2(s):
    s = re.sub(r'@kernel\.Cap::mint\(\),\s*', '', s)
    return re.sub(r'@kernel\.Cap::mint\(\)', '', s)


def drop_param(s):
    s = re.sub(r'\n[ \t]*_cap : @kernel\.Cap,[ \t]*(?=\n)', '', s)
    s = re.sub(r'_cap : @kernel\.Cap,\s*', '', s)
    return re.sub(r',\s*_cap : @kernel\.Cap(?=\s*\))', '', s)


def normalise_tree(root, mode, log):
    if mode == 'none':
        log.append(f'normalise {os.path.basename(root)}: none')
        return
    order = [rule1, rule2] if mode == 'full' else [rule2, rule1]
    changed = 0
    for dp, dn, fn in os.walk(os.path.join(root, 'src')):
        rel = os.path.relpath(dp, root)
        if rel == 'src/internal' or rel.startswith('src/internal/'):
            continue
        for f in fn:
            p = os.path.join(dp, f)
            if os.path.islink(p):
                continue
            if f.endswith('.mbt'):
                s = open(p, encoding='utf-8').read()
                t = s
                for r in order:
                    t = r(t)
                t = drop_param(t)
            elif f.endswith('.mbti'):
                s = open(p, encoding='utf-8').read()
                t = re.sub(r',\s*@kernel\.Cap(?=\s*[,)])', '', s)
                t = re.sub(r'\(\s*@kernel\.Cap,\s*', '(', t)
                t = re.sub(r'\(\s*@kernel\.Cap\s*\)', '()', t)
            else:
                continue
            if t != s:
                open(p, 'w', encoding='utf-8').write(t)
                changed += 1
    env = dict(os.environ, PATH=MOON_PATH + ':' + os.environ.get('PATH', ''))
    r = subprocess.run(['moon', 'fmt'], cwd=root, capture_output=True, text=True, env=env)
    log.append(f'normalise {os.path.basename(root)}: mode={mode}, files rewritten={changed}, moon fmt exit={r.returncode}')
    if r.returncode != 0:
        sys.exit('moon fmt failed in ' + root + '\n' + r.stderr[-2000:])


def materialise(repo, rev, work, mode, log):
    sha = sh(['git', 'rev-parse', '--short', rev + '^{commit}'], cwd=repo).strip()
    raw = os.path.join(work, f'raw-{sha}')
    if not os.path.isdir(raw):
        os.makedirs(raw)
        subprocess.run(f'git -C "{repo}" archive {sha} | tar -x -C "{raw}"', shell=True, check=True)
    norm = os.path.join(work, f'norm-{mode}-{sha}')
    if not os.path.isdir(norm):
        shutil.copytree(raw, norm, symlinks=True)
        normalise_tree(norm, mode, log)
    return sha, Tree(raw), Tree(norm)


# ------------------------------------------------------------------------------------------- population
def read_pop(repo, spec):
    rev, path = spec.split(':', 1)
    text = sh(['git', 'show', f'{rev}:{path}'], cwd=repo)
    rows, steps = collections.OrderedDict(), {}
    for l in text.split('\n'):
        m = ROW_RE.match(l)
        if m:
            c = [x.strip() for x in l.split('|')]
            rows[c[1]] = dict(id=c[1], sym=c[3], pos=c[4].strip('`'), cls=c[6], basis='|'.join(c[7:-1]).strip())
            continue
        m = H_RE.match(l)
        if m:
            c = [x.strip() for x in l.split('|')]
            steps[m.group(1)] = dict(locked=c[2], disp=c[3], step=c[6])
    return rows, steps, section_paragraphs(text)


def expand_ids(text):
    out = []
    for m in ID_RE.finditer(text):
        p, a, p2, b = m.group(1), int(m.group(2)), m.group(3), m.group(4)
        if b and (p2 is None or p2 == p) and int(b) >= a:
            out += [f'{p}-{n:03d}' for n in range(a, int(b) + 1)]
        else:
            out.append(f'{p}-{a:03d}')
            if b and p2:
                out.append(f'{p2}-{int(b):03d}')
    return out


def cited_locations(text, own_file, reading='all'):
    """([(candidate paths, lo, hi)], [other paths]) from the backticked locations of one cell.

    An explicit `path:line` has one candidate. A bare `:line` means "same file as before", but the prose does not
    always say which file that is (it can return to the row's own file after a parenthetical cite of another
    file, or follow a command whose output lives in a third file). With reading='all' its candidates are the
    closest preceding explicit path, the row's 位置 file (`own_file`; None for a section paragraph) and every
    other explicit path of the cell; reading='preceding' takes the closest preceding explicit path only (for a
    section paragraph without one: the closest following). A range `x`–`y` takes the candidates of `x`."""
    toks = list(re.finditer(r'`([^`]*)`', text))
    explicit = [(t.start(), re.match(r'^((?:src|docs|scripts)/[^ :`]*):([0-9]+)$', t.group(1))) for t in toks]
    explicit = [(pos, m.group(1)) for pos, m in explicit if m]
    locs, other, last = [], [], None
    i = 0
    while i < len(toks):
        s = toks[i].group(1)
        m = re.match(r'^((?:src|docs|scripts)/[^ :`]*):([0-9]+)$', s)
        m2 = re.match(r'^:([0-9]+)$', s)
        if m:
            cands, lo = [m.group(1)], int(m.group(2))
            last = m.group(1)
        elif m2:
            lo = int(m2.group(1))
            if reading == 'all':
                cands = [last, own_file] + [pth for pos, pth in explicit]
            else:
                cands = [last or next((pth for pos, pth in explicit if pos > toks[i].start()), None)]
            cands = list(dict.fromkeys(c for c in cands if c))
        else:
            if re.match(r'^(src|docs|scripts)/', s):
                other.append(s)
            i += 1
            continue
        hi = lo
        if i + 1 < len(toks):
            between = text[toks[i].end():toks[i + 1].start()]
            nxt = toks[i + 1].group(1)
            n = re.match(r'^:([0-9]+)$', nxt) or (len(cands) == 1 and re.match('^' + re.escape(cands[0]) + r':([0-9]+)$', nxt))
            if between.strip() in ('–', '-', '—') and n:
                hi = int(n.group(1))
                i += 1
        src = [c for c in cands if c.startswith('src/')]
        if src:
            locs.append((src, lo, hi))
        elif cands:
            other.append(f'{cands[0]}:{lo}')
        else:
            locs.append(([], lo, hi))
        i += 1
    return locs, other


def section_paragraphs(text):
    """{'(viii)-N': paragraph text} of section 1 (viii) of population.md."""
    try:
        sec = text[text.index('### (viii)'):]
        sec = sec[:sec.index('\n### ', 1)]
    except ValueError:
        return {}
    parts = re.split(r'\n\*\*(\(viii\)-[0-9]+)', sec)
    return {parts[i]: parts[i + 1] for i in range(1, len(parts), 2)}


# ------------------------------------------------------------------------------------------- resolution
def mbti_source(tree, mbti_path, key):
    pkg = pkg_of(mbti_path)
    if key.startswith('impl '):
        keys = set()
        for f in tree.package_files(pkg):
            if not is_test(f):
                keys |= {b[2] for b in tree.mbt_blocks(f) if b[2] and (b[2] == key or b[2].startswith(key + ' :: '))}
        return [('mbt', pkg, k, False) for k in sorted(keys)] or None
    if key.startswith('using '):
        _, sub, rest = key.split(' ', 2)
        return reexport(tree, 'src/' + sub, rest)
    if tree.find_decl(pkg, key):
        return [('mbt', pkg, key, False)]
    if pkg == 'src':
        # a symbol of the root interface that the root package does not declare is a re-export: take the unique
        # package that declares it
        found = [p for p in tree.all_packages()
                 if p != 'src' and not p.startswith('src/internal') and tree.find_decl(p, key)]
        if len(found) == 1:
            return reexport(tree, found[0], key)
    return None


def reexport(tree, origin, key):
    """A root re-export stands for the origin declaration and for the root `pub using @<pkg> {...}` block naming it."""
    if not tree.find_decl(origin, key):
        return None
    name = key.split(' ', 1)[1]
    using = 'using @' + os.path.basename(origin)
    blocks = [b for _, b in tree.find_decl('src', using)]
    if len(blocks) != 1 or using_entry(blocks[0][3], name) is None:
        return None
    return [('mbt', origin, key, False), ('using', 'src', using, name)]


def using_entry(block_text, name):
    """The entry lines of `name` in a `pub using @pkg { ... }` block (e.g. `  type X,` or `  f,`), or None."""
    hits = [l for l in block_text.split('\n')
            if re.search(r'(?<![A-Za-z0-9_])' + re.escape(name) + r'(?![A-Za-z0-9_])', l) and not l.startswith('///')]
    return '\n'.join(hits) if hits else None


def resolve(tree, path, lo, hi, lenient=False):
    """Identities of the declarations at path:lo..hi: [('mbti', path, key) | ('mbt', pkg, key, in_test)].
    Strict: any item or block of the range that cannot be attributed makes the whole location unknown.
    lenient (a candidate file of a bare `:line` that has other candidates): such items are skipped, and the
    location is unknown only if nothing in it can be attributed."""
    skip = []
    if tree.lines(path) is None:
        return None, f'no such file {path}'
    if path.endswith('.mbti'):
        hit = [it for it in tree.mbti_items(path) if it[0] <= hi and it[1] >= lo]
        if not hit:
            return None, f'no interface item at {path}:{lo}'
        ids = []
        for it in hit:
            if not it[2]:
                skip.append(f'unkeyed interface item at {path}:{it[0]}')
                continue
            src = mbti_source(tree, path, it[2])
            if src is None:
                skip.append(f'no unique source declaration for [{it[2]}] of {path}:{it[0]}')
                continue
            ids += [('mbti', path, it[2])] + src
        if skip and (not lenient or not ids):
            return None, skip[0]
        return ids, None
    if not path.endswith('.mbt'):
        return None, f'not a MoonBit source file {path}'
    hit = [b for b in tree.mbt_blocks(path) if b[0] <= hi and b[1] >= lo]
    if not hit:
        return None, f'no declaration block at {path}:{lo}'
    ids = []
    for b in hit:
        if not b[2] or b[2].startswith('AMBIGUOUS'):
            skip.append(f'block without exactly one declaration at {path}:{b[0]}')
            continue
        hits = tree.find_decl(pkg_of(path), b[2], tests=is_test(path))
        if len({f for f, _ in hits}) != len(hits):
            skip.append(f'declaration key repeated within one file: {b[2]} ({path})')
            continue
        ids.append(('mbt', pkg_of(path), b[2], is_test(path)))
    if skip and (not lenient or not ids):
        return None, skip[0]
    return ids, None


def text_of(tree, ident):
    if ident[0] == 'using':
        # a re-export is compared by its own entry in the root `pub using` block, not by the whole block
        h = tree.find_decl(ident[1], ident[2])
        if len(h) != 1:
            return None, 'missing' if not h else 'ambiguous'
        e = using_entry(h[0][1][3], ident[3])
        return (e, None) if e is not None else (None, 'missing')
    if ident[0] == 'mbti':
        h = tree.find_item(ident[1], ident[2])
        return (h[0][3], None) if len(h) == 1 else (None, 'missing' if not h else 'ambiguous')
    h = tree.find_decl(ident[1], ident[2], tests=ident[3])
    if not h:
        return None, 'missing'
    if len({f for f, _ in h}) != len(h):
        return None, 'ambiguous'
    # one declaration per file; several files only for target-specific variants (e.g. *_native.mbt / *_js.mbt):
    # compared as the sorted multiset of their texts, so moving a declaration between files is a position change
    return '\n\x00\n'.join(sorted(b[3] for _, b in h)), None


def show(ident):
    if ident[0] == 'using':
        return f'{ident[1]}{{{ident[2]} :: {ident[3]}}}'
    return f'{ident[1]}{{{ident[2]}}}' if ident[0] == 'mbt' else f'{ident[1]}[{ident[2]}]'


# ------------------------------------------------------------------------------------------- main
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--repo', default='.')
    ap.add_argument('--pop', required=True)
    ap.add_argument('--base', required=True)
    ap.add_argument('--bases')
    ap.add_argument('--target')
    ap.add_argument('--target-dir')
    ap.add_argument('--norm', default='full', choices=['full', 'none', 'wrong-order'])
    ap.add_argument('--bare-reading', default='all', choices=['all', 'preceding'])
    ap.add_argument('--work')
    ap.add_argument('--out', required=True)
    a = ap.parse_args()
    if bool(a.target) == bool(a.target_dir):
        sys.exit('give exactly one of --target and --target-dir')
    repo = os.path.abspath(a.repo)
    work = a.work or tempfile.mkdtemp(prefix='carry-')
    os.makedirs(work, exist_ok=True)
    os.makedirs(a.out, exist_ok=True)
    log = []
    rows, steps, paras = read_pop(repo, a.pop)
    log.append(f'population {a.pop}: {len(rows)} rows; 附录 H entries {len(steps)}')
    if set(rows) != set(steps):
        sys.exit('population rows and 附录 H entries differ')

    bases = {}
    if a.bases:
        for l in open(a.bases, encoding='utf-8'):
            if l.strip() and not l.startswith('#'):
                rid, rev, step = l.rstrip('\n').split('\t')
                bases[rid] = (rev, step)
    trees = {}

    def tree_for(rev):
        if rev not in trees:
            trees[rev] = materialise(repo, rev, work, a.norm, log)
        return trees[rev]

    if a.target_dir:
        tdir = os.path.abspath(a.target_dir)
        traw = Tree(tdir)
        tnorm_dir = os.path.join(work, f'norm-{a.norm}-dir-{os.path.basename(tdir.rstrip("/"))}')
        if os.path.isdir(tnorm_dir):
            shutil.rmtree(tnorm_dir)
        shutil.copytree(tdir, tnorm_dir, symlinks=True)
        normalise_tree(tnorm_dir, a.norm, log)
        tlabel, tnorm = 'dir ' + tdir, Tree(tnorm_dir)
    else:
        tlabel, traw, tnorm = tree_for(a.target)

    out_rows, diag = [], collections.Counter()
    raw_changed_norm_same = set()
    for rid, r in rows.items():
        brev, bstep = bases.get(rid, (a.base, None))
        bsha, braw, bnorm = tree_for(brev)
        reasons, compared, idents = [], [], []
        step = steps[rid]['step']
        adjudicated = r['cls'] != '未归类'
        if not adjudicated:
            reasons.append('no-adjudication')
        elif step != '不再裁定' and bstep != step:
            reasons.append('premise:' + step)
        pf, pl = r['pos'].rsplit(':', 1)
        own, err = resolve(braw, pf, int(pl), int(pl))
        if err:
            reasons.append('unresolved-own:' + err)
        else:
            idents += [('own', x) for x in own]
        sections = sorted(set(SEC_RE.findall(r['basis'])))
        cells = [('cite', r['basis'], pf)] + [('sec ' + sname, paras[sname], None)
                                              for sname in sections if sname in paras]
        for role, cell, ownf in cells:
            locs, other = cited_locations(cell, ownf, a.bare_reading)
            diag['backticked paths outside src/ (not declarations)'] += len(other)
            for (cands, lo, hi) in locs:
                # an explicit location has one candidate and any failure to attribute it is unknown; a bare
                # `:line` with several candidate files compares every candidate that names a declaration (a
                # superset of the meant one), and is unknown only when none does
                kind = 'unresolved-' + role.split()[0]
                if not cands:
                    if role.startswith('sec'):
                        # a command-output line of a section paragraph that names no file (e.g. (viii)-3 (a):
                        # "`:203` HX-085"); the row id next to it identifies the member row
                        diag['bare `:line` in a section paragraph that names no file (not compared)'] += 1
                    else:
                        reasons.append(f'{kind}:bare :{lo} with no path in the cell')
                    continue
                res = [(c,) + resolve(braw, c, lo, hi, lenient=len(cands) > 1) for c in cands]
                ok = [x for c, x, err in res if not err]
                if len(cands) > 1:
                    diag['bare `:line` with more than one candidate file'] += 1
                    diag['  of which more than one names a declaration'] += len(ok) > 1
                if not ok:
                    reasons += [f'{kind}:{err}' for c, x, err in res]
                    continue
                for x in ok:
                    idents += [(role, y) for y in x]
        cited_ids = []
        for cid in expand_ids(r['basis']):
            if cid == rid or cid in cited_ids:
                continue
            cited_ids.append(cid)
            cr = rows.get(cid)
            if cr is None:
                reasons.append('unresolved-row:' + cid)
                continue
            cf, cl = cr['pos'].rsplit(':', 1)
            x, err = resolve(braw, cf, int(cl), int(cl))
            if err:
                reasons.append(f'unresolved-row:{cid}:{err}')
            else:
                idents += [('row ' + cid, y) for y in x]
        seen = set()
        for role, ident in idents:
            if ident in seen:
                continue
            seen.add(ident)
            bt, e1 = text_of(bnorm, ident)
            tt, e2 = text_of(tnorm, ident)
            if e1:
                st = 'base-' + e1
            elif e2:
                st = 'target-' + e2
            elif bt != tt:
                st = 'differs'
            else:
                st = 'same'
                rb, _ = text_of(braw, ident)
                rt, _ = text_of(traw, ident)
                if rb is not None and rt is not None and rb != rt:
                    st = 'same-after-normalisation'
                    raw_changed_norm_same.add(ident)
            compared.append((role, ident, st))
            if not st.startswith('same'):
                reasons.append(f'{st}:{show(ident)}')
        out_rows.append(dict(id=rid, verdict='沿用' if not reasons else '重裁', reasons=reasons, compared=compared,
                             step=step, disp=steps[rid]['disp'], base=bsha, cited_ids=cited_ids,
                             sections=[x for x in sections if x not in paras]))
        diag['declarations compared (sum over rows)'] += len(compared)

    with open(os.path.join(a.out, 'rows.tsv'), 'w', encoding='utf-8') as f:
        f.write('id\tverdict\treasons\t裁定步\t处置\tbase\tn_compared\tn_same_after_normalisation\tcited_rows\tcompared\tsections_not_expanded\n')
        for o in out_rows:
            f.write('\t'.join([o['id'], o['verdict'], ' ; '.join(o['reasons']) or '-', o['step'], o['disp'], o['base'],
                               str(len(o['compared'])),
                               str(sum(1 for c in o['compared'] if c[2] == 'same-after-normalisation')),
                               ','.join(o['cited_ids']) or '-',
                               ' ; '.join(f'{c[0]}={show(c[1])}={c[2]}' for c in o['compared']) or '-',
                               ','.join(o['sections']) or '-']) + '\n')
    cnt = collections.Counter(o['verdict'] for o in out_rows)
    by_kind = collections.Counter(','.join(sorted({x.split(':')[0] for x in o['reasons']})) or '-' for o in out_rows)
    with open(os.path.join(a.out, 'summary.txt'), 'w', encoding='utf-8') as f:
        f.write('\n'.join(log) + '\n')
        f.write(f'target: {tlabel}; default base: {a.base}; --bases entries: {len(bases)}; normalisation: {a.norm}; '
                f'bare-line reading: {a.bare_reading}\n')
        f.write(f'rows {len(out_rows)}: 沿用 {cnt["沿用"]}, 重裁 {cnt["重裁"]}\n')
        f.write('rows by the set of reason kinds:\n')
        for k, v in sorted(by_kind.items()):
            f.write(f'  {v}\t{k}\n')
        f.write('重裁 rows among the adjudicated rows whose 裁定步 is 不再裁定, with reasons:\n')
        for o in out_rows:
            if o['verdict'] == '重裁' and o['step'] == '不再裁定':
                f.write(f'  {o["id"]}\t{" ; ".join(o["reasons"])}\n')
        f.write(f'declarations whose raw text differs between base and target but whose normalised text is identical: '
                f'{len(raw_changed_norm_same)}\n')
        for x in sorted(raw_changed_norm_same, key=show):
            f.write('  ' + show(x) + '\n')
        f.write('沿用 rows with at least one such declaration: '
                + ' '.join(o['id'] for o in out_rows if o['verdict'] == '沿用'
                           and any(c[2] == 'same-after-normalisation' for c in o['compared'])) + '\n')
        dep = [o['id'] for o in out_rows if o['verdict'] == '沿用' and o['sections']]
        f.write(f'沿用 rows whose 依据 also cites a derivation section or appendix that is not expanded: {len(dep)}: '
                + ' '.join(dep) + '\n')
        for k, v in sorted(diag.items()):
            f.write(f'{k}: {v}\n')
        f.write('沿用: ' + ' '.join(o['id'] for o in out_rows if o['verdict'] == '沿用') + '\n')
        f.write('重裁: ' + ' '.join(o['id'] for o in out_rows if o['verdict'] == '重裁') + '\n')
    print(open(os.path.join(a.out, 'summary.txt'), encoding='utf-8').read())


if __name__ == '__main__':
    main()
