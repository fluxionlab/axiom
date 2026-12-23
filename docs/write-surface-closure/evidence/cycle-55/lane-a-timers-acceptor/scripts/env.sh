export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
export AXIOM_PG_HOST=127.0.0.1 AXIOM_PG_PORT=55439 AXIOM_PG_USER=axiom AXIOM_PG_PASSWORD=axiom AXIOM_PG_DB=axiom_default AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
R=/private/tmp/claude-501/s/189661908435/scratchpad/c55l-acceptor
# t <log> <clone> <target> <files...>
t() { local log=$R/log/$1 c=$2 g=$3; shift 3; echo "\$ [$c $(git -C $R/$c rev-parse --short HEAD)] moon test --target $g $*" >> $log; (cd $R/$c && NODE_PATH=$R/$c/node_modules moon test --target $g "$@") >> $log 2>&1; echo "exit $?" >> $log; }
