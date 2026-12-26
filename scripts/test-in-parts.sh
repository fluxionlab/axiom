#!/usr/bin/env bash
# Runs the native and the js suites, at once or one after the other, and tells how each part of them
# ended. `ci.sh` sources this file.
#
# A test program runs its tests on one core. So, when all runs at once, the files of the two longest
# packages are dealt out to several processes.
#
# What there is to run is taken from `moon test --outline`, and compared with the tests that stand in
# the source. So a new file is in some part without being named anywhere, and a part that did not run
# its share fails, also when its process ended well.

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
  ran=$(awk '/^Total tests: / { n += $5 } END { print n + 0 }' "$PARTS_DIR/$i.log")
  if [[ $status -ne 0 ]]; then
    PART_STATES[$i]="FAILED, exit $status"
  elif [[ "${PART_TESTS[$i]}" != - && "$ran" -ne "${PART_TESTS[$i]}" ]]; then
    PART_STATES[$i]="FAILED, $ran tests passed of ${PART_TESTS[$i]}"
  else
    PART_STATES[$i]=ok
  fi
  echo "--> ${PART_NAMES[$i]}: ${PART_STATES[$i]}, after $((SECONDS - PARTS_STARTED)) s"
  cat "$PARTS_DIR/$i.log"
}

# Waits for all parts, so that one run shows all that is wrong. Fails if one of them did.
await_parts() {
  local i running=1 failed=0 said=$SECONDS names
  while [[ $running -eq 1 ]]; do
    running=0
    names=
    for ((i = 0; i < ${#PART_PIDS[@]}; i++)); do
      [[ "${PART_STATES[$i]}" == running ]] || continue
      if kill -0 "${PART_PIDS[$i]}" 2>/dev/null; then
        running=1
        names+="; ${PART_NAMES[$i]}"
      else
        end_part "$i"
      fi
    done
    if [[ $running -eq 1 && $((SECONDS - said)) -ge 60 ]]; then
      echo "... after $((SECONDS - PARTS_STARTED)) s, still running: ${names#; }"
      said=$SECONDS
    fi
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

# Writes the tests that moon lists for a target to `<target>.tests`, as `file:line name`. A list that is
# empty, that does not count from one, or that is written otherwise than here expected, is an error.
list_tests() { # target
  moon test --target "$1" --target-dir "$(target_dir "$1")" --outline "${ALL_PKGS[@]}" >"$PARTS_DIR/$1.outline"
  awk -v target="$1" '
    $1 == (NR ".") && $3 ~ /:[0-9]+$/ && $4 ~ /^index=[0-9]+$/ && (NF == 4 || $5 ~ /^name="/) {
      dir = $2
      sub(/^[^\/]+\/[^\/]+/, "src", dir)
      name = $0
      if (NF == 4 || !sub(/^[^"]*"/, "", name)) name = ""
      print dir "/" $3 " " name
      next
    }
    { print "error: not understood in the tests that moon lists for " target ": " $0 > "/dev/stderr"; bad = 1; exit }
    END {
      if (!bad && NR == 0) { print "error: moon lists no tests for " target > "/dev/stderr"; bad = 1 }
      exit bad
    }' "$PARTS_DIR/$1.outline" >"$PARTS_DIR/$1.tests"
}

# Prints `file:line` of each test in the source, and behind it `skip` or `some` if a `#skip` or a `#cfg`
# is put before it. The line is that of the first attribute, as moon counts. In documentation only what
# stands within "```mbt check" is a test.
tests_in_source() {
  find src -name '*.mbt' -o -name '*.mbt.md' | LC_ALL=C sort | while IFS= read -r file; do
    awk -v file="$file" '
      BEGIN { markdown = file ~ /\.md$/ }
      { line = $0; documentation = markdown }
      !markdown && /^\/\/\/( |$)/ { documentation = 1; sub(/^\/\/\/ ?/, "", line) }
      !documentation { checked = 0 }
      documentation && line ~ /^```/ { checked = !checked && line ~ /^```(mbt|moonbit) check/; next }
      documentation && !checked { attribute = 0; next }
      line ~ /^#[a-z]/ { if (!attribute) { attribute = FNR; some = "" } if (line ~ /^#skip/) some = " skip"; else if (line ~ /^#cfg/ && !some) some = " some"; next }
      line ~ /^(async )?test([ {"]|$)/ { print file ":" (attribute ? attribute : FNR) (attribute ? some : "") }
      { attribute = 0 }' "$file"
  done
}

# Whether a file is not for every target by what the `moon.pkg` next to it says.
is_file_of_some_targets() { # file, target
  local pkg
  pkg=$(dirname "$1")/moon.pkg
  grep -Fq "\"$(basename "$1")\": [" "$pkg" || { grep -q '^supported_targets' "$pkg" && ! grep '^supported_targets' "$pkg" | grep -q "$2"; }
}

# Every test in the source has to be in what moon lists for both targets, but for those that are declared
# for some targets only: they have to be in one of the two. Whatever moon lists has to be in the source,
# once for each time that it is listed. `#skip` is not allowed.
compare_with_source() {
  local target test some others wrong=0
  tests_in_source >"$PARTS_DIR/source"
  while read -r test some; do
    [[ "$some" == skip ]] || continue
    echo "error: #skip keeps the test at $test from running" >&2
    wrong=1
  done <"$PARTS_DIR/source"

  for target in native js; do
    cut -d' ' -f1 "$PARTS_DIR/$target.tests" >"$PARTS_DIR/$target.lines"
    awk 'FILENAME == ARGV[1] { found[$1]++; next } --found[$1] < 0' \
      "$PARTS_DIR/source" "$PARTS_DIR/$target.lines" >"$PARTS_DIR/$target.unknown"
    while read -r test; do
      echo "error: moon lists a test at $test for $target, where the source has none, or fewer" >&2
      wrong=1
    done <"$PARTS_DIR/$target.unknown"
  done

  for target in native js; do
    while read -r test some; do
      [[ "$some" != skip ]] || continue
      if [[ "$some" == some ]] || is_file_of_some_targets "${test%:*}" "$target"; then
        if grep -Fqx "$test" "$PARTS_DIR/native.lines" "$PARTS_DIR/js.lines"; then continue; fi
      fi
      echo "error: the source has a test at $test, where moon lists none for $target" >&2
      others=$(awk -v file="${test%:*}" '{ at = $1; sub(/:[0-9]+$/, "", at); if (at == file) { sub(/.*:/, ""); print } }' \
        "$PARTS_DIR/$target.unknown" | paste -sd' ' -)
      if [[ -n "$others" ]]; then
        echo "  In this file moon lists some at line $others instead. Is a comment between an attribute and its test?" >&2
      fi
      wrong=1
    done < <(awk 'FILENAME == ARGV[1] { listed[$1]; next } !($1 in listed)' "$PARTS_DIR/$target.lines" "$PARTS_DIR/source")
  done
  return "$wrong"
}

# Prints `file tests` for the files of one package.
files_of() { # target, package directory
  sed 's/ .*//; s/:[0-9]*$//' "$PARTS_DIR/$1.tests" | LC_ALL=C sort | uniq -c |
    awk -v dir="$2" '{ file = $2; of = $2; sub(/\/[^\/]*$/, "", of); if (of == dir) print file, $1 }'
}

start_packages() { # name, target, package directories...
  local name=$1 target=$2 pkg tests=0 dirs=()
  shift 2
  for pkg in "$@"; do
    dirs+=("./$pkg")
    tests=$((tests + $(files_of "$target" "$pkg" | awk '{ n += $2 } END { print n + 0 }')))
  done
  start_part "$name" "$tests" moon test --target "$target" --target-dir "$(target_dir "$target")" "${dirs[@]}"
}

# Prints `part file tests` for each file of a package. The slowest file goes first, always to the part
# with the least to do.
deal_out() { # target, package directory, number of parts
  files_of "$1" "$2" |
    awk 'FILENAME == ARGV[1] { if ($1 !~ /^#/) seconds[$2] = $1; next }
      { printf "%.1f %s %d\n", ($1 in seconds) ? seconds[$1] : 0.2 * $2, $1, $2 }' scripts/slow-test-files.txt - |
    LC_ALL=C sort -k1,1nr -k2,2 |
    awk -v parts="$3" '{
      least = 1
      for (i = 2; i <= parts; i++) if (load[i] < load[least]) least = i
      load[least] += $1
      print least, $2, $3
    }'
}

# `src/README.mbt.md` is a link out of its package, which moon does not take as a file of it. So its
# examples are chosen by their names, which have to begin with `readme: `, and those of no other test.
check_names_of_readme() { # target
  local wrong
  wrong=$(awk '$1 ~ /^src\/[^\/]*$/ && ($1 ~ /^src\/README\.mbt\.md:/) != ($0 ~ /^[^ ]+ readme: /)' "$PARTS_DIR/$1.tests")
  [[ -n "$wrong" ]] || return 0
  echo "error: in ./src the examples of the README, and no other tests, have to be named 'readme: ...':" >&2
  echo "$wrong" >&2
  return 1
}

start_package_in_parts() { # target, package directory, number of parts
  local target=$1 pkg=$2 parts=$3 dealt n files tests part file count
  dealt=$(deal_out "$target" "$pkg" "$parts")
  for ((n = 1; n <= parts; n++)); do
    files=()
    tests=0
    while read -r part file count; do
      [[ "$part" -eq "$n" ]] || continue
      if [[ "$file" == src/README.mbt.md ]]; then
        start_part "$target $pkg, examples of the README" "$count" \
          moon test --target "$target" --target-dir "$(target_dir "$target")" "./$pkg" -f 'readme: *'
        continue
      fi
      files+=("$file")
      tests=$((tests + count))
    done <<<"$dealt"
    [[ ${#files[@]} -gt 0 ]] || continue
    start_part "$target $pkg, part $n of $parts" "$tests" \
      moon test --target "$target" --target-dir "$(target_dir "$target")" "${files[@]}"
  done
}

# Builds everything, and finds out what there is to run.
prepare_suites() {
  local target
  PARTS_STARTED=$SECONDS
  PARTS_DIR=$(mktemp -d "${TMPDIR:-/tmp}/axiom-ci-parts.XXXXXX")
  trap 'stop_parts; rm -rf "$PARTS_DIR"' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM HUP
  export NODE_PATH="$ROOT_DIR/node_modules"

  for target in native js; do
    start_part "$target, build" - \
      moon test --target "$target" --target-dir "$(target_dir "$target")" --build-only "${ALL_PKGS[@]}"
  done
  await_parts
  list_tests native
  list_tests js
  compare_with_source
  check_names_of_readme native
  check_names_of_readme js
}

run_suites_at_once() {
  local target
  for target in native js; do
    start_package_in_parts "$target" src/migration 4
    start_package_in_parts "$target" src 3
    start_packages "$target, the other packages" "$target" "${OTHER_PKGS[@]}"
  done
  await_parts
}

run_suites_in_turn() { # target
  wait_for_pf_states
  start_packages "$1 src" "$1" src
  await_parts
  wait_for_pf_states
  start_packages "$1 src/migration" "$1" src/migration
  await_parts
  wait_for_pf_states
  start_packages "$1, the other packages" "$1" "${OTHER_PKGS[@]}"
  await_parts
}
