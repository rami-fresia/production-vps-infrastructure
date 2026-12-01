# Mantenimiento: baja de una instalación abandonada

| | |
|---|---|
| **Fecha** | 18 de noviembre de 2026 |
| **Tipo** | Limpieza / reducción de superficie |
| **Impacto en producción** | Ninguno |

## Contexto

En el servidor seguía corriendo una instalación de Supabase (levantada con Supabase CLI) que pertenecía a una versión vieja del CRM comercial. Revisando la infraestructura confirmé que el CRM real (frontend en Vercel) ya usaba **Supabase Cloud** y que esta instalación no la usaba nada.

## Por qué darla de baja

- **Recursos:** un stack de Supabase son más de 10 contenedores consumiendo RAM en un servidor que ya tuvo [una caída por presión de memoria](../incidentes/2026-07-caida-por-memoria.md).
- **Seguridad:** un servicio que nadie usa ni actualiza es superficie de ataque sin beneficio.
- **Claridad:** menos cosas corriendo, más fácil entender y documentar el servidor.

## Procedimiento

1. **Verificar que no tiene uso:** confirmar que el frontend del CRM apunta a Supabase Cloud y no a esta instancia.
2. **Apagar primero, borrar después:** detener los contenedores y esperar para confirmar que nada se rompía.
3. **Borrar por completo:** contenedores, volúmenes y red de Docker de esa instalación.
4. **Conservar el código:** el código del proyecto se mantiene; solo se eliminó la infraestructura.

```bash
docker ps -a --filter "name=<proyecto>"         # identificar los contenedores del stack
docker stop $(docker ps -q --filter "name=<proyecto>")
# período de observación: nada dependía de la instancia
docker rm $(docker ps -aq --filter "name=<proyecto>")
docker volume ls --filter "name=<proyecto>"     # revisar antes de borrar volúmenes
docker volume rm <volúmenes del proyecto>
docker network rm <red del proyecto>
```
