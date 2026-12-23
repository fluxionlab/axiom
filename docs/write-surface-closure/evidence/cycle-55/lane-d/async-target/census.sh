#!/usr/bin/env bash
# usage: bash census.sh <checkout>    Lists, outside tests, every ComputationHandle and what its target() gives,
# every place that makes a ComputationOwner, and every place that reads a handle's target.
cd "$1" || exit 1
src() { grep -rnE "$1" src --include='*.mbt' | grep -vE '_test\.mbt|_wbtest\.mbt'; }
echo '## impl ComputationHandle, target()'
src 'impl (@runtime\.)?ComputationHandle for [A-Za-z]+ with fn target\(' | while IFS=: read -r f l _; do
  name=$(sed -n "${l}p" "$f" | sed -E 's/.*for ([A-Za-z]+) with.*/\1/')
  body=$(sed -n "$((l)),$((l+6))p" "$f" | sed -n '/{$/,/^}/p' | sed -e 1d -e '/^}/d' | tr -s ' ' | tr '\n' ' ')
  echo "$f:$l $name:$body"
done
echo '## the struct ComputationOwner is written out (its constructor form, or both fields in src/runtime)'
src 'ComputationOwner::\{'; grep -nE '^ *(\{ id: .*, target: |target: ComputationTarget::of_binding_target)' src/runtime/write_authorization.mbt | sed 's|^|src/runtime/write_authorization.mbt:|'
echo '## ComputationOwner::of_*, declared_async_computation'
src 'ComputationOwner::of_[a-z]+\(|declared_async_computation\(|\.owned_copy\(\)'
echo '## target() of a handle is read'
src '\.target\(\)'
echo '## where the target of an engine entry (or of the handle made from it) is used'
grep -nE 'def\.target' src/async_computations/engine.mbt src/async_computations/handle.mbt
echo '## the public declarations of async_computations that name a target, a definition, an owner or a handle'
grep -nE 'ComputationTarget|AsyncComputationDef|ComputationOwner|ComputationHandle' src/async_computations/pkg.generated.mbti
