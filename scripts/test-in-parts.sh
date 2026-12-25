#!/usr/bin/env bash
# Runs the native and the js suites at once, each in three parts. `ci.sh` sources this file.
#
# A part that ran more or fewer tests than `moon test --outline` lists for its packages fails.

PART_NAMES=()
PART_PIDS=()
PART_TESTS=()
PART_STATES=() # running, ok, or what went wrong
PARTS_DIR=

# Each part is a process group of its own, whose number is the process id that was noted at its start.
stop_parts() {
  local i pid left waited=0
  while :; do
    left=0
    for ((i = 0; i < ${#PART_PIDS[@]}; i++)); do
      pid=${PART_PIDS[$i]}
      [[ "${PART_STATES[$i]}" == running ]] && kill -0 -- "-$pid" 2>/dev/null || continue
      left=1
      if [[ $waited -eq 0 ]]; then kill -TERM -- "-$pid" 2>/dev/null || true; fi
      if [[ $waited -eq 50 ]]; then kill -KILL -- "-$pid" 2>/dev/null || true; fi
    done
    [[ $left -eq 1 && $waited -lt 60 ]] || return 0
    sleep 0.1
    waited=$((waited + 1))
  done
}

start_part() { # name, number of tests, command...
  local name=$1 tests=$2 i=${#PART_NAMES[@]}
  shift 2
  # Under `set -m` a job gets a process group of its own.
  set -m
  "$@" >"$PARTS_DIR/$i.log" 2>&1 </dev/null &
  PART_PIDS[$i]=$!
  set +m
  PART_NAMES[$i]=$name
  PART_TESTS[$i]=$tests
  PART_STATES[$i]=running
}

# Prints what a part printed once it has ended, and notes how it ended.
end_part() {
  local i=$1 status=0 ran
  wait "${PART_PIDS[$i]}" || status=$?
  ran=$(awk '/^Total tests: / { n += $3 } END { print n + 0 }' "$PARTS_DIR/$i.log")
  if [[ $status -ne 0 ]]; then
    PART_STATES[$i]="FAILED, exit $status"
  elif [[ "${PART_TESTS[$i]}" != - && "$ran" -ne "${PART_TESTS[$i]}" ]]; then
    PART_STATES[$i]="FAILED, ran $ran tests of ${PART_TESTS[$i]}"
  else
    PART_STATES[$i]=ok
  fi
  echo "--> ${PART_NAMES[$i]}: ${PART_STATES[$i]}, after $((SECONDS - PARTS_STARTED)) s"
  cat "$PARTS_DIR/$i.log"
}

# Waits for all parts, so that one run shows all that is wrong. Fails if one of them did.
await_parts() {
  local i running=1 failed=0
  while [[ $running -eq 1 ]]; do
    running=0
    for ((i = 0; i < ${#PART_PIDS[@]}; i++)); do
      [[ "${PART_STATES[$i]}" == running ]] || continue
      if kill -0 "${PART_PIDS[$i]}" 2>/dev/null; then running=1; else end_part "$i"; fi
    done
    sleep 0.5
  done
  for ((i = 0; i < ${#PART_PIDS[@]}; i++)); do
    [[ "${PART_STATES[$i]}" == ok ]] && continue
    echo "error: ${PART_NAMES[$i]}: ${PART_STATES[$i]}" >&2
    failed=1
  done
  PART_NAMES=()
  PART_PIDS=()
  PART_TESTS=()
  PART_STATES=()
  return "$failed"
}

# Two targets in one directory would wait for each other's build.
target_dir() { if [[ "$1" == js ]]; then echo _build/js-suites; else echo _build; fi; }

start_packages() { # name, target, packages...
  local name=$1 target=$2 tests
  shift 2
  tests=$(moon test --target "$target" --target-dir "$(target_dir "$target")" --outline "$@" | wc -l)
  start_part "$name" "$((tests))" moon test --target "$target" --target-dir "$(target_dir "$target")" "$@"
}

run_suites_in_parts() {
  local target
  PARTS_STARTED=$SECONDS
  PARTS_DIR=$(mktemp -d "${TMPDIR:-/tmp}/axiom-ci-parts.XXXXXX")
  trap 'stop_parts; rm -rf "$PARTS_DIR"' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM HUP
  export NODE_PATH="$ROOT_DIR/node_modules"

  for target in native js; do
    start_part "$target, build" - moon test --target "$target" --target-dir "$(target_dir "$target")" \
      --build-only ./src ./src/migration "${OTHER_PKGS[@]}"
  done
  await_parts

  for target in native js; do
    start_packages "$target src/migration" "$target" ./src/migration
    start_packages "$target src" "$target" ./src
    start_packages "$target, the other packages" "$target" "${OTHER_PKGS[@]}"
  done
  await_parts
}
