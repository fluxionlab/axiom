#!/usr/bin/env bash
# One-off: rerun every derivation command of population.md at HEAD and log output with exit codes.
# Run from the repository root: bash docs/write-surface-closure/evidence/cycle-6/01-rerun.sh > docs/write-surface-closure/evidence/cycle-6/01-rerun-log.txt
set -o pipefail
D=docs/write-surface-closure/evidence/cycle-6/derive
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
export PYTHONDONTWRITEBYTECODE=1
P=docs/write-surface-closure/population.md
echo "# HEAD $(git rev-parse --short HEAD); D=$D"
run() { echo; echo "\$ $1"; bash -o pipefail -c "$1" 2>&1 | sed 's/^ *//'; echo "exit=${PIPESTATUS[0]}"; }
run "git diff --stat 0a81e35 HEAD -- src | wc -l"
run "git grep -n -E '\\.execute\\(|::execute\\(' HEAD -- 'src/storage/*.mbt' ':!src/storage/*_test.mbt' ':!src/storage/*_wbtest.mbt' | wc -l"
run "git grep -n -E '\\.query\\(|::query\\(' HEAD -- 'src/storage/*.mbt' ':!src/storage/*_test.mbt' ':!src/storage/*_wbtest.mbt' | wc -l"
run "grep -E '^\\| \`src/storage/' $P | awk -F'|' '\$4 ~ /DML/ {gsub(/[\` ]/,\"\",\$2); print \$2}' | python3 -B $D/wsc_pop.py enclose . | awk -F'\\t' '{split(\$1,a,\":\"); print a[1]\"\\t\"\$5\"\\t\"\$2}' | sort -u | diff - <(sort -u $D/storage-seeds.tsv) && echo storage-seeds-identical"
run "grep -E '^\\| \`src/storage/' $P | awk -F'|' '\$4 ~ /DDL|会话/ {gsub(/[\` ]/,\"\",\$2); print \$2}' | python3 -B $D/wsc_pop.py enclose . | awk -F'\\t' '{split(\$1,a,\":\"); print a[1]\"\\t\"\$5\"\\t\"\$2}' | sort -u | diff - <(sort -u $D/storage-nondml-seeds.tsv) && echo storage-nondml-seeds-identical"
run "python3 -B $D/closure.py HEAD $D/storage-seeds.tsv all src/storage/ | sort | diff - <(sort $D/storage-edges.tsv) && echo storage-edges-identical"
run "python3 -B $D/closure.py HEAD $D/storage-nondml-seeds.tsv all src/storage/ | sort | diff - <(sort $D/storage-nondml-edges.tsv) && echo storage-nondml-edges-identical"
run "git grep -n -E '\\.execute\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' ':!src/driver/*' ':!src/storage/*' | wc -l"
run "git grep -n -E '\\.query\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' ':!src/driver/*' ':!src/storage/*' | wc -l"
run "git grep -n -E '\\.execute\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' ':!src/driver/*' ':!src/storage/*' | cut -d: -f2,3 | diff - <(cut -f1 $D/sites-s3.tsv) && echo s3-identical"
run "git grep -n -E '\\.query\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' ':!src/driver/*' ':!src/storage/*' | cut -d: -f2,3 | diff - <(cut -f1 $D/sites-s4.tsv) && echo s4-identical"
run "git grep -n -E '^[[:space:]]*//.*\\.(execute|query)\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' ':!src/driver/*' ':!src/storage/*' | wc -l"
run "git grep -n -E '\\.(execute|query)\\(.*\\.(execute|query)\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' ':!src/driver/*' ':!src/storage/*' | wc -l"
run "git grep -n -E '::(execute|query)\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' ':!src/driver/*' ':!src/storage/*' | wc -l"
run "bash $D/sinkprobe.sh HEAD $D/targets-s1s2.tsv > $T/probe.out; for t in native js; do awk -F'\\t' -v t=\$t '\$1==t && \$3 !~ /_(wb)?test\\.mbt|\\.mbt\\.md/ && \$3 !~ /^src\\/storage\\//' $T/probe.out | wc -l; done; grep -c ERROR $T/probe.out || true"
run "awk -F'\\t' '\$1==\"native\" && \$3 !~ /_(wb)?test\\.mbt|\\.mbt\\.md/ && \$3 !~ /^src\\/storage\\//{split(\$3,a,\":\"); print a[1]\":\"a[2]\"\\tS1S2:\"\$2}' $T/probe.out | sort | diff - <(sort $D/sites-s12.tsv) && echo s12-identical"
run "cat $D/sites-s12.tsv $D/sites-s3.tsv $D/sites-s4.tsv | awk -F'\\t' '\$2!=\"S4:query-read\"{print \$1}' | python3 -B $D/wsc_pop.py enclose . | awk -F'\\t' '{split(\$1,a,\":\"); print a[1]\"\\t\"\$5\"\\t\"\$2\"\\t\"\$3\"\\t\"\$4}' | sort -u | diff - <(sort -u $D/sink-encl.tsv) && echo sink-encl-identical"
run "python3 -B $D/trait_seeds.py count"
run "python3 -B $D/trait_seeds.py raw | diff - $D/trait-seeds-raw.tsv && wc -l < $D/trait-seeds-raw.tsv && echo trait-seeds-raw-identical"
run "python3 -B $D/trait_seeds.py seeds | diff - $D/trait-seeds.tsv && wc -l < $D/trait-seeds.tsv && echo trait-seeds-identical"
run "python3 -B $D/trait_seeds.py check $D/all-edges2.tsv"
run "cat <(cut -f1-3 $D/sink-encl.tsv) $D/trait-seeds.tsv | sort -u -t\$'\\t' -k1,1 -k2,2n | diff - $D/all-seeds.tsv && wc -l < $D/all-seeds.tsv && echo all-seeds-is-union"
run "python3 -B $D/closure.py HEAD $D/all-seeds.tsv all src/ | sort | diff - <(sort $D/all-edges2.tsv) && echo all-edges-identical"
run "python3 -B $D/handle_types.py --trace"
run "python3 -B $D/handout.py | diff - $D/handout.tsv && echo handout-identical"
run "python3 -B $D/handout.py --all | wc -l"
run "grep -nE '^[[:space:]]+[[:alnum:]_]+ : @?(runtime\\.)?Controller\\??\$' src/pkg.generated.mbti src/*/pkg.generated.mbti | wc -l"
run "git grep -n -E 'Scheduler::(new|build|from)[a-z_]*\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | wc -l"
run "git grep -n -E '\\.register_computation\\(|\\.register_handle\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | wc -l"
run "git grep -n -E 'Cap::mint\\(\\)' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | wc -l"
run "git grep -n -E 'active_owner[[:space:]]*=|active_owner~|with_owner_scope\\(|active_owner[[:space:]]*:|^[[:space:]]*active_owner,' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | wc -l"
run "git grep -n -E 'active_owner[[:space:]]*=|active_owner~|with_owner_scope\\(|active_owner[[:space:]]*:|^[[:space:]]*active_owner,' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | grep -v -E '^HEAD:[^:]+:[0-9]+:[[:space:]]*//' | wc -l"
run "grep -nE '&(@runtime\\.)?ComputationHandle' src/pkg.generated.mbti src/*/pkg.generated.mbti | wc -l"
run "grep -HnE '^pub (async )?fn Scheduler::' src/runtime/pkg.generated.mbti | wc -l"
run "for e in ComputationOutput AsyncComputeOutcome AsyncReturnApplyResult; do awk -v e=\"\$e\" '\$0 ~ (\"^pub\\\\(all\\\\) enum \" e \" \\\\{\") {f=1; next} f && /^}/ {f=0} f {print FILENAME\":\"FNR\": \"\$0}' src/*/pkg.generated.mbti; done | wc -l"
run "git grep -n -E 'def\\.id([^a-z_]|\$)|resolve_task_table_name\\(|\\.require_entry\\(' HEAD -- 'src/async_computations/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | wc -l"
run "git grep -n -E '\\.run_in_retryable_framework_transaction\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | cut -d: -f2 | sort | uniq -c"
run "for s in 'Cap::mint' register_declared_computation register_declared_handle schema_declares_async_computation_on owned_copy; do echo \"\$s \$(git grep -l -E \"\$s\" HEAD -- 'src/*.mbt' | wc -l)\"; done; test -d src/internal && echo internal-exists || echo no-src-internal"
run "python3 -B $D/gen_population.py $D | diff - $P && echo population-identical"
run "python3 -B $D/gen_population.py $D --view > $T/view.md; grep -cE '^\\| (TR|HX|SC|OV|AD|SW|SN)-[0-9]+ ' $T/view.md; grep -c '| 归类 | 依据 |' $T/view.md; diff <(grep -E '^\\| [A-Z]{2}-[0-9]+ ' $T/view.md | cut -d'|' -f2-6) <(grep -E '^\\| [A-Z]{2}-[0-9]+ ' $P | cut -d'|' -f2-6) && echo view-rows-identical"
run "diff <(cut -f1 $D/row-ids.tsv | sort) <(grep -oE '^\\| [A-Z]{2}-[0-9]+ ' $P | tr -d '| ' | sort) | grep '^[<>]'; true"
run "grep -cE '^\\| (TR|HX|SC|OV|AD|SW|SN)-[0-9]+ ' $P; grep -cE '^\\| (TR|HX|SC|OV|AD|SW|SN)-[0-9]+ .*\\| 未归类 \\|' $P"
run "awk '/^### A.1/,/^### A.2/' $P | grep -cE '^\\| \`src/'; awk '/^### A.2/,/^## 附录 B/' $P | grep -cE '^\\| \`src/'"
# M-02 step 2: shared-condition commands of the groups (population.md section 1 (viii))
run "grep -nE '^pub async fn [[:alnum:]_]+::(create_fact|create_facts_batch|update_fact|delete_fact|create_relation|update_relation|delete_relation)\\(Self, String' src/pkg.generated.mbti src/*/pkg.generated.mbti"
run "grep -nE 'async \\((ActionWriteContext|BusinessTransactionScope|StorageTransactionScope|TransactionalAuditContext|Self)[,)]|-> (@runtime\\.)?(ActionWriteContext|BusinessTransactionScope|StorageTransactionScope|TransactionalAuditContext|ManagedRuntime)([ ?]|\$)|^pub fn Controller::new\\(' src/pkg.generated.mbti src/*/pkg.generated.mbti | cut -c1-160"
run "python3 -B $D/handout.py --all | awk -F'\\t' 'NF==3 && \$3!=\"takes-or-receiver\" && \$3!=\"impl\" && \$3!=\"re-export\" {split(\$1,a,\":\"); print a[1], a[2], \$3}' | while read f n k; do if sed -n \"\${n}p\" \"\$f\" | grep -qE 'ActionWriteContext|BusinessTransactionScope|StorageTransactionScope|TransactionalAuditContext'; then echo \"\$f:\$n \$k\"; fi; done | sort"
run "git grep -n -E 'action_handlers\\.get\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'"
run "bash $D/g1_bodies.sh"
run "git grep -n -E 'run_transactional_audit_callbacks_in_tx\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'"
run "awk -F'\\t' '\$1 ~ /^src\\/driver\\//' $D/handout.tsv"
run "sed -n '/^import {/,/^}/p' src/driver/pkg.generated.mbti"
# M-02 step 3: card 3 (Self outside the receiver) and the shared-condition commands of the step-3 groups
run "$(cat <<'CMD'
T=$(python3 -B docs/write-surface-closure/evidence/cycle-6/derive/handle_types.py | paste -sd'|' -); grep -nE "^pub (async )?fn(\[[^]]*\])? ($T)::[[:alnum:]_]+\(" src/pkg.generated.mbti src/*/pkg.generated.mbti | sed -E 's/::([[:alnum:]_]+)\(Self([,)])/::\1(<receiver>\2/' | grep -E '(^|[^[:alnum:]_])Self([^[:alnum:]_]|$)' | cut -d: -f1,2 | while read l; do r=$(grep -E '^\| [A-Z]{2}-[0-9]+ ' docs/write-surface-closure/population.md | awk -F'|' '{print $2"|"$5"|"$6}' | grep -E "\`$l\`|（$l）" | cut -d' ' -f2 | paste -sd, -); echo "$l ${r:-MISSING}"; done
CMD
)"
run "$(cat <<'CMD'
T=$(python3 -B docs/write-surface-closure/evidence/cycle-6/derive/handle_types.py | paste -sd'|' -); grep -hoE "^pub impl(\[[^]]*\])? @?[[:alnum:]_.]+ for ($T)\$" src/pkg.generated.mbti src/*/pkg.generated.mbti | awk '{print $3}' | sed 's/.*\.//' | sort -u
CMD
)"
run "$(cat <<'CMD'
for t in DatabaseDriver RecordReader; do awk -v t="$t" '$0 ~ ("^pub(\\([a-z]+\\))? trait " t " ") {f=1; next} f && /^}/ {f=0} f' src/pkg.generated.mbti src/*/pkg.generated.mbti; done | wc -l
CMD
)"
run "$(cat <<'CMD'
for t in DatabaseDriver RecordReader; do awk -v t="$t" '$0 ~ ("^pub(\\([a-z]+\\))? trait " t " ") {f=1; next} f && /^}/ {f=0} f' src/pkg.generated.mbti src/*/pkg.generated.mbti; done | sed -E 's/\(Self([,)])/(<receiver>\1/' | grep -cE '(^|[^[:alnum:]_])Self([^[:alnum:]_]|$)'
CMD
)"
run "$(cat <<'CMD'
T=$(python3 -B docs/write-surface-closure/evidence/cycle-6/derive/handle_types.py | paste -sd'|' -); grep -nE '^pub type [[:alnum:]_]+ = ' src/pkg.generated.mbti src/*/pkg.generated.mbti | grep -E "($T)" | grep -v -- '->' | wc -l
CMD
)"
run "$(cat <<'CMD'
D=docs/write-surface-closure/evidence/cycle-6/derive; python3 -B $D/handout.py --all | awk -F'\t' 'NF==3 && $3!="takes-or-receiver" && $3!="impl" && $3!="re-export" {split($1,a,":"); print a[1], a[2], $3}' | while read f n k; do if sed -n "${n}p" "$f" | grep -qE 'ActionWriteContext|BusinessTransactionScope|StorageTransactionScope|TransactionalAuditContext'; then r=$(grep -E '^\| [A-Z]{2}-[0-9]+ ' docs/write-surface-closure/population.md | awk -F'|' '{print $2"|"$5"|"$6}' | grep -E "\`$f:$n\`|（$f:$n）" | cut -d' ' -f2 | paste -sd, -); echo "$f:$n $k ${r:-MISSING}"; fi; done | sort
CMD
)"
run "$(cat <<'CMD'
grep -E '^\| [A-Z]{2}-[0-9]+ ' docs/write-surface-closure/population.md | awk -F'|' '$4 ~ /`(ActionWriteContext|BusinessTransactionScope|StorageTransactionScope|TransactionalAuditContext)::/ {print $2}' | tr -d ' ' | paste -sd' ' -; grep -E '^\| [A-Z]{2}-[0-9]+ ' docs/write-surface-closure/population.md | awk -F'|' '$4 ~ /`(ActionWriteContext|BusinessTransactionScope|StorageTransactionScope|TransactionalAuditContext)::/' | wc -l
CMD
)"
run "$(cat <<'CMD'
D=docs/write-surface-closure/evidence/cycle-6/derive; awk -F'\t' '$3 ~ /^(returns|public-field)$/ && $1 !~ /^src\/driver\//{print $1}' $D/handout.tsv | while IFS=: read f n; do t=$(sed -n "${n}p" "$f" | sed -E 's/^pub (async )?fn(\[[^]]*\])? ([[:alnum:]_]+)(::.*-> )Self/pub fn \3\4\3/; s/ raise .*$//; s/^.*(-> |: )//'); r=$(grep -E '^\| [A-Z]{2}-[0-9]+ ' docs/write-surface-closure/population.md | awk -F'|' '{print $2"|"$5"|"$6}' | grep -E "\`$f:$n\`|（$f:$n）" | cut -d' ' -f2 | paste -sd, -); echo "$f:$n ${r:-MISSING} hands-out: $t"; done
CMD
)"
run "git grep -n -E 'FaultInjectingDriver::wrap\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'"
# M-02 step 4: derived sink and handle sets (population.md section 0, section 1 (ix)(x)(xi)); prints ids and counts only
run "grep -HnE '^pub(\\(open\\))? trait ' src/pkg.generated.mbti src/*/pkg.generated.mbti"
run "git grep -n -E '\\.(put|delete)\\(|::(put|delete)\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | wc -l"
run "git grep -n -E '\\.(put|delete)\\(|::(put|delete)\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | cut -d: -f2,3 | diff - <(cut -f1 $D/sites-s5.tsv) && echo s5-identical"
run "cut -f2 $D/sites-s5.tsv | sort | uniq -c"
run "awk -F'\\t' '\$2 ~ /^S5:(put|delete)\$/ {print \$1}' $D/sites-s5.tsv | python3 -B $D/wsc_pop.py enclose . | awk -F'\\t' '{split(\$1,a,\":\"); print a[1]\"\\t\"\$5\"\\t\"\$2}' | sort -u | diff - <(sort -u $D/s5-seeds.tsv) && echo s5-seeds-identical"
run "python3 -B $D/closure.py HEAD $D/s5-seeds.tsv all src/ | sort | diff - <(sort $D/s5-edges.tsv) && wc -l < $D/s5-edges.tsv && echo s5-edges-identical"
run "python3 -B $D/trait_seeds.py check $D/s5-edges.tsv"
run "git grep -n -E '\\.(execute|query)\\(|::(execute|query)\\(' HEAD -- 'src/driver/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | cut -d: -f2,3"
run "git grep -n -E '::(execute|query)\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' ':!src/driver/*' ':!src/storage/*' | wc -l"
run "python3 -B $D/handle_types.py | wc -l"
run "python3 -B $D/handle_types.py --derived --trace"
run "python3 -B $D/handout.py --derived | diff - $D/handout-derived.tsv && wc -l < $D/handout-derived.tsv && echo handout-derived-identical"
run "diff $D/handout.tsv $D/handout-derived.tsv | grep -c '^>'; diff $D/handout.tsv $D/handout-derived.tsv | grep -c '^<'"
run "$(cat <<'CMD'
T=$(python3 -B docs/write-surface-closure/evidence/cycle-6/derive/handle_types.py --derived | paste -sd'|' -); grep -nE "^pub (async )?fn(\[[^]]*\])? ($T)::[[:alnum:]_]+\(" src/pkg.generated.mbti src/*/pkg.generated.mbti | sed -E 's/::([[:alnum:]_]+)\(Self([,)])/::\1(<receiver>\2/' | grep -E '(^|[^[:alnum:]_])Self([^[:alnum:]_]|$)' | cut -d: -f1,2 | while read l; do r=$(grep -E '^\| [A-Z]{2}-[0-9]+ ' docs/write-surface-closure/population.md | awk -F'|' '{print $2"|"$5"|"$6}' | grep -E "\`$l\`|（$l）" | cut -d' ' -f2 | paste -sd, -); echo "$l ${r:-MISSING}"; done
CMD
)"
run "$(cat <<'CMD'
T=$(python3 -B docs/write-surface-closure/evidence/cycle-6/derive/handle_types.py --derived | paste -sd'|' -); grep -hoE "^pub impl(\[[^]]*\])? @?[[:alnum:]_.]+ for ($T)\$" src/pkg.generated.mbti src/*/pkg.generated.mbti | awk '{print $3}' | sed 's/.*\.//' | sort -u
CMD
)"
run "$(cat <<'CMD'
for t in AsyncTaskLifecycleHook ComputationHandle DatabaseDriver ExternalBlobStore PiiErasureHook RecordReader RuntimeHook SetupAcceptanceHook; do awk -v t="$t" '$0 ~ ("^pub(\\([a-z]+\\))? trait " t " ") {f=1; next} f && /^}/ {f=0} f' src/pkg.generated.mbti src/*/pkg.generated.mbti; done | wc -l; for t in AsyncTaskLifecycleHook ComputationHandle DatabaseDriver ExternalBlobStore PiiErasureHook RecordReader RuntimeHook SetupAcceptanceHook; do awk -v t="$t" '$0 ~ ("^pub(\\([a-z]+\\))? trait " t " ") {f=1; next} f && /^}/ {f=0} f' src/pkg.generated.mbti src/*/pkg.generated.mbti; done | sed -E 's/\(Self([,)])/(<receiver>\1/' | grep -cE '(^|[^[:alnum:]_])Self([^[:alnum:]_]|$)'
CMD
)"
run "$(cat <<'CMD'
T=$(python3 -B docs/write-surface-closure/evidence/cycle-6/derive/handle_types.py --derived | paste -sd'|' -); grep -nE '^pub type [[:alnum:]_]+ = ' src/pkg.generated.mbti src/*/pkg.generated.mbti | grep -E "($T)" | grep -v -- '->' | wc -l
CMD
)"
run "grep -nE 'set_blob_store' $D/handout-derived.tsv $D/s5-edges.tsv $D/all-edges2.tsv | wc -l"
run "grep -E '^\\| [A-Z]{2}-[0-9]+ ' $P | awk -F'|' '\$7 !~ /未归类/ && \$8 ~ /只剩|还剩|剩下|不剩/ {print \$2}' | tr -d ' ' | paste -sd' ' -"
run "awk '/^### A.3/,/^## 附录 B/' $P | grep -cE '^\\| \`src/'"
run "$(cat <<'CMD'
grep -E '^\| [A-Z]{2}-[0-9]+ ' docs/write-surface-closure/population.md | awk -F'|' '$7 ~ /本项关闭/ {print $2 "\t" $7}' | sed -E 's/^ *([A-Z]{2}-[0-9]+) *\t.*处置：(删除|改为私有|加闸|保留)[；）].*$/\2\t\1/' | sort | cut -f1 | uniq -c
CMD
)"
run "git grep -n 'drop_isolated_pg_db\\|with_isolated_pg_db' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | cut -d: -f2,3"
run "python3 -B docs/write-surface-closure/evidence/cycle-12/sens_hook_traits.py $D | diff $D/handout-derived.tsv - | grep '^>' | cut -f1,2"
# Review c10 follow-up (answers to Q1, Q2): rebinding (population.md section 1 (xii)) and the adopted trait reading ((x)-5)
run "python3 -B docs/write-surface-closure/evidence/cycle-12/sens_hook_traits.py $D 2>/dev/null | diff $D/handout-derived.tsv - && echo sens-identical"
run "$(cat <<'CMD'
T=$(python3 -B docs/write-surface-closure/evidence/cycle-6/derive/handle_types.py --derived | paste -sd'|' -); git grep -nE "^[[:space:]]*(priv )?mut [a-z_0-9]+ *:.*(^|[^A-Za-z0-9_])($T)([^A-Za-z0-9_]|$)" HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'
CMD
)"
run "git grep -nE \"\\.(blob_store|read_replica_driver|scheduler|storage_cache) = \" HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | cut -d: -f2,3 | diff - <(cut -f1 $D/rebind-sites.tsv) && echo rebind-sites-identical"
run "cut -f2 $D/rebind-sites.tsv | sort | uniq -c"
run "$(cat <<'CMD'
git grep -nE "(^|[^A-Za-z0-9_])(blob_store|read_replica_driver|scheduler|storage_cache)[[:space:]]*=[^=]" HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | grep -v 'let ' | grep -vE '\.(blob_store|read_replica_driver|scheduler|storage_cache) = ' | cut -d: -f2,3
CMD
)"
run "$(cat <<'CMD'
D=docs/write-surface-closure/evidence/cycle-6/derive; awk -F'\t' '$2 ~ /^REBIND:/ {print $1}' $D/rebind-sites.tsv | python3 -B $D/wsc_pop.py enclose . | awk -F'\t' '{split($1,a,":"); print a[1]"\t"$5"\t"$2}' | sort -u | diff - <(sort -u $D/rebind-seeds.tsv) && echo rebind-seeds-identical
CMD
)"
run "python3 -B $D/closure.py HEAD $D/rebind-seeds.tsv all src/ | sort | diff - <(sort $D/rebind-edges.tsv) && wc -l < $D/rebind-edges.tsv && echo rebind-edges-identical"
run "python3 -B $D/trait_seeds.py check $D/rebind-edges.tsv"
run "awk '/^## 附录 E/,0' $P | grep -cE '^\\| \`src/'"
run "git grep -n -E '\\.on_setup\\(|::on_setup\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | cut -d: -f2,3 | python3 -B $D/wsc_pop.py enclose . | diff - $D/rebind-dispatch.tsv && echo rebind-dispatch-identical"
run "$(cat <<'CMD'
D=docs/write-surface-closure/evidence/cycle-6/derive; python3 -B -c "import sys; sys.path.insert(0, '$D'); import handle_types as h; r = set(h.sink_receivers()) - {'Controller'}; a = set(t for _, t, _ in h.trait_impls()); print(len(r), len(r & a), len(r - a))"
CMD
)"
# Guard: the 376 rows of ecaf7c4 keep their ids and first five columns; new ids are listed
run "diff <(git show ecaf7c4:$P | grep -E '^\\| [A-Z]{2}-[0-9]+ ' | cut -d'|' -f2-6) <(grep -E '^\\| [A-Z]{2}-[0-9]+ ' $P | cut -d'|' -f2-6 | grep -vE '^ HX-(08[7-9]|09[0-9]|1[0-9][0-9]) ') && echo first-five-columns-identical-376"
run "diff <(git show ecaf7c4:$P | grep -oE '^\\| [A-Z]{2}-[0-9]+ ' | tr -d '| ' | sort) <(grep -oE '^\\| [A-Z]{2}-[0-9]+ ' $P | tr -d '| ' | sort) | grep '^>' | tr -d '> ' | paste -sd' ' -"
run "git diff --stat ecaf7c4 HEAD -- src | wc -l"
# M-02 step 5: shared conditions (viii)-5 and (viii)-6, facts cited by the step-5 rows; none of these prints the 归类 / 依据 columns
run "$(cat <<'CMD'
grep -nE '^pub (async )?fn [[:alnum:]_]+::[[:alnum:]_]+\(Self[,)].*-> &(@storage\.)?ExternalBlobStore' src/pkg.generated.mbti src/*/pkg.generated.mbti | cut -d: -f1,2 | while read l; do r=$(grep -E '^\| [A-Z]{2}-[0-9]+ ' docs/write-surface-closure/population.md | awk -F'|' '{print $2"|"$5"|"$6}' | grep -E "\`$l\`|（$l）" | cut -d' ' -f2 | paste -sd, -); echo "$l ${r:-MISSING}"; done
CMD
)"
run "grep -E '^\\| [A-Z]{2}-[0-9]+ \\| \\(xii\\) ' $P | cut -d'|' -f2,4,5"
run "awk -F'\\t' '\$2 ~ /^REBIND:/ {print \$1\"\\t\"\$2}' $D/rebind-sites.tsv; cat $D/rebind-edges.tsv"
run "git grep -n -E 'set_blob_store\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | cut -d: -f2,3"
run "git grep -n -E 'set_blob_store\\(' HEAD -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**' | wc -l"
run "git grep -n -E 'Controller::blob_store|\\.blob_store\\(\\)' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | cut -d: -f2,3"
run "git grep -n -E 'ensure_blob_store\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | cut -d: -f2,3"
run "git grep -n -E 'self\\.read_replica_driver|read_replica_driver\\(\\)' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | cut -d: -f2,3"
run "git grep -n -E 'reader : ReadExecutor' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | cut -d: -f2-"
run "for f in all-edges2.tsv s5-edges.tsv storage-edges.tsv rebind-edges.tsv; do echo \"\$f \$(grep -c -E 'execute_readonly_get_dispatch|execute_get_query|ReadExecutor' $D/\$f)\"; done; for f in sites-s12.tsv sites-s3.tsv sites-s4.tsv sites-s5.tsv; do echo \"\$f \$(grep -c 'src/runtime/read_query.mbt' $D/\$f)\"; done"
# Guard: the 416 rows of 6151702 keep their ids and first five columns
run "diff <(git show 6151702:$P | grep -E '^\\| [A-Z]{2}-[0-9]+ ' | cut -d'|' -f2-6) <(grep -E '^\\| [A-Z]{2}-[0-9]+ ' $P | cut -d'|' -f2-6) && echo first-five-columns-identical-416"
run "diff <(grep -oE '^\\| [A-Z]{2}-[0-9]+ ' $P | tr -d '| ' | sort) <(cut -f1 $D/row-ids.tsv | sort) && echo row-ids-identical"
run "git grep -n -E 'read_replica_driver' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | cut -d: -f2,3"
run "$(cat <<'CMD'
D=docs/write-surface-closure/evidence/cycle-6/derive; cut -f1 $D/handout-derived.tsv | while IFS=: read f n; do if sed -n "${n}p" "$f" | grep -q 'ERStorage'; then r=$(grep -E '^\| [A-Z]{2}-[0-9]+ ' docs/write-surface-closure/population.md | awk -F'|' '{print $2"|"$5"|"$6}' | grep -E "\`$f:$n\`|（$f:$n）" | cut -d' ' -f2 | paste -sd, -); echo "$f:$n ${r:-MISSING}"; fi; done
CMD
)"
# M-02 step 6: shared conditions (viii)-7 and (viii)-8, facts cited by the step-6 rows; none of these prints the 归类 / 依据 columns
run "$(cat <<'CMD'
D=docs/write-surface-closure/evidence/cycle-6/derive; { awk -F'\t' '$5=="pub"{print $4}' $D/storage-edges.tsv; cut -f3 $D/storage-seeds.tsv; } | sort -u | while read n; do l=$(grep -nE "^pub (async )?fn ${n}\(" src/storage/pkg.generated.mbti | cut -d: -f1); [ -n "$l" ] || continue; r=$(grep -E '^\| [A-Z]{2}-[0-9]+ ' docs/write-surface-closure/population.md | awk -F'|' '{print $2"|"$4}' | grep -F "\`$n\`" | cut -d' ' -f2 | paste -sd, -); echo "src/storage/pkg.generated.mbti:$l $n ${r:-MISSING}"; done
CMD
)"
run "git grep -n -E 'DerivedFieldGuard|derived_guard' HEAD -- 'src/storage/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | wc -l"
run "sed -n '/^import {/,/^}/p' src/storage/pkg.generated.mbti"
run "$(cat <<'CMD'
D=docs/write-surface-closure/evidence/cycle-6/derive; { awk -F'\t' '$5=="pub"{print $4}' $D/storage-edges.tsv; cut -f3 $D/storage-seeds.tsv; } | sort -u | while read n; do grep -nE "^pub (async )?fn ${n}\(" src/storage/pkg.generated.mbti | cut -d: -f1 || true; done | while read l; do sed -n "${l}p" src/storage/pkg.generated.mbti | grep -oE '\(Self, &@driver\.(DatabaseDriver|TransactionConn), (String|AtomicTarget|Array\[\(String, String\)\])' || echo "NO-MATCH line $l"; done | sed -E 's/^\(Self, //' | sort | uniq -c
CMD
)"
run "$(cat <<'CMD'
D=docs/write-surface-closure/evidence/cycle-6/derive; pubm() { while read n; do grep -qE "^pub (async )?fn ${n}\(" src/storage/pkg.generated.mbti && echo "$n"; done | sort -u; }; comm -23 <({ awk -F'\t' '$5=="pub"{print $4}' $D/storage-nondml-edges.tsv; cut -f3 $D/storage-nondml-seeds.tsv; } | sort -u | pubm) <({ awk -F'\t' '$5=="pub"{print $4}' $D/storage-edges.tsv; cut -f3 $D/storage-seeds.tsv; } | sort -u | pubm) | while read n; do r=$(grep -E '^\| [A-Z]{2}-[0-9]+ ' docs/write-surface-closure/population.md | awk -F'|' '{print $2"|"$4}' | grep -F "\`$n\`" | cut -d' ' -f2 | paste -sd, -); echo "$n ${r:-MISSING}"; done
CMD
)"
run "grep -E '^\\| \`src/storage/' $P | awk -F'|' '\$4 ~ /DDL|会话|序列/ {print \$2\"|\"\$3\"|\"\$4\"|\"\$5}'"
run "git grep -n 'hnsw_iterative_scan_sql' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | cut -d: -f2-"
run "sed -n '3076,3084p' src/storage/sql_compiler.mbt; grep -n -A4 'enum HnswIterativeScan' src/storage/pkg.generated.mbti"
run "$(cat <<'CMD'
D=docs/write-surface-closure/evidence/cycle-6/derive; git grep -n -E 'allocate_id_in_tx\(|allocate_ids_batch_in_tx\(|observe_explicit_id_in_tx\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | cut -d: -f2,3 | python3 -B $D/wsc_pop.py enclose . | cut -f2 | sort -u
CMD
)"
run "$(cat <<'CMD'
D=docs/write-surface-closure/evidence/cycle-6/derive; grep -cE $'\tERStorage::(find|find_in_tx|find_one|find_one_in_tx|find_page|find_page_in_tx|find_with_query_fn|find_page_with_query_fn|setup)\t' $D/storage-edges.tsv
CMD
)"
run "awk '/^## 附录 C/,/^## 附录 D/' $P | grep -oE '\\| (SW|SN)-[0-9]+ \\|' | tr -d '| ' | paste -sd' ' -"
run "grep -E '^\\| \`src/storage/(er_storage.mbt:(2522|2534|5137)|rich_queries.mbt:(1610|1621|1667))\`' $P"
run "$(cat <<'CMD'
git grep -n -E 'DROP|ALTER' HEAD -- 'src/storage/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | grep -vE '^HEAD:[^:]+:[0-9]+:[[:space:]]*//'
CMD
)"
run "grep -n 'table_map: EntityToTableMap::from_schema' src/storage/er_storage.mbt"
# M-02 step 7: shared conditions (viii)-9 and (viii)-10, facts cited by the step-7 rows; none of these prints the 归类 / 依据 columns
run "$(cat <<'CMD'
grep -E '^\| TR-[0-9]+ ' docs/write-surface-closure/population.md | awk -F'|' '$4 ~ /`ComputationContext::/ {gsub(/[ `]/,"",$2); gsub(/[ `]/,"",$5); print $2, $5}' | while read id loc; do f=${loc%:*}; n=${loc#*:}; awk -v s=$n -v id=$id -v f=$f 'NR>=s { if (NR>s && /^\/\/\/\|/) {exit} if (!g && match($0, /require_(entity|relation|global|property)_owner|require_patch_properties_owned|self\.active_owner|require_internal_state_key|allow_external_process_fence/)) {g=substr($0,RSTART,RLENGTH)" @"NR} if (!k && match($0, /(self\.storage\.[a-z_]+_in_tx|[a-z_]+_row(s)?(_by_key)?_in_tx|insert_relation_link_in_tx|hook\.on_schedule_timer)\(/)) {k=substr($0,RSTART,RLENGTH-1)" @"NR} e=NR } END {printf "%s %s:%d-%d guard=%s first-write=%s\n", id, f, s, e, (g?g:"NONE"), (k?k:"NONE")}' "$f"; done
CMD
)"
run "sed -n '443,533p' src/runtime/protocol.mbt"
run "$(cat <<'CMD'
for m in set_owned_global_value update_owned_entity upsert_owned_entity_by_key delete_owned_entity create_owned_relation update_owned_relation_by_id delete_owned_relation update_owned_property atomic_delta_owned compare_and_set_owned compare_and_set_relation_owned; do echo "$m: $(git grep -n -E "\.$m\(" HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | cut -d: -f2,3 | paste -sd' ' -)"; done
CMD
)"
run "git grep -n -E 'with_owner_scope\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | cut -d: -f2,3"
run "sed -n '785,793p' src/migration/keyset_batch.mbt; sed -n '3634,3641p' src/migration/recompute_executor.mbt; sed -n '3025,3040p' src/migration/recompute_executor.mbt"
run "sed -n '200,206p;49,56p;673,677p' src/storage/concurrency_primitives.mbt"
run "$(cat <<'CMD'
grep -E '^\| HX-[0-9]+ ' docs/write-surface-closure/population.md | awk -F'|' '{print $2"|"$4}' | grep -E '`(Controller::(run_in_retryable_framework_transaction|propagate_mutations_in_tx|propagate_mutations_with_phase1_in_tx|claim_idempotency_in_tx|finish_idempotency_in_tx|notify_before_commit_in_tx)|Scheduler::(propagate|propagate_with_async_hooks|initialize_all|initialize_all_with_async_hooks)|ComputationContext::(new|set_internal_state))`'
CMD
)"
run "git grep -n -E 'ComputationContext::new\\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | cut -d: -f2,3"
# Guard: the 416 rows of the step-7 dispatch commit 13c249f keep their ids and first five columns
run "diff <(git show 13c249f:$P | grep -E '^\\| [A-Z]{2}-[0-9]+ ' | cut -d'|' -f2-6) <(grep -E '^\\| [A-Z]{2}-[0-9]+ ' $P | cut -d'|' -f2-6) && echo first-five-columns-identical-13c249f"
# M-02 step 7 rework: write-set table derivation (section 1 (xiii), appendix F) and directed sweep row set (xiv); none of these prints the 归类 / 依据 columns
run "grep -n -E 'fn ERStorage::(offload_external_blob_fields|allocate_id_in_tx|allocate_ids_batch_in_tx|observe_explicit_id_in_tx)\\(' src/storage/blob_store.mbt src/storage/er_storage.mbt; cat $D/writeset-seeds.tsv"
run "python3 -B $D/closure.py HEAD $D/writeset-seeds.tsv all src/storage/ | sort | diff - <(sort $D/writeset-edges.tsv) && wc -l < $D/writeset-edges.tsv && echo writeset-edges-identical"
run "$(cat <<'CMD'
python3 -B - <<'PY'
import collections, re
D = 'docs/write-surface-closure/evidence/cycle-6/derive'
down = collections.defaultdict(set)
for fn in ('storage-edges.tsv', 'writeset-edges.tsv'):
    for l in open(f'{D}/{fn}'):
        f = l.rstrip('\n').split('\t')
        if len(f) > 2 and f[2].startswith('src/storage/'):
            down[f[2]].add(f[0])
seeds = {}
for fn in ('storage-seeds.tsv', 'writeset-seeds.tsv'):
    for l in open(f'{D}/{fn}'):
        p, n, name = l.rstrip('\n').split('\t')[:3]
        seeds[f'{p}:{n}'] = name.replace('ERStorage::', '')
def reach(loc):
    st, seen = [loc], {loc}
    while st:
        for y in down.get(st.pop(), ()):
            if y not in seen:
                seen.add(y); st.append(y)
    return ', '.join(sorted(seeds[s] for s in seen if s in seeds))
calls = {'insert_entity_row_in_tx': 'ERStorage::create_in_tx', 'insert_entity_rows_in_tx': 'ERStorage::create_batch_in_tx',
         'insert_relation_link_in_tx': 'ERStorage::create_relation_in_tx', 'upsert_entity_row_by_key_in_tx': 'ERStorage::upsert_by_key_in_tx',
         'ensure_entity_row_by_key_in_tx': 'ERStorage::ensure_record_by_key_in_tx'}
pop = open('docs/write-surface-closure/population.md').read()
sw = {m.group(2): m.group(3) for m in re.finditer(r'^\| (SW-\d+) \|[^|]*\| `([^`]*)` \| `([^`]*)` \|', pop, re.M)}
tab = pop.split('## 附录 F.')[1]
n = bad = 0
for m in re.finditer(r'^\| `([^`]*)` \| (SW-\d+|S2) \| `([^`]*)` \| ([^|]*) \|', tab, re.M):
    sym, rid, loc, col = m.groups()
    want = reach(sw[calls[sym]] if rid == 'S2' else loc)
    n += 1
    if col.strip() != want:
        bad += 1; print('MISMATCH', sym, col.strip(), '|', want)
    print(rid, sym, '->', want)
print(n, 'rows', bad, 'mismatches')
PY
CMD
)"
run "grep -E '^\\| [A-Z]{2}-[0-9]+ ' $P | awk -F'|' '\$7 ~ /由声明驱动的框架写|内核跨包管道|处置：保留/ {print \$2}' | tr -d ' ' | paste -sd' ' -"
run "git grep -n -E 'fk_property|offload_external_blob_fields\\(|is_target_reliance|patch_touches_inline_fk' HEAD -- 'src/storage/*.mbt' ':!src/storage/*_test.mbt' ':!src/storage/*_wbtest.mbt' | wc -l"
run "sed -n '121,142p;190p;244p;276p;361p' src/runtime/retention.mbt"
# Guard: the 416 rows of the rework dispatch commit 27c1cc6 keep their ids and first five columns
run "diff <(git show 27c1cc6:$P | grep -E '^\\| [A-Z]{2}-[0-9]+ ' | cut -d'|' -f2-6) <(grep -E '^\\| [A-Z]{2}-[0-9]+ ' $P | cut -d'|' -f2-6) && echo first-five-columns-identical-27c1cc6"
# M-02 step 7 second rework: exhaustiveness sources of contract 1 C, reverse check (B), directed sweep for SW-024/025/027
run "git grep -n -E 'columns.push|column_by_property.set' HEAD -- src/storage/table_map.mbt | cut -d: -f3"
run "git grep -n -i -E 'on delete|on update (cascade|set)|create trigger' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | cut -d: -f2,3; { git grep -n -w -i -E 'on delete|on update (cascade|set)|create trigger' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' || true; } | wc -l"
run "git grep -n -E 'foreign_keys = ON' HEAD -- src/driver | cut -d: -f2,3"
run "{ git grep -n -i deferrable HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' || true; } | wc -l"
run "sed -n '3504p;4038p' src/storage/er_storage.mbt; sed -n '2484p' src/storage/table_map.mbt; sed -n '1784p' src/storage/rich_queries.mbt"
run "$(cat <<'CMD'
python3 -B - <<'PY'
import collections, re, sys
D = 'docs/write-surface-closure/evidence/cycle-6/derive'
sys.path.insert(0, D)
import writeset, wsc_pop
pop = open('docs/write-surface-closure/population.md').read()
a2 = pop.split('### A.2 ')[1].split('### A.3 ')[0]
sites = [m.group(1) for m in re.finditer(r'^\| `([^`]*)` \| (?:execute|query) \| (?:DML|序列)', a2, re.M)]
assert sorted(sites) == sorted(writeset.SITE), 'A.2 write sites differ from writeset.SITE'
dc = {}
def decl(s):
    p, n = s.split(':')
    if p not in dc: dc[p] = wsc_pop.decls(p)
    return f'{p}:{[x for x in dc[p] if x[0] <= int(n)][-1][0]}'
down = collections.defaultdict(set)
for fn in ('storage-edges.tsv', 'writeset-edges.tsv'):
    for l in open(f'{D}/{fn}'):
        f = l.rstrip('\n').split('\t')
        if len(f) > 2 and f[2].startswith('src/storage/'):
            down[f[2]].add(f[0])
def reach(loc):
    st, seen = [loc], {loc}
    while st:
        for y in down.get(st.pop(), ()):
            if y not in seen:
                seen.add(y); st.append(y)
    return seen
sw = {m.group(2): m.group(3) for m in re.finditer(r'^\| (SW-\d+) \|[^|]*\| `([^`]*)` \| `([^`]*)` \|', pop, re.M)}
tab = pop.split('## 附录 F.')[1].split('## 附录 G.')[0]
rows = {}
for l in tab.splitlines():
    m = re.match(r'^\| `([^`]*)` \| (SW-\d+|S2) \| `([^`]*)` \| [^|]* \| ([^|]*) \| ([^|]*) \|', l)
    if m: rows[m.group(1)] = m.groups()
def text(sym, d=0):
    t = rows[sym][3] + ' ' + rows[sym][4]
    for ref in re.findall(r'(?:同|以及) `([^`]+)`', t):
        for c in (ref, 'ERStorage::' + ref):
            if c in rows and c != sym and d < 3: t += ' ' + text(c, d + 1)
    return t
n = pairs = bad = 0
for sym, (_, rid, loc, _, _) in rows.items():
    base_sym = writeset.S2_CALLS[sym] if rid == 'S2' else sym
    seen = reach(sw[base_sym] if rid == 'S2' else loc)
    n += 1
    for s in sorted(writeset.SITE):
        if decl(s) not in seen: continue
        pairs += 1
        a = writeset.attribute(base_sym, s)
        if a.startswith('不经'): continue
        for k in a.split():
            if k != '点名' and not re.search(k + r'(?!\d)', text(sym)):
                bad += 1; print('UNATTRIBUTED', rid, sym, s, k)
print(n, 'rows', pairs, 'pairs', bad, 'unattributed')
PY
CMD
)"
run "$(cat <<'CMD'
python3 -B - <<'PY'
import collections, re, sys
D = 'docs/write-surface-closure/evidence/cycle-6/derive'
sys.path.insert(0, D)
import wsc_pop
down = collections.defaultdict(set)
for l in open(f'{D}/all-edges2.tsv'):
    f = l.rstrip('\n').split('\t')
    down[f[2]].add(f[0])
want = {'ERStorage::delete_in_tx': 'SW-027', 'ERStorage::delete': 'SW-024', 'ERStorage::delete_beyond_cap_window_in_tx': 'SW-025'}
hit, dc = collections.defaultdict(set), {}
for l in open(f'{D}/sites-s12.tsv'):
    site, lab = l.rstrip('\n').split('\t')[:2]
    if lab.split(':', 1)[1] in want:
        p, n = site.split(':')[:2]
        if p not in dc: dc[p] = wsc_pop.decls(p)
        hit[f'{p}:{[x for x in dc[p] if x[0] <= int(n)][-1][0]}'].add(want[lab.split(':', 1)[1]])
out = []
for l in open('docs/write-surface-closure/population.md'):
    m = re.match(r'^\| ([A-Z]{2}-\d+) \|[^|]*\|[^|]*\| `([^`]*)` \|[^|]*\|([^|]*)\|', l)
    if not m or not re.search(r'由声明驱动的框架写|内核跨包管道|处置：保留', m.group(3)): continue
    st, seen = [m.group(2)], {m.group(2)}
    while st:
        for y in down.get(st.pop(), ()):
            if y not in seen: seen.add(y); st.append(y)
    r = sorted(set().union(*[hit[s] for s in seen if s in hit])) if any(s in hit for s in seen) else []
    if r: out.append(m.group(1) + '(' + ','.join(r) + ')')
print(len(out), 'rows:', ' '.join(out))
PY
CMD
)"
# Guard: the 416 rows of the second-rework dispatch commit 3e37d9f keep their ids and first five columns
run "diff <(git show 3e37d9f:$P | grep -E '^\\| [A-Z]{2}-[0-9]+ ' | cut -d'|' -f2-6) <(grep -E '^\\| [A-Z]{2}-[0-9]+ ' $P | cut -d'|' -f2-6) && echo first-five-columns-identical-3e37d9f"
# M-02 step 8: disposition list (section 1 (xv), appendix H) and D-19 P1 (section 1 (xvi))
A8='^\| `[A-Z]{2}-[0-9]+` \|'
run "grep -cE '$A8' $P"
run "grep -E '$A8' $P | awk -F'|' '{gsub(/ /,\"\",\$4); print \$4}' | sort | uniq -c"
run "grep -E '$A8' $P | awk -F'|' '{gsub(/^ +| +\$/,\"\",\$7); print \$7}' | sort | uniq -c"
run "grep -E '$A8' $P | awk -F'|' '{gsub(/ /,\"\",\$4); gsub(/ /,\"\",\$7)} \$4==\"\" || \$7==\"\"' | wc -l"
# the line 'unlocked closing rows:' pairs ids with dispositions; it is left out of the log (the rows are in appendix H)
run "python3 -B $D/disposition.py check docs/write-surface-closure/write-surface-closure.md $P | grep -v '^unlocked closing rows:'"
run "python3 -B $D/disposition.py named docs/write-surface-closure/write-surface-closure.md $P | grep '^== '"
C8='require_entity_owner require_relation_owner require_global_owner require_property_owner require_patch_properties_owned'
E8=docs/write-surface-closure/evidence/cycle-22
run "python3 -I $E8/p1.py $D base $C8 | diff - docs/write-surface-closure/evidence/cycle-21/review-c20/p1-backtest-output.txt && echo p1-backtest-identical"
run "python3 -I docs/write-surface-closure/evidence/cycle-21/review-c20/p1_backtest.py $D $C8 | diff - docs/write-surface-closure/evidence/cycle-21/review-c20/p1-backtest-output.txt && echo p1-backtest-original-script-identical"
run "python3 -I $E8/p1.py $D all $C8 > $T/p1.out && diff $T/p1.out $E8/p1-output.txt && echo p1-output-identical && grep -E '^(== |entries )' $T/p1.out"
run "for k in \$(grep ^REPORT docs/write-surface-closure/evidence/cycle-21/review-c20/p1-backtest-output.txt | cut -f2); do sed -n '/^== union/,\$p' $T/p1.out | grep -q \"^REPORT	\$k	\" || echo MISSING \$k; done; echo p1-union-includes-backtest-reports"
# Guards: section-3 rows unchanged since the step-8 dispatch commit 299e127; the no-classification view unchanged
run "diff <(git show 299e127:$P | grep -E '^\\| [A-Z]{2}-[0-9]+ ') <(grep -E '^\\| [A-Z]{2}-[0-9]+ ' $P) && echo section3-rows-identical-299e127"
run "mkdir -p $T/v && git archive 299e127 $D | tar -x -C $T/v && diff <(python3 -B $T/v/$D/gen_population.py $T/v/$D --view) <(python3 -B $D/gen_population.py $D --view) && echo view-identical-299e127"
run "git diff --stat 299e127 HEAD -- src | wc -l"
