# 14 · Entrega, demostración y evaluación

## 1. Entregables

| # | Entregable | Formato | Ubicación |
|---:|---|---|---|
| 1 | Memoria del proyecto | Markdown/PDF | `README.md` + `docs/` |
| 2 | Arquitectura y plan de red | Diagrama + tablas | `docs/01-arquitectura.md` |
| 3 | Procedimientos de implantación | Markdown con comandos | `docs/02`–`docs/11` |
| 4 | Configuraciones reales | Ficheros | `infra/` |
| 5 | Scripts de automatización | Bash comentado | `infra/**/*.sh` |
| 6 | Plan de backups y pruebas | Markdown + evidencias | `docs/10-backups.md`, `docs/evidencias/` |
| 7 | Runbook | Markdown | `docs/12-runbook.md` |
| 8 | Plan de seguridad | Markdown | `docs/13-seguridad.md` |
| 9 | Repositorio Git con historial | GitHub | URL del repositorio |
| 10 | Demostración en vivo | 20 min | Guion §3 |

### 1.1 Evidencias mínimas

- Captura de Proxmox con las VMs encendidas y el estado de los storages.
- `samba-tool domain level show` y listado de OUs/grupos.
- Login de un usuario de AD en Windows y en Linux.
- Nextcloud con un fichero subido y la cuota visible.
- `docker compose ps` con healthchecks en verde.
- Navegador con candado válido en `cloud.empresa.local` y `app.empresa.local`.
- Panel de Uptime Kuma con monitores UP y una alerta de prueba.
- Informe de `restore-test.sh` firmado.
- Prueba de firewall: `nc` fallando desde VLAN 30 a backup/MGMT.

> Las capturas van en `docs/evidencias/` con nombres `NN-descripcion.png`. No incluir contraseñas, tokens ni IPs públicas reales.

## 2. Estructura de la memoria

1. Portada (título, autor, tutor, curso, fecha).
2. Índice.
3. Resumen ejecutivo (1 página).
4. Contexto y requisitos.
5. Arquitectura y decisiones (ADR).
6. Implantación paso a paso (referencia a docs).
7. Pruebas y resultados (tabla de aceptación).
8. Backup y recuperación (RTO/RPO medidos).
9. Seguridad y segmentación.
10. Operación y runbook.
11. Conclusiones y mejoras.
12. Anexos: glosario, comandos, bibliografía.

> La memoria no debe repetir los documentos: los referencia. El tribunal valora criterio, no volumen.

## 3. Guion de demostración (20 minutos)

| Min | Acción | Qué demuestra |
|---:|---|---|
| 0–2 | Diagrama y resumen del alcance | Visión global |
| 2–5 | Proxmox: VMs, storages, backup reciente | Virtualización y backup |
| 5–8 | AD: alta de usuario, login en Windows y Linux | Identidad centralizada |
| 8–10 | DNS/DHCP: `ipconfig /all`, `dig`, reserva | Servicios de red |
| 10–12 | Nextcloud: login con la cuenta nueva, cuota, fichero | Colaboración |
| 12–14 | Docker: `compose ps`, healthcheck, app con BD | Contenedores y datos |
| 14–16 | NPM: candado, certificado, HSTS | Publicación segura |
| 16–18 | Kuma: monitores, apagar un servicio y ver la alerta | Monitorización |
| 18–19 | Firewall: `nc` bloqueado desde cliente | Segmentación |
| 19–20 | Restauración de un fichero o BD | Recuperación real |

### 3.1 Plan B

Si falla la red o un servicio:

- Tener capturas y vídeos de las pruebas en `docs/evidencias/`.
- Tener el informe de restauración firmado.
- Explicar el fallo y el procedimiento de diagnóstico: demuestra más que una demo perfecta.

## 4. Mapa de evaluación

| Criterio típico | Evidencia en el repositorio |
|---|---|
| Diseño de la solución | `docs/01`, ADR, diagramas |
| Instalación y configuración | `docs/02`–`docs/11`, `infra/` |
| Gestión de usuarios y permisos | `docs/03`, `docs/04`, scripts |
| Servicios de red | `docs/05`, `infra/dns-dhcp/` |
| Servicios de aplicación | `docs/06`, `docs/07`, compose |
| Seguridad | `docs/11`, `docs/13`, matriz de firewall |
| Copias y recuperación | `docs/10`, `infra/backup/`, evidencias |
| Monitorización | `docs/09`, `infra/docker/monitorizacion/` |
| Documentación | README, docs, runbook |
| Autonomía y criterio | ADR, problemas típicos, decisiones justificadas |
| Presentación | Guion §3, memoria estructurada |

### 4.1 Preguntas que probablemente harán

Ver [`docs/anexos/preguntas-defensa.md`](anexos/preguntas-defensa.md). Las cinco más habituales:

1. ¿Qué pasa si cae el DC? ¿Cuánto tardas en recuperarlo?
2. ¿Por qué Samba y no Windows Server?
3. ¿Cómo justificas las VLANs y las reglas del firewall?
4. ¿Has restaurado de verdad? ¿Cuánto tardaste?
5. ¿Qué harías con 3 nodos y presupuesto para HA?

## 5. Mejoras y hoja de ruta

| Prioridad | Mejora | Beneficio | Esfuerzo |
|---|---|---|---|
| Alta | Segundo DC (`srv-dc02`) | Continuidad de autenticación | M |
| Alta | PBS offsite automático | Protección ante pérdida de sede | M |
| Alta | MFA en VPN y jump host | Reduce riesgo de credenciales | S |
| Media | HA con 3 nodos + Ceph | Sin parada por fallo de host | L |
| Media | Ansible para configuración | Reproducibilidad y deriva cero | M |
| Media | Authelia/Authentik delante de paneles | SSO + MFA | M |
| Media | Suricata/IDS en el firewall | Detección de tráfico anómalo | M |
| Baja | SSO en Nextcloud con SAML/OIDC | Mejor experiencia | S |
| Baja | Métricas con Prometheus + Grafana | Capacidad y tendencias | M |
| Baja | Terraform/Proxmox provider | Infraestructura como código | L |

## 6. Publicación en GitHub

```bash
git init
git add .
git commit -m "feat: laboratorio ASIR completo (Proxmox, AD, DNS/DHCP, Nextcloud, Docker, NPM, Kuma, backups, firewall)"
git branch -M main
git remote add origin https://github.com/<usuario>/lab-asir-pyme.git
git push -u origin main
```

Antes de publicar:

```bash
# 1. Verificar que no hay secretos
grep -rInE '(password|passwd|secret|token|api[_-]?key)\s*[:=]\s*[^" ]{6,}' . --include='*.md' --include='*.yml' --include='*.sh' | grep -v CAMBIAR | head

# 2. Revisar el diff
git status
git diff --cached --stat

# 3. Escanear con gitleaks (si está instalado)
gitleaks detect --source . --no-git
```

> Si se ha subido un secreto por error: **rotarlo primero**, luego limpiar el historial (`git filter-repo`) y forzar el push. Asumir que ya está comprometido.

### 6.1 README de perfil

En la raíz del repositorio, el `README.md` ya incluye:

- Descripción y diagrama.
- Índice de documentación.
- Puesta en marcha.
- Decisiones y límites.
- Licencia.

Añadir al final una sección "Sobre este proyecto" con el contexto formativo y qué se aprendió.

## 7. Checklist final de entrega

- [ ] Repositorio público (o compartido con el tutor) y con licencia.
- [ ] README con diagrama, índice y puesta en marcha.
- [ ] Todos los documentos revisados ortográficamente.
- [ ] Sin secretos, IPs públicas reales ni datos personales.
- [ ] Scripts con `shellcheck` limpio y permisos correctos.
- [ ] `docker compose config` válido en los tres stacks.
- [ ] Evidencias de cada bloque funcional.
- [ ] Informe de restauración firmado y con RTO medido.
- [ ] Demo ensayada al menos dos veces, con plan B.
- [ ] Memoria exportada a PDF y subida junto al repositorio.
- [ ] Tag `v1.0.0` creado en Git.
