# Runbook de operación

Guía de los chequeos y comandos que uso para operar el servidor. Sirve también para quien tenga que hacerse cargo si no estoy.

## Chequeo rápido de salud

```bash
uptime                   # tiempo encendido y carga promedio (1, 5 y 15 min)
free -h                  # memoria y swap: el recurso más crítico en este servidor
                         # (mirar la columna "available", no "free": Linux usa la RAM libre como caché)
df -h /                  # espacio en disco
docker ps --format 'table {{.Names}}\t{{.Status}}'   # ¿está todo "Up"? ¿algo reiniciándose?
docker stats --no-stream # consumo por contenedor
```

Para gráficos en tiempo real está Netdata (solo local): `ssh -L 19999:localhost:19999 <servidor>` y abrir `http://localhost:19999`.

**Qué mirar:**
- **Carga** sostenida por encima de 4 (la cantidad de vCPU): el servidor no da abasto.
- **Memoria disponible** por debajo de ~1 GB, o swap creciendo: riesgo de OOM (ver [incidente](incidentes/2026-07-caida-por-memoria.md)).
- **Disco** por encima del 80 %: revisar logs y backups locales.
- **Contenedores** en `Restarting`: mirar sus logs.

## Un servicio no responde

```bash
docker ps -a | grep <servicio>             # ¿está corriendo?
docker logs --tail 100 -f <contenedor>     # ¿qué dice?
docker inspect --format '{{json .State.Health}}' <contenedor>   # resultado del healthcheck
dmesg -T | grep -i oom                     # ¿lo mató el kernel por memoria?
```

Después:
1. Si es un solo servicio, redeploy desde EasyPanel.
2. Si es Supabase y fallan servicios dependientes (`meta`, `studio`), revisar que `analytics` haya terminado de arrancar antes de reintentar.
3. Si el servidor no responde por SSH, reiniciar desde el panel del proveedor y verificar que PostgreSQL termine su recuperación (`docker logs <contenedor-db>`).

## Un workflow de n8n falla

1. Llega el mail del Error Workflow con el nombre del workflow y el nodo que falló.
2. Revisar la ejecución en n8n: entrada y salida del nodo.
3. Causas más comunes: token vencido de una API externa, límite de rate, datos incompletos en la planilla de origen.
4. **Antes de modificar un workflow en producción, exportarlo** como backup. Lo aprendí rompiendo uno.

## Disco lleno

```bash
du -sh /var/lib/docker/containers/*/*-json.log | sort -h | tail   # logs de Docker más grandes
docker system df                                                   # espacio por imágenes, volúmenes y caché
ls -lh /root/backups_*/                                           # backups locales
```

Los logs de Docker se limpian solos cada 6 horas (`docker-log-cleanup.sh` en cron), y los backups locales rotan a los 7 días.

## Backups

- Revisar los logs de los backups nocturnos:
  ```bash
  tail -5 /root/backups_supabase/backup.log   # tiene que terminar en "backup OK"
  tail -5 /root/backups_n8n/backup.log
  ```
- Ver los backups en Backblaze (descifrados por rclone): `rclone ls b2crypt:`
- Para restaurar: [backups.md → Restore](backups.md#restore-cómo-se-recupera-una-base).
