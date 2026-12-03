# Backups

## Principio

**Un backup en el mismo servidor no protege contra la pérdida del servidor.** Por eso todo se respalda cada noche a **Backblaze B2**, un proveedor distinto del de hosting, **cifrado antes de salir del servidor**.

```mermaid
flowchart LR
    subgraph VPS
        SB[("Supabase<br/>PostgreSQL")]
        N8N[("n8n<br/>SQLite + clave")]
        CRM["Export del CRM"]
        S1["backup_supabase.sh<br/>03:00"]
        S2["backup_n8n.sh<br/>03:30"]
        S3["export + rclone<br/>04:30 / 05:00"]
        CRYPT["rclone crypt<br/>(cifrado local)"]
        SB --> S1 --> CRYPT
        N8N --> S2 --> CRYPT
        CRM --> S3 --> CRYPT
    end
    CRYPT -->|"solo datos cifrados"| B2[("Backblaze B2<br/>bucket privado")]
```

## Qué se respalda

| Qué | Script | Cuándo | Verificación | Local | Remoto |
|-----|--------|--------|--------------|-------|--------|
| Supabase (toda la instancia de PostgreSQL) | [`backup_supabase.sh`](../scripts/backup_supabase.sh) | Diario, 03:00 | gzip válido + `dump complete` + `rclone cryptcheck` | 7 días | B2 cifrado |
| n8n (base SQLite + clave de cifrado de credenciales) | [`backup_n8n.sh`](../scripts/backup_n8n.sh) | Diario, 03:30 | `PRAGMA integrity_check` + cantidad de workflows + `rclone cryptcheck` | 7 días | B2 cifrado |
| CRM comercial (Supabase Cloud, export) | script de export + `rclone copy` | Diario, 04:30 y 05:00 | — | Sí | B2 cifrado |

Programación en cron:

```cron
0 3  * * *  /root/backup_supabase.sh >> /root/backups_supabase/backup.log 2>&1
30 3 * * *  /root/backup_n8n.sh      >> /root/backups_n8n/backup.log      2>&1
30 4 * * *  <script de export del CRM>
0 5  * * *  rclone copy /root/backups/crm-prospectos b2crypt:crm-prospectos-prod/
```

## Cómo funciona cada backup

### Supabase: `pg_dumpall`

1. **Exporta** toda la instancia (bases, roles y permisos) con `pg_dumpall` dentro del contenedor y la comprime.
2. **Verifica** que el gzip no esté corrupto (`gzip -t`) y que el dump haya terminado: `pg_dumpall` escribe `dump complete` al final, y si falta es porque se cortó a la mitad.
3. **Sube** al remoto cifrado y compara la copia con `rclone cryptcheck`.
4. **Rota** las copias locales de más de 7 días.

### n8n: SQLite + clave

n8n guarda workflows, credenciales e historial en **SQLite**. Las credenciales están cifradas con una clave que vive en el archivo `config` del volumen. **Un backup de la base sin esa clave no permite recuperar ninguna credencial**, por eso se respaldan juntos.

1. **Copia en caliente** con la API de backup de SQLite. Un `cp` mientras n8n escribe puede dar un archivo corrupto; la API garantiza una copia consistente e incluye lo que todavía está en el WAL.
2. **Verifica** la estructura (`PRAGMA integrity_check`) y que haya workflows. Un backup vacío no sirve.
3. **Empaqueta** base y clave en un `.tar.gz` con permisos `600`. La carpeta temporal se borra siempre con un `trap ... EXIT`, aunque el script falle.
4. **Sube** y verifica con `rclone cryptcheck`. Rota las copias locales de más de 7 días.

## Cifrado

Los backups se cifran **en el servidor, antes de subir**, con un remoto `crypt` de rclone que envuelve al de Backblaze:

```
b2crypt  (tipo crypt)  ──>  backblaze:<bucket>/cifrado  (tipo b2)
```

- En Backblaze se ven solo **nombres y contenidos ilegibles**. Quien acceda al bucket (por ejemplo, con una application key filtrada) no puede leer nada.
- Las dos claves del cifrado se generaron con `openssl rand -base64 32` y están en el gestor de contraseñas. **Sin ellas los backups no se pueden recuperar.**
- Como los archivos remotos están cifrados, `rclone check` no puede comparar hashes. Se usa `rclone cryptcheck`, que cifra el archivo local con la misma clave y compara.

```bash
# Lo que ve rclone a través del cifrado:
rclone ls b2crypt:supabase-auto/
#   1990000 supabase_20261130.sql.gz

# Lo que hay realmente en Backblaze:
rclone ls backblaze:<bucket>/cifrado/
#   1990032 q3v1k0.../a9fj2m4h0s...
```

Antes de noviembre de 2026 los backups subían sin cifrar; ver [la auditoría](mantenimiento/2026-11-auditoria-y-endurecimiento.md).

## Seguridad de los backups

- **Bucket privado**, sin acceso público.
- **Application key de B2** limitada a ese bucket.
- **Cifrado del lado del cliente** con `rclone crypt`.
- **Archivos locales** con permisos restringidos y rotación de 7 días.

## Restore: cómo se recupera una base

### Supabase

```bash
# 1. Bajar el backup (rclone lo descifra al bajarlo)
rclone copy b2crypt:supabase-auto/supabase_<fecha>.sql.gz /tmp/restore/

# 2. Restaurar, idealmente primero en una instancia de prueba
gunzip -c /tmp/restore/supabase_<fecha>.sql.gz | docker exec -i <contenedor-db> psql -U postgres

# 3. Verificar: contar filas de las tablas principales
docker exec -it <contenedor-db> psql -U postgres -d postgres -c "SELECT count(*) FROM <tabla>;"
```

### n8n

```bash
rclone copy b2crypt:n8n/n8n_<fecha>.tar.gz /tmp/restore/
# con n8n detenido; borrar antes los -wal/-shm viejos para que no se mezclen con la base restaurada:
rm -f /var/lib/docker/volumes/<volumen-n8n>/_data/database.sqlite-{wal,shm}
tar -xzf /tmp/restore/n8n_<fecha>.tar.gz -C /var/lib/docker/volumes/<volumen-n8n>/_data/
# volver a levantar n8n y comprobar que los workflows y credenciales funcionen
```

**Probado:** hice un restore completo de la base del CRM comercial cuando corría en este servidor, antes de que migrara a Supabase Cloud.

## Pendiente

- **Prueba de restore desde el remoto cifrado**, para confirmar el circuito completo: bajar, descifrar y restaurar.
- **Alerta si un backup falla.** Hoy queda en el log; la idea es que cada script avise al terminar y que el monitoreo externo alerte si no llega el aviso.
- **Borrar los backups viejos sin cifrar** cuando haya una semana de backups cifrados.
- **Revisar la retención en B2** (regla de ciclo de vida del bucket).
