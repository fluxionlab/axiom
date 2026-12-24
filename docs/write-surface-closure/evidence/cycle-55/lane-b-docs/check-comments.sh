#!/bin/bash
# The step that changed comments of src/ only. $1 = a clone whose HEAD holds the comments,
# $2 = the commit before. First the comparison, then the same with one word of code changed
# (it has to say so), then formatting, both targets' type check, and the interface files of
# both targets against the committed ones.
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
here=$(cd "$(dirname "$0")" && pwd)
cd "$1" || exit 2
echo "== comments only"; python3 "$here/only-comments.py" "$2"; echo "exit $?"
echo "== one word of code changed"
sed -i '' 's/^  self\.handles\.copy()$/  self.handles.clear()/' src/runtime/protocol.mbt
python3 "$here/only-comments.py" "$2" | head -6; echo "exit ${PIPESTATUS[0]}"
git checkout -q -- src/runtime/protocol.mbt
echo "== restored"; python3 "$here/only-comments.py" "$2" | head -1; echo "exit ${PIPESTATUS[0]}"
echo "== moon fmt --check"; moon fmt --check 2>&1 | tail -5; echo "exit ${PIPESTATUS[0]}"
for t in native js; do
  echo "== $t moon check --deny-warn"; moon check --deny-warn --target $t 2>&1 | tail -3; echo "exit ${PIPESTATUS[0]}"
  echo "== $t moon info"; moon info --target $t 2>&1 | tail -2; echo "exit ${PIPESTATUS[0]}"
  echo "interface files: $(git ls-files '*pkg.generated.mbti' | wc -l | tr -d ' '), changed: $(git status --short -- '*pkg.generated.mbti' | wc -l | tr -d ' ')"
done
echo "== left changed in the clone: $(git status --short | wc -l | tr -d ' ')"
