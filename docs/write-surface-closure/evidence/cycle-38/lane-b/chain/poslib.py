#!/usr/bin/env python3
# M-04 step (2a0): position map from the population tree (0a81e35) to the tree being derived. One-off evidence tool,
# not a gate, not maintained.
#
# The archived derivation (evidence/cycle-6/derive/) carries two kinds of input that are not derived from the tree:
#   - judgements made by reading a call site (S4 DML / read, S5 sink / not a sink, the storage-site labels of
#     population.md appendix A.2, the rebinding-site reasons), keyed by `path:line` on 0a81e35;
#   - constants of gen_population.py and row-ids.tsv, keyed by `path:line` on 0a81e35.
# To derive on another tree these keys are carried to that tree by identity, never by line number:
#   - a `.mbt` line is identified by its enclosing top-level declaration (the declaration parser of wsc_pop.py:
#     name and kind, with the ordinal among same-named declarations of the file) and, for a line inside the
#     declaration, by its normalised text and the ordinal of that text inside the declaration;
#   - a `.mbti` line (or a `.mbt` line before the first declaration) by its normalised text and its ordinal in the file.
# Normalisation drops what M-03/M-04 added to signatures and calls (design contract 3 class B rules 1 and 2 and the
# capability parameter, as in evidence/cycle-29/carry.py) and all whitespace. On the population tree itself the map
# is the identity (every key is found at its own line), which the positive control checks byte for byte.
# A key that is not found gives None: the caller reports it, it is never guessed.
import os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ARCH = os.environ.get('ARCH_DERIVE', 'docs/write-surface-closure/evidence/cycle-6/derive')
sys.path.insert(0, ARCH)
import wsc_pop  # noqa: E402

_R1 = re.compile(r'\.storage\(\s*@kernel\.Cap::mint\(\)\s*,?\s*\)')
_R2 = re.compile(r'@kernel\.Cap::mint\(\)\s*,?')
_P = re.compile(r'_?cap\s*:\s*@kernel\.Cap\s*,?|,\s*_?cap\s*:\s*@kernel\.Cap')
_M = re.compile(r'@kernel\.Cap\s*,\s*|,\s*@kernel\.Cap(?=\s*[,)])|\(@kernel\.Cap\)')


def norm(s):
    s = _R1.sub('.storage', s)
    s = _R2.sub('', s)
    s = _P.sub('', s)
    s = _M.sub(lambda m: '()' if m.group(0).startswith('(') else '', s)
    return re.sub(r'\s+', '', s)


class Tree:
    def __init__(self, root):
        self.root = root
        self._lines, self._decls = {}, {}

    def lines(self, path):
        if path not in self._lines:
            p = os.path.join(self.root, path)
            self._lines[path] = open(p, encoding='utf-8').read().split('\n') if os.path.isfile(p) else None
        return self._lines[path]

    def decls(self, path):
        if path not in self._decls:
            p = os.path.join(self.root, path)
            ds = wsc_pop.decls(p) if os.path.isfile(p) else []
            seen, out = {}, []
            for ln, name, vis, kind in ds:
                k = (name, kind)
                seen[k] = seen.get(k, 0) + 1
                out.append((ln, name, vis, kind, seen[k]))
            self._decls[path] = out
        return self._decls[path]

    def enclosing(self, path, ln):
        best, nxt = None, None
        for d in self.decls(path):
            if d[0] <= ln:
                best = d
            else:
                nxt = d[0]
                break
        return best, nxt


class PosMap:
    """map(path, line) on the old tree -> line on the new tree, or None; why() says how."""

    def __init__(self, old_root, new_root):
        self.old, self.new = Tree(old_root), Tree(new_root)

    def _file_ordinal(self, path, ln, lo, hi, old_lines, new_lines, nlo, nhi):
        t = norm(old_lines[ln - 1])
        k = sum(1 for j in range(lo, ln) if norm(old_lines[j - 1]) == t)
        hits = [j for j in range(nlo, nhi) if norm(new_lines[j - 1]) == t]
        return hits[k] if k < len(hits) and t else None

    def map(self, path, ln):
        ol, nl = self.old.lines(path), self.new.lines(path)
        if ol is None or nl is None or ln < 1 or ln > len(ol):
            return None, 'no-file'
        if not path.endswith('.mbt'):
            r = self._file_ordinal(path, ln, 1, len(ol) + 1, ol, nl, 1, len(nl) + 1)
            return r, ('text' if r else 'text-gone')
        d, nxt = self.old.enclosing(path, ln)
        if d is None:
            first_new = self.new.decls(path)[0][0] if self.new.decls(path) else len(nl) + 1
            r = self._file_ordinal(path, ln, 1, ln + 1, ol, nl, 1, first_new)
            return r, ('text' if r else 'text-gone')
        cand = [x for x in self.new.decls(path) if (x[1], x[3], x[4]) == (d[1], d[3], d[4])]
        if not cand:
            return None, 'decl-gone'
        nd = cand[0]
        nds = self.new.decls(path)
        nnext = next((x[0] for x in nds if x[0] > nd[0]), len(nl) + 1)
        if ln == d[0]:
            return nd[0], 'decl'
        r = self._file_ordinal(path, ln, d[0], ln + 1, ol, nl, nd[0], nnext)
        return r, ('in-decl' if r else 'line-gone')


def carry_labels(pm, old, new_sites):
    """old: {(path, line): label}; new_sites: [(path, line)] on the new tree.
    Returns ({new site: label or 'UNLABELED'}, [old sites that map to no new site, with the reason])."""
    fwd, lost = {}, []
    for (p, ln), lab in old.items():
        r, why = pm.map(p, ln)
        if r is None:
            lost.append((f'{p}:{ln}', lab, why))
            continue
        fwd[(p, r)] = lab
    out = {}
    for s in new_sites:
        out[s] = fwd.get(s, 'UNLABELED')
    for (p, r), lab in fwd.items():
        if (p, r) not in set(new_sites):
            lost.append((f'{p}:? (mapped to {p}:{r}, not a site of the new grep)', lab, 'not-a-site'))
    return out, lost
