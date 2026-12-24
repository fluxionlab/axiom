#!/usr/bin/env bash
# usage: run-acc50.sh <rev> <target> <probe file>   (repository root); exports <rev>, adds the probe to src/, runs it
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
S=/private/tmp/claude-501/s/189661908435/scratchpad/c50a-acceptor
T=$S/probe-$1; [ -d $T ] || { git clone -q --no-hardlinks $S/step $T; git -C $T checkout -q $1; (cd $T; bash scripts/ensure-deps.sh >/dev/null 2>&1); }
n=$(basename $3 .txt); cp $3 $T/src/$n; cd $T
moon test --target $2 src/$n 2>&1 | grep -vE '^Warning|^ *[0-9]* *│|─|╭|╰|^ +│|^ *$'
rm src/$n
