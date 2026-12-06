#!/bin/bash
# =============================================================================
# 01_setup_postgres.sh
# Esegui DENTRO proot Debian: proot-distro login debian
# Installa PostgreSQL 17 + VectorChord e crea il database Immich
# =============================================================================

set -euo pipefail

echo "==> [1/5] Aggiornamento pacchetti..."
apt-get update

echo "==> [2/5] Installazione PostgreSQL 17..."
apt-get install -y postgresql postgresql-contrib curl gnupg openssl

# Determina la versione PostgreSQL installata
PG_VERSION=$(pg_lsclusters -h | awk '{print $1}' | head -1)
echo "    PostgreSQL versione rilevata: $PG_VERSION"

echo "==> [3/5] Installazione VectorChord..."
# Добавление GPG-ключа
mkdir -p /etc/apt/keyrings

curl -fsSL https://repo.pigsty.io/key \
    | gpg --dearmor -o /etc/apt/keyrings/pigsty.gpg

# Добавление репозитория
echo "deb [signed-by=/etc/apt/keyrings/pigsty.gpg] https://repo.pigsty.io/apt/pgsql/bookworm bookworm main" \
    > /etc/apt/sources.list.d/pigsty.list

apt-get update
apt-get install -y "postgresql-17-vchord" || {
    echo "    ⚠ VectorChord non trovato per PG17, provo pgvector come fallback..."
    apt-get install -y "postgresql-17-pgvector"
    USE_PGVECTOR=1
}



echo "==> [4/5] Avvio PostgreSQL..."

# Определяем установленную версию
PG_VERSION=$(ls /usr/lib/postgresql/ | sort -V | tail -n 1)

if [ -z "$PG_VERSION" ]; then
    echo "ERRORE: PostgreSQL non installato!"
    exit 1
fi

echo "PostgreSQL versione: $PG_VERSION"

# Исправляем владельца каталогов PostgreSQL
echo "Correzione permessi..."

chown -R postgres:postgres /var/lib/postgresql
chown -R postgres:postgres /var/log/postgresql

# Проверяем наличие кластера
if ! pg_lsclusters --no-header | grep -q "^$PG_VERSION "; then
    echo "Creazione cluster PostgreSQL..."
    pg_createcluster "$PG_VERSION" main
fi

# Запускаем PostgreSQL
pg_ctlcluster "$PG_VERSION" main start

sleep 3

# Проверяем доступность
if ! pg_isready; then
    echo "ERRORE: PostgreSQL non avviato!"
    pg_lsclusters
    cat /var/log/postgresql/*.log
    exit 1
fi

echo "PostgreSQL avviato correttamente!"


echo "==> [5/5] Creazione database e utente Immich..."

# Genera password casuale
DB_PASSWORD=$(openssl rand -hex 16)

su -s /bin/bash postgres -c "psql" <<SQL
CREATE DATABASE immich;
CREATE USER immich WITH ENCRYPTED PASSWORD '${DB_PASSWORD}';
GRANT ALL PRIVILEGES ON DATABASE immich TO immich;
ALTER DATABASE immich OWNER TO immich;
ALTER USER immich WITH SUPERUSER;
SQL

# Attiva estensione vettoriale nel database immich
if [ "${USE_PGVECTOR:-0}" = "1" ]; then
    su -s /bin/bash postgres -c "psql -d immich" <<SQL
CREATE EXTENSION IF NOT EXISTS vector CASCADE;
SQL
    echo "    Usato pgvector come estensione vettoriale"
else
    su -s /bin/bash postgres -c "psql -d immich" <<SQL
CREATE EXTENSION IF NOT EXISTS vchord CASCADE;
SQL
    echo "    Usato VectorChord come estensione vettoriale"
fi

echo ""
echo "============================================"
echo "✅ PostgreSQL pronto."
echo ""
echo "  DB_PASSWORD=${DB_PASSWORD}"
echo ""
echo "⚠️  COPIA QUESTA PASSWORD e inseriscila nel"
echo "   file ~/immich/env prima di proseguire!"
echo "============================================"

# Salva la password in un file temporaneo leggibile da Termux
echo "$DB_PASSWORD" > /sdcard/immich_db_password.tmp
echo "    Password salvata anche in /sdcard/immich_db_password.tmp"
