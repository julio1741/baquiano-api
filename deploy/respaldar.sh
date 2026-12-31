#!/bin/bash
# Respaldo de la base. Conserva 14 días. Si RESPALDO_REMOTO está definido en
# .env (un destino de rclone, por ejemplo b2:pideloya), también lo copia fuera.
set -Eeuo pipefail
cd "$(dirname "$0")"
umask 077
leer() { grep -E "^$1=" .env | tail -1 | cut -d= -f2- || true; }
carpeta=${RESPALDOS:-/var/backups/pideloya}
base=$(leer BASE_DE_DATOS)
archivo="$carpeta/pideloya-$(date +%Y%m%d-%H%M%S).dump"
mkdir -p "$carpeta"
trap 'rm -f "$archivo.parcial"' EXIT
trap 'echo "ERROR: el respaldo del $(date) falló" >&2' ERR
docker compose exec -T db pg_dump -U pideloya -Fc "${base:-pideloya}" > "$archivo.parcial"
# Sin grep -q: cierra la tubería antes de tiempo y el respaldo bueno falla al azar.
docker compose exec -T db pg_restore --list < "$archivo.parcial" | grep 'TABLE DATA public orders' > /dev/null
mv "$archivo.parcial" "$archivo"
remoto=$(leer RESPALDO_REMOTO)
if [ -n "$remoto" ]; then rclone copy "$archivo" "$remoto"; fi
find "$carpeta" -name 'pideloya-*.dump' -mtime +14 -delete
echo "Respaldo: $archivo ($(du -h "$archivo" | cut -f1))"
