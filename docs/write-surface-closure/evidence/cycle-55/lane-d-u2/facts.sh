#!/usr/bin/env bash
# What the rows of step U2 state about 3292a25a (M4), and section 1 (viii) of population.md there.
# usage (repository root, src/ = 3292a25a): facts.sh > facts.txt ; section 3 is sn.txt (sn.sh)
set -uo pipefail
R=3292a25a; U=docs/write-surface-closure/evidence/cycle-55/lane-d-u2; D=docs/write-surface-closure/evidence/cycle-6/derive
git diff --quiet $R -- src || { echo 'src/ is not that of 3292a25a'; exit 2; }
NT=(':!*_test.mbt' ':!*_wbtest.mbt'); M=src/runtime/pkg.generated.mbti
h() { printf '\n== %s\n' "$*"; }
g() { git grep -n -E "$1" $R -- "${@:2}" | cut -d: -f2-; }
h '1. The rows of the step in the interfaces'
g 'after_propagation_before_finalize|on_schedule_timer|before_setup|ComputationContext::new\(|BusinessTransactionScope::(run_in_business_transaction|with_savepoint)|register_(engine_)?hook\(|register_setup_hook' $M
g 'async_return|^  storage :|ERStorage::(new|with_blob_store)\(' src/async_computations/pkg.generated.mbti src/storage/pkg.generated.mbti
h '2. Where the kernel calls the hooks of HX-074, HX-077, HX-078, and the callback of HX-084; public write methods of ComputationContext without a capability'
g '\.(after_propagation_before_finalize|on_schedule_timer|before_setup)\(|ask_phase1_hooks\(' 'src/*.mbt' "${NT[@]}"
g '\.async_return\)?\(|lend_to_definition\(' 'src/async_computations/*.mbt' "${NT[@]}"
g '^pub async fn ComputationContext::' $M | grep -vE 'kernel.Cap|::(find|get|count|aggregate)' | sed -E 's/\(Self.*//'
h '3. Public methods of ERStorage without a capability, and constructors; which of them issue a statement that is not a read: sn.txt'
g '^pub (async )?fn(\[[^]]*\])? ERStorage::' src/storage/pkg.generated.mbti | grep -v 'kernel.Cap' | cut -c1-150
echo "-- end of sn.txt"; sed -n '/^-- reach/,$p' $U/sn.txt
h '4. Public functions that take ERStorage or a context and no capability (consumers.py)'
python3 -I $U/consumers.py $R | sed -n '/^# candidates/,/^$/p' | cut -c1-200
h '5. ComputationContext::new outside tests'
g 'ComputationContext::new\(' 'src/*.mbt' "${NT[@]}"
h '6. Public methods of BusinessTransactionScope; what its file issues itself'
g '^pub (async )?fn(\[[^]]*\])? BusinessTransactionScope::' $M | sed -E 's/\(Self.*//'
echo '-- what that file calls on the controller or its storage, by the declaration that calls it'
git grep -n -E 'self\.controller\.[a-z_]+(\.[a-z_]+)*\(|ReadExecutor::Tx' HEAD -- src/runtime/business_transaction.mbt | grep -v ':///' | while IFS=: read -r _ f n t; do printf '%s:%s\n' "$f" "$n" | python3 -B $D/wsc_pop.py enclose . | awk -F'\t' -v t="$(echo "$t" | grep -oE 'self\.controller\.[a-z_.]+\(|ReadExecutor::Tx.*\(' | head -1)" '{print $2"\t"t}'; done | sort | uniq -c
echo '-- raw statements or write methods of the storage in business_transaction.mbt'; g '\.(execute|query)\(|storage\.(create|update|delete|upsert|atomic|compare|set)_' src/runtime/business_transaction.mbt || true
h '7. Section 1 (viii) on M4'
echo '(viii)-1 (a)'; g '^pub async fn [[:alnum:]_]+::(create_fact|create_facts_batch|update_fact|delete_fact|create_relation|update_relation|delete_relation)\(Self, (@kernel.Cap, )?String' src/pkg.generated.mbti 'src/*/pkg.generated.mbti' | sed -E 's/^[^:]*:[0-9]+:pub async fn ([A-Za-z]+)::.*/\1/' | sort | uniq -c
echo '(viii)-1 (b)'; g 'async \((ActionWriteContext|BusinessTransactionScope|StorageTransactionScope|TransactionalAuditContext|Self)[,)]|-> (@runtime\.)?(ActionWriteContext|BusinessTransactionScope|StorageTransactionScope|TransactionalAuditContext|ManagedRuntime)([ ?]|$)|^pub fn Controller::new\(' src/pkg.generated.mbti 'src/*/pkg.generated.mbti' | cut -c1-170
echo '(viii)-1 (c), deleted types and methods: hits'; for w in StorageTransactionScope 'BusinessTransactionScope::(create|update|delete)_' 'TransactionalAuditContext::(create|update|delete)_' 'Controller::(create|update|delete)_(fact|relation)' 'ManagedRuntime::(create|update|delete)_'; do echo "$w: $(g "$w" src/pkg.generated.mbti 'src/*/pkg.generated.mbti' | wc -l)"; done
for p in driver storage; do echo "(viii) imports of src/$p"; sed -n '/^import {/,/^}/p' src/$p/pkg.generated.mbti; done
echo '(viii)-3 (a) and (viii)-1 (b), the other way'; g '^pub .*async \((ActionWriteContext|BusinessTransactionScope|TransactionalAuditContext|Self)[,)]' src/pkg.generated.mbti 'src/*/pkg.generated.mbti' | cut -c1-120
echo '(viii)-4 fields of ERStorage'; sed -n '/^pub struct ERStorage {/,/^}/p' src/storage/er_storage.mbt
echo '(viii)-4 HX-053, HX-183, HX-193'; g '^  storage :|Controller::storage\(' $M; grep -hoE '^\| HX-(183|193) \|[^|]*\| `[^`]*`' docs/write-surface-closure/population-additions.md
echo '(viii)-5'; g '^pub (async )?fn [[:alnum:]_]+::[[:alnum:]_]+\(Self[,)].*-> &(@storage\.)?ExternalBlobStore' src/pkg.generated.mbti 'src/*/pkg.generated.mbti'
echo '(viii)-2: who hands begin_transaction a driver of the kernel'; g 'begin_transaction\(Self' src/driver/pkg.generated.mbti
echo '(viii)-6'; g 'set_blob_store|read_replica_driver = ' 'src/*.mbt' 'src/*.mbti' "${NT[@]}"
echo '(viii)-7 (a), (c)'; { awk -F'\t' '$5=="pub"{print $4}' $D/storage-edges.tsv; cut -f3 $D/storage-seeds.tsv; } | sort -u | while read -r n; do grep -E "^pub (async )?fn(\[[^]]*\])? ${n}\(" src/storage/pkg.generated.mbti; done > ${TMPDIR:-/tmp}/viii7; echo "methods $(wc -l < ${TMPDIR:-/tmp}/viii7), as written $(grep -cE '\(Self, &@driver\.' ${TMPDIR:-/tmp}/viii7)"; grep -oE '\(Self, @kernel\.Cap, &@driver\.(DatabaseDriver|TransactionConn), (String|AtomicTarget|Array\[\(String, String\)\])' ${TMPDIR:-/tmp}/viii7 | sort | uniq -c
echo '(viii)-7 (b)'; g 'DerivedFieldGuard|derived_guard' 'src/storage/*.mbt' "${NT[@]}" | wc -l
echo '(viii)-9 guards'; g 'require_(entity|relation|global|property)_owner|require_patch_properties_owned' 'src/*.mbt' | wc -l
echo '(viii)-9 callers of the owned writes, by package'; g '\.(set_owned_global_value|(create|update|delete)_owned_[a-z_]+|upsert_owned_entity_by_key|atomic_delta_owned|compare_and_set(_relation)?_owned)\(' 'src/*.mbt' "${NT[@]}" | cut -d/ -f2 | sort | uniq -c
echo '(viii)-10 (a); (b) is section 5'; grep -E '^\| HX-[0-9]+ ' docs/write-surface-closure/population.md | awk -F'|' '{print $2"|"$4}' | grep -E '`(Controller::(run_in_retryable_framework_transaction|propagate_mutations_in_tx|propagate_mutations_with_phase1_in_tx|claim_idempotency_in_tx|finish_idempotency_in_tx|notify_before_commit_in_tx)|Scheduler::(propagate|propagate_with_async_hooks|initialize_all|initialize_all_with_async_hooks)|ComputationContext::(new|set_internal_state))`'
h '8. Rows that name a condition of (viii) and whose class is not 本项关闭, on this branch'
rows() { python3 -I -c "$FILTER"; }
FILTER=$(cat <<'P'
import re, sys
for f in (1,):
    for l in sys.stdin:
        c = l[2:].split(' | ')
        if re.match(r'(TR|HX|SC|OV|AD|SW|SN)-\d+$', c[0]) and len(c) == 7 and '(viii)' in c[6] and not c[5].startswith('本项关闭'):
            print(c[0], c[5], ' '.join(sorted(set(re.findall(r'\(viii\)(?:-\d+)?', c[6])))))
P
)
cat docs/write-surface-closure/population.md docs/write-surface-closure/population-additions.md | rows
B=8a62466c; echo "-- the same on lane B ($B)"
for f in population.md population-additions.md; do git show $B:docs/write-surface-closure/$f; done | rows
