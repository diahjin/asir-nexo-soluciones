# Política de seguridad

## Alcance

Este repositorio contiene **configuración e infraestructura como código** para un laboratorio
formativo. Aun así, se aplican prácticas de entorno productivo.

## Versiones soportadas

| Versión | Soporte |
|---------|:-------:|
| 1.x | ✅ |

## Cómo reportar una vulnerabilidad

**No abras un issue público** si el hallazgo implica riesgo. Envía un correo a
`seguridad@empresa.local` (dirección ficticia del proyecto) con:

- Descripción del problema y componente afectado.
- Pasos para reproducirlo.
- Impacto estimado.
- Propuesta de mitigación, si la tienes.

Recibirás respuesta en un plazo orientativo de 72 horas y se coordinará la divulgación responsable
tras aplicar la corrección.

## Buenas prácticas obligatorias

1. **Nunca** subir secretos: claves, tokens, certificados ni ficheros `.env` reales.
2. Usar marcadores evidentemente ficticios (`CAMBIAR_*`, `CambiarEsto123!`) y documentarlo.
3. Los scripts destructivos deben pedir confirmación explícita.
4. Mantener dependencias actualizadas; imágenes Docker con etiqueta fija y revisión mensual.
5. Aplicar mínimo privilegio en usuarios, grupos, `sudo`, contenedores y reglas de firewall.
6. TLS obligatorio en cualquier servicio publicado fuera de la red de gestión.

## Checklist antes de publicar el repositorio

- [ ] `git grep -nEi '(password|passwd|secret|token|api[_-]?key)\s*='` sin valores reales.
- [ ] `.env`, `secrets/` y certificados fuera del índice (`git status --ignored`).
- [ ] Historial revisado (`git log -p`) por si se filtró algo en commits anteriores.
- [ ] Datos de la empresa y de las personas son ficticios.
- [ ] Gitleaks en verde (job `secrets` del CI).

## Deuda de seguridad conocida

| Elemento | Riesgo | Plan |
|----------|--------|------|
| Un solo DC | Alto | DC secundario |
| MFA solo en VPN/administración | Medio | SSO con Keycloak + TOTP |
| Sin SIEM | Medio | rsyslog central + Loki (evolución) |
