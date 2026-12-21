import re, sys, subprocess, collections
root = sys.argv[1]
files = subprocess.check_output(['git','-C',root,'ls-files','src/*.mbt','src/**/*.mbt']).decode().split()
FW = ["_Outbox_","_ScheduledTrigger_","_RealDictionary_","_DispatchIdempotency_","_MigrationManifest_","_MigrationLock_","_MigrationRunState_","_MigrationOpLog_","_axiom_id_seq","_InteractionEvent_"]
fwl = {n.lower(): n for n in FW}
ent_re = re.compile(r'Entity::new\(\s*"([A-Za-z_][A-Za-z0-9_]*)"', re.S)
ent_const_re = re.compile(r'Entity::new\(\s*(?:@core\.)?interaction_event_entity_name', re.S)
rel_re = re.compile(r'Relation::new\((?:(?!Relation::new).){0,400}?name\s*=\s*Some\(\s*"([A-Za-z_][A-Za-z0-9_]*)"', re.S)
task_re = re.compile(r'task_record_name\s*=\s*"([A-Za-z_][A-Za-z0-9_]*)"')
res = collections.defaultdict(list)
for f in files:
    src = open(f'{root}/{f}').read()
    ents = ent_re.findall(src)
    nconst = len(ent_const_re.findall(src))
    rels = rel_re.findall(src)
    tasks = task_re.findall(src)
    es = set(ents)
    # 1 framework-named entities
    for e in es:
        if e.lower() in fwl:
            res['1 entity named like framework table (literal)'].append((f, e))
    if nconst:
        res['1b Entity::new(interaction_event_entity_name)'].append((f, nconst))
    # 2 entity name == rel_<relation> (ci)
    for r in set(rels):
        for e in es:
            if e.lower() == ('rel_'+r).lower():
                res['2 entity == rel_<relation> (ci)'].append((f, e, r))
    # 3 ci-equal but not identical entity names in same file
    byl = collections.defaultdict(set)
    for e in es: byl[e.lower()].add(e)
    for k, v in byl.items():
        if len(v) > 1:
            res['3 entity names equal ignoring case only'].append((f, sorted(v)))
    # 3b relation name equal to entity name ignoring case only
    for r in set(rels):
        for e in es:
            if r.lower() == e.lower() and r != e:
                res['3b relation name == entity name ignoring case only'].append((f, r, e))
    # 4 task_record_name equal (ci) to entity name / rel_ table / framework
    for t in set(tasks):
        hits = [e for e in es if e.lower()==t.lower()] + ['rel_'+r for r in set(rels) if ('rel_'+r).lower()==t.lower()] + [n for n in FW if n.lower()==t.lower()]
        if hits:
            res['4 task_record_name == entity/join/framework table (ci)'].append((f, t, hits))
    for e in es:
        if e.lower().startswith('_asynctask_') or e.lower().startswith('__axiom_shadow_'):
            res['5 entity with _AsyncTask_/__axiom_shadow_ prefix'].append((f, e))
    # 6 duplicate task_record_name across bindings in same file (possible shared task table)
    c = collections.Counter(t.lower() for t in tasks)
    for t, n in c.items():
        if n > 1:
            res['6 same task_record_name used more than once in a file (may be different schemas)'].append((f, t, n))
for k in sorted(res):
    v = res[k]
    print(f'== {k}: {len(v)} hits in {len(set(x[0] for x in v))} files')
    for x in v[:40]:
        print('   ', x)
