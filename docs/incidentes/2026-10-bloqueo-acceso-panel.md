# Incidente: sin acceso al panel de administración por falla de 2FA

| | |
|---|---|
| **Fecha** | Octubre de 2026 |
| **Severidad** | Baja: los servicios nunca dejaron de funcionar |
| **Impacto** | Sin acceso a la interfaz web de EasyPanel para administrar despliegues |
| **Resolución** | Reseteo de credenciales desde el servidor por SSH |

## Resumen

Durante la migración de las cuentas del servidor a cuentas de la empresa, falló la verificación en dos pasos al querer entrar a la interfaz web de EasyPanel. Los servicios seguían en línea, pero sin el panel no se podía administrar nada desde la web.

## Resolución

El acceso por **SSH** seguía funcionando, que es un canal independiente del panel web. Desde ahí reseteé la contraseña de EasyPanel con su comando de mantenimiento, que corre dentro de su propio contenedor de Docker:

```bash
docker run --rm -it \
  -v /etc/easypanel:/etc/easypanel \
  -v /var/run/docker.sock:/var/run/docker.sock:ro \
  easypanel/easypanel reset-password
```

Con eso recuperé el acceso sin tocar ningún servicio en producción.

## Qué aprendí

- **Tener más de una vía de acceso** (panel web y SSH) evita que un problema de autenticación se convierta en un bloqueo total.
- **Códigos de recuperación del 2FA** guardados en un gestor de contraseñas (Bitwarden).
- **Las cuentas de infraestructura no deben estar a nombre personal:** inicié la transferencia de titularidad del VPS a la empresa y saqué del servidor los tokens personales (GitHub, Supabase, Vercel) que tenía guardados ahí.
