# ADR-0008 · Sin alta disponibilidad en la primera fase

- **Estado:** aceptada
- **Fecha:** 2026-02-20
- **Decisores:** Alumno, tutor, cliente ficticio

## Contexto

La alta disponibilidad real de Proxmox requiere al menos tres nodos, almacenamiento replicado (Ceph) y
una red dedicada. El presupuesto del proyecto es de un único equipo y el objetivo formativo es
demostrar operación y recuperación, no clustering.

## Decisión

La primera fase usará **un solo nodo** con RAID1, SAI, PBS y restic, y un **RTO/RPO documentados**.
La HA se registra como evolución en la hoja de ruta.

## Alternativas consideradas

| Alternativa | Pros | Contras | Motivo de descarte |
|-------------|------|---------|--------------------|
| 3 nodos + Ceph | HA real | Coste ×3, complejidad, red 10 GbE | Presupuesto |
| 2 nodos + réplica ZFS | Tolerancia a fallo de nodo | No es HA automática; split-brain | Compromiso futuro |
| Nodo único + backups | Coste mínimo, recuperación probada | Parada total si falla el host | Aceptado con mitigaciones |

## Consecuencias

### Positivas
- Coste contenido y foco en la recuperación, que es lo que se evalúa.
- Menos piezas que pueden fallar de forma silenciosa.
- Los backups y el runbook quedan probados de verdad.

### Negativas / riesgos
- Un fallo del host detiene todo el entorno (SPOF asumido y documentado).
- El RTO depende de la reinstalación y restauración desde PBS.
- No se puede hacer mantenimiento sin ventana de parada.

### Neutras
- Se mitiga con RAID1, SAI con apagado ordenado, PBS en VLAN separada y pruebas trimestrales.

## Seguimiento

- Revisión: al evaluar el segundo nodo (hoja de ruta v1.1).
- Métrica: recuperación completa del entorno en menos de 8 h, medida en el plan de pruebas.
