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

if is_ready; then
  exit 0
fi

# Atomic machine-level lock so concurrent worktrees never race starting axiom-pg-test.
LOCK_DIR="/tmp/${CONTAINER_NAME}.lock"
WAIT_LOCK=0
while ! mkdir "$LOCK_DIR" 2>/dev/null; do
  if is_ready; then
    exit 0
  fi
  sleep 0.5
  WAIT_LOCK=$((WAIT_LOCK + 1))
  if [[ "$WAIT_LOCK" -gt 60 ]]; then
    rmdir "$LOCK_DIR" 2>/dev/null || true
  fi
done
trap 'rmdir "$LOCK_DIR" 2>/dev/null || true' EXIT

if is_ready; then
  exit 0
fi

if ! command -v docker >/dev/null 2>&1; then
  echo "error: docker is not available and PostgreSQL is not reachable at ${PG_HOST}:${PG_PORT}" >&2
  exit 1
fi

PG_IMAGE="postgres:18"
if ! docker image inspect "$PG_IMAGE" >/dev/null 2>&1; then
  if docker image inspect "pgvector/pgvector:pg18" >/dev/null 2>&1; then
    PG_IMAGE="pgvector/pgvector:pg18"
  fi
fi

if docker ps -a --format '{{.Names}}' | grep -qx "$CONTAINER_NAME"; then
  if ! docker ps --format '{{.Names}}' | grep -qx "$CONTAINER_NAME"; then
    docker start "$CONTAINER_NAME" >/dev/null
  fi
else
  docker run -d \
    --name "$CONTAINER_NAME" \
    -p "127.0.0.1:${PG_PORT}:5432" \
    -e "POSTGRES_USER=${PG_USER}" \
    -e "POSTGRES_PASSWORD=${PG_PASSWORD}" \
    -e "POSTGRES_DB=${PG_DB}" \
    "$PG_IMAGE" \
    -c max_connections=200 \
    -c fsync=off \
    -c synchronous_commit=off \
    -c full_page_writes=off >/dev/null
fi

for _ in $(seq 1 60); do
  if is_ready; then
    exit 0
  fi
  sleep 0.5
done

echo "error: PostgreSQL container '${CONTAINER_NAME}' on ${PG_HOST}:${PG_PORT} did not become ready in time" >&2
docker logs --tail 30 "$CONTAINER_NAME" >&2 || true
exit 1
