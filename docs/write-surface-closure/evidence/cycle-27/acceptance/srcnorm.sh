#!/usr/bin/env bash
# Non-test, non-internal source files changed by the step (808fc15..7b20b6c): apply the same normalisation
# (accessor call -> field read, drop cap args, drop cap param lines, moon fmt) to both sides and compare.
export PATH="$HOME/.moon/bin:$PATH"; S=/private/tmp/claude-501/s/189661908435/scratchpad/c27acc
cd $S/clone
L=$(git diff --name-only 808fc15 7b20b6c -- 'src/**.mbt' 'src/*.mbt' | grep -vE '_(wb)?test\.mbt$' | grep -v '^src/internal/')
echo "files: $(wc -l <<<"$L")"
for side in 808fc15 7b20b6c; do
  rm -rf $S/norm-$side; mkdir -p $S/norm-$side; git archive $side | tar -x -C $S/norm-$side
  for f in $L; do perl -0pi -e 's/\.storage\(\s*\@kernel\.Cap::mint\(\)\s*,?\s*\)/.storage/g; s/\@kernel\.Cap::mint\(\),\s*//g; s/\@kernel\.Cap::mint\(\)//g; s/^\s*_cap : \@kernel\.Cap,\n//mg' "$S/norm-$side/$f"; done
  (cd $S/norm-$side && moon fmt >/dev/null 2>&1)
done
s=0; for f in $L; do if cmp -s "$S/norm-808fc15/$f" "$S/norm-7b20b6c/$f"; then s=$((s+1)); else echo "DIFF $f"; diff "$S/norm-808fc15/$f" "$S/norm-7b20b6c/$f" | head -30; fi; done; echo "same=$s"
