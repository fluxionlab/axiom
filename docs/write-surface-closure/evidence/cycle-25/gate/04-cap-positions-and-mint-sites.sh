#!/usr/bin/env bash
# One-off: contract 1 B (7), third clause, and the mint-site list for M-04's B (7).
# Non-test, non-internal source = src/**/*.mbt not ending in _test.mbt / _wbtest.mbt, outside src/internal/.
# Run from the repository root on the working tree.
echo "# HEAD $(git rev-parse --short HEAD) (working tree)"
F=$(git ls-files -co --exclude-standard 'src/*.mbt' | grep -vE '_(wb)?test\.mbt$' | grep -v '^src/internal/')
echo "## every line mentioning kernel.Cap, by form"
grep -nE 'kernel\.Cap' $F > /tmp/wsc-cap.$$
echo "total: $(wc -l < /tmp/wsc-cap.$$)"
echo "parameter declarations '_cap : @kernel.Cap,' : $(grep -cE ':[[:space:]]*_cap : @kernel\.Cap,$' /tmp/wsc-cap.$$)"
echo "call arguments '@kernel.Cap::mint()' : $(grep -cE '@kernel\.Cap::mint\(\)' /tmp/wsc-cap.$$)"
echo "## lines that are neither (must be empty)"
grep -vE ':[[:space:]]*_cap : @kernel\.Cap,$' /tmp/wsc-cap.$$ | grep -vE '@kernel\.Cap::mint\(\)' || true
echo "## mint lines whose mint is not directly a call argument (must be empty): the mint must follow '(' or ',' or start the line, and be followed by ',' or ')'"
grep -E '@kernel\.Cap::mint\(\)' /tmp/wsc-cap.$$ | grep -vE '(\(|, |:[[:space:]]+)@kernel\.Cap::mint\(\)(,|\))' || true
echo "## more than one mint on one line"; grep -E '@kernel\.Cap::mint\(\).*@kernel\.Cap::mint\(\)' /tmp/wsc-cap.$$ || true
echo "## mint sites (file:line), non-test non-internal, by package"
grep -E '@kernel\.Cap::mint\(\)' /tmp/wsc-cap.$$ | cut -d: -f1 | sed -E 's#^src/([^/]+)/.*#\1#; s#^src/[^/]+\.mbt$#root#' | sort | uniq -c
grep -E '@kernel\.Cap::mint\(\)' /tmp/wsc-cap.$$ | cut -d: -f1,2
rm -f /tmp/wsc-cap.$$
