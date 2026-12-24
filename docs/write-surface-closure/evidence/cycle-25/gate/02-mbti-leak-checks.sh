#!/usr/bin/env bash
# One-off: D-02 leakage forms and the kinds of @kernel.Cap occurrences in every non-internal .mbti
# (the eight of the design plus the prototype package). Run from the repository root.
M=$(ls src/pkg.generated.mbti src/*/pkg.generated.mbti)
echo "# HEAD $(git rev-parse --short HEAD) (working tree)"; echo "files: $(echo $M | wc -w)"
echo "## lines mentioning @kernel.Cap"; grep -hE '@kernel\.Cap' $M | wc -l
echo "## (1) function returning Cap"; grep -nE -- '-> *(@kernel\.)?Cap([^[:alnum:]_]|$)' $M | wc -l
echo "## (2) field typed with Cap (indented 'name : ...Cap')"; grep -nE '^[[:space:]]+(mut )?[[:alnum:]_]+ *: .*@kernel\.Cap' $M | wc -l
echo "## (3) Cap inside a function type (any '@kernel.Cap' preceded on the line by '(' that opens a function type '(...) ->' other than the method's own parameter list)"
grep -hE '@kernel\.Cap' $M | sed -E 's/^pub (async )?fn [^(]+\(//' | grep -cE '\([^()]*@kernel\.Cap[^()]*\) *(async )?->|async \([^()]*@kernel\.Cap' || true
echo "## (4) Cap in a pub(open) trait body"; awk '/^pub\(open\) trait/{f=1} f&&/^}/{f=0} f&&/@kernel\.Cap/{print FILENAME":"FNR": "$0}' $M | wc -l
echo "## (5) using / re-export of the kernel package or Cap"; grep -nE 'using|kernel\.Cap *$|^type .*kernel' $M | grep -c kernel || true
echo "## position of @kernel.Cap in each line (receiver, then Cap as the first parameter)"
grep -hE '@kernel\.Cap' $M | sed -E 's/^(pub (async )?fn [[:alnum:]_]+::[[:alnum:]_]+)\((Self, @kernel\.Cap, ).*/\3/' | sort | uniq -c
echo "## packages importing internal/kernel (from .mbti import blocks)"; grep -l '"fluxionlab/axiom/internal/kernel"' $M
