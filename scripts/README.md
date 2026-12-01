# Scripts

Scripts que corren en el servidor, comentados para que se entienda qué hace cada paso y por qué.

| Script | Cron | Qué hace |
|--------|------|----------|
| [`backup_supabase.sh`](backup_supabase.sh) | `0 3 * * *` | `pg_dumpall` de toda la instancia de Supabase → verifica que el gzip sea válido y que el dump esté completo → sube cifrado a B2 → `rclone cryptcheck` → rota las copias locales |
| [`backup_n8n.sh`](backup_n8n.sh) | `30 3 * * *` | Copia en caliente de la base SQLite de n8n (API de backup de SQLite) → `PRAGMA integrity_check` → empaqueta con la clave de cifrado → sube cifrado a B2 → `rclone cryptcheck` → rota las copias locales |
| `docker-log-cleanup.sh` | `0 */6 * * *` | Vacía los logs de los contenedores para que no llenen el disco |

## Patrones comunes

- **Fallar fuerte:** `set -euo pipefail` (o `set -o pipefail` con chequeos explícitos). Si un paso falla, el script corta y el error queda en el log; nunca sigue como si nada.
- **Verificar, no asumir:** que el archivo exista no prueba que el backup sirva. Se valida el contenido (`dump complete`, `integrity_check`, cantidad de workflows) y que la copia remota coincida con la local.
- **Limpieza garantizada:** `trap 'rm -rf "$WORK"' EXIT` borra los archivos temporales con datos sensibles aunque el script falle.
- **Mínimos permisos:** los backups que incluyen claves se guardan con `chmod 600`.

## Qué se cambió respecto de los scripts reales

Nada en la lógica. Solo se agregaron comentarios explicativos.
