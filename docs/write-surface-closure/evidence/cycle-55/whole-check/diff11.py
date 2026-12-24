#!/usr/bin/env python3
# The rows of the two population files that differ between two trees, and that each differs by the words of whole-check.md section 2 and no others: the words are there
# once in the old row, and the old row with them replaced is the new row. usage (repository root): python3 -B diff11.py <old rev> <new rev | WORKTREE>
import re, subprocess, sys
D = 'docs/write-surface-closure/'
def text(rev, f):
    return open(D + f, encoding='utf-8').read() if rev == 'WORKTREE' else subprocess.run(['git', 'show', f'{rev}:{D}{f}'], capture_output=True, text=True, check=True).stdout
def split(t):
    rows, rest, sec = {}, [], ''
    for l in t.split('\n'):
        m = re.match(r'\| `?((?:TR|HX|SC|OV|AD|SW|SN)-\d+)`? \|', l)
        sec = l if l.startswith('#') else sec
        if m:
            assert (sec, m[1]) not in rows, (sec, m[1]); rows[sec, m[1]] = l
        else:
            rest.append(l)
    return rows, rest
T3 = '`insert_entity_row_in_tx`、`insert_relation_link_in_tx`、`upsert_entity_row_by_key_in_tx`、'
OWN = '被包的是内建 handle 时由它自己调；'
WORDS = {'SC-002': [('，迁移的 `write_computation_columns_in_tx` 与 `write_migration_scalar_value_in_tx`', '')],
         'SC-007': [('附录 F SW-013、SW-015、SW-027、SW-036、SW-039、' + T3 + '`ensure_entity_row_by_key_in_tx` 各行「由声明决定」的全部对象。', '没有；附录 F SW-003、SW-009、SW-032、SW-034 各行除点名的记录外没有别的对象。')],
         'SC-008': [(T3, ''), ('SW-027、', '')], 'SC-016': [(T3, '')], 'HX-109': [('、`GlobalValue`', '')], **{f'HX-{n}': [(OWN, '')] for n in range(241, 246)},
         'TR-163': [('位置取自 4219524', '位置取自 3292a25'), ('`src/runtime/protocol.mbt:1347`–`:1396`', '`src/runtime/protocol.mbt:1504`–`:1554`'),
                    ('它先要求上下文许可推进围栏（`:1355`）', '它在交给 `ComputationContext::write`（`:321`）的闭包里先要求上下文许可推进围栏（`:1514`）'), ('`:237`', '`:258`'), ('`:1362`', '`:1521`'), ('`:1376`', '`:1535`'),
                    ('write_authorization.mbt:323`–`:334`', 'write_authorization.mbt:307`–`:318`'), ('protocol.mbt:1383`', 'protocol.mbt:1540`'), ('`:1388`', '`:1545`'), ('external_process.mbt:1264`', 'external_process.mbt:1274`'), ('pkg.generated.mbti:216`', 'pkg.generated.mbti:215`')]}
seen = []
for f in ('population.md', 'population-additions.md'):
    (a, ra), (b, rb) = split(text(sys.argv[1], f)), split(text(sys.argv[2], f))
    assert a.keys() == b.keys(), a.keys() ^ b.keys()
    for k in a:
        if a[k] != b[k]:
            i, t = k[1], a[k]; seen.append(i)
            for old, now in WORDS[i]:
                assert t.count(old) == 1, (i, t.count(old), old); t = t.replace(old, now)
            assert t == b[k], (i, 'differs in something else'); print(i, 'differs by the words given and by nothing else')
    print(f'{f}: lines outside the rows that differ:')
    for s, x, y in (('-', ra, rb), ('+', rb, ra)):
        for l in x:
            if l not in y: print(' ', s, len(l), 'characters', l[:60])
assert sorted(seen) == sorted(WORDS), set(seen) ^ set(WORDS)
print(len(seen), 'rows differ')
