#!/usr/bin/env bash
set -euo pipefail

export PATH="/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"

CONTAINER_NAME="${AXIOM_PG_CONTAINER:-axiom-pg-test}"
PG_HOST="${AXIOM_PG_HOST:-127.0.0.1}"
PG_PORT="${AXIOM_PG_PORT:-55439}"
PG_USER="${AXIOM_PG_USER:-axiom}"
PG_PASSWORD="${AXIOM_PG_PASSWORD:-axiom}"
PG_DB="${AXIOM_PG_DB:-axiom_default}"

if [[ "${AXIOM_PG_EXTERNAL:-0}" == "1" && -n "${AXIOM_PG_URL:-}" ]]; then
  pg_isready -d "$AXIOM_PG_URL" >/dev/null
  exit 0
fi

is_ready() {
  PGPASSWORD="$PG_PASSWORD" psql -h "$PG_HOST" -p "$PG_PORT" -U "$PG_USER" -d "$PG_DB" -tAc "SELECT 1" 2>/dev/null | grep -q "^1$"
}

has_local_pgvector_image() {
  command -v docker >/dev/null 2>&1 && docker image inspect "pgvector/pgvector:pg18" >/dev/null 2>&1
}

container_has_vector_control() {
  docker exec "$CONTAINER_NAME" sh -c 'ls /usr/share/postgresql/*/extension/vector.control >/dev/null 2>&1' 2>/dev/null
}

needs_pgvector_upgrade() {
  if ! has_local_pgvector_image; then
    return 1
  fi
  if ! docker ps --format '{{.Names}}' | grep -qx "$CONTAINER_NAME"; then
    return 1
  fi
  if container_has_vector_control; then
    return 1
  fi
  return 0
}

# On a busy machine a test may compute for more than a minute without yielding, while a connection of
# its is logging in: at the default of 60 seconds the server closes that connection.
AUTH_TIMEOUT_SECONDS=600

# `ci.sh` runs some thirty test programs at once, each with up to ten tests that hold several
# connections. A container that was made with fewer keeps what it has: the number is an argument of
# its start. `docker rm -fv axiom-pg-test`, while nobody uses it, and this script make a new one.
MAX_CONNECTIONS=1000
MAX_LOCKS_PER_TRANSACTION=256

# The data is in memory. Every test makes a database and drops it, and a drop waits for a checkpoint,
# which there is one of at a time. On the disk of the container a checkpoint took 9 ms while few tests
# ran, and mostly 5 to 8 seconds while `ci.sh` ran its parts at once; in three samples 64 to 108
# server processes were in DROP DATABASE. A stop of the container loses the data, and its next start
# makes an empty server. The size is a limit; nothing is reserved. A container that was made without
# this keeps its data on disk, until a new one is made as said above.
DATA_IN_MEMORY="/var/lib/postgresql:rw,size=16g"

# For a container that was made without the setting. Only the dedicated test instance is changed.
allow_slow_logins() {
  if [[ "$PG_HOST" != "127.0.0.1" || "$PG_PORT" != "55439" ]]; then
    return 0
  fi
  local sql=(env "PGPASSWORD=$PG_PASSWORD" psql -h "$PG_HOST" -p "$PG_PORT" -U "$PG_USER" -d "$PG_DB" -v ON_ERROR_STOP=1 -qtA)
  if [[ "$("${sql[@]}" -c "SELECT setting FROM pg_settings WHERE name = 'authentication_timeout'")" != "$AUTH_TIMEOUT_SECONDS" ]]; then
    "${sql[@]}" -c "ALTER SYSTEM SET authentication_timeout = $AUTH_TIMEOUT_SECONDS" -c "SELECT pg_reload_conf()" >/dev/null
  fi
  # pgvector 1.0.0 changed compiled-in boot_val of hnsw.iterative_scan from 'off' (0.8.6) to 'strict_order'.
  # Align the dedicated local test instance to 'off' so frozen v2 pgvector GUC-isolation tests remain green
  # while SET LOCAL hnsw.iterative_scan = 'relaxed_order' | 'strict_order' continues to work inside transactions.
  if [[ "$("${sql[@]}" -c "SELECT COALESCE((SELECT setting FROM pg_settings WHERE name = 'hnsw.iterative_scan'), '')")" != "off" ]]; then
    "${sql[@]}" -c "ALTER SYSTEM SET hnsw.iterative_scan = 'off'" -c "SELECT pg_reload_conf()" >/dev/null
  fi
}

if is_ready && ! needs_pgvector_upgrade; then
  allow_slow_logins
  exit 0
fi

# Atomic machine-level lock so concurrent worktrees never race starting or upgrading axiom-pg-test.
LOCK_DIR="/tmp/${CONTAINER_NAME}.lock"
WAIT_LOCK=0
while ! mkdir "$LOCK_DIR" 2>/dev/null; do
  if is_ready && ! needs_pgvector_upgrade; then
    allow_slow_logins
    exit 0
  fi
  sleep 0.5
  WAIT_LOCK=$((WAIT_LOCK + 1))
  if [[ "$WAIT_LOCK" -gt 60 ]]; then
    rmdir "$LOCK_DIR" 2>/dev/null || true
  fi
done
trap 'rmdir "$LOCK_DIR" 2>/dev/null || true' EXIT

if is_ready && ! needs_pgvector_upgrade; then
  allow_slow_logins
  exit 0
fi

if ! command -v docker >/dev/null 2>&1; then
  echo "error: docker is not available and PostgreSQL is not reachable at ${PG_HOST}:${PG_PORT}" >&2
  exit 1
fi

PG_IMAGE=""
if docker image inspect "pgvector/pgvector:pg18" >/dev/null 2>&1; then
  PG_IMAGE="pgvector/pgvector:pg18"
elif docker image inspect "postgres:18" >/dev/null 2>&1; then
  PG_IMAGE="postgres:18"
else
  echo "error: neither local image 'pgvector/pgvector:pg18' nor 'postgres:18' is cached in Docker (external pull disabled)" >&2
  exit 1
fi

start_fresh_container() {
  docker run -d \
    --name "$CONTAINER_NAME" \
    -p "127.0.0.1:${PG_PORT}:5432" \
    --tmpfs "$DATA_IN_MEMORY" \
    -e "POSTGRES_USER=${PG_USER}" \
    -e "POSTGRES_PASSWORD=${PG_PASSWORD}" \
    -e "POSTGRES_DB=${PG_DB}" \
    "$PG_IMAGE" \
    -c "max_connections=$MAX_CONNECTIONS" \
    -c "max_locks_per_transaction=$MAX_LOCKS_PER_TRANSACTION" \
    -c "authentication_timeout=$AUTH_TIMEOUT_SECONDS" \
    -c "hnsw.iterative_scan=off" \
    -c fsync=off \
    -c synchronous_commit=off \
    -c full_page_writes=off >/dev/null
}

if docker ps -a --format '{{.Names}}' | grep -qx "$CONTAINER_NAME"; then
  if ! docker ps --format '{{.Names}}' | grep -qx "$CONTAINER_NAME"; then
    docker start "$CONTAINER_NAME" >/dev/null
  fi
  if [[ "$PG_IMAGE" == "pgvector/pgvector:pg18" ]] && ! container_has_vector_control; then
    docker rm -f "$CONTAINER_NAME" >/dev/null
    start_fresh_container
  fi
else
  start_fresh_container
fi

for _ in $(seq 1 60); do
  if is_ready && ! needs_pgvector_upgrade; then
    allow_slow_logins
    exit 0
  fi
  sleep 0.5
done

echo "error: PostgreSQL container '${CONTAINER_NAME}' on ${PG_HOST}:${PG_PORT} did not become ready in time" >&2
docker logs --tail 30 "$CONTAINER_NAME" >&2 || true
exit 1
