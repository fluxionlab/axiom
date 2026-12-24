# usage: per-pg-connection.sh <connections>: the states that short connections to the test PostgreSQL leave, and for how long
s() { zprint pfstatepl | awk '$1 == "pfstatepl" { print $(NF-2) }'; }
export PGPASSWORD=axiom
echo "before $(s)"; t=$(date +%s)
for _ in $(seq "$1"); do psql -h 127.0.0.1 -p 55439 -U axiom -d axiom_default -Atqc 'select 1' > /dev/null || echo failed; done
echo "$1 connections in $(($(date +%s) - t)) s"; t=$(date +%s)
while [ $(($(date +%s) - t)) -lt 130 ]; do echo "$(($(date +%s) - t)) s  $(s)"; sleep 5; done
