#!/bin/bash
# =============================================================================
# Backup diario de la base de Supabase self-hosted -> disco local + Backblaze B2
#
# Cron:  0 3 * * *  /root/backup_supabase.sh >> /root/backups_supabase/backup.log 2>&1
#
# Pasos:
#   1. Exporta TODA la instancia de PostgreSQL (pg_dumpall) y la comprime.
#   2. Verifica que el archivo sea un gzip válido y que el dump haya terminado.
#   3. Lo sube CIFRADO a Backblaze B2 (rclone crypt) y comprueba la copia remota.
#   4. Borra las copias locales de más de 7 días.
#
# Si cualquier paso falla, el script corta con exit 1 y deja el error en el log.
# =============================================================================

# pipefail: si pg_dumpall falla dentro del pipe "pg_dumpall | gzip",
# el pipe completo devuelve error (sin esto, solo contaría el código de gzip).
set -o pipefail

DATE=$(date +%Y%m%d)
BACKUPS_DIR="/root/backups_supabase"
FILE="$BACKUPS_DIR/supabase_$DATE.sql.gz"
REMOTE="b2crypt:supabase-auto/"   # remoto rclone crypt: cifra antes de subir

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $1"; }

mkdir -p "$BACKUPS_DIR"
log "inicio"

# 1. Exportar y comprimir -----------------------------------------------------
# pg_dumpall corre DENTRO del contenedor de Postgres de Supabase e incluye
# todas las bases, roles y permisos (no solo una base como pg_dump).
if ! docker exec <proyecto>_supabase-db-1 pg_dumpall -U postgres | gzip > "$FILE"; then
  log "ERROR: fallo la exportacion"; exit 1
fi

# 2. Verificar integridad -----------------------------------------------------
# a) El gzip no está corrupto.
if ! gzip -t "$FILE"; then
  log "ERROR: archivo comprimido corrupto"; exit 1
fi
# b) pg_dumpall escribe "dump complete" al final. Si no está, el dump se cortó
#    a la mitad (por ejemplo, el contenedor se reinició durante la exportación).
if ! zcat "$FILE" | tail -n 5 | grep -q "dump complete"; then
  log "ERROR: exportacion incompleta"; exit 1
fi
log "integridad=ok archivo $(du -h "$FILE" | cut -f1)"

# 3. Subir a Backblaze B2 y verificar -----------------------------------------
# Backup fuera del servidor: sobrevive aunque se pierda el VPS entero.
if ! rclone copy "$FILE" "$REMOTE"; then
  log "ERROR: fallo la subida a Backblaze"; exit 1
fi
# rclone cryptcheck cifra el archivo local con la misma clave y lo compara
# contra el remoto (con cifrado, un `rclone check` común no puede comparar hashes).
# --one-way: solo verifica que lo local esté en el remoto (no al revés).
if ! rclone cryptcheck "$BACKUPS_DIR" "$REMOTE" --one-way --include "$(basename "$FILE")"; then
  log "ERROR: la copia en Backblaze no coincide"; exit 1
fi
log "subido a Backblaze"

# 4. Rotación local ------------------------------------------------------------
# Mantiene 7 días en disco para restores rápidos sin bajar nada de B2.
find "$BACKUPS_DIR" -name "*.sql*" -mtime +7 -delete

log "backup OK"
