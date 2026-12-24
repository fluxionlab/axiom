# shopall.sh native|js : the second application, seeded with main, then every probe on it
cd /private/tmp/claude-501/s/189661908435/scratchpad/c56c-acceptor; T=${1:0:1}
bash shop.sh old $1 'seed*' shop-seed-$T
for x in "g plain" "g colon" "g noengine" "h plain" "h colon" "h noengine" "h not"; do bash shop.sh new $1 "$x" "$(echo $x|tr ' ' '-')-$T"; done
