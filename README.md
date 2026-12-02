# Laboratorio de infraestructura para una PYME

> Proyecto de fin de ciclo **ASIR** — Diseño, implantación y operación de una infraestructura de red completa sobre Proxmox VE, con directorio activo, servicios de red, aplicaciones web, monitorización, copias de seguridad y segmentación perimetral.

![Estado](https://img.shields.io/badge/estado-documentado%20y%20automatizable-2ea043)
![Licencia](https://img.shields.io/badge/licencia-MIT-blue)
![Proxmox](https://img.shields.io/badge/Proxmox%20VE-8.x-e57000)
![Debian](https://img.shields.io/badge/Debian-12%20Bookworm-A81D33)
![Docker](https://img.shields.io/badge/Docker-Compose-2496ED)

---

## 1. Resumen ejecutivo

La empresa ficticia **Nexo Soluciones S.L.** (18 empleados) necesita sustituir un conjunto de PCs haciendo de servidor y un NAS doméstico por una infraestructura centralizada, administrable y recuperable.

Este repositorio contiene **todo lo necesario para reproducir el laboratorio**: decisiones de arquitectura, procedimientos de instalación, ficheros de configuración reales, scripts de automatización, plan de copias, pruebas de restauración, matriz de firewall y runbook de operación.

No es una colección de apuntes: cada servicio incluye **verificación**, **errores típicos** y **criterio de aceptación**. El objetivo es que otra persona pueda reconstruir el entorno desde cero siguiendo el repositorio, y que el resultado se pueda operar sin depender de quien lo montó.

### Qué demuestra este proyecto

| Competencia | Dónde se evidencia |
|---|---|
| Virtualización y alta disponibilidad | `docs/02-proxmox.md`, `infra/proxmox/` |
| Administración de SO y usuarios | `docs/03-debian-base.md`, `infra/scripts/` |
| Directorio activo y políticas | `docs/04-samba-ad.md`, `infra/samba/` |
| Servicios de red (DNS/DHCP) | `docs/05-dns-dhcp.md`, `infra/dns-dhcp/` |
| Servicios de ficheros y colaboración | `docs/06-nextcloud.md` |
| Contenedores y bases de datos | `docs/07-docker-web-db.md`, `infra/docker/` |
| Publicación segura con TLS | `docs/08-nginx-proxy-manager.md` |
| Monitorización y alertado | `docs/09-uptime-kuma.md` |
| Backup, restauración y DR | `docs/10-backups.md`, `infra/backup/` |
| Firewall y segmentación | `docs/11-firewall.md`, `infra/firewall/` |
| Operación, seguridad y entrega | `docs/12-runbook.md`, `docs/13-seguridad.md`, `docs/14-entrega.md` |

---

## 2. Arquitectura en una imagen

```mermaid
flowchart TB
    Internet((Internet))

    subgraph FW["fw01 — OPNsense (VM)"]
        WAN[WAN]
        VPN[WireGuard<br/>acceso remoto]
    end

    subgraph V10["VLAN 10 · MGMT 10.10.10.0/24"]
        PVE[pve01<br/>Proxmox VE<br/>10.10.10.10]
    end

    subgraph V40["VLAN 40 · DMZ 10.10.40.0/24"]
        NPM[npm01<br/>Nginx Proxy Manager<br/>10.10.40.10]
    end

    subgraph V20["VLAN 20 · SRV 10.10.20.0/24"]
        DC[srv-dc01<br/>Samba AD + DNS<br/>10.10.20.10]
        NET[srv-net01<br/>DHCP + DNS caché<br/>10.10.20.11]
        FILES[srv-files01<br/>Nextcloud + Samba<br/>10.10.20.20]
        APPS[srv-apps01<br/>Docker: web + BD<br/>10.10.20.30]
        MON[srv-mon01<br/>Uptime Kuma<br/>10.10.20.50]
    end

    subgraph V30["VLAN 30 · CLIENTES 10.10.30.0/24"]
        PC[Puestos Windows / Linux]
        WIFI[WiFi corporativa]
    end

    subgraph V50["VLAN 50 · BACKUP 10.10.50.0/24"]
        PBS[pbs01<br/>Proxmox Backup Server<br/>10.10.50.15]
        NAS[(NAS / repositorio restic<br/>10.10.50.20)]
    end

    subgraph V60["VLAN 60 · INVITADOS 10.10.60.0/24"]
        GUEST[WiFi invitados]
    end

    Internet --> WAN --> FW
    FW -->|443 solo si se publica| NPM
    FW -->|reglas por servicio| V20
    FW --> V30
    FW -->|solo salida a Internet| V60
    FW -->|VPN| VPN
    NPM -->|8080| APPS
    NPM -->|8080| FILES
    NPM -->|3001| MON
    PVE -->|backup 8007| PBS
    PBS -->|sync offsite| NAS
    V30 -->|DNS/DHCP| DC
    V30 -->|DNS/DHCP| NET
```

**Principio rector:** *default deny* entre VLANs. Un cliente no habla con la VLAN de backup, un servidor de aplicaciones no inicia conexiones hacia clientes, y la gestión de Proxmox solo es accesible desde la VLAN de management o por VPN.

---

## 3. Plan de direccionamiento

| VLAN | Nombre | Red | Gateway | Uso |
|---:|---|---|---|---|
| 10 | MGMT | `10.10.10.0/24` | `10.10.10.1` | Proxmox, iDRAC/IPMI, switch, jump host |
| 20 | SRV | `10.10.20.0/24` | `10.10.20.1` | AD/DNS, DHCP, ficheros, aplicaciones |
| 30 | CLIENTES | `10.10.30.0/24` | `10.10.30.1` | Puestos de trabajo y WiFi corporativa |
| 40 | DMZ | `10.10.40.0/24` | `10.10.40.1` | Reverse proxy y servicios publicados |
| 50 | BACKUP | `10.10.50.0/24` | `10.10.50.1` | PBS y repositorio externo |
| 60 | INVITADOS | `10.10.60.0/24` | `10.10.60.1` | WiFi invitados, solo salida a Internet |

| Host | IP | Servicio |
|---|---|---|
| `fw01` | `10.10.10.1` + una IP por VLAN | Firewall, NAT, VPN, relay DHCP |
| `pve01` | `10.10.10.10` / `10.10.50.10` | Hipervisor (mgmt + backup) |
| `pbs01` | `10.10.50.15` | Proxmox Backup Server |
| `srv-dc01` | `10.10.20.10` | Samba AD DC, DNS autoritativo |
| `srv-net01` | `10.10.20.11` | DHCP, DNS caché (dnsmasq), rsyslog, NTP secundario |
| `srv-files01` | `10.10.20.20` | Nextcloud, recurso SMB |
| `srv-apps01` | `10.10.20.30` | Docker: web + PostgreSQL |
| `srv-mon01` | `10.10.20.50` | Uptime Kuma |
| `npm01` | `10.10.40.10` (DMZ) + `10.10.10.20` (MGMT) | Nginx Proxy Manager (80/443; panel 81 solo MGMT) |

Dominio interno: `empresa.local` (realm `EMPRESA.LOCAL`, NetBIOS `EMPRESA`).
Dominio público de ejemplo para ACME: `empresa.example` (sustitúyelo por el real).

---

## 4. Índice de documentación

| # | Documento | Contenido |
|---:|---|---|
| 01 | [Arquitectura y decisiones](docs/01-arquitectura.md) | Requisitos, capacidad, VLANs, nombres, ADR |
| 02 | [Proxmox VE](docs/02-proxmox.md) | Instalación, storage, bridges, plantillas cloud-init, backups |
| 03 | [Debian base](docs/03-debian-base.md) | Particionado, hardening, usuarios, cuotas, parcheo |
| 04 | [Samba AD DC](docs/04-samba-ad.md) | Provisioning, OUs, grupos, GPO, unión de clientes |
| 05 | [DNS y DHCP](docs/05-dns-dhcp.md) | Zonas, reenvío, reservas, DDNS, relay, verificación |
| 06 | [Nextcloud](docs/06-nextcloud.md) | Despliegue, LDAP/AD, cuotas, TLS, mantenimiento |
| 07 | [Docker: web + BD](docs/07-docker-web-db.md) | Compose, secretos, healthchecks, hardening |
| 08 | [Nginx Proxy Manager](docs/08-nginx-proxy-manager.md) | Proxy hosts, Let's Encrypt DNS-01, CA interna |
| 09 | [Uptime Kuma](docs/09-uptime-kuma.md) | Monitorización, alertas, status page, heartbeat |
| 10 | [Backups y restauración](docs/10-backups.md) | 3-2-1-1-0, PBS, restic, RTO/RPO, pruebas |
| 11 | [Firewall y segmentación](docs/11-firewall.md) | Matriz de reglas, NAT, VPN, nftables |
| 12 | [Runbook de operación](docs/12-runbook.md) | Rutinas, incidentes, cambios, DR |
| 13 | [Seguridad](docs/13-seguridad.md) | Checklist, CIS, TLS, secretos, auditoría |
| 14 | [Entrega y defensa](docs/14-entrega.md) | Entregables, demo, rúbrica, mejoras |
| 15 | [Planificación](docs/15-planificacion.md) | Fases, cronograma, riesgos, costes |
| — | [ADRs](docs/adr/README.md) | Decisiones de arquitectura y alternativas evaluadas |
| — | [Glosario](docs/anexos/glosario.md) | Términos y acrónimos |
| — | [Preguntas de defensa](docs/anexos/preguntas-defensa.md) | 40 preguntas con respuesta breve |

---

## 5. Estructura del repositorio

```text
.
├── README.md
├── CONTRIBUTING.md
├── SECURITY.md
├── CHANGELOG.md
├── LICENSE
├── Makefile                  # atajos: lint, up, backup, restore-test
├── docs/                     # documentación y procedimientos
│   ├── README.md             # índice de la documentación
│   ├── adr/                  # decisiones de arquitectura
│   ├── anexos/
│   └── evidencias/           # capturas y pruebas (ver README interno)
├── infra/
│   ├── proxmox/              # plantillas cloud-init y alta de VMs
│   ├── samba/                # provisioning AD, usuarios, smb.conf, sssd
│   ├── dns-dhcp/             # dhcpd.conf, hook DDNS, zonas
│   ├── docker/               # compose de web, proxy y monitorización
│   ├── firewall/             # nftables y matriz de reglas
│   ├── backup/               # restic, verificación y prueba de restauración
│   └── scripts/              # base Debian, healthcheck, utilidades
└── .github/
    ├── workflows/            # CI: shellcheck, markdownlint, yamllint, compose, gitleaks
    ├── ISSUE_TEMPLATE/       # plantillas de bug y mejora
    └── PULL_REQUEST_TEMPLATE.md
```

---

## 6. Puesta en marcha rápida (laboratorio)

> Requisitos: Proxmox VE 8.x con 32 GB de RAM y 500 GB de disco (o 3 nodos para HA), un switch gestionable con VLANs y salida a Internet.

```bash
# 1. Clonar y revisar variables
git clone https://github.com/<usuario>/lab-asir-pyme.git
cd lab-asir-pyme
sudo install -m 600 infra/backup/restic-env.example /etc/restic/env   # completar antes de usar

# 2. Preparar plantilla Debian 12 en Proxmox
bash infra/proxmox/crear-plantilla.sh

# 3. Crear las VMs (orden importa: DC antes que clientes)
# El DC aún no tiene DNS: usar un resolutor externo durante la instalación
NAMESERVER=1.1.1.1 NAMESERVER=1.1.1.1 bash infra/proxmox/crear-vm.sh srv-dc01 10.10.20.10 4 4096 40
bash infra/proxmox/crear-vm.sh srv-net01 10.10.20.11 2 2048 20
# ...

# 4. Provisionar AD y servicios
bash infra/samba/provision-ad.sh
bash infra/samba/usuarios-grupos.sh infra/samba/altas-ejemplo.csv --dry-run
bash infra/samba/usuarios-grupos.sh infra/samba/altas-ejemplo.csv

# 5. Levantar aplicaciones
docker compose -f infra/docker/web/docker-compose.yml up -d
docker compose -f infra/docker/proxy/docker-compose.yml up -d

# 6. Comprobar y respaldar
bash infra/scripts/healthcheck.sh
bash infra/backup/backup.sh
```

Cada documento incluye los comandos completos; el bloque anterior es solo el mapa.

---

## 7. Decisiones de diseño (resumen)

1. **Proxmox VE** frente a Hyper-V/ESXi: sin coste de licencia, snapshots, API y PBS integrado. Se descarta HA con Ceph por presupuesto; se documenta como evolución.
2. **Samba AD** frente a Windows Server: requisito del ciclo y coste cero. Se asume la limitación de GPO avanzadas y se compensa con SSSD y políticas locales.
3. **DNS interno de Samba** como autoritativo del dominio (necesario para los SRV de AD) y **reenvío** al resolver de la DMZ/Internet. Sin DNS split-brain innecesario.
4. **DHCP en un host distinto del DC** para que un reinicio del DC no deje la red sin leases; relay DHCP en el firewall.
5. **Nginx Proxy Manager en DMZ**, backends en VLAN de servidores, reglas explícitas DMZ→backend:8080. La administración de NPM solo desde MGMT/VPN.
6. **Docker Compose** para aplicaciones: reproducible, versionado y sin dependencias del host. Secretos fuera del repositorio.
7. **Backup en tres capas**: PBS para VMs, restic para datos/configuración y Git para IaC/documentación. Restauración probada y cronometrada, no supuesta.
8. **Segmentación default-deny** con matriz de flujos documentada y verificada con `nmap`/`nc`.

El detalle y las alternativas descartadas están en [docs/01-arquitectura.md](docs/01-arquitectura.md).

---

## 8. Estado y límites conocidos

| Elemento | Estado | Nota |
|---|---|---|
| Proxmox, Debian, Samba AD, DNS/DHCP | Documentado y reproducible | Un solo DC; segundo DC como mejora |
| Nextcloud, Docker, NPM, Uptime Kuma | Documentado y reproducible | TLS interno con CA propia o DNS-01 |
| Backups y restauración | Documentado + scripts | Prueba trimestral obligatoria |
| Alta disponibilidad | Fuera de alcance | Requiere 3 nodos + Ceph |
| Correo corporativo | Fuera de alcance | Se integra con proveedor externo |

---

## 9. Licencia y uso

MIT. El contenido es material formativo: **no contiene credenciales reales**, solo marcadores (`CAMBIAR_*`) y ejemplos. Antes de usarlo en producción, rota todos los secretos y revisa el apartado de seguridad.

- **Contribuir:** [CONTRIBUTING.md](CONTRIBUTING.md) — ramas, Conventional Commits, `make lint` y checklist de PR.
- **Seguridad:** [SECURITY.md](SECURITY.md) — cómo reportar un hallazgo y checklist antes de publicar.
- **Cambios:** [CHANGELOG.md](CHANGELOG.md) — historial de versiones.
- **Decisiones:** [docs/adr/](docs/adr/README.md) — por qué se eligió cada tecnología.

Autor: *Jose Garces Lopez* — CFGS Administración de Sistemas Informáticos en Red.
Tutor: *[Nombre del tutor]* — Curso *2026/27*.
