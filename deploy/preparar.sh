#!/bin/bash
# Crea deploy/.env con claves nuevas. Se corre una sola vez.
set -euo pipefail
cd "$(dirname "$0")"
[ -e .env ] && { echo "Ya existe .env; no lo toco."; exit 1; }
umask 077
cp .env.example .env.nuevo
for clave in DATABASE_PASSWORD SECRET_KEY_BASE AR_ENCRYPTION_PRIMARY_KEY \
  AR_ENCRYPTION_DETERMINISTIC_KEY AR_ENCRYPTION_KEY_DERIVATION_SALT BLIND_INDEX_PEPPER; do
  valor=$(openssl rand -hex 32)
  echo "$clave=$valor" >> .env.nuevo
done
mv .env.nuevo .env
chmod 600 .env
echo "Listo. Completa los datos de deploy/.env y guarda una copia en un gestor de contraseñas."
