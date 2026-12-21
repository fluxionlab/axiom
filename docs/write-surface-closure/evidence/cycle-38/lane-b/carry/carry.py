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
#       on the target tree (unresolved, ambiguous or missing = unknown = fail);
#   (5) every premise its 依据 states as a command, or as a whole file, reads the same `src/` content on the
#       target as on the base (see "Premises" below; changed or unknown = fail).
#
# Premises (added in cycle 29, the remedy of the cycle 28 lane B card 1). A 依据 can rest on facts that are not
# declarations: the output of a quoted command (`sed -n '/^import {/,/^}/p' src/driver/pkg.generated.mbti`,
# `git grep … | wc -l`), or a whole file named without a line (`src/driver/moon.pkg`). Both are compared, for the
# row's own 依据 cell and for every cited `(viii)-N` paragraph (one level, as for locations):
#   * Command premise: a backtick span (single or double) whose text starts with a shell command word followed
#     by an argument (COMMAND_RE; `\|` inside a table cell is the Markdown escape of `|`). It is run with bash
#     (120 s alarm, standard input closed so that a fragment that names its files only in the prose fails
#     instead of reading an empty input, LC_ALL=C so that the tools read bytes as the population's commands were
#     run, D=$DERIVE) on two premise trees:
#       - the base premise tree: the normalised base tree, plus population.md and $DERIVE taken from the
#         population revision (the files the commands read), committed into a fresh git repository so that
#         `git grep … HEAD` reads it;
#       - the target premise tree: the same for the normalised target tree, except that every `src/<file>:<line>`
#         of those docs, and every literal line address of a `sed -n` on a `src/` file in the command text, is
#         carried to the target by a line map of that file (base normalised -> target normalised, difflib, lines
#         of equal runs only). A line that is not in an equal run has no image: it is replaced by LINE_GONE, so a
#         command that reads it reads nothing there and its output differs.
#     The premise is the command's standard output and exit status (standard error is diagnostics, e.g. the
#     header of handout.py, DIAGNOSTIC_STDERR; it is kept in premises.txt). The two outputs are compared after
#     masking line numbers (mask_positions: `<path>:<n>[-<m>]`, `@<n>`, `NO-MATCH line <n>`), so a position
#     that moves is not a change, while every other character, counts included, is compared. Same output =
#     'same'; otherwise 'differs'. 'unknown' when, on either tree, the run times out, exits with status >= 126,
#     or writes a standard-error line other than DIAGNOSTIC_STDERR (an error that may have degraded the output
#     on both trees alike).
#   * File premise: a backticked `src/` path without a line that names a file on the base tree; its normalised
#     text is compared whole. A backticked `src/` path that names a directory (a package name) is not compared;
#     summary.txt lists the 沿用 rows that cite one.
#   A row whose premise is 'differs' or 'unknown' is 重裁 with reason `premise-<state>:<premise id>`; summary.txt
#   lists every premise with its state, the rows it reaches and, for a changed one, the masked difference.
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
# M-04 step (2a0) copy (evidence/cycle-38/lane-b/carry/carry.py; review ledger N-49 (3)). The cycle 29 command read
# every location of a row on the row's base. A row re-adjudicated in place keeps the 位置 column and the text written
# before its adjudication marker in the positions of the population tree, and only the text after the marker
# 「裁定：第 <c> 圈，位置取自 <commit>」 in that commit's positions, so with --bases such a row came out 重裁 with
# `unresolved-*` reasons (M-03 end, evidence/cycle-34/carry.txt). Changes, all in where a location is attributed;
# what is compared (the normalised text of the attributed declarations on the base and on the target) is unchanged:
#   - --positions REV (default: --base): the tree the 位置 column, the text before the first marker of a 依据 cell and
#     the section (viii) paragraphs are read on; the text after a marker is read on the marker's commit;
#   - a cited row of population-additions.md (read at the --pop revision) is attributed on the commit its 位置 cell
#     names with 「位置取自 <commit>」, else on the commit that last wrote the row (git blame), instead of being
#     unknown (`unresolved-row:<id>`);
#   - a cited `src/**/moon.pkg` location names no declaration: the whole file is compared (identity `file`), instead of
#     being unknown (`not a MoonBit source file`).
# Usage (repository root):
#   python3 -I carry.py --pop REV:docs/write-surface-closure/population.md --base 0a81e35 --target REV --out DIR
#       [--bases FILE] [--norm full|none|wrong-order] [--target-dir DIR] [--work DIR]
#   --target-dir: compare against an already materialised tree instead of a revision (controls).
#   --bases: lines `id<TAB>revision<TAB>step` (step spelt as in 附录 H, e.g. 「M-03 末」); listed rows use that
#     revision as their base, all others use --base.
#   --premises off: skip condition (5) (control only: the cycle 28 definition).
#   --carry-positions off: run the target premise tree with the base positions left as they are (control only: the
#     fixed-line reading that the cycle 28 acceptance found to report moved positions as changes).
# Output: DIR/rows.tsv (one line per row), DIR/summary.txt (counts, both lists, diagnostics),
#   DIR/premises.txt (every premise: id, text, state, rows, raw outputs on both trees when they differ).
import argparse, collections, difflib, os, re, shutil, subprocess, sys, tempfile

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

POP_PATH = 'docs/write-surface-closure/population.md'
DERIVE = 'docs/write-surface-closure/evidence/cycle-6/derive'
COMMAND_RE = re.compile(r'^(git grep|grep|sed|awk|bash|python3|cat|for|comm|cut|wc|find|rg|ls|D=\S+;|\{)\s+\S')
LINE_GONE = 99999999
# standard-error lines that are diagnostics, not errors (handout.py prints its totals there); any other line on
# either tree makes the premise unknown
DIAGNOSTIC_STDERR = re.compile(r'^#total-mentioning [0-9]+ hands-out [0-9]+$')
SRC_POS_RE = re.compile(r'(src/[A-Za-z0-9_./-]+?\.(?:mbti|mbt|pkg)):([0-9]+)')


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


# the marker of design contract 1 C 「裁定所在的树」, and the earlier form of cycle 30 (M-03 step (4) first batch), which
# names the commit whose src/ equals the adjudication commit's
MARK_RE = re.compile(r'裁定：第 [0-9]+ 圈，位置取自 ([0-9a-f]{7,40})|本段的位置取自裁定提交，其 `src/` 与 `([0-9a-f]{7,40})` 相同')


def read_additions(repo, rev, path='docs/write-surface-closure/population-additions.md'):
    """{id: (location, commit)} for the rows of population-additions.md at rev: the first backticked `src/…:<line>`
    of the 位置 cell, attributed on the commit that cell names (「位置取自 <commit>」) or else on the commit that last
    wrote the row (git blame at rev)."""
    r = subprocess.run(['git', 'show', f'{rev}:{path}'], cwd=repo, capture_output=True, text=True)
    if r.returncode != 0:
        return {}
    out = {}
    for n, l in enumerate(r.stdout.split('\n'), 1):
        m = ROW_RE.match(l)
        if not m:
            continue
        c = [x.strip() for x in l.split('|')]
        loc = re.search(r'`(src/[^`:]+):([0-9]+)`', c[4])
        if not loc:
            continue
        named = re.search(r'位置取自 ([0-9a-f]{7,40})', c[4])
        if named:
            commit = named.group(1)
        else:
            bl = sh(['git', 'blame', '--porcelain', '-L', f'{n},{n}', rev, '--', path], cwd=repo)
            commit = bl.split(' ', 1)[0][:10]
        out[m.group(1)] = (f'{loc.group(1)}:{loc.group(2)}', commit)
    return out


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


def cited_locations(text, own_file, reading='all', with_offset=False):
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
            locs.append((src, lo, hi, toks[i].start()) if with_offset else (src, lo, hi))
        elif cands:
            other.append(f'{cands[0]}:{lo}')
        else:
            locs.append(([], lo, hi, toks[i].start()) if with_offset else ([], lo, hi))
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


# ------------------------------------------------------------------------------------------- premises
def premise_commands(text, in_cell):
    """Quoted commands of one cell or paragraph, in order: double-backtick spans, then single-backtick spans that
    start with a command word and an argument. In a table cell `\\|` is the Markdown escape of `|`."""
    out = [m.group(1) for m in re.finditer(r'`` (.+?) ``', text)]
    rest = re.sub(r'`` .+? ``', ' ', text)
    out += [m.group(1) for m in re.finditer(r'`([^`]+)`', rest) if COMMAND_RE.match(m.group(1))]
    return [c.replace('\\|', '|') for c in out] if in_cell else out


def bare_src_paths(text):
    """Backticked `src/...` paths without a line, outside the quoted commands."""
    rest = re.sub(r'`` .+? ``', ' ', text)
    return [m.group(1) for m in re.finditer(r'`(src/[^`\s:]*)`', rest)]


def mask_positions(s):
    s = re.sub(r'((?:src|docs)/[^\s:`]+):[0-9]+(?:-[0-9]+)?', r'\1:#', s)
    s = re.sub(r'@[0-9]+', '@#', s)
    return re.sub(r'NO-MATCH line [0-9]+', 'NO-MATCH line #', s)


class Premises:
    """Runs command premises on the base and target premise trees and compares whole-file premises; results are
    cached per (base, premise)."""

    def __init__(self, repo, poprev, work, log, carry_positions=True):
        self.repo, self.poprev, self.work, self.log = repo, poprev, work, log
        self.carry_positions = carry_positions
        self.trees, self.maps, self.cache, self.outputs = {}, {}, {}, {}

    def line_map(self, bdir, tdir, path):
        """{base line: target line} over the equal runs of the normalised texts (1-based)."""
        k = (bdir, tdir, path)
        if k not in self.maps:
            a = open(os.path.join(bdir, path), encoding='utf-8').read().split('\n')
            tp = os.path.join(tdir, path)
            b = open(tp, encoding='utf-8').read().split('\n') if os.path.isfile(tp) else []
            m = {}
            if a == b:
                m = {i + 1: i + 1 for i in range(len(a))}
            else:
                for i, j, n in difflib.SequenceMatcher(None, a, b, autojunk=False).get_matching_blocks():
                    m.update({i + x + 1: j + x + 1 for x in range(n)})
            self.maps[k] = m
        return self.maps[k]

    def carry_text(self, text, bdir, tdir):
        def sub(mo):
            path, n = mo.group(1), int(mo.group(2))
            if not os.path.isfile(os.path.join(bdir, path)):
                return mo.group(0)
            return f'{path}:{self.line_map(bdir, tdir, path).get(n, LINE_GONE)}'
        return SRC_POS_RE.sub(sub, text)

    def carry_command(self, cmd, bdir, tdir):
        """Literal line addresses of `sed -n 'A[,B]p' src/<file>` carried to the target."""
        def sub(mo):
            q, a, b, path = mo.group(1), int(mo.group(2)), mo.group(3), mo.group(4)
            if not os.path.isfile(os.path.join(bdir, path)):
                return mo.group(0)
            m = self.line_map(bdir, tdir, path)
            rng = str(m.get(a, LINE_GONE)) + (',' + str(m.get(int(b), LINE_GONE)) if b else '')
            return f"sed -n {q}{rng}p{q} {path}"
        return re.sub(r"sed -n (['\"])([0-9]+)(?:,([0-9]+))?p\1 (src/\S+)", sub, cmd)

    def premise_tree(self, norm_dir, label, base_norm_dir=None):
        """A copy of a normalised tree with the population and $DERIVE of the population revision, committed into
        a fresh repository. For a target tree (base_norm_dir given) the `src/` positions in those docs are
        carried to the target."""
        k = (norm_dir, base_norm_dir)
        if k in self.trees:
            return self.trees[k]
        d = os.path.join(self.work, 'premise-' + label + ('' if self.carry_positions or not base_norm_dir else '-uncarried'))
        if os.path.isdir(d):
            shutil.rmtree(d)
        shutil.copytree(norm_dir, d, symlinks=True)
        shutil.rmtree(os.path.join(d, 'docs'), ignore_errors=True)
        subprocess.run(f'git -C "{self.repo}" archive {self.poprev} {POP_PATH} {DERIVE} | tar -x -C "{d}"',
                       shell=True, check=True)
        carried = 0
        if base_norm_dir and self.carry_positions:
            for dp, dn, fn in os.walk(os.path.join(d, 'docs')):
                for f in fn:
                    if f.endswith(('.md', '.tsv')):
                        p = os.path.join(dp, f)
                        s = open(p, encoding='utf-8').read()
                        t = self.carry_text(s, base_norm_dir, norm_dir)
                        if t != s:
                            open(p, 'w', encoding='utf-8').write(t)
                            carried += 1
        subprocess.run('git init -q && git add -A && git -c user.name=carry -c user.email=carry@localhost '
                       'commit -qm premise-tree', shell=True, cwd=d, check=True)
        self.log.append(f'premise tree {label}: docs from {self.poprev}'
                        + (f', src positions carried to the target in {carried} files' if base_norm_dir else ''))
        if base_norm_dir and not self.carry_positions:
            self.log.append(f'premise tree {label}: positions NOT carried (--carry-positions off, control only)')
        self.trees[k] = d
        return d

    def run(self, tree, cmd):
        env = dict(os.environ, D=DERIVE, LC_ALL='C', LANG='C',
                   PATH=MOON_PATH + ':' + os.environ.get('PATH', ''))
        # standard input is closed: a quoted fragment that names its files only in the prose (e.g. `grep -c PAT`)
        # would otherwise read an empty input and agree with itself; closed, it fails on standard error -> unknown
        r = subprocess.run(['perl', '-e', 'alarm 120; exec @ARGV', 'bash', '-c', 'exec 0<&-; ' + cmd], cwd=tree, env=env,
                           stdin=subprocess.DEVNULL, capture_output=True, text=True)
        return r.returncode, r.stdout, r.stderr

    def command(self, bnorm_dir, tnorm_dir, blabel, tlabel, cmd):
        k = ('cmd', bnorm_dir, tnorm_dir, cmd)
        if k not in self.cache:
            bt = self.premise_tree(bnorm_dir, blabel)
            tt = self.premise_tree(tnorm_dir, tlabel + '-from-' + blabel, base_norm_dir=bnorm_dir)
            tcmd = self.carry_command(cmd, bnorm_dir, tnorm_dir) if self.carry_positions else cmd
            be, bo, berr = self.run(bt, cmd)
            te, to, terr = self.run(tt, tcmd)
            if be < 0 or te < 0 or be >= 126 or te >= 126 or any(
                    l and not DIAGNOSTIC_STDERR.match(l) for l in (berr + terr).split('\n')):
                st = 'unknown'
            elif be != te or mask_positions(bo) != mask_positions(to):
                st = 'differs'
            else:
                st = 'same'
            self.cache[k] = st
            self.outputs[k] = dict(cmd=cmd, tcmd=tcmd, base=(be, bo, berr), target=(te, to, terr),
                                   raw_differs=(bo != to))
        return self.cache[k]

    def file(self, bnorm_dir, tnorm_dir, path):
        k = ('file', bnorm_dir, tnorm_dir, path)
        if k not in self.cache:
            bp, tp = os.path.join(bnorm_dir, path), os.path.join(tnorm_dir, path)
            if not os.path.isfile(tp):
                st = 'differs'
            else:
                st = 'same' if open(bp, encoding='utf-8').read() == open(tp, encoding='utf-8').read() else 'differs'
            self.cache[k] = st
        return self.cache[k]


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
        items = tree.mbti_items(path)
        if not hit and items and hi < items[0][0]:
            # the `package` / `import` header names no item: it is compared as a whole (lane-b copy)
            return [('head', path)], None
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
    if path.endswith('/moon.pkg'):
        return [('file', path)], None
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
    if ident[0] == 'file':
        L = tree.lines(ident[1])
        return ('\n'.join(L), None) if L is not None else (None, 'missing')
    if ident[0] == 'head':
        L, it = tree.lines(ident[1]), tree.mbti_items(ident[1])
        return ('\n'.join(L[:it[0][0] - 1]).rstrip(), None) if L is not None and it else (None, 'missing')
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
    if ident[0] == 'file':
        return f'{ident[1]}(file)'
    if ident[0] == 'head':
        return f'{ident[1]}(header)'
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
    ap.add_argument('--premises', default='on', choices=['on', 'off'])
    ap.add_argument('--carry-positions', default='on', choices=['on', 'off'])
    ap.add_argument('--work')
    ap.add_argument('--positions')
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
    additions = read_additions(repo, a.pop.split(':', 1)[0])
    log.append(f'population-additions rows (cited rows attributed on their own commit): {len(additions)}')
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
    tkey = re.sub(r'[^A-Za-z0-9_.-]', '_', tlabel)[-60:]
    prem = Premises(repo, a.pop.split(':', 1)[0], work, log, carry_positions=(a.carry_positions == 'on'))
    pids, pwhere, prows = {}, collections.defaultdict(list), collections.defaultdict(set)
    dir_rows = collections.defaultdict(set)

    def pid(kind, text, where):
        if (kind, text) not in pids:
            pids[(kind, text)] = f'{kind}{sum(1 for k in pids if k[0] == kind) + 1:02d}'
        if where not in pwhere[(kind, text)]:
            pwhere[(kind, text)].append(where)
        return pids[(kind, text)]

    out_rows, diag = [], collections.Counter()
    raw_changed_norm_same = set()
    for rid, r in rows.items():
        brev, bstep = bases.get(rid, (a.base, None))
        bsha, braw, bnorm = tree_for(brev)
        praw = tree_for(a.positions or a.base)[1]
        marks = [(mm.start(), mm.group(1) or mm.group(2)) for mm in MARK_RE.finditer(r['basis'])]
        reasons, compared, idents, premises = [], [], [], []
        step = steps[rid]['step']
        adjudicated = r['cls'] != '未归类'
        if not adjudicated:
            reasons.append('no-adjudication')
        elif step != '不再裁定' and bstep != step:
            reasons.append('premise:' + step)
        pf, pl = r['pos'].rsplit(':', 1)
        own, err = resolve(praw, pf, int(pl), int(pl))
        if err:
            reasons.append('unresolved-own:' + err)
        else:
            idents += [('own', x) for x in own]
        sections = sorted(set(SEC_RE.findall(r['basis'])))
        cells = [('cite', r['basis'], pf)] + [('sec ' + sname, paras[sname], None)
                                              for sname in sections if sname in paras]
        for role, cell, ownf in cells:
            locs, other = cited_locations(cell, ownf, a.bare_reading, with_offset=True)
            diag['backticked paths outside src/ (not declarations)'] += sum(1 for o in other if not o.startswith('src/'))
            if a.premises == 'on':
                where = role[4:] if role.startswith('sec ') else rid + ' cell'
                for cmd in premise_commands(cell, in_cell=(role == 'cite')):
                    premises.append(('C', cmd, where))
                for path in bare_src_paths(cell):
                    if os.path.isdir(os.path.join(braw.root, path)):
                        dir_rows[path].add(rid)
                        diag['backticked src/ directory without a line (a package name; not compared)'] += 1
                    else:
                        premises.append(('F', path, where))
            for (cands, lo, hi, off) in locs:
                # the tree this location's text was written on: the population tree before the first marker of
                # the row's own cell (and in the section paragraphs), the marker's commit after it
                mk = [c for o, c in marks if o < off] if role == 'cite' else []
                ltree = tree_for(mk[-1])[1] if mk else praw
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
                res = [(c,) + resolve(ltree, c, lo, hi, lenient=len(cands) > 1) for c in cands]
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
            if cr is None and cid in additions:
                cf, cl = additions[cid][0].rsplit(':', 1)
                x, err = resolve(tree_for(additions[cid][1])[1], cf, int(cl), int(cl))
                if err:
                    reasons.append(f'unresolved-row:{cid}:{err}')
                else:
                    idents += [('row ' + cid, y) for y in x]
                continue
            if cr is None:
                reasons.append('unresolved-row:' + cid)
                continue
            cf, cl = cr['pos'].rsplit(':', 1)
            x, err = resolve(praw, cf, int(cl), int(cl))
            if err:
                reasons.append(f'unresolved-row:{cid}:{err}')
            else:
                idents += [('row ' + cid, y) for y in x]
        pcompared, pseen = [], set()
        for kind, text, where in premises:
            i = pid(kind, text, where)
            if (i, where) in pseen:
                continue
            pseen.add((i, where))
            if kind == 'C':
                st = prem.command(bnorm.root, tnorm.root, bsha, tkey, text)
            elif not os.path.isfile(os.path.join(bnorm.root, text)):
                st = 'unknown'  # neither a file nor a directory on the base (e.g. a glob): cannot be compared
            else:
                st = prem.file(bnorm.root, tnorm.root, text)
            prows[(kind, text)].add(rid)
            pcompared.append((i, where, st))
            if st != 'same':
                reasons.append(f'premise-{st}:{i}[{where}]')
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
                             sections=[x for x in sections if x not in paras], premises=pcompared))
        diag['premises compared (sum over rows)'] += len(pcompared)
        diag['declarations compared (sum over rows)'] += len(compared)

    with open(os.path.join(a.out, 'rows.tsv'), 'w', encoding='utf-8') as f:
        f.write('id\tverdict\treasons\t裁定步\t处置\tbase\tn_compared\tn_same_after_normalisation\tcited_rows\tcompared\tsections_not_expanded\tpremises\n')
        for o in out_rows:
            f.write('\t'.join([o['id'], o['verdict'], ' ; '.join(o['reasons']) or '-', o['step'], o['disp'], o['base'],
                               str(len(o['compared'])),
                               str(sum(1 for c in o['compared'] if c[2] == 'same-after-normalisation')),
                               ','.join(o['cited_ids']) or '-',
                               ' ; '.join(f'{c[0]}={show(c[1])}={c[2]}' for c in o['compared']) or '-',
                               ','.join(o['sections']) or '-',
                               ' ; '.join(f'{p[0]}[{p[1]}]={p[2]}' for p in o['premises']) or '-']) + '\n')
    cnt = collections.Counter(o['verdict'] for o in out_rows)
    by_kind = collections.Counter(','.join(sorted({x.split(':')[0] for x in o['reasons']})) or '-' for o in out_rows)
    with open(os.path.join(a.out, 'summary.txt'), 'w', encoding='utf-8') as f:
        f.write('\n'.join(log) + '\n')
        f.write(f'target: {tlabel}; default base: {a.base}; --bases entries: {len(bases)}; normalisation: {a.norm}; '
                f'bare-line reading: {a.bare_reading}; positions: {a.positions or a.base}\n')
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
        # premises (condition (5))
        f.write(f'premises: {a.premises}; command premises {sum(1 for k in pids if k[0] == "C")}, '
                f'file premises {sum(1 for k in pids if k[0] == "F")} (full text and outputs in premises.txt)\n')
        pst = {}
        for o in out_rows:
            for i, where, st in o['premises']:
                pst[i] = st
        for (kind, text), i in sorted(pids.items(), key=lambda kv: kv[1]):
            f.write(f'  {i}\t{pst.get(i, "-")}\tquoted in {", ".join(pwhere[(kind, text)])}\t{text[:120]}\n')
        moved = sorted(pids[('C', v['cmd'])] for k, v in prem.outputs.items()
                       if v['raw_differs'] and prem.cache[k] == 'same')
        f.write(f'command premises whose raw standard output differs between the trees but is the same after masking '
                f'line numbers (positions moved): {len(moved)}: {" ".join(moved)}\n')
        flipped = [o for o in out_rows if any(x.startswith('premise-') for x in o['reasons'])]
        f.write(f'rows with a premise that is not same: {len(flipped)}\n')
        for o in flipped:
            others = [x for x in o['reasons'] if not x.startswith('premise-')]
            f.write(f'  {o["id"]}\t{" ; ".join(x for x in o["reasons"] if x.startswith("premise-"))}'
                    f'\tother reasons: {" ; ".join(others) or "none (沿用 without condition (5))"}\n')
        dr = sorted({r for v in dir_rows.values() for r in v} & {o['id'] for o in out_rows if o['verdict'] == '沿用'})
        f.write(f'沿用 rows whose 依据 names a src/ directory without a line (not compared): {len(dr)}: {" ".join(dr)}\n')
        for path, rs in sorted(dir_rows.items()):
            f.write(f'  {path}: {" ".join(sorted(rs))}\n')
    with open(os.path.join(a.out, 'premises.txt'), 'w', encoding='utf-8') as f:
        f.write('# every premise of condition (5): id, kind (C command, F whole file), state, where it is quoted, rows that\n'
                '# cite it; for a command whose state is not same, both runs (exit status, standard output, standard error)\n'
                '# and the masked standard-output difference\n')
        for (kind, text), i in sorted(pids.items(), key=lambda kv: kv[1]):
            f.write(f'\n## {i} {pst.get(i, "-")}\nquoted in: {", ".join(pwhere[(kind, text)])}\n'
                    f'rows: {" ".join(sorted(prows[(kind, text)]))}\ntext: {text}\n')
            if kind != 'C':
                for k, st in prem.cache.items():
                    if k[0] == 'file' and k[3] == text and st != 'same':
                        bp, tp = os.path.join(k[1], text), os.path.join(k[2], text)
                        bl = open(bp, encoding='utf-8').read().splitlines()
                        tl = open(tp, encoding='utf-8').read().splitlines() if os.path.isfile(tp) else []
                        f.write(f'--- normalised file difference ({os.path.basename(k[1])} -> {os.path.basename(k[2])})\n'
                                + '\n'.join(difflib.unified_diff(bl, tl, 'base', 'target', lineterm='', n=1)) + '\n')
                continue
            for k, v in prem.outputs.items():
                if k[3] != text:
                    continue
                if v['tcmd'] != text:
                    f.write(f'target command (line addresses carried): {v["tcmd"]}\n')
                if prem.cache[k] == 'same':
                    f.write(f'base: exit {v["base"][0]}, {len(v["base"][1].splitlines())} stdout lines; same on target\n')
                    continue
                for side in ('base', 'target'):
                    e, o_, err = v[side]
                    f.write(f'--- {side}: exit {e}\n{o_}' + (f'--- {side} stderr\n{err}' if err else ''))
                d = difflib.unified_diff(mask_positions(v['base'][1]).splitlines(), mask_positions(v['target'][1]).splitlines(),
                                         'base (masked)', 'target (masked)', lineterm='', n=1)
                f.write('--- masked stdout difference\n' + '\n'.join(d) + '\n')
    print(open(os.path.join(a.out, 'summary.txt'), encoding='utf-8').read())


if __name__ == '__main__':
    main()
