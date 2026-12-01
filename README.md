# Infraestructura de producción en un VPS

Administración de punta a punta del servidor que sostiene las automatizaciones, bases de datos e integraciones de **Berta**, una agencia de marketing de Leones, Córdoba, con unos 30 clientes activos. Está en producción desde **marzo de 2026**, con tráfico y usuarios reales.

> **Mi rol:** soy el único administrador. Despliegue de servicios, backups, seguridad, resolución de incidentes y documentación.

| | |
|---|---|
| **Proveedor** | Contabo (VPS) |
| **Sistema operativo** | Ubuntu 24.04 LTS |
| **Recursos** | 4 vCPU · 7,8 GB RAM + 4 GB swap · 145 GB de disco (35 % en uso) |
| **Contenedores** | Docker (modo Swarm), gestionado con EasyPanel |
| **Servicios principales** | n8n 2.11 · Supabase self-hosted (PostgreSQL 15) · Traefik 3.6 |
| **Workflows de n8n activos** | 18 |
| **Backups** | Diarios, verificados y cifrados, a Backblaze B2 |
| **Última auditoría** | 30/11/2026 ([informe](docs/mantenimiento/2026-11-auditoria-y-endurecimiento.md)) |

---

## Arquitectura

```mermaid
flowchart LR
    U(("Internet")) -->|"22 · 80 · 443"| FW

    subgraph VPS["VPS · Ubuntu 24.04 · Docker Swarm"]
        FW["UFW + DOCKER-USER<br/>firewall"]
        RP["Traefik<br/>reverse proxy + TLS"]
        EP["EasyPanel<br/>gestión"]
        N8N["n8n<br/>(SQLite)"]
        subgraph SUPA["Supabase self-hosted"]
            KONG["Kong<br/>API gateway"]
            DB[("PostgreSQL 15")]
            REST["PostgREST · Auth<br/>Realtime · Storage"]
        end
        ND["Netdata<br/>(solo localhost)"]
        FW --> RP
        RP --> N8N
        RP --> KONG
        RP --> EP
        KONG --> REST --> DB
        N8N --> KONG
    end

    N8N -->|API| YC["WhatsApp Business API<br/>(YCloud)"]
    N8N -->|API| ZOHO["Zoho Books"]
    N8N -->|API| META["Meta Graph API"]
    N8N -->|API| GOOG["Google Workspace"]
    VERCEL["Dashboard web<br/>(Vercel)"] -->|"HTTPS + RLS"| RP
    DB -.->|"backup cifrado"| B2[("Backblaze B2")]
    N8N -.->|"backup cifrado"| B2
```

**Cómo fluye una petición:** solo están abiertos tres puertos (SSH, HTTP y HTTPS). Todo el tráfico web entra por **Traefik**, que termina TLS y lo enruta al contenedor que corresponde según el dominio. **PostgreSQL no tiene ningún puerto publicado**: solo se llega a él desde la red interna de Docker, a través de Kong y PostgREST, con Row Level Security. El dashboard de métricas, en Vercel, consume esa API.

| Componente | Imagen | Función |
|------------|--------|---------|
| Traefik | `traefik:3.6.7` | Reverse proxy, TLS con Let's Encrypt |
| EasyPanel | `easypanel/easypanel` | Despliegues, dominios y servicios sobre Docker Swarm |
| n8n | `n8nio/n8n:2.11.1` | Automatizaciones (datos en SQLite dentro de su volumen) |
| Supabase | 13 contenedores: `supabase/postgres:15.8`, `kong:2.8`, `postgrest:v14`, `gotrue`, `realtime`, `storage-api`, `studio`, `logflare`, `supavisor`… | Backend de la plataforma de métricas |
| Netdata | servicio del sistema | Métricas de CPU, memoria, disco y red, solo accesible por túnel SSH |

---

## Qué corre en el servidor

| Servicio | Para qué |
|----------|----------|
| [Generación de remitos](https://github.com/rami-fresia/automatizacion-remitos) | ~29 remitos por mes en Zoho Books, sin carga manual |
| [Cobranza por WhatsApp](https://github.com/rami-fresia/automatizacion-cobranzas-whatsapp) | ~115 recordatorios por mes con el PDF del remito |
| [Métricas de Instagram](https://github.com/rami-fresia/instagram-metrics) | 24 cuentas sincronizadas a diario + informe online por cliente |
| Informes mensuales | Envío del link al informe de cada cliente por WhatsApp |

En conjunto, estas automatizaciones liberan unas **6 horas por mes** de trabajo administrativo.

---

## Documentación

| Documento | Contenido |
|-----------|-----------|
| [Backups](docs/backups.md) | Qué se respalda, cómo se verifica, cómo se cifra y cómo se restaura |
| [Seguridad](docs/seguridad.md) | Medidas implementadas (con el comando para verificar cada una), riesgos aceptados y pendientes |
| [Runbook](docs/runbook.md) | Chequeos de salud y qué hacer ante cada tipo de falla |
| [Scripts](scripts/) | Scripts de backup comentados línea por línea |

### Incidentes resueltos

Cada informe cuenta qué pasó, cómo lo diagnostiqué, cómo lo resolví y qué cambié después.

| Fecha | Incidente | Severidad |
|-------|-----------|-----------|
| Jul 2026 | [Caída total por presión de memoria](docs/incidentes/2026-07-caida-por-memoria.md): OOM, recuperación de PostgreSQL por WAL sin pérdida de datos, orden de arranque de Supabase | Alta |
| Ago 2026 | [Número de WhatsApp restringido](docs/incidentes/2026-08-whatsapp-numero-restringido.md): migración de una integración no oficial a la API oficial | Media |
| Oct 2026 | [Sin acceso al panel por falla de 2FA](docs/incidentes/2026-10-bloqueo-acceso-panel.md): recuperación por SSH sin cortar el servicio | Baja |

### Mantenimiento

| Fecha | Tarea |
|-------|-------|
| Nov 2026 | [Baja de una instalación de Supabase abandonada](docs/mantenimiento/2026-11-baja-crm-abandonado.md) |
| Nov 2026 | [Auditoría de seguridad y endurecimiento](docs/mantenimiento/2026-11-auditoria-y-endurecimiento.md): verificación del firewall frente a Docker, baja de servicios sin uso (uno con acceso web público a una base) y cifrado de los backups |

---

## Decisiones técnicas

| Decisión | Alternativa descartada | Por qué |
|----------|------------------------|---------|
| **Self-hosted en un VPS** | n8n Cloud y Supabase Cloud | Costo fijo en lugar de cobro por ejecución, y control total sobre los datos de los clientes |
| **EasyPanel** | Docker Compose a mano | Despliegues desde plantillas, dominios y SSL automáticos: menos configuración que mantener para un solo administrador |
| **Backups cifrados en otro proveedor** | Copias en el mismo VPS / sin cifrar | Un backup en el mismo servidor no sobrevive a su pérdida, y uno sin cifrar expone los datos si se filtra el acceso al bucket |
| **Scripts propios de backup** | Backup integrado del panel | Verificación explícita de cada paso (integridad, contenido, copia remota) y control total de qué se respalda |
| **API oficial de WhatsApp (YCloud)** | Evolution API (no oficial) | La no oficial hizo que restringieran el número. La oficial cuesta ~USD 4 por mes y cumple las políticas de Meta |
| **Alertas por mail** | Alertas por WhatsApp | Si falla el canal de WhatsApp, una alerta por WhatsApp no llega nunca |

---

## Próximos pasos

- [x] Firewall verificado frente a Docker (`DOCKER-USER`)
- [x] SSH solo con clave + fail2ban + parches automáticos
- [x] Baja de servicios sin uso
- [x] Backups cifrados del lado del cliente
- [ ] Monitoreo externo con alertas desde mi [homelab](https://github.com/rami-fresia/homelab) (Uptime Kuma)
- [ ] Alertas de backup fallido
- [ ] Prueba de restore desde el remoto cifrado
- [ ] Usuario con `sudo` en lugar de root
- [ ] Auditoría con Lynis

Detalle y prioridades en [seguridad.md](docs/seguridad.md#pendiente).

---

## Sobre este repositorio

Documenta infraestructura real con fines de portfolio. **No contiene IPs, dominios, credenciales ni datos de clientes.** Los comandos usan marcadores como `<contenedor>` o `<bucket>` en lugar de los valores reales.
