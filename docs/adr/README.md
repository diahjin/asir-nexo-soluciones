# Architecture Decision Records (ADR)

Registro de las decisiones de arquitectura del proyecto: contexto, alternativas evaluadas,
decisión tomada y consecuencias. Se escriben **cuando se decide**, no después, y no se modifican:
si una decisión cambia, se crea un ADR nuevo que sustituye al anterior.

| ADR | Decisión | Estado | Fecha |
|-----|----------|:------:|-------|
| [0000](0000-plantilla.md) | Plantilla | — | — |
| [0001](0001-proxmox-como-hipervisor.md) | Proxmox VE como hipervisor | ✅ Aceptada | 2026-01-20 |
| [0002](0002-samba-ad-en-lugar-de-windows-ad.md) | Samba AD en lugar de Windows Server AD | ✅ Aceptada | 2026-01-22 |
| [0003](0003-dhcp-separado-del-dc.md) | DHCP separado del controlador de dominio | ✅ Aceptada | 2026-01-26 |
| [0004](0004-reverse-proxy-en-dmz.md) | Reverse proxy en la DMZ | ✅ Aceptada | 2026-01-28 |
| [0005](0005-docker-compose-frente-a-kubernetes.md) | Aplicaciones en Docker Compose | ✅ Aceptada | 2026-02-02 |
| [0006](0006-tls-dns-01-y-ca-interna.md) | TLS con DNS-01 wildcard y CA interna de respaldo | ✅ Aceptada | 2026-02-04 |
| [0007](0007-pbs-y-restic-para-copias.md) | Backup en capas: PBS + restic (3-2-1-1-0) | ✅ Aceptada | 2026-02-10 |
| [0008](0008-sin-alta-disponibilidad-fase-1.md) | Sin alta disponibilidad en la primera fase | ✅ Aceptada | 2026-02-20 |
| [0009](0009-segmentacion-vlan-y-dmz.md) | Segmentación por VLAN y DMZ dedicada | ✅ Aceptada | 2026-02-22 |

## Convención

- Nombre: `NNNN-titulo-en-kebab-case.md`.
- Numeración secuencial, sin reutilizar números.
- Estados: `propuesta`, `aceptada`, `rechazada`, `sustituida por ADR-NNNN`.
- Todo cambio de arquitectura en un PR debe incluir su ADR o actualizar el estado del existente.
