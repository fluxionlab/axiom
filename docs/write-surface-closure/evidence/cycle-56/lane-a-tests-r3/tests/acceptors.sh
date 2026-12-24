#!/usr/bin/env bash
# The variants the acceptance names, as the acceptor wrote them and with the acceptor's runner: G6 on SQLite and on
# PostgreSQL, H2 and W1 on SQLite, each block alone, native and js, stopped after 150 s.
# usage: acceptors.sh <repository> <commit> <empty directory>     (under the lock of the variants)
set -euo pipefail
export PATH="$HOME/.moon/bin:$HOME/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
repo=$1 commit=$2 dir=$3; from=$repo/docs/write-surface-closure/evidence/cycle-56/lane-a-tests-r2-acceptor/tests
mkdir -p "$dir/s"; cp "$from/own.py.txt" "$dir/s/own.py"; cp "$from/run.py.txt" "$dir/s/run.py"
git clone -q --shared "$repo" "$dir/t"; cd "$dir/t"; ln -s "$repo/node_modules" node_modules
for db in sqlite pg; do
  git checkout -q -f "$commit"; python3 -I "$dir/s/own.py" $db
  git -c user.name=x -c user.email=x@localhost commit -qam $db
  echo "## $db"
  if [ $db = sqlite ]; then python3 "$dir/s/run.py" "$dir/out" "$dir/t" 150 none G6-every-read-begins-late H2-waits-for-the-read-left W1-waits-for-a-read-instead-of-refusing
  else WITH_PG=1 python3 "$dir/s/run.py" "$dir/out" "$dir/t" 150 none G6-every-read-begins-late; fi
  cat "$dir/out"; rm "$dir/out"
done
cd /; rm -rf "$dir/t"
