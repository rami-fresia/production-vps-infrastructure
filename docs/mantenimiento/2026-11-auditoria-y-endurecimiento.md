# Mantenimiento: auditoría de seguridad y endurecimiento

| | |
|---|---|
| **Fecha** | 30 de noviembre de 2026 |
| **Tipo** | Auditoría + correcciones |
| **Impacto en producción** | Ninguno (cero cortes) |

## Objetivo

Revisar el servidor de punta a punta contra lo que decía la documentación, encontrar lo que sobraba o estaba mal, y corregirlo sin cortar el servicio. Regla de trabajo: **comprobar antes de tocar** y **todo cambio reversible primero**.

## 1. Relevamiento

| Qué revisé | Comando | Resultado |
|------------|---------|-----------|
| Contenedores y versiones | `docker ps --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}'` | 20 contenedores, todos estables desde hace 6 semanas |
| Recursos | `free -h && df -h / && uptime` | 4,9 GB de RAM disponible de 7,8 · disco al 35 % · carga ~2,5 en 4 vCPU |
| Tareas programadas | `crontab -l` | 3 backups diarios + limpieza de logs cada 6 h |
| Firewall | `ufw status verbose` | Deniega todo lo entrante salvo 22, 80 y 443 |
| Puertos en escucha | `ss -tlnp` | Puerto 3000 (panel) escuchando en `0.0.0.0`; Netdata solo en localhost |
| Configuración SSH | `sshd -T` | Solo clave, sin contraseña |
| Servicios de seguridad | `systemctl is-active fail2ban unattended-upgrades` | Ambos activos |

## 2. Hallazgos y acciones

### Puerto 3000 escuchando en todas las interfaces

`ss -tlnp` mostraba el panel de EasyPanel en `0.0.0.0:3000` vía `docker-proxy`. Docker publica puertos con sus propias reglas de iptables, que se evalúan **antes** que UFW, así que "no está permitido en UFW" no alcanza para decir que está cerrado.

**Verificación desde afuera** (antes de cambiar nada):

```powershell
Test-NetConnection <ip-del-vps> -Port 3000   # TcpTestSucceeded : False
Test-NetConnection <ip-del-vps> -Port 443    # TcpTestSucceeded : True  (control)
```

La prueba de control con el 443 descarta que el bloqueo sea de la red de origen. El 3000 ya estaba cerrado por una regla en la cadena `DOCKER-USER`, persistida en `/etc/ufw/after.rules`:

```
-A DOCKER-USER -i eth0 -p tcp -m conntrack --ctorigdstport 3000 --ctdir ORIGINAL -j DROP
```

Se usa `--ctorigdstport` porque Docker reescribe el puerto de destino (DNAT): la regla tiene que mirar el puerto **original** de la conexión. **Sin cambios necesarios; queda documentado.**

### Servicios sin uso: PostgreSQL, pgweb y dos Redis

Junto a n8n corrían `postgres`, `pgweb` (cliente web de la base, **publicado con un dominio público**, protegido por forward-auth del panel) y dos instancias de Redis. Antes de apagar nada, comprobé que nadie los usara:

1. **¿Qué base usa n8n?** No tiene `DB_TYPE` ni `EXECUTIONS_MODE` definidos, así que usa SQLite y modo normal, sin Redis. El `database.sqlite-wal` se había escrito ese mismo día.
2. **¿Qué hay en el Postgres?** Una base con 2 tablas de prueba (2 filas en total). En los logs, un solo checkpoint desde el arranque, hace 6 semanas: sin escrituras desde entonces.
3. **¿Quién está conectado?** `pg_stat_activity` mostró una sola conexión, de `10.11.0.28`. Busqué esa IP en las redes de Docker: era el propio pgweb.
4. **¿Algún workflow los usa?** Crucé en la base de n8n las credenciales de tipo Postgres y Redis contra los nodos de todos los workflows: ninguno las referencia.
5. **¿Conexiones a Redis?** Sin la contraseña, conté las conexiones TCP establecidas al puerto 6379 desde `/proc/net/tcp` de cada contenedor: 0 en ambos.

```bash
docker exec <redis> sh -c 'cat /proc/net/tcp /proc/net/tcp6' | awk '$2 ~ /:18EB$/ && $4=="01"' | wc -l
```

**Acciones:**
- `evolution-api-redis` (resto de una integración ya dada de baja): eliminado.
- `postgres` y `redis`: **detenidos, no eliminados**. Quedan apagados unos días antes de borrarlos, por si algo dependía de ellos.
- `pgweb`: llevado a 0 réplicas (`docker service scale <proyecto>_postgres_pgweb=0`), con lo que se cierra el acceso web público a la base.
- Tres credenciales sin uso eliminadas de n8n.

### Backups sin cifrar

`rclone listremotes --long` mostró un único remoto de tipo `b2`, sin capa de cifrado. Los backups llegaban legibles a Backblaze, y el de n8n incluye la clave que descifra todas sus credenciales.

**Acción:** remoto `crypt` de rclone sobre el bucket, con claves generadas con `openssl rand -base64 32` y guardadas en el gestor de contraseñas. Los tres backups pasaron a subir por ese remoto, y la verificación pasó de `rclone check` a `rclone cryptcheck`: con cifrado no se pueden comparar los hashes directamente, así que `cryptcheck` cifra el archivo local y lo compara con el remoto. Detalle en [backups.md](../backups.md).

Las claves se pasaron en un comando precedido por un espacio (no queda en el historial de bash) y con `--obscure`. Al terminar comprobé que no hubieran quedado en `~/.bash_history`.

## 3. Lo que resultó estar mejor de lo documentado

La documentación anterior listaba como pendientes cosas que ya estaban hechas: SSH solo con clave, fail2ban y actualizaciones de seguridad automáticas. Se corrigió. También se corrigió que n8n "usaba PostgreSQL y Redis": usa SQLite.

## 4. Pendiente

Ver [seguridad.md → Pendiente](../seguridad.md#pendiente).
