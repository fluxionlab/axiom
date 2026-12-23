#!/usr/bin/env bash
# What the bases of the rows adjudicated at the end of M-06 rest on, on commit $1 (default fb0990e).
# usage (repository root, bash): premises.sh [commit]
set -uo pipefail
R=${1:-fb0990e}; N=(':!src/internal'); T=(':!*_test.mbt' ':!*_wbtest.mbt')
echo "== (1) the methods and types M-06 deleted: lines of the interface files on $R that name them, and the commit that took the last one out"
for s in 'TransactionalAuditContext::create_fact(' 'TransactionalAuditContext::create_facts_batch(' BusinessTransactionScope::{create_fact,create_facts_batch,update_fact,delete_fact,create_relation,update_relation,delete_relation}'(' 'StorageTransactionScope' 'run_in_storage_transaction'; do
  printf '%s\t%s\t%s\n' "$s" "$(git grep -F "$s" "$R" -- 'src/*.mbti' "${N[@]}" | wc -l | tr -d ' ')" "$(git log --format=%h -1 -S"$s" "$R" -- src/runtime/pkg.generated.mbti)"
done
echo "== (2) where the interface files give out or name the two scopes, methods of the types themselves left out"
git grep -n -E '(^|[^A-Za-z_])(BusinessTransactionScope|TransactionalAuditContext)([^A-Za-z_:]|$)' "$R" -- 'src/*.mbti' "${N[@]}" | grep -vE ':pub (async )?fn(\[T\])? (BusinessTransactionScope|TransactionalAuditContext)::' | cut -c1-230
git grep -n -E 'fn(\[T\])? BusinessTransactionScope::.*async \(Self\)' "$R" -- 'src/*.mbti' | cut -c1-230
echo "== (3) all public methods of the two types"
git grep -n -E '^pub (async )?fn(\[T\])? (BusinessTransactionScope|TransactionalAuditContext)::|^pub impl .* for (BusinessTransactionScope|TransactionalAuditContext)$' "$R" -- src/runtime/pkg.generated.mbti | cut -c1-150
echo "== (4) where the two values are made (record literals with the annotated type), tests left out"
git grep -n -E ': (BusinessTransactionScope|TransactionalAuditContext) = \{' "$R" -- 'src/*.mbt' "${T[@]}"
echo "== (5) in business_transaction.mbt and audit.mbt: capabilities minted, raw statements, blob writes, row helpers"
git grep -n -E 'Cap::mint\(\)|\.execute\(|\.query\(|\.put\(|store\.delete\(|insert_(entity|relation)_[a-z_]*in_tx\(' "$R" -- src/runtime/business_transaction.mbt src/runtime/audit.mbt || echo none
echo "== (6) in the same files: what is called on the controller's storage or on the transaction"
for f in business_transaction audit; do git show "$R:src/runtime/$f.mbt" | grep -oE '(self\.controller\.storage|self\.storage|self\.reader|self\.tx|ReadExecutor::Tx\(self\.tx\)|[^a-z_.]tx)\.[a-z_]+\(' | sort | uniq -c | sed "s/^/$f.mbt /"; done
echo "== (7) callers of the functions the bases name"
git grep -n -E 'execute_dispatch_attempt_in_tx(_inner)?\(|run_transactional_audit_callbacks_in_tx\(|reclaim_committed_external_blobs\(|maintain_entity_retention\(|transactional_audit_callbacks' "$R" -- 'src/*.mbt' "${T[@]}"
echo "== (8) in the attempt of a dispatch (Controller::execute_dispatch_attempt_in_tx_inner): sink calls"
git show "$R":src/runtime/controller.mbt | awk '/^(pub )?(async )?fn /{f=$0} /insert_entity_row_in_tx\(|storage\.(claim|finish)_dispatch|storage\.update_in_tx\(|store\.put\(|erase_subject_in_tx\(|propagate_with_async_hooks\(|run_phase1_hooks|notify_before_commit_in_tx\(/{print NR"\t"$0"\t| "f}' | grep -E 'execute_dispatch_attempt_in_tx_inner|serialize_interaction_payload_json|run_phase1'
