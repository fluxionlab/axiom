#!/usr/bin/env bash
# The queries on src/ that the sentences of this step which count something rest on, run on a commit (default 3292a25a). One-off, not a gate.
# usage (repository root): premises.sh [COMMIT]
set -uo pipefail
R=${1:-3292a25a}; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; git archive "$R" src | tar -x -C "$T"; cd "$T" || exit 2
CODE=(--include='*.mbt' --exclude='*_test.mbt' --exclude='*_wbtest.mbt'); B=(src/pkg.generated.mbti src/*/pkg.generated.mbti)
echo "commit $R"
echo; echo '## 1 who calls the methods of the open hook traits'
grep -rnE '\.(on_sync_output_produced|on_async_scheduled|on_mutations_propagated|on_erase_subject|on_erase_subject_with_context|before_commit|on_setup|before_setup|after_setup)\(' "${CODE[@]}" src
echo; echo '## 2 how a hook is registered'
grep -nE 'register_(async_|engine_|pii_erasure_|setup_)?hook\(' src/runtime/pkg.generated.mbti; grep -rnE '\.register_engine_hook\(' "${CODE[@]}" src
echo; echo '## 3 the driver: where one is handed out outside src/driver, and who wraps one'
grep -nE '(-> |^  [a-z_]+ : )&@driver\.DatabaseDriver|async fn (on_setup|before_setup|after_setup)\(' "${B[@]}" | cut -c1-220
grep -rnE 'FaultInjectingDriver::wrap\(' "${CODE[@]}" src
echo; echo '## 4 the kernel capability in src/driver'
grep -rnE '@kernel' "${CODE[@]}" src/driver
echo; echo '## 5 ActionWriteContext: points of construction, where handlers are kept, methods'
grep -rnE 'ActionWriteContext = \{|action_handlers\.' "${CODE[@]}" src; grep -oE 'fn ActionWriteContext::[a-z_]+' src/runtime/pkg.generated.mbti | sort | uniq
echo; echo '## 6 PostCommitContext: where it is handed out, points of construction, who runs the handlers'
grep -nE '(^|[^A-Za-z0-9_])PostCommitContext([^A-Za-z0-9_]|$)' "${B[@]}" | grep -vE ':(pub (async )?fn PostCommitContext::|pub (\([a-z]+\) )?struct PostCommitContext |pub impl .* for PostCommitContext$)'
grep -rnE 'PostCommitContext = \{|\.run_post_commit_(handlers|phase)\(' "${CODE[@]}" src
awk 'NR>=247 && NR<=364' src/runtime/post_commit.mbt | grep -oE 'self\.(storage\.[a-z_]+|driver|controller)|\.(execute|query)\(|_in_tx\(|hydrate_lookups' | sort | uniq -c
grep -nE 'RecordReader for PostCommitContext' src/runtime/record_reader.mbt; awk 'NR>=614 && NR<=690' src/runtime/record_reader.mbt | grep -oE '(PostCommitContext::|self\.)[a-z_]+\(' | sort | uniq -c
echo; echo '## 7 who reads mutations and after_dispatch_context of a dispatch result'
grep -rnE 'res\.(mutations|after_dispatch_context)|extract_deferred_trigger_due_at_ms\(|\.(latest_record|final_records)\(' "${CODE[@]}" src
echo; echo '## 8 functions with ExternalBlobStore in the signature'
grep -nE 'fn .*ExternalBlobStore' "${B[@]}" | cut -c1-330
echo; echo '## 9 read_replica_driver, and what read_query.mbt calls'
grep -rnE 'read_replica_driver' "${CODE[@]}" src; grep -rnE 'reader : ReadExecutor' "${CODE[@]}" src
grep -oE 'storage\.[a-z_]+\(|\.(execute|query)\(' src/runtime/read_query.mbt | sort | uniq -c
echo; echo '## 10 ERStorage outside its own methods; DROP and ALTER in src/storage'
grep -nE '@storage\.ERStorage([^:A-Za-z]|$)' "${B[@]}" | cut -c1-200
grep -rnE 'DROP|ALTER' "${CODE[@]}" src/storage | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//'
