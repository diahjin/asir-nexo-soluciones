# 01 · Arquitectura y decisiones

## 1. Contexto

**Nexo Soluciones S.L.** es una consultoría de 18 personas. Su infraestructura actual son tres PCs antiguos con discos compartidos por SMB, un router doméstico y copias manuales a un disco USB. Los problemas declarados por el cliente:

- No hay control central de altas/bajas de usuarios ni política de contraseñas.
- Un fallo de un PC deja sin acceso a los ficheros de todo un departamento.
- No existe inventario de servicios ni forma de saber si algo está caído antes de que lo reporte un usuario.
- Las copias no se prueban; nadie sabe cuánto se tardaría en recuperar el servicio.
- Todo el personal comparte la misma red que los servidores.

El objetivo del proyecto es sustituir esa infraestructura por un entorno virtualizado, segmentado, monitorizado y recuperable, usando exclusivamente software libre y un presupuesto de hardware contenido.

## 2. Requisitos

### 2.1 Funcionales

| ID | Requisito | Criterio de aceptación |
|---|---|---|
| RF-01 | Autenticación centralizada | Un usuario se autentica en Windows y Linux con la misma cuenta; alta/baja en un único punto |
| RF-02 | Gestión de identidades | OUs por departamento, grupos de seguridad, política de contraseñas y cuentas de servicio |
| RF-03 | Resolución de nombres y direccionamiento | Todos los clientes obtienen IP, puerta de enlace, DNS y NTP por DHCP; nombres internos resuelven |
| RF-04 | Compartición de ficheros | Cada usuario dispone de 20 GB con cuota; recursos por departamento con permisos por grupo |
| RF-05 | Aplicación web con base de datos | Despliegue reproducible con Docker, persistencia y healthchecks |
| RF-06 | Publicación HTTPS | Todos los servicios internos accesibles por nombre y certificado válido, sin avisos del navegador |
| RF-07 | Monitorización | Estado de los servicios en un panel; alerta en menos de 5 minutos ante caída |
| RF-08 | Copias de seguridad | Backup diario de VMs y datos, retención definida y restauración probada |
| RF-09 | Segmentación | Clientes, servidores, DMZ, backup y gestión en VLANs separadas con reglas explícitas |
| RF-10 | Administración remota | Acceso a la gestión solo por VPN con MFA, nunca exponiendo Proxmox/SSH a Internet |

### 2.2 No funcionales

| Atributo | Objetivo | Cómo se consigue |
|---|---|---|
| Disponibilidad | 99,5 % en horario laboral (≈ 2 h/mes de parada) | Servicios en VMs independientes, arranque automático, monitorización |
| RPO | ≤ 24 h | Backup diario de VMs + dumps de BD cada 6 h |
| RTO | ≤ 4 h para un servicio, ≤ 8 h para el DC | Runbook de restauración + PBS en red separada |
| Seguridad | Default deny, mínimo privilegio, TLS 1.2+ | VLANs, firewall, cuentas de servicio, certificados |
| Mantenibilidad | Reconstruir un servicio en < 1 h | IaC en Git, compose versionado, documentación |
| Escalabilidad | Añadir 20 usuarios y 2 servicios sin rediseño | Direccionamiento con holgura, Proxmox con recursos libres |
| Observabilidad | Saber qué pasa sin entrar por SSH | Uptime Kuma + rsyslog central + alertas |

## 3. Dimensionado

### 3.1 Hardware del hipervisor

| Recurso | Mínimo laboratorio | Recomendado producción | Justificación |
|---|---|---|---|
| CPU | 8 hilos | 12–16 hilos (Xeon E-23xx / Ryzen 7) | 7 VMs con poca CPU; margen para picos |
| RAM | 32 GB | 64 GB ECC | Suma de VMs ≈ 30 GB; ECC evita corrupción silenciosa |
| Disco | 2× 512 GB SSD | 2× 1 TB NVMe empresarial en RAID1 (ZFS mirror) | IOPS para BD y backups; RAID1 tolera un fallo |
| Red | 1 GbE | 2× 1 GbE (mgmt + trunk) o 10 GbE | Separar gestión y tráfico de VMs |
| Backup | NAS 2 TB | PBS + NAS/cloud offsite | 3-2-1 |

### 3.2 Reparto de recursos por VM

| VM | vCPU | RAM | Disco | Notas |
|---|---:|---:|---:|---|
| `fw01` (OPNsense) | 2 | 4 GB | 16 GB | WAN + una NIC por VLAN (o trunk) |
| `srv-dc01` | 2 | 4 GB | 40 GB | No sobreasignar; DNS crítico |
| `srv-net01` | 1 | 1 GB | 16 GB | DHCP/syslog |
| `srv-files01` | 4 | 8 GB | 40 GB + 500 GB | Datos en disco separado |
| `srv-apps01` | 4 | 8 GB | 60 GB | Docker + PostgreSQL |
| `srv-mon01` | 1 | 2 GB | 20 GB | Uptime Kuma |
| `npm01` | 1 | 1 GB | 16 GB | DMZ |
| `pbs01` | 2 | 4 GB | 32 GB + 1 TB | Datastore |
| **Total** | **17** | **32 GB** | — | Ajustar con ballooning; reservar RAM al DC |

> **Criterio:** se reserva memoria (`balloon: 0`) en `srv-dc01` y `fw01`. El resto puede usar ballooning. No se sobreasigna CPU más de 2:1.

## 4. Diseño de red

### 4.1 VLANs y direccionamiento

| VLAN | Red | Gateway | DHCP | Propósito |
|---:|---|---|---|---|
| 10 | `10.10.10.0/24` | `.1` | No | Gestión: Proxmox, IPMI, switch, jump host |
| 20 | `10.10.20.0/24` | `.1` | Reservas | Servidores |
| 30 | `10.10.30.0/24` | `.1` | `.100–.200` | Puestos y WiFi corporativa |
| 40 | `10.10.40.0/24` | `.1` | No | DMZ: reverse proxy |
| 50 | `10.10.50.0/24` | `.1` | No | Backup: PBS, NAS |
| 60 | `10.10.60.0/24` | `.1` | `.100–.200` | Invitados, solo Internet |

Reservas fuera del pool DHCP: `.1–.99` para infraestructura y `.201–.254` para impresoras y dispositivos fijos.

### 4.2 Matriz de flujos permitidos

| Origen | Destino | Puerto | Motivo |
|---|---|---|---|
| CLIENTES | DC | 53, 88, 389, 445, 636, 3268 | Kerberos, LDAP, SMB, DNS |
| CLIENTES | NET | 67/68, 514 | DHCP y syslog |
| CLIENTES | FILES | 445, 443 | Recursos y Nextcloud (vía NPM) |
| CLIENTES | Internet | 80, 443 | Navegación (proxy transparente opcional) |
| DMZ | APPS | 8080/TCP | Reverse proxy → web |
| DMZ | FILES | 8080/TCP | Reverse proxy → Nextcloud |
| DMZ | MON | 3001/TCP | Reverse proxy → panel |
| SRV | PBS | 8007/TCP | Backups de VMs |
| SRV | NAS | 8000/TCP | restic/SMB de backup |
| MGMT | Todos | SSH/RDP/8006 | Administración |
| INVITADOS | Internet | 80, 443, 53 | Solo salida |
| `*` | `*` | `*` | **Denegado y registrado** |

La matriz completa, con orden de reglas y ejemplos de `nftables`/OPNsense, está en [11-firewall.md](11-firewall.md).

### 4.3 Nombres y DNS

- Dominio AD: `empresa.local`; sufijo DNS de los clientes: `empresa.local`.
- Hosts: `pve01`, `pbs01`, `srv-dc01`, `srv-net01`, `srv-files01`, `srv-apps01`, `srv-mon01`, `npm01`, `fw01`.
- Servicios: `cloud.empresa.local`, `app.empresa.local`, `status.empresa.local`, `pve.empresa.local`.
- Los nombres de servicio apuntan a `npm01` (`10.10.40.10`), no a la IP del backend: así se puede mover un servicio sin tocar clientes ni certificados.
- `npm01` tiene una segunda interfaz en MGMT (`10.10.10.20`) usada **solo** por el panel de administración (81). El tráfico web entra y sale por `10.10.40.10`.
- Zona inversa `20.10.10.in-addr.arpa` y `30.10.10.in-addr.arpa` para PTR.

### 4.4 Flujo de una petición HTTPS

```mermaid
sequenceDiagram
    participant C as Cliente (VLAN 30)
    participant D as DNS Samba (10.10.20.10)
    participant N as NPM (10.10.40.10)
    participant A as srv-apps01 (10.10.20.30)
    C->>D: A? cloud.empresa.local
    D-->>C: 10.10.40.10
    C->>N: TLS 443 (SNI cloud.empresa.local)
    N->>N: Termina TLS, aplica HSTS
    N->>A: HTTP 8080 (X-Forwarded-*)
    A-->>N: 200
    N-->>C: 200 (TLS)
```

## 5. Decisiones de arquitectura (ADR)

### [ADR-01](adr/0001-proxmox-como-hipervisor.md) · Hipervisor: Proxmox VE

- **Contexto:** se necesita virtualizar 7–8 máquinas sin licencias y con backups integrados.
- **Decisión:** Proxmox VE 8.x sobre Debian, con ZFS mirror y PBS.
- **Alternativas:** ESXi (licencia y límite de APIs), Hyper-V (coste Windows Server), XCP-ng (menos ecosistema en el ciclo).
- **Consecuencias:** consola web y API excelentes; requiere conocer Debian para troubleshooting. Sin soporte comercial en la versión gratuita.

### [ADR-02](adr/0002-samba-ad-en-lugar-de-windows-ad.md) · Directorio: Samba AD DC

- **Contexto:** requisito formativo de directorio activo y presupuesto cero.
- **Decisión:** Samba 4.17 en Debian 12, `--use-rfc2307`, DNS interno.
- **Alternativas:** Windows Server (licencias), FreeIPA (excelente para Linux, pero no es AD), OpenLDAP (sin Kerberos/GPO integrados).
- **Consecuencias:** compatible con clientes Windows y Linux; algunas GPO avanzadas no están soportadas. Se documenta el workaround.

### [ADR-03](adr/0003-dhcp-separado-del-dc.md) · DHCP separado del DC

- **Contexto:** si DHCP y DC comparten host, un reinicio deja a los clientes sin renovar lease y sin DNS.
- **Decisión:** `srv-net01` con ISC DHCP y relay en el firewall.
- **Consecuencias:** un punto más que mantener; a cambio, el fallo del DC no impide arrancar la red. Se documenta DHCP failover como mejora.

### [ADR-04](adr/0004-reverse-proxy-en-dmz.md) · Reverse proxy en DMZ

- **Contexto:** no se quiere exponer cada backend ni gestionar certificados en cada servicio.
- **Decisión:** NPM en VLAN 40, único punto de entrada TLS; backends solo aceptan tráfico desde `10.10.40.10`.
- **Consecuencias:** un componente crítico más (se monitoriza y se puede reconstruir desde compose en minutos). El tráfico se descifra en la DMZ: es el punto de confianza.

### [ADR-05](adr/0005-docker-compose-frente-a-kubernetes.md) · Aplicaciones en Docker Compose

- **Contexto:** el ciclo incluye contenedores y se busca reproducibilidad.
- **Decisión:** compose por stack, imágenes fijadas por versión, volúmenes nombrados, healthchecks y redes internas.
- **Alternativas:** paquetes nativos (más fáciles de depurar, menos portables), Kubernetes (sobredimensionado).
- **Consecuencias:** actualizar es cambiar un tag y recrear; el estado vive en volúmenes que hay que respaldar explícitamente.

### [ADR-06](adr/0006-tls-dns-01-y-ca-interna.md) · TLS: DNS-01 wildcard con CA interna de respaldo

- **Contexto:** los servicios son internos; HTTP-01 no es viable sin exponer puertos.
- **Decisión:** certificado wildcard `*.empresa.local` por DNS-01 (Cloudflare) si el dominio está delegado; si no, CA interna y distribución de la raíz por GPO.
- **Consecuencias:** hay que custodiar el token DNS; la CA interna obliga a renovar y redistribuir. Se documentan ambos caminos.

### [ADR-07](adr/0007-pbs-y-restic-para-copias.md) · Backup en capas

- **Contexto:** un backup dentro del mismo almacenamiento no protege de ransomware ni de fallo del pool.
- **Decisión:** PBS para VMs (VLAN 50) + restic cifrado a NAS/cloud + configuración en Git.
- **Consecuencias:** tres mecanismos que probar; a cambio, se cubren fallo de disco, borrado lógico y pérdida del sitio.

### [ADR-08](adr/0008-sin-alta-disponibilidad-fase-1.md) · Sin alta disponibilidad en la primera fase

- **Contexto:** HA real requiere 3 nodos, Ceph y red dedicada; el presupuesto no lo permite.
- **Decisión:** un nodo con RAID1, backups y RTO documentado. HA como hoja de ruta.
- **Consecuencias:** una parada del host detiene todo el entorno; se mitiga con hardware redundante, UPS y pruebas de recuperación.

### [ADR-09](adr/0009-segmentacion-vlan-y-dmz.md) · Segmentación por VLAN y DMZ dedicada

- **Contexto:** la red era plana; cualquier equipo comprometido alcanzaba servidores, hipervisor y copias.
- **Decisión:** seis VLANs (MGMT, SRV, CLIENTES, DMZ, BACKUP e INVITADOS) con *default deny* y publicación solo a través del proxy de la DMZ.
- **Consecuencias:** contención del movimiento lateral y reglas auditables; exige mantener la matriz de flujos y un switch gestionable con 802.1Q.

## 6. Riesgos iniciales

| Riesgo | Prob. | Impacto | Mitigación |
|---|---|---|---|
| Fallo del único nodo Proxmox | Media | Alto | RAID1, UPS, PBS, runbook de reinstalación |
| Pérdida del DC sin backup | Baja | Alto | Backup diario + prueba de restauración trimestral |
| Error humano en firewall | Alta | Medio | Cambios versionados, ventana de mantenimiento, rollback |
| Ransomware en un cliente | Media | Alto | Segmentación, backups inmutables, permisos mínimos |
| Fuga de credenciales en Git | Media | Alto | `.gitignore`, gitleaks en CI, rotación |
| Certificado caducado | Media | Medio | Renovación automática + monitor de expiración |

## 7. Criterios de aceptación globales

1. Un usuario nuevo creado en AD accede a su equipo, a su carpeta personal y a Nextcloud con la misma contraseña.
2. Un cliente recibe IP por DHCP, resuelve `cloud.empresa.local` y accede por HTTPS sin avisos.
3. Al apagar `srv-apps01`, Uptime Kuma alerta en menos de 5 minutos y el servicio se restaura desde backup en menos de 4 horas.
4. Desde un cliente no se puede acceder a `10.10.50.0/24` ni a la gestión de Proxmox; desde MGMT sí.
5. `restore-test.sh` finaliza con código 0 y deja evidencia firmada en `docs/evidencias/`.
