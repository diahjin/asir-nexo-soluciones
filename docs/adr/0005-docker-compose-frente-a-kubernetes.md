# ADR-0005 · Aplicaciones en Docker Compose

- **Estado:** aceptada
- **Fecha:** 2026-02-02
- **Decisores:** Alumno

## Contexto

Hay que desplegar la aplicación web con PostgreSQL, Nextcloud, el reverse proxy y la monitorización.
La escala es de 18 usuarios y el equipo es una persona. Se valora usar Kubernetes «porque es lo que
se usa en producción».

## Decisión

Usaremos **Docker + Docker Compose** con un fichero por stack, secretos montados como ficheros,
healthchecks, límites de recursos y volúmenes persistentes.

## Alternativas consideradas

| Alternativa | Pros | Contras | Motivo de descarte |
|-------------|------|---------|--------------------|
| Kubernetes (k3s) | Escalado, ecosistema, auto-reparación | Complejidad operativa y curva de aprendizaje | Sobredimensionado |
| Podman + Quadlet | Sin daemon, integración systemd | Menos ejemplos y ecosistema | Madurez del equipo |
| Instalación nativa (apt) | Sencilla | Dependencias del sistema, upgrades delicados | Aislamiento |
| Docker Swarm | Sencillo | Ecosistema en declive | Futuro incierto |

## Consecuencias

### Positivas
- Reproducible, legible y versionado en Git.
- Aislamiento de dependencias y actualizaciones por imagen.
- Migración futura a k3s sin rediseñar las imágenes.

### Negativas / riesgos
- Sin autoescalado ni auto-reparación multi-nodo.
- Exige disciplina con los backups de volúmenes y bases de datos.

### Neutras
- Se fijan versiones de imagen para evitar sorpresas en los despliegues.

## Seguimiento

- Revisión: si se superan 10 servicios o se requiere alta disponibilidad.
- Métrica: desplegar un servicio nuevo en menos de 30 min.
