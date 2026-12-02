# ADR-0001 · Proxmox VE como hipervisor

- **Estado:** aceptada
- **Fecha:** 2026-01-20
- **Decisores:** Alumno (responsable de sistemas), tutor

## Contexto

Hay que virtualizar siete servidores (firewall, AD, DHCP, ficheros, aplicaciones, monitorización y
proxy) en un único equipo físico con 32–64 GB de RAM. El presupuesto de licencias es cero y el
proyecto lo mantiene una sola persona, por lo que la simplicidad operativa pesa tanto como las
prestaciones.

## Decisión

Usaremos **Proxmox VE 8.x** como hipervisor, con ZFS en espejo para las imágenes de disco y
**Proxmox Backup Server (PBS)** en la VLAN de backup para las copias de VM.

## Alternativas consideradas

| Alternativa | Pros | Contras | Motivo de descarte |
|-------------|------|---------|--------------------|
| VMware ESXi | Madurez, ecosistema | Licencias; fin de la versión gratuita | Coste |
| Hyper-V Server | Integración Windows | EOL de la edición gratuita; menos cómodo en Linux | Hoja de ruta del producto |
| XCP-ng | Open source, Xen | Menor integración con ZFS/LXC; comunidad más pequeña | Ecosistema |
| KVM + libvirt manual | Control total | Sin interfaz, mantenimiento alto | No sostenible para una persona |

## Consecuencias

### Positivas
- Interfaz web, snapshots, consola serie, API y backups integrados.
- KVM para sistemas completos y LXC para servicios ligeros.
- PBS deduplica y verifica los backups de VM de forma nativa.
- Documentación y comunidad amplias; adecuado para el ciclo ASIR.

### Negativas / riesgos
- Un solo nodo es un punto único de fallo. Se mitiga con PBS + restic y runbook de recuperación.
- El repositorio `no-subscription` no incluye soporte comercial.
- Requiere aprender la CLI (`qm`, `pvesh`), aunque es estable.

### Neutras
- La alta disponibilidad con Ceph queda fuera de alcance y documentada como evolución.

## Seguimiento

- Revisión: al evaluar un segundo nodo (mejora futura).
- Métrica: restaurar una VM desde PBS en menos de 1 h.
