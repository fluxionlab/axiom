#!/usr/bin/env python3
"""The mechanical part of the changes to existing tests: every older key written out becomes the same key from the encoder, and the
three exhaustive matches over StorageError get their arm. Run in a checkout of the commit before, then `moon fmt`; rewrite-check.sh
compares the result with the step commit."""
import re
K='@storage.internal_state_key'
FAM={'sum':'Sum','avg':'Average','bool':'BooleanCounters','ext':'Extremum','sm':'StateMachine'}
PART={'last':'LastTime','next':'NextTime','gen':'Generation'}
def conv(lit,var,tail):
    m=re.match(r'__axiom_(\w+?)__:(.*)$',lit); fam,rest=m.groups()
    if var: owner=rest[:-1]; host=f'Some({var})'
    elif fam=='rt': owner,_,host=rest[:-len(rest.rsplit(':',1)[1])-1].rpartition(':')
    else: owner,_,host=rest.rpartition(':')
    if not var:
        if fam=='rt': tail=rest.rsplit(':',1)[1]
        host='None' if host=='__global__' else f'Some("{host}")'
    if fam in FAM: slot=f'{FAM[fam]}(host_id={host})'
    elif fam=='rt': slot=f'RealTime(part={PART[tail]}, host_id={host})'
    elif fam=='tf': slot=f'TransformSource(source_id={var})'
    elif fam=='kp_key': slot=f'ProjectionKey(canonical_key="{rest.rpartition(":")[2]}")'; owner=rest.rpartition(':')[0]
    elif fam=='kp_src':
        owner,al,src=rest.rsplit(':',2); slot=f'ProjectionSource(source_alias="{al}", source_id="{src}")'
    elif fam=='seq':
        owner,sc=rest.split(':',1); slot=f'SequenceCounter(scope_json="{sc}")'
    else: raise Exception(fam)
    return f'{K}("{owner}", {slot})'
files='''src/computations/numeric_agg_contract_test.mbt src/computations/state_machine_contract_test.mbt src/computations/transform_contract_test.mbt src/computations/realtime_dict_custom_contract_test.mbt src/computations/v2_bool_agg_dual_counter_test.mbt src/computations/v2_sequence_range_and_realtime_timer_test.mbt src/migration/execution_contract_wbtest.mbt src/migration/v2_bool_agg_backfill_wbtest.mbt src/migration/v2_modular_migration_contract_wbtest.mbt src/migration/kill_resume_contract_wbtest.mbt src/migration/v2_column_promotion_and_takeover_wbtest.mbt'''.split()
rx=re.compile(r'"(__axiom_(?:sum|avg|bool|ext|sm|rt|tf|kp_key|kp_src|seq)__:(?:[^"\\\n]|\\.)*)"(?: \+ (\w+)(?: \+ ":(\w+)")?)?')
OLD = """__axiom_seq__:kitem_seq:%'","""
NS = """" +
    @storage.internal_state_namespace(SequenceCounter, "kitem_seq") +
    "%'","""
p = "src/migration/kill_resume_contract_wbtest.mbt"
s = open(p).read(); assert s.count(OLD) == 2
open(p, "w").write(s.replace(OLD, NS))
for f in files:
    out=[]
    for l in open(f).read().split('\n'):
        if l.strip().startswith('//') or 'LIKE' in l or l.startswith('async test') : out.append(l); continue
        out.append(rx.sub(lambda m:conv(m[1],m[2],m[3]),l))
    open(f,'w').write('\n'.join(out))
for f,arms in (('src/storage/driver_differential_fuzz_test.mbt',['    @storage.StorageError::OlderInternalState(..) => "OlderInternalState"\n','    @storage.StorageError::OlderInternalState(key~, message~) =>\n      "OlderInternalState(" + key + ":" + message + ")"\n']),('src/storage/write_path_structural_fuzz_test.mbt',['    @storage.StorageError::OlderInternalState(key~, message~) =>\n      "OlderInternalState(" + key + ": " + message + ")"\n'])):
    s=open(f).read()
    xs=[m.start() for m in re.finditer(r'    @storage\.StorageError::InvalidRecord\(\w\) => "InvalidRecord',s)]
    assert len(xs)==len(arms),(f,xs)
    for x,a in reversed(list(zip(xs,arms))): s=s[:x]+a+s[x:]
    open(f,'w').write(s)
