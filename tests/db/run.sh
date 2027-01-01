#!/usr/bin/env bash
# Testa supabase/schema.sql num banco descartável. Precisa de um PostgreSQL
# local (as variáveis PG* do psql valem). Cria e apaga o banco "agile_teste".
set -euo pipefail
cd "$(dirname "$0")/../.."

db=agile_teste
dropdb --if-exists "$db"
createdb "$db"
trap 'dropdb --if-exists "$db"' EXIT

run() { psql -X -q -v ON_ERROR_STOP=1 -d "$db" "$@"; }

run -f tests/db/supabase-stub.sql
# Duas vezes: o SETUP.md promete que rodar de novo é seguro.
run -f supabase/schema.sql 2>/dev/null
run -f supabase/schema.sql 2>/dev/null

for file in tests/db/*.test.sql; do
  run -f tests/db/helpers.sql -f "$file"
  echo "ok  $file"
done
