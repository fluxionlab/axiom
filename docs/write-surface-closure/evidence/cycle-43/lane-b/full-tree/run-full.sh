#!/usr/bin/env bash
# usage: run-full.sh <tree-dir> <log-prefix>
# Runs the native and the js full test suites of <tree-dir>; writes <log-prefix>-native.log and <log-prefix>-js.log,
# each ending with `<target> exit=<code>`. The js run needs the project's node_modules (scripts/ensure-deps.sh) in
# <tree-dir> or on NODE_PATH.
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
cd "$1"
date
moon test --target native > "$2-native.log" 2>&1; echo "native exit=$?" >> "$2-native.log"
date
moon test --target js > "$2-js.log" 2>&1; echo "js exit=$?" >> "$2-js.log"
date
