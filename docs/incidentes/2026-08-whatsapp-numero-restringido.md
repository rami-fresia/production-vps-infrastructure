# Incidente: número de WhatsApp restringido por integración no oficial

| | |
|---|---|
| **Fecha** | Agosto de 2026 |
| **Severidad** | Media: los recordatorios de cobranza no llegaban a clientes nuevos |
| **Impacto** | Mensajes en `PENDING` que nunca se entregaban, con el log diciendo que estaba todo bien |
| **Resolución** | Migración a la API oficial (WhatsApp Business Cloud API vía YCloud) |

## Resumen

Las automatizaciones mandaban WhatsApp con **Evolution API**, una integración no oficial que conecta el número como si fuera un dispositivo vinculado más. Al mandar en volumen, WhatsApp restringió el número por mensajería masiva: los mensajes a chats nuevos quedaban en `PENDING` y nunca se entregaban.

## Diagnóstico

1. Consulté el estado real de cada mensaje en la base de Evolution API (pendiente vs. entregado) en lugar de confiar en el log del workflow, que escribía `enviado_ok` como texto fijo.
2. Probé con sesiones nuevas para descartar un problema de conexión de la instancia.
3. Confirmé la causa con el aviso de restricción en el teléfono.

## Resolución

- Migración a la **WhatsApp Business Cloud API** a través de **YCloud** (BSP oficial de Meta), en modo **Coexistence**: el mismo número sigue funcionando en la app del celular y en la API.
- Seis plantillas de mensaje creadas y aprobadas por Meta.
- Verificación de empresa en Meta Business.
- Workflows de n8n reescritos para usar la API HTTP de YCloud.
- Evolution API dada de baja del servidor.

## Qué cambió

- **El log refleja la entrega real:** el estado se toma del proveedor (enviado, entregado, leído, fallido), no de lo que el workflow cree que hizo.
- **Las alertas no viajan por el canal que falla:** los errores avisan por mail, no por WhatsApp.
- **Resultado:** 0 mensajes fallidos desde la migración.

Detalle del workflow en [automatizacion-cobranzas-whatsapp](https://github.com/rami-fresia/automatizacion-cobranzas-whatsapp).
