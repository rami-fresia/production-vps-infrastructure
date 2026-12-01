# Seguridad

Estado real de la seguridad del servidor, verificado con comandos el 30/11/2026 ([auditoría](mantenimiento/2026-11-auditoria-y-endurecimiento.md)).

## Implementado

### Red y exposición

| Medida | Detalle | Cómo se verifica |
|--------|---------|------------------|
| **Firewall** | UFW con política `deny` para todo lo entrante; solo abre 22 (SSH), 80 y 443 (Traefik) | `ufw status verbose` |
| **Docker no saltea el firewall** | Docker publica puertos con reglas de iptables que se evalúan antes que UFW. El puerto del panel (3000) se bloquea en la cadena `DOCKER-USER` con `conntrack --ctorigdstport`, persistido en `/etc/ufw/after.rules` | `iptables -S DOCKER-USER` + `Test-NetConnection` desde afuera |
| **TLS en todo lo expuesto** | Traefik como reverse proxy con certificados de Let's Encrypt renovados automáticamente | — |
| **Bases de datos no expuestas** | PostgreSQL solo es accesible desde la red interna de Docker; ningún puerto publicado | `ss -tlnp` |
| **Monitoreo solo local** | Netdata escucha en `127.0.0.1`, no expuesto | `ss -tlnp` |
| **Superficie mínima** | Eliminados o apagados los servicios sin uso, incluido un cliente web de la base que estaba publicado | `docker ps` |

### Acceso

| Medida | Detalle | Cómo se verifica |
|--------|---------|------------------|
| **SSH solo con clave** | `PasswordAuthentication no`. Root solo puede entrar con clave (`PermitRootLogin without-password`) | `sshd -T` |
| **fail2ban** | Activo contra fuerza bruta | `systemctl is-active fail2ban` |
| **2FA** | En el panel del proveedor de hosting, con códigos de recuperación en el gestor de contraseñas | — |
| **Más de una vía de acceso** | Panel web y SSH independientes ([por qué importa](incidentes/2026-10-bloqueo-acceso-panel.md)) | — |
| **Prompt de root en rojo** | Recordatorio visual de que se está operando como root en producción | — |

### Datos y secretos

| Medida | Detalle |
|--------|---------|
| **Backups cifrados** | `rclone crypt`: los datos se cifran en el servidor antes de subir a Backblaze ([backups.md](backups.md#cifrado)) |
| **Supabase asegurado** | Secreto JWT propio rotado (venía con el de demo), keys regeneradas y Row Level Security en todas las tablas ([instagram-metrics](https://github.com/rami-fresia/instagram-metrics)) |
| **Gestión de secretos** | Credenciales en un gestor de contraseñas y en el gestor cifrado de n8n. Nunca en repositorios ni en el historial de bash |
| **Limpieza de accesos personales** | Saqué del servidor los tokens personales (GitHub, Supabase, Vercel); está en curso la transferencia de las cuentas a nombre de la empresa |

### Sistema

| Medida | Detalle | Cómo se verifica |
|--------|---------|------------------|
| **Parches de seguridad automáticos** | `unattended-upgrades` activo | `systemctl is-active unattended-upgrades` |
| **Alertas de error** | Los Error Workflows de n8n avisan por mail, un canal independiente de lo que se monitorea | — |

## Riesgos aceptados

| Riesgo | Por qué se acepta |
|--------|-------------------|
| El panel se usa por IP con un certificado autofirmado (el navegador avisa "No es seguro") | El tráfico va cifrado. Darle un dominio con certificado válido implica tocar el DNS de la empresa; queda como mejora futura |

## Pendiente

Ordenado por prioridad:

1. **Monitoreo externo** con Uptime Kuma desde mi [homelab](https://github.com/rami-fresia/homelab): disponibilidad de los servicios, puerto SSH y vencimiento de certificados, con alertas. Netdata vigila desde adentro, pero si el servidor se cae, Netdata se cae con él.
2. **Alertas de backup fallido**, integradas con el monitoreo externo.
3. **Prueba de restore desde el remoto cifrado.**
4. **Usuario administrador con `sudo`** en lugar de entrar como root, con `PermitRootLogin no`. Se prueba con una segunda sesión abierta para no quedar afuera.
5. **Aplicar las actualizaciones pendientes** (~80 paquetes que no son de seguridad) en una ventana de mantenimiento, porque pueden reiniciar Docker.
6. **Borrar definitivamente** el PostgreSQL y el Redis ya detenidos, y los backups viejos sin cifrar.
7. **Auditoría con Lynis**, para tener un puntaje de base y medir las mejoras.
