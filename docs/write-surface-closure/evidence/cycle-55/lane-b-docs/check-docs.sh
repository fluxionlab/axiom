#!/bin/bash
# README doc tests of the root package (none needs PostgreSQL) and the snippets and
# queries of the upgrade notes, native and js; then the interface files of both
# targets against the committed ones. $1 = a clone in which
# src/README.mbt.md is a copy of README.mbt.md, not a link (moon test does not
# take a link out of the package), and upgrade_notes_check_test.mbt.txt is
# src/upgrade_notes_check_test.mbt.
export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
cd "$1" || exit 2
for t in native js; do
  echo "== $t README"; moon test --target $t src/README.mbt.md 2>&1 | tail -15
  echo "== $t notes"; moon test --target $t src/upgrade_notes_check_test.mbt 2>&1 | tail -40
done
for t in native js; do
  moon info --target $t 2>&1 | tail -2; echo "== $t interface files changed:"; git status --short -- src/pkg.generated.mbti 'src/**/pkg.generated.mbti' | wc -l
done
