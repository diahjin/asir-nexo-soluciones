# Changelog

Formato basado en [Keep a Changelog](https://keepachangelog.com/es-ES/1.1.0/) y versionado
[SemVer](https://semver.org/lang/es/).

## [1.0.0] — 2026-12-02

### Añadido

- Documentación completa del laboratorio: arquitectura, red y segmentación, capacidad,
  Proxmox VE, Debian base, Samba AD, DNS/DHCP, Nextcloud, Docker, NPM, Uptime Kuma, backups,
  firewall, runbook, seguridad, entrega y planificación.
- ADRs 0001–0009 con contexto, alternativas y consecuencias, e índice en `docs/adr/`.
- Scripts de provisión de Samba AD, alta masiva de usuarios, creación de VMs en Proxmox y
  plantilla cloud-init.
- Stacks de Docker Compose para Nextcloud, aplicación web + PostgreSQL, Nginx Proxy Manager y
  Uptime Kuma, con secretos fuera del repositorio y healthchecks.
- Firewall nftables de referencia con política default-deny y NAT de ejemplo.
- Backups en tres capas (PBS, restic y Git) y script de prueba de restauración con informe.
- CI de GitHub Actions: shellcheck, markdownlint, yamllint, validación de compose y gitleaks.
- Guías de contribución y política de seguridad.

### Notas

- Todos los secretos son marcadores (`CAMBIAR_*`); rotar antes de cualquier uso real.
- La alta disponibilidad y el correo corporativo quedan fuera de alcance y documentados como
  evolución.
