# Documentación técnica

Índice de capítulos. Se recomienda leer en orden la primera vez; después, usar como referencia
y consultar el [runbook de operación](12-runbook.md) ante cualquier incidencia.

## Capítulos

| # | Documento | Contenido |
|:-:|---|---|
| 01 | [Arquitectura y decisiones](01-arquitectura.md) | Requisitos, capacidad, VLANs, nombres, ADR |
| 02 | [Proxmox VE](02-proxmox.md) | Instalación, storage, bridges, plantillas cloud-init, backups |
| 03 | [Debian base](03-debian-base.md) | Particionado, hardening, usuarios, cuotas, parcheo |
| 04 | [Samba AD DC](04-samba-ad.md) | Provisioning, OUs, grupos, GPO, unión de clientes |
| 05 | [DNS y DHCP](05-dns-dhcp.md) | Zonas, reenvío, reservas, DDNS, relay, verificación |
| 06 | [Nextcloud](06-nextcloud.md) | Despliegue, LDAP/AD, cuotas, TLS, mantenimiento |
| 07 | [Docker: web + BD](07-docker-web-db.md) | Compose, secretos, healthchecks, hardening |
| 08 | [Nginx Proxy Manager](08-nginx-proxy-manager.md) | Proxy hosts, Let's Encrypt DNS-01, CA interna |
| 09 | [Uptime Kuma](09-uptime-kuma.md) | Monitorización, alertas, status page, heartbeat |
| 10 | [Backups y restauración](10-backups.md) | 3-2-1-1-0, PBS, restic, RTO/RPO, pruebas |
| 11 | [Firewall y segmentación](11-firewall.md) | Matriz de reglas, NAT, VPN, nftables |
| 12 | [Runbook de operación](12-runbook.md) | Rutinas, incidentes, cambios, DR |
| 13 | [Seguridad](13-seguridad.md) | Checklist, CIS, TLS, secretos, auditoría |
| 14 | [Entrega y defensa](14-entrega.md) | Entregables, demo, rúbrica, mejoras |
| 15 | [Planificación](15-planificacion.md) | Fases, cronograma, riesgos, costes |

## Referencia

| Documento | Contenido |
|---|---|
| [ADRs](adr/README.md) | Decisiones de arquitectura con contexto, alternativas y consecuencias |
| [Glosario](anexos/glosario.md) | Términos y acrónimos |
| [Preguntas de defensa](anexos/preguntas-defensa.md) | 40 preguntas con respuesta breve |
| [Evidencias](evidencias/README.md) | Capturas y pruebas de aceptación |

## Convenciones

- Los documentos usan encabezados numerados y enlaces relativos; cualquier cambio de
  infraestructura debe actualizar el capítulo afectado y la matriz de
  [firewall](11-firewall.md) si aplica.
- Los comandos se muestran completos y listos para copiar. Los valores sensibles aparecen como
  `CAMBIAR_*`; nunca se incluyen credenciales reales.
- La documentación de una decisión cerrada no se reescribe: se crea un nuevo
  [ADR](adr/README.md).
