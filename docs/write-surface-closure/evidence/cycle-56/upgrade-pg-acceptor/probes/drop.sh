# drops the databases these probes made; $1 is n or j; "seeds" as $2 drops the seeds too
P=axiom_test_$(cat /private/tmp/claude-501/s/189661908435/scratchpad/c56c-acceptor/hash)_upgpg_$1_
U=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default
psql $U -Atc "select datname from pg_database" | while read d; do
  case "$d" in ${P}old|${P}small) [ "$2" = seeds ] || continue;; ${P}*) ;; *) continue;; esac
  psql $U -qc "DROP DATABASE \"$d\""
done
psql $U -Atc "select datname from pg_database" | grep -c "^$P"
