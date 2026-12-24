export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
# run.sh old|new target filter out-dir
S=/private/tmp/claude-501/s/189661908435/scratchpad/c55ce-acceptor
mkdir -p $S/$4; [ $1 = new ] && cp $S/seed/*.db $S/$4/
D=$S/ws-$1/app/src/acc; for f in $S/src/*.mbt; do b=$(basename $f .mbt); case $b in old) [ $1 = old ] && cp $f $D/${b}_test.mbt;; app2) cp $f $D/${b}_test.mbt;; app) cp $f $D/${b}_test.mbt;; *) [ $1 = new ] && cp $f $D/${b}_test.mbt;; esac; done
printf '///|\nlet base : String = "%s/%s/"\n' $S $4 > $D/base_test.mbt
cd $S/ws-$1 || exit 1
perl -e 'alarm 580; exec @ARGV' lockf -k /private/tmp/claude-501/s/189661908435/scratchpad/variants-b.lock moon test --target $2 -p outsider/app/acc -f "$3" > $S/$4/out.txt 2>&1
echo "exit $?"; grep -n -A6 '^Error\|Error: \[' $S/$4/out.txt | head -${5:-60}; grep '!!\|Total' $S/$4/out.txt | cut -c1-600 | head -40
