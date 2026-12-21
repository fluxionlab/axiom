#!/usr/bin/env bash
# D-02 leak forms and gating lines over the nine non-internal .mbti at <rev>. usage: mbti_checks.sh <repo> <rev>
set -u
cd "$1"; H="$2"
files() { git ls-tree -r --name-only "$1" -- src | grep 'pkg.generated.mbti$' | grep -v '/internal/'; }
echo "non-internal mbti at $H:"; files "$H"; echo "count=$(files "$H" | wc -l | tr -d ' ')"
all=$(for f in $(files "$H"); do git show "$H:$f" | sed "s|^|$f: |"; done)
cap=$(grep '@kernel\.Cap' <<<"$all")
echo "lines with @kernel.Cap: $(grep -c . <<<"$cap")"
echo "== F1 function returning @kernel.Cap (Cap after '->')"; grep -E -- '->[^(]*@kernel\.Cap' <<<"$cap" | grep -c . 
echo "== F2 struct/enum field lines whose type mentions @kernel.Cap (indented, not 'fn')"; grep -E '^[^:]+: +[^ ]' <<<"$cap" | grep -vE ': pub (async )?fn' | grep -c .
echo "== F3 @kernel.Cap inside a nested parenthesis of a signature (callback parameter)"
grep -c . < <(perl -ne 'next unless /\@kernel\.Cap/; ($p)=/^[^(]*\((.*)$/; $d=0; $hit=0; for $t ($p =~ /(\(|\)|\@kernel\.Cap)/g){ if($t eq "("){$d++} elsif($t eq ")"){$d--} elsif($d>0){$hit=1} } print if $hit;' <<<"$cap")
echo "== F4 pub(open) trait method lines mentioning kernel (per file, block ends at '}')"
n4=0; for f in $(files "$H"); do c=$(git show "$H:$f" | awk '/^pub\(open\) trait/{t=1} t&&/kernel/{n++} t&&/^}/{t=0} END{print n+0}'); n4=$((n4+c)); done; echo "$n4"
echo "open traits per file:"; for f in $(files "$H"); do echo "  $f $(git show "$H:$f" | grep -c '^pub(open) trait')"; done
echo "== F5 pub using / alias mentioning kernel or Cap"; grep -E 'using|typealias' <<<"$all" | grep -cE 'kernel|[^a-zA-Z]Cap[^a-zA-Z]'
echo "== all @kernel.Cap lines (shape: direct parameter of a plain function)"; sed 's/^/  /' <<<"$cap" | grep -v 'ERStorage::'
echo "  … plus $(grep -c 'ERStorage::' <<<"$cap") ERStorage:: lines, all of shape (Self, @kernel.Cap, …): $(grep 'ERStorage::' <<<"$cap" | grep -cE 'fn ERStorage::[a-z_0-9]+\(Self, @kernel\.Cap, ')"
echo "== import lines of internal/kernel"; grep 'internal/kernel' <<<"$all"
echo "== gating of this step's symbols"
git show "$H:src/runtime/pkg.generated.mbti" | grep -nE '^pub struct Controller' -A5
git show "$H:src/runtime/pkg.generated.mbti" | grep -nE 'fn Controller::(storage|driver|read_replica_driver)\('
git show "$H:src/driver/pkg.generated.mbti" | grep -n 'with_transaction'
echo "root facade with_transaction lines: $(git show "$H:src/pkg.generated.mbti" | grep -c with_transaction)"
echo "baseline e225a67:"; git show "e225a67:src/runtime/pkg.generated.mbti" | grep -nE 'storage : @storage|fn Controller::(driver|read_replica_driver)\('; git show "e225a67:src/driver/pkg.generated.mbti" | grep -n with_transaction; git show "e225a67:src/pkg.generated.mbti" | grep -n with_transaction
