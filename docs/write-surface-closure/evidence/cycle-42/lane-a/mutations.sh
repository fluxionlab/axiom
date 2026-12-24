#!/usr/bin/env bash
# One-off: discrimination of the D-12 fix and its tests. Applies one mutation at a time to a scratch
# worktree of <rev> and runs the new tests (native). usage: bash mutations.sh <rev> <scratch-dir>
set -u
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
REV=$1; W=$2/mut-wt
git worktree add -q --detach "$W" "$REV"
trap 'git worktree remove --force "$W"' EXIT
run() {
  ( cd "$W" && moon test --target native -p fluxionlab/axiom/async_computations -f '*self-chosen target*' 2>&1 | tail -1
    moon test --target native -p fluxionlab/axiom/async_computations -f '*own copy*' 2>&1 | tail -1
    moon test --target native -p fluxionlab/axiom/runtime -f '*keeps the id*' 2>&1 | tail -1
    moon test --target native -p fluxionlab/axiom/runtime -f '*without an asynchronous binding*' 2>&1 | tail -1
    moon test --target native -p fluxionlab/axiom/runtime -f '*even if its own array grows*' 2>&1 | tail -1 ) | paste -sd'|' -
}
mutate() { # name file perl-expr
  ( cd "$W" && git checkout -q -- src && perl -0pi -e "$3" "$2" && git diff --quiet -- "$2" && echo "MUTATION DID NOT APPLY" ) 
  echo "$1: $(run)"
}
echo "# rev $(git rev-parse --short $REV); columns: [3 red tests] | [engine copy] | [2 id tests] | [non-async binding rejected] | [declared target copied at resolution]"
( cd "$W" && git checkout -q -- src ); echo "M0 unmutated: $(run)"
mutate "M1 declared handle not checked against the schema" src/runtime/protocol.mbt 's/if !schema_declares_async_computation_on\(schema, key\) \{/if false \&\& !schema_declares_async_computation_on(schema, key) {/'
mutate "M2 handle_async_return does not check the schema" src/async_computations/engine.mbt 's/if !\@runtime\.schema_declares_async_computation_on\(/if false \&\& !\@runtime.schema_declares_async_computation_on(/'
mutate "M3 PinnedHandle::id forwards to the wrapped handle" src/runtime/protocol.mbt 's/(with fn id\(self\) \{\n  )self\.pinned_id/$1self.inner.id()/'
mutate "M4 declared handle checked but not pinned" src/runtime/protocol.mbt 's/out\.push\(PinnedHandle::\{\n\s*inner: h,\n\s*pinned: reported,\n\s*pinned_id: reported_id,\n\s*\}\)/out.push(h)/'
mutate "M5 engine keeps the application's target array" src/async_computations/engine.mbt 's/let def = \{ \.\.def, target: def\.target\.owned_copy\(\),? \}/let def = def/'
mutate "M6 any binding on the target counts, async or not" src/runtime/protocol.mbt 's/binding\.spec\.async_config\(\) is Some\(_\)/true/'
mutate "M7 declared handle's target pinned without a copy" src/runtime/protocol.mbt 's/let reported = h\.target\(\)\.owned_copy\(\)/let reported = h.target()/'
