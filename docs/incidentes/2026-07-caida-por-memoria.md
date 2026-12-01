# Incidente: caída total del servidor por presión de memoria

| | |
|---|---|
| **Fecha** | Julio de 2026 |
| **Severidad** | Alta: caída total (n8n y Supabase fuera de servicio) |
| **Impacto** | Automatizaciones y dashboard de métricas sin servicio hasta el reinicio |
| **Pérdida de datos** | Ninguna |

## Resumen

El servidor dejó de responder: n8n y Supabase estaban caídos. La causa fue **presión de memoria**: quedaba ~1 GB libre de 7,8 GB y el kernel empezó a matar procesos (OOM). Después de reiniciar el VPS, PostgreSQL se recuperó solo con el WAL, sin pérdida de datos. Supabase tardó en volver por un problema de **orden de arranque** de sus contenedores.

## Línea de tiempo

1. **Detección:** las automatizaciones dejan de responder y el dashboard no carga.
2. **Diagnóstico por SSH:** memoria disponible ~1 GB de 7,8 GB. En los logs aparecen señales de OOM (el kernel matando procesos por falta de memoria).
3. **Mitigación:** reinicio del VPS desde el panel de Contabo, porque el sistema estaba demasiado cargado para operar con normalidad.
4. **Recuperación de PostgreSQL:** al arrancar después de un apagado no limpio, Postgres reprodujo el WAL (*write-ahead log*) y quedó consistente. Sin pérdida de datos.
5. **Segundo problema, Supabase no levanta:** el deploy fallaba porque el contenedor `analytics` (Logflare, hecho en Elixir/Erlang) tardaba en arrancar más de lo que permitía el *healthcheck* de Docker. Los servicios que dependen de él (`meta`, `studio`) fallaban en cadena.
6. **Resolución:** un segundo redeploy, con `analytics` ya "caliente" del intento anterior, levantó todo el stack.
7. **Ruido posterior:** Supabase Studio entró en un bucle de reinicios porque el endpoint `run-lints` daba timeout contra Kong (el API gateway). No era falta de recursos; se estabilizó solo cuando terminó de arrancar todo el stack.

## Diagnóstico: comandos útiles

```bash
free -h                              # memoria y swap disponibles
docker stats --no-stream             # consumo de RAM por contenedor
dmesg -T | grep -i -E "oom|killed"   # procesos que mató el kernel
journalctl -k --since "1 hour ago"   # logs del kernel
docker ps -a                         # contenedores caídos o reiniciando
docker logs --tail 100 <contenedor>  # por qué no levanta un servicio
```

## Causa raíz

- **Memoria:** 8 GB compartidos entre n8n, Supabase self-hosted y otros servicios. Cada instancia de Supabase levanta más de 10 contenedores (Postgres, Kong, GoTrue, PostgREST, Realtime, Storage, Studio, Logflare…), y en ese momento corría más de una, así que la memoria se fue acumulando hasta quedarse sin margen.
- **Arranque:** el healthcheck de `analytics` no le daba tiempo suficiente para arrancar después de un reinicio en frío.

## Qué aprendí y qué cambió

- **Backups externos diarios:** después de esto armé los respaldos automáticos a Backblaze B2 (ver [backups.md](../backups.md)). El WAL salvó los datos esa vez, pero no hay que depender de eso.
- **Menos servicios corriendo:** di de baja una instalación de Supabase abandonada ([detalle](../mantenimiento/2026-11-baja-crm-abandonado.md)) y otros servicios sin uso ([auditoría](../mantenimiento/2026-11-auditoria-y-endurecimiento.md)). Hoy quedan ~4,9 GB de RAM disponibles.
- **Monitoreo:** Netdata instalado en el servidor (solo accesible localmente). Pendiente: monitoreo externo con alertas, para enterarme antes de que el servicio se caiga ([seguridad.md](../seguridad.md#pendiente)).
