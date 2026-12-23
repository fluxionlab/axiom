S=/private/tmp/claude-501/s/189661908435/scratchpad/c55aj-acceptor
calm() { while [ "$(zprint pfstatepl | awk 'END{print $7}')" -gt 6000 ]; do sleep 5; done; }
p() { calm; echo "== $1 (HEAD $(git -C $S/$1 rev-parse --short=8 HEAD)) $2 $3 against $4 '$5'"; (cd $S/$1; bash scripts/escape-proof.sh --target $2 $3 $4 "$5" 2>&1 </dev/null | grep -aE '^Total|ESCAPE-PROOF|\) failed' | cut -c1-260); }
for t in native js; do
 for r in a42cb0d7 HEAD; do p p1 $t src $r 'a write*'; p p1 $t src $r '*nothing is left of a failed write*'; p p2 $t src/runtime $r "a computation's write*"; done
 for r in f63be064 HEAD; do p p3 $t src $r 'a write that *'; done
done
