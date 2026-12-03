#!/bin/bash
# =============================================================================
# Backup diario de n8n (base SQLite + clave de cifrado) -> disco local + Backblaze B2
#
# Cron:  30 3 * * *  /root/backup_n8n.sh >> /root/backups_n8n/backup.log 2>&1
#
# n8n guarda workflows, credenciales e historial en una base SQLite dentro de
# su volumen de Docker. Las credenciales están cifradas con una clave que vive
# en el archivo `config` del mismo volumen: sin esa clave, un backup de la base
# no permite recuperar ninguna credencial. Por eso se respaldan juntos.
#
# Pasos:
#   1. Copia consistente de la base con la API de backup de SQLite
#      (segura aunque n8n esté escribiendo en ese momento).
#   2. Verifica integridad (PRAGMA integrity_check) y que haya workflows.
#   3. Empaqueta base + clave en un .tar.gz con permisos 600.
#   4. Sube CIFRADO a Backblaze B2 (rclone crypt) y comprueba la copia remota.
#   5. Borra las copias locales de más de 7 días.
#
# =============================================================================

# -e: corta ante cualquier error · -u: error si se usa una variable no definida
# -o pipefail: un fallo dentro de un pipe hace fallar todo el pipe
set -euo pipefail

DATE=$(date +%Y%m%d)
SRC="/var/lib/docker/volumes/<proyecto>_n8n_data/_data"   # volumen de datos de n8n
BACKUPS_DIR="/root/backups_n8n"
WORK="$BACKUPS_DIR/tmp_$DATE"                          # carpeta temporal de trabajo
ARCHIVE="$BACKUPS_DIR/n8n_$DATE.tar.gz"
REMOTE="b2crypt:n8n/"   # remoto rclone crypt: cifra antes de subir

mkdir -p "$WORK"
# trap: pase lo que pase (éxito o error), al salir se borra la carpeta temporal,
# que contiene una copia sin comprimir de la base y la clave de cifrado.
trap 'rm -rf "$WORK"' EXIT

echo "$(date '+%F %T') inicio"

# 1. Copia consistente de la base ---------------------------------------------
# Copiar database.sqlite con `cp` mientras n8n escribe puede dar un archivo
# corrupto. La API de backup de SQLite hace una copia consistente en caliente.
# La base origen se abre en modo solo lectura (mode=ro) para no tocarla.
python3 - "$SRC/database.sqlite" "$WORK/database.sqlite" <<'EOF'
import sqlite3, sys
src = sqlite3.connect(f"file:{sys.argv[1]}?mode=ro", uri=True)
dst = sqlite3.connect(sys.argv[2])
src.backup(dst)
dst.close(); src.close()
EOF

# 2. Verificar integridad y contenido ------------------------------------------
# No alcanza con que el archivo exista: se valida la estructura de la base
# y que tenga workflows. Un backup vacío no sirve.
python3 - "$WORK/database.sqlite" <<'EOF'
import sqlite3, sys
db = sqlite3.connect(sys.argv[1])
ok = db.execute("PRAGMA integrity_check").fetchone()[0]
wf = db.execute("SELECT count(*) FROM workflow_entity").fetchone()[0]
cred = db.execute("SELECT count(*) FROM credentials_entity").fetchone()[0]
print(f"integridad={ok} workflows={wf} credenciales={cred}")
if ok != "ok" or wf == 0:
    sys.exit("backup invalido")
EOF

# 3. Empaquetar con la clave de cifrado ----------------------------------------
cp "$SRC/config" "$WORK/config"
tar -czf "$ARCHIVE" -C "$WORK" database.sqlite config
chmod 600 "$ARCHIVE"   # solo root puede leerlo: contiene la clave de cifrado
echo "archivo $(du -h "$ARCHIVE" | cut -f1)"

# 4. Subir a Backblaze y verificar ---------------------------------------------
rclone copy "$ARCHIVE" "$REMOTE"
rclone cryptcheck "$BACKUPS_DIR" "$REMOTE" --include "n8n_$DATE.tar.gz" --one-way
echo "subido a Backblaze"

# 5. Retención local de 7 días -------------------------------------------------
find "$BACKUPS_DIR" -name "n8n_*.tar.gz" -mtime +7 -delete

echo "$(date '+%F %T') backup OK"
