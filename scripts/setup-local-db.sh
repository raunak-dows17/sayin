#!/usr/bin/env bash
#
# Creates the local development role and database for a native Postgres
# install. This is the fallback when the Docker Compose plugin is unavailable.
# The defaults match .env and docker-compose.yml.
#
# macOS/Homebrew: psql -d postgres usually works as the current user.
# Linux: run with "sudo -u postgres ./scripts/setup-local-db.sh" if peer auth
# blocks your normal account. PGUSER/PGPASSWORD are honored for admin access.
set -euo pipefail

DB_USER="${POSTGRES_USER:-sayin}"
DB_PASSWORD="${POSTGRES_PASSWORD:-sayin}"
DB_NAME="${POSTGRES_DB:-sayin}"

case "$DB_USER" in
  [A-Za-z_][A-Za-z0-9_]*) ;;
  *)
    echo "POSTGRES_USER must be a simple SQL identifier" >&2
    exit 1
    ;;
esac
case "$DB_NAME" in
  [A-Za-z_][A-Za-z0-9_]*) ;;
  *)
    echo "POSTGRES_DB must be a simple SQL identifier" >&2
    exit 1
    ;;
esac

if ! command -v psql >/dev/null 2>&1; then
  echo "psql was not found. Install Postgres or use Docker Compose." >&2
  exit 1
fi

# Pick an admin connection that can read pg_roles and create databases.
ADMIN=()
if psql -d postgres -Atc "SELECT 1" >/dev/null 2>&1; then
  ADMIN=(psql -d postgres)
elif command -v sudo >/dev/null 2>&1 &&
  sudo -n -u postgres psql -d postgres -Atc "SELECT 1" >/dev/null 2>&1; then
  ADMIN=(sudo -u postgres psql -d postgres)
else
  cat >&2 <<'EOF'
Could not connect to Postgres as the current user.

Try one of these:
  macOS Homebrew:  psql -d postgres
  Linux:           sudo -u postgres ./scripts/setup-local-db.sh
  Password auth:   PGUSER=postgres PGPASSWORD=... pnpm db:local
  Docker:          make db-up
EOF
  exit 1
fi

run_admin() {
  "${ADMIN[@]}" "$@"
}

sql_literal() {
  printf "%s" "${1//\'/\'\'}"
}

role_exists="$(run_admin -Atc "SELECT 1 FROM pg_roles WHERE rolname = '$(sql_literal "$DB_USER")'")"
if [[ "$role_exists" != "1" ]]; then
  run_admin -v ON_ERROR_STOP=1 \
    -c "CREATE ROLE \"$DB_USER\" LOGIN PASSWORD '$(sql_literal "$DB_PASSWORD")'"
  echo "Created Postgres role $DB_USER"
else
  run_admin -v ON_ERROR_STOP=1 \
    -c "ALTER ROLE \"$DB_USER\" WITH LOGIN PASSWORD '$(sql_literal "$DB_PASSWORD")'"
  echo "Updated Postgres role $DB_USER"
fi

db_exists="$(run_admin -Atc "SELECT 1 FROM pg_database WHERE datname = '$(sql_literal "$DB_NAME")'")"
if [[ "$db_exists" != "1" ]]; then
  run_admin -v ON_ERROR_STOP=1 \
    -c "CREATE DATABASE \"$DB_NAME\" OWNER \"$DB_USER\""
  echo "Created Postgres database $DB_NAME"
else
  echo "Postgres database $DB_NAME already exists"
fi

APP_HOST="${PGHOST:-127.0.0.1}"
APP_PORT="${PGPORT:-5432}"
PGPASSWORD="$DB_PASSWORD" psql -h "$APP_HOST" -p "$APP_PORT" \
  -U "$DB_USER" -d "$DB_NAME" \
  -Atc "SELECT current_user || '@' || current_database()"
