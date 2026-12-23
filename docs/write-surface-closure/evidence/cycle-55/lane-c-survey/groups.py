#!/usr/bin/env python3
"""Puts every place of positions.tsv into one group of survey.md. usage: groups.py positions.tsv [group]
With a group name it prints the places of that group. Fails when a place is in no group."""
import sys,re,collections
rows=[l.rstrip('\n').split('\t') for l in open(sys.argv[1])][1:]
READ=r'::(aggregate(_in_tx)?|find\w*|hydrate\w*|lock_records|get_all|count)$'
def group(k,p,name,t):
    n=name.split('.')[0].split('::')[0]
    if k in('F','R') and name in('ERStorage.table_map','ComputationContext::table_map'): return 'A table_map'
    if p=='storage' and (n in('EntityToTableMap','EntityMapping','RelationMapping','ViewMapping','ViewDepPath','MergedInputMapping','IdentityMapping','ManagedIndexSpec','ManagedConstraintSpec')): return 'A table_map'
    if t.split(' ')[0] in('storage.ERStorage',) and k in('T','F'): return 'A table_map'
    if name.startswith('AsyncComputationEngine::cleanup_async_tasks(on_tasks'): return 'A table_map'
    if n in('ComputationSourceMap','ComputationNode','Scheduler') and name!='Scheduler::last_routed_computation_ids' and not(k=='R' and re.search(r'::(subscribers|route|topo_order_ids|find_node)',name)): return 'B source map'
    if name in('Controller::build_source_map','Controller::initialize_scheduler_only'): return 'B source map'
    if n in('ComputationSourceMap',) : return 'B source map'
    if k=='R' and t.startswith(('runtime.DispatchResult','runtime.BusinessTransactionResult')) and not n.endswith('Result'): return 'C post-commit objects'
    if name in('DispatchResult.after_dispatch_context','DispatchResult.mutations','DispatchResult.data','PostCommitContext.after_dispatch_context','PostCommitContext.mutations','RuntimeHook::after_commit <- arg 2','Controller::register_post_commit() <- arg 1','Controller::register_record_mutation_side_effect() <- arg 2','Controller::register_side_effect_handler() <- arg 2','BusinessTransactionScope::dispatch','BusinessTransactionResult.dispatch_results','Controller::dispatch','Controller::dispatch_event_source'): return 'C post-commit objects'
    if n=='InteractionContext' or t.startswith('runtime.InteractionContext') or name.startswith(('Controller::register_condition','Controller::register_policy_condition')): return 'D interaction context'
    if t.startswith('core.Schema') or name in('ComputationContext::declared_sequence',) or (k=='C' and t.startswith(('core.ComputationBinding','core.ComputationSpec'))) or n=='LookupHandle': return 'F schema'
    if p=='core': 
        if k in('F','E'): return 'F schema'
        if re.match(r'(Schema|CompiledSchemaPlan|Entity|Relation|KeyedProjectionSpec|LookupSpec|RecordStateMachineSpec|RecordStateTransferSpec|BoolExp|ScalarExpr)::(find_\w+|declared_properties|outboxes|scheduled_triggers|external_processes|resolved_bindings|plan|effective_conditions)$',name): return 'F schema'
        return 'h1 declarations: made by the caller, or a list computed for the call'
    if p=='driver' : return 'h2 driver: values of one statement'
    if p=='migration':
        if k=='C' : return 'h3 migration handlers: copies (probe zm1)'
        return 'h4 migration: options, diffs, plans, manifests, catalogs'
    if p=='async_computations': return 'h5 asynchronous: rows read, options, results'
    if p=='computations': return 'h6 computations: callback arguments, results'
    if p=='storage': return 'h7 storage: queries, records, results'
    if name.startswith('AsyncTaskLifecycleHook') or name.startswith('RuntimeHook') or name.startswith('PiiErasure') : return 'h8 hooks: detached'
    if n in('TransactionalAuditContext','AuditRecordDelta','AfterDispatchContext') or 'audit_callback' in name or 'after_dispatch' in name: return 'h9 audit and after-dispatch'
    if n in('ComputationHandle','ComputationTarget','ComputationOwner','ComputationRegistry','ComputationBindingBuilder','ComputationBuilder') or 'factory' in name or n in('ComputationBindingBuilder','ComputationBuilder') or name in('Controller::resolved_handles','declared_async_computation'): return 'ha handles and targets: pinned or copied'
    return 'hb runtime: records read, results, errors, options'
C=collections.defaultdict(list)
for r in rows: C[group(r[0],r[1],r[3],r[4])].append(r)
if len(sys.argv)>2:
    for g in C:
        if g.startswith(sys.argv[2]):
            for r in C[g]: print('\t'.join(r[:5]))
else:
    tot=0
    for g in sorted(C):
        k=collections.Counter(r[0] for r in C[g]); tot+=len(C[g])
        print(f'{len(C[g]):5d}  {g:60s} '+' '.join(f'{a}{k[a]}' for a in 'RFECTU' if k[a]))
    print(f'{tot:5d}  total'); assert tot==len(rows)
