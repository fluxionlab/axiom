#!/usr/bin/env python3
# Reads the raw output of the probe (lines ZM|...): every statement that is not a read and that a call of migrate sent through
# execute, reduced to its verb, its table and, for an UPDATE or INSERT of a framework table, its columns; tables that are not
# framework tables are written <declared>. Prints each shape with its count.
import collections, re, sys
FW = {'_MigrationRunState_','_MigrationOpLog_','_MigrationLock_','_MigrationManifest_','_RealDictionary_','_Outbox_','_ScheduledTrigger_','_AxiomIdSequence_'}
n = collections.Counter(); begins = 0; file = None; files = collections.Counter(); res = []
for l in open(sys.argv[1], encoding='utf-8', errors='replace'):
    if l.startswith('Total tests'): res.append((file, l.strip()))
    if 'ZM|' not in l: continue
    _, kind, sql = l[l.index('ZM|'):].rstrip('\n').split('|', 2)
    if kind == 'file': file = sql; continue
    if kind == 'begin': begins += 1; files[file] += 1; continue
    s = ' '.join(sql.split())
    m = re.match(r'(CREATE TABLE|CREATE UNIQUE INDEX|CREATE INDEX|DROP TABLE|DROP INDEX|ALTER TABLE|INSERT INTO|UPDATE|DELETE FROM|PRAGMA)( IF NOT EXISTS| IF EXISTS)? ?"?([^" (]*)"?', s)
    if not m: n[(kind, 'OTHER ' + s[:120])] += 1; continue
    v, _, t = m.groups()
    if 'INDEX' in v: 
        q = re.search(r' ON "([^"]+)"', s); t = q[1] if q else '-'
    tt = t if t in FW or v == 'PRAGMA' else '<declared>' if not re.search('shadow|promot|rebuild', t, re.I) else '<shadow>'
    cols = ''
    if v == 'UPDATE' and t in FW: cols = ' SET ' + ', '.join(re.findall(r'"(\w+)" = ', s.split(' WHERE ')[0])) + ' WHERE ' + ', '.join(sorted(set(re.findall(r'"(\w+)"', s.split(' WHERE ',1)[-1]))))
    if v == 'DELETE FROM' and t in FW: cols = ' WHERE ' + ', '.join(sorted(set(re.findall(r'"(\w+)"', s.split(' WHERE ',1)[-1]))))
    if v == 'ALTER TABLE': cols = ' ' + (re.search(r'(ADD COLUMN|RENAME TO|DROP COLUMN|DROP CONSTRAINT|ADD CONSTRAINT)', s) or ['', '?'])[1]
    if v == 'PRAGMA': cols = ' ' + s[7:]; tt = ''
    n[(kind, f'{v} {tt}{cols}')] += 1
print('calls of migrate', begins, dict(files))
for f, r in res: print(f, r)
for (k, s), c in sorted(n.items(), key=lambda x: x[0][1]): print(f'{c}\t{k}\t{s}')
