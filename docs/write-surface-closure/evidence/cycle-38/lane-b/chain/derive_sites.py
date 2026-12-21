#!/usr/bin/env python3
# M-04 step (2a0): the site tables of the population derivation, taken from the tree in the current directory.
# One-off evidence tool, not a gate, not maintained. Run from the root of the tree being derived (a git repository
# whose HEAD is that tree), with
#   OLD_ROOT     a directory holding src/ of the population tree 0a81e35 (the tree the judgement keys refer to)
#   ARCH_DERIVE  the archived derivation directory (evidence/cycle-6/derive of the docs revision)
#   POP          population.md of the docs revision (appendix A.2 holds the storage-site judgements)
# usage: python3 -B derive_sites.py <mode>      modes: storage-sites s3 s4 s5 rebind targets writeset-seeds
# The site list of every mode is the raw output of the grep the population names (section 1); only the judgement
# column is carried, by poslib.carry_labels. A site of this tree without a carried judgement is written with the
# judgement UNLABELED and treated as a sink by the chain (it is never dropped); every carried judgement that finds no
# site, and every UNLABELED site, is listed on standard error with a leading '#'.
import os, re, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import poslib  # noqa: E402

ARCH = os.environ.get('ARCH_DERIVE', 'docs/write-surface-closure/evidence/cycle-6/derive')
NT = [':!*_test.mbt', ':!*_wbtest.mbt']


def gg(pattern, *paths):
    out = subprocess.run(['git', 'grep', '-n', '-E', pattern, 'HEAD', '--'] + list(paths),
                         capture_output=True, text=True).stdout
    res = []
    for l in out.split('\n'):
        if l:
            _, p, n, _ = l.split(':', 3)
            res.append((p, int(n)))
    return res


def rd(name):
    return [l.rstrip('\n').split('\t') for l in open(os.path.join(ARCH, name), encoding='utf-8')
            if l.strip() and not l.startswith('#')]


PM = poslib.PosMap(os.environ['OLD_ROOT'], '.')


def carry(old, sites, what):
    lab, lost = poslib.carry_labels(PM, old, sites)
    for s, v in lab.items():
        if v == 'UNLABELED':
            print(f'#{what} UNLABELED {s[0]}:{s[1]}', file=sys.stderr)
    for x in lost:
        print(f'#{what} judgement-without-site {x[0]} [{x[1]}] ({x[2]})', file=sys.stderr)
    print(f'#{what} sites {len(sites)} carried {sum(1 for v in lab.values() if v != "UNLABELED")} '
          f'unlabeled {sum(1 for v in lab.values() if v == "UNLABELED")} lost {len(lost)}', file=sys.stderr)
    return lab


def site_old(table, col=1):
    out = {}
    for r in rd(table):
        p, n = r[0].split(':')[:2]
        out[(p, int(n))] = '\t'.join(r[col:])
    return out


mode = sys.argv[1]
if mode == 'storage-sites':
    # population.md appendix A.2: | `path:line` | execute|query | judgement | `decl` |
    old = {}
    a2 = open(os.environ['POP'], encoding='utf-8').read().split('### A.2 ')[1].split('### A.3 ')[0]
    for m in re.finditer(r'^\| `(src/storage/[^`:]+):(\d+)` \| (execute|query) \| ([^|]+?) \|', a2, re.M):
        old[(m.group(1), int(m.group(2)))] = m.group(3) + '\t' + m.group(4)
    ex = gg(r'\.execute\(|::execute\(', 'src/storage/*.mbt', ':!src/storage/*_test.mbt', ':!src/storage/*_wbtest.mbt')
    qu = gg(r'\.query\(|::query\(', 'src/storage/*.mbt', ':!src/storage/*_test.mbt', ':!src/storage/*_wbtest.mbt')
    lab = carry(old, ex + qu, 'storage')
    for kind, sites in (('execute', ex), ('query', qu)):
        for s in sites:
            v = lab[s]
            if v != 'UNLABELED' and v.split('\t')[0] != kind:
                print(f'#storage CALL-KIND-CHANGED {s[0]}:{s[1]} {v}', file=sys.stderr)
            print(f'{s[0]}:{s[1]}\t{kind}\t{v.split(chr(9))[-1]}')
elif mode == 's3':
    for p, n in gg(r'\.execute\(', 'src/*.mbt', *NT, ':!src/driver/*', ':!src/storage/*'):
        print(f'{p}:{n}\tS3:execute')
elif mode == 's4':
    sites = gg(r'\.query\(', 'src/*.mbt', *NT, ':!src/driver/*', ':!src/storage/*')
    lab = carry(site_old('sites-s4.tsv'), sites, 's4')
    for s in sites:
        v = lab[s]
        print(f'{s[0]}:{s[1]}\t' + ('S4:UNLABELED' if v == 'UNLABELED' else v))
elif mode == 's5':
    sites = gg(r'\.(put|delete)\(|::(put|delete)\(', 'src/*.mbt', *NT)
    lab = carry(site_old('sites-s5.tsv'), sites, 's5')
    for s in sites:
        v = lab[s]
        print(f'{s[0]}:{s[1]}\t' + ('S5:UNLABELED' if v == 'UNLABELED' else v))
elif mode == 'rebind':
    sites = gg(r'\.(blob_store|read_replica_driver|scheduler|storage_cache) = ', 'src/*.mbt', *NT)
    lab = carry(site_old('rebind-sites.tsv'), sites, 'rebind')
    for s in sites:
        v = lab[s]
        print(f'{s[0]}:{s[1]}\t' + ('REBIND:UNLABELED\tUNLABELED' if v == 'UNLABELED' else v))
elif mode == 'targets':
    # (vi)-4: the public storage declarations that are seeds or callers in the storage DML closure, sorted by name
    # (gen_population.py W), then the five row-insertion helpers of src/runtime/row_insert.mbt (S2), found by name.
    D = sys.argv[2]
    W = set()
    for e in [l.rstrip('\n').split('\t') for l in open(os.path.join(D, 'storage-edges.tsv'), encoding='utf-8') if l.strip()]:
        if e[2].startswith('src/storage/') and e[4] == 'pub':
            W.add((e[2], e[3]))
    tree = poslib.Tree('.')
    for s in [l.rstrip('\n').split('\t') for l in open(os.path.join(D, 'storage-seeds.tsv'), encoding='utf-8') if l.strip()]:
        d, _ = tree.enclosing(s[0], int(s[1]))
        if d[2] == 'pub':
            W.add((f'{s[0]}:{s[1]}', s[2]))
    for loc, name in sorted(W, key=lambda x: x[1]):
        p, n = loc.rsplit(':', 1)
        print(f'{p}\t{n}\t{name}')
    for r in rd('targets-s1s2.tsv'):
        if r[0] == 'src/runtime/row_insert.mbt':
            hits = [d for d in tree.decls(r[0]) if d[1] == r[2] and d[3] == 'fn']
            if len(hits) != 1:
                print(f'#targets helper {r[2]}: {len(hits)} declarations', file=sys.stderr)
            for d in hits:
                print(f'{r[0]}\t{d[0]}\t{r[2]}')
elif mode == 'writeset-seeds':
    # population.md (xiii)-1: four named declarations that issue no DML and write other objects; found by name
    tree = poslib.Tree('.')
    out = []
    for r in rd('writeset-seeds.tsv'):
        hits = [d for d in tree.decls(r[0]) if d[1] == r[2]]
        if len(hits) != 1:
            print(f'#writeset-seeds {r[2]}: {len(hits)} declarations', file=sys.stderr)
        for d in hits:
            out.append(f'{r[0]}\t{d[0]}\t{r[2]}')
    print('\n'.join(sorted(out)))
else:
    sys.exit('unknown mode ' + mode)
