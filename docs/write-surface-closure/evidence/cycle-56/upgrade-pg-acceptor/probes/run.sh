export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
# run.sh old|new native|js filter out-file
S=/private/tmp/claude-501/s/189661908435/scratchpad/c56c-acceptor; mkdir -p $S/out
D=$S/ws-$1/app/src/acc
for f in app app2; do cp $S/src/$f.mbt $D/${f}_test.mbt; done
if [ $1 = old ]; then cp $S/src/old.mbt $D/old_test.mbt; else for f in new new2 $EXTRA; do cp $S/src/$f.mbt $D/${f}_test.mbt; done; fi
printf '///|\nlet pre : String = "axiom_test_%s_upgpg_%s_"\n' $(cat $S/hash) ${2:0:1} > $D/pre_test.mbt
cd $S/ws-$1 || exit 1
perl -e 'alarm 580; exec @ARGV' lockf -k /private/tmp/claude-501/s/189661908435/scratchpad/variants-b.lock moon test --target $2 -p outsider/app/acc -f "$3" > $S/out/$4.txt 2>&1
echo "exit $?"; grep -A7 '^Error: \[' $S/out/$4.txt | head -60; grep '!!\|Total\|ConnectionFailed\|failed' $S/out/$4.txt | grep -v '│' | cut -c1-500 | head -40
