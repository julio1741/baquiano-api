#!/bin/bash
# Construye y publica lo que haya en las cuatro carpetas. Respalda antes.
set -euo pipefail
cd "$(dirname "$0")"
if [ -n "$(docker compose ps -q db)" ]; then ./respaldar.sh; fi
# De a uno: compilar todo junto no cabe en un servidor de 4 GB.
for servicio in api web admin comercio; do docker compose build "$servicio"; done
docker compose up -d --wait --wait-timeout 240
# Sin esto las compilaciones viejas llenan el disco.
docker image prune -f > /dev/null
docker builder prune -f --filter until=336h > /dev/null
docker compose ps --format 'table {{.Service}}\t{{.Status}}'
