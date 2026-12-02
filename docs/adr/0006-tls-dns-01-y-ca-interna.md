# ADR-0006 · TLS con DNS-01 wildcard y CA interna de respaldo

- **Estado:** aceptada
- **Fecha:** 2026-02-04
- **Decisores:** Alumno

## Contexto

Los servicios usan nombres internos (`cloud.empresa.local`, `app.empresa.local`,
`status.empresa.local`). El reto HTTP-01 de Let's Encrypt exige exponer el puerto 80 y un dominio
público resoluble, lo que no encaja con un laboratorio interno.

## Decisión

Emitiremos un certificado **wildcard `*.empresa.local` por DNS-01** (proveedor con API) cuando el
dominio esté delegado. Si no lo está, se usará una **CA interna** y se distribuirá su raíz por GPO a
los clientes Windows (y manualmente en Linux).

## Alternativas consideradas

| Alternativa | Pros | Contras | Motivo de descarte |
|-------------|------|---------|--------------------|
| HTTP-01 | Sencillo, sin token DNS | Requiere puerto 80 público y dominio real | No viable en interno |
| Autofirmado por servicio | Sin dependencias | Avisos en navegador y mantenimiento por servicio | Mala experiencia |
| CA interna únicamente | Sin dependencia externa | Hay que distribuir y renovar la raíz | Solo como respaldo |
| mkcert en cada equipo | Rápido en desarrollo | No escala ni es auditable | No es producción |

## Consecuencias

### Positivas
- Un solo certificado cubre todos los nombres internos.
- Renovación automática gestionada por el proxy.
- La CA interna permite un laboratorio 100 % offline.

### Negativas / riesgos
- Hay que custodiar el token de la API DNS (secreto crítico).
- La CA interna obliga a renovar y redistribuir la raíz; si se olvida, aparecen avisos.
- El certificado wildcard no cubre subdominios de tercer nivel sin SAN adicional.

### Neutras
- Se monitoriza la caducidad con alerta a 21 y 7 días.

## Seguimiento

- Revisión: anual o si cambia el proveedor DNS.
- Métrica: 0 avisos de certificado en los clientes del dominio.
