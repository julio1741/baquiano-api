#!/bin/bash
# Restaura un respaldo en una base NUEVA; la actual no se toca.
#   ./restaurar.sh /var/backups/pideloya/pideloya-....dump
set -euo pipefail
cd "$(dirname "$0")"
archivo=${1:?Falta el archivo del respaldo}
[ -r "$archivo" ] || { echo "No puedo leer $archivo"; exit 1; }
nueva="pideloya_$(date +%Y%m%d_%H%M%S)"
docker compose exec -T db createdb -U pideloya -T template0 "$nueva"
docker compose exec -T db pg_restore -U pideloya -d "$nueva" --no-owner --exit-on-error < "$archivo"
docker compose exec -T db psql -U pideloya -d "$nueva" -Atc \
  "select 'Restaurado: ' || (select count(*) from orders) || ' pedidos, ' || (select count(*) from users) || ' usuarios, el último pedido del ' || coalesce((select max(created_at)::text from orders), '(ninguno)')"
echo "Para usarla: pon BASE_DE_DATOS=$nueva en deploy/.env y corre: docker compose up -d"
