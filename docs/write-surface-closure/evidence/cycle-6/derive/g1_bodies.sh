#!/usr/bin/env bash
# One-off (M-02 step 2, population.md section 1 (viii)-1 (c)); not a gate, not maintained.
# For each public direct-write method of Controller, BusinessTransactionScope, StorageTransactionScope,
# TransactionalAuditContext and ManagedRuntime, print its derived-field-guard calls, its scope-usability checks, its write-sink or
# forwarding calls, the transaction it opens, and its line range ("END" line). Run from the repository root.
for f in src/facade.mbt src/runtime/audit.mbt src/runtime/business_transaction.mbt src/runtime/controller.mbt; do
  awk -v F="$f" '
    function fin() { if (on) print F ":" s "-" last ": END " m; on = 0 }
    /^pub async fn (Controller|BusinessTransactionScope|StorageTransactionScope|TransactionalAuditContext|ManagedRuntime)::(create_fact|create_facts_batch|update_fact|delete_fact|create_relation|update_relation|delete_relation)\(/ {
      fin(); m = $0; sub(/\(.*/, "", m); sub(/^pub async fn /, "", m); on = 1; s = NR; next
    }
    /^\/\/\/\|/ { fin() }
    on && /[^[:space:]]/ { last = NR }
    on && /derived_guard\.|assert_(usable|active)\(|_in_tx\(|with_hooked_transaction\(|controller\.create_facts?(_batch)?\(/ { print F ":" NR ": " $0 }
    END { fin() }' "$f"
done | sed 's/  */ /g'
