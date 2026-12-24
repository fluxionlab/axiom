import re, sys, pathlib
root = pathlib.Path(sys.argv[1])
targets = {
 'src/runtime/controller.mbt': [r'pub async fn Controller::(create_fact|create_facts_batch|update_fact|delete_fact|create_relation|update_relation|delete_relation)\(',
                                 ],
 'src/runtime/business_transaction.mbt': [r'pub async fn BusinessTransactionScope::(create_fact|create_facts_batch|update_fact|delete_fact|create_relation|update_relation|delete_relation)\(',
                                 r'(pub )?(async )?fn(\[T\])? StorageTransactionScope::\w+\(', r'pub struct StorageTransactionScope \{',
                                 r'pub async fn\[T\] Controller::run_in_storage_transaction\(', r'pub (async )?fn(\[T\])? Controller::run_in_storage_transaction'],
 'src/runtime/audit.mbt': [r'pub async fn TransactionalAuditContext::(create_fact|create_facts_batch)\('],
 'src/facade.mbt': [r'pub async fn ManagedRuntime::(create_fact|create_facts_batch)\('],
}
total = 0
for rel, pats in targets.items():
    p = root / rel
    lines = p.read_text().split('\n')
    out = []; i = 0; n = 0
    while i < len(lines):
        if any(re.match(pt, lines[i]) for pt in pats):
            # drop preceding doc comments / attributes
            while out and (out[-1].startswith('///') or out[-1].startswith('#')):
                out.pop()
            j = i
            while j < len(lines) and lines[j] != '}':
                j += 1
            i = j + 1; n += 1
            continue
        out.append(lines[i]); i += 1
    p.write_text('\n'.join(out)); total += n
    print(rel, 'deleted items', n)
print('total', total)
