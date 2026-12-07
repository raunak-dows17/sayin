#!/usr/bin/env bash
#
# Creates the local development role and database for a Homebrew Postgres
# install. This is the fallback when the Docker Compose plugin is unavailable.
# The defaults match .env and docker-compose.yml.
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

role_exists="$(psql -d postgres -Atc "SELECT 1 FROM pg_roles WHERE rolname = '$DB_USER'")"
if [[ "$role_exists" != "1" ]]; then
  psql -d postgres -v ON_ERROR_STOP=1 \
    -c "CREATE ROLE \"$DB_USER\" LOGIN PASSWORD '$DB_PASSWORD'"
  echo "Created Postgres role $DB_USER"
else
  psql -d postgres -v ON_ERROR_STOP=1 \
    -c "ALTER ROLE \"$DB_USER\" WITH LOGIN PASSWORD '$DB_PASSWORD'"
  echo "Updated Postgres role $DB_USER"
fi

db_exists="$(psql -d postgres -Atc "SELECT 1 FROM pg_database WHERE datname = '$DB_NAME'")"
if [[ "$db_exists" != "1" ]]; then
  createdb --owner="$DB_USER" "$DB_NAME"
  echo "Created Postgres database $DB_NAME"
else
  echo "Postgres database $DB_NAME already exists"
fi

PGPASSWORD="$DB_PASSWORD" psql -h 127.0.0.1 -U "$DB_USER" -d "$DB_NAME" \
  -Atc "SELECT current_user || '@' || current_database()"
