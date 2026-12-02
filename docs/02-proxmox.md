# 02 · Proxmox VE: instalación, red y plantillas

## 1. Objetivo

Dejar un hipervisor reproducible con:

- Almacenamiento redundante (ZFS mirror) y discos de VM en `local-zfs`.
- Bridge *VLAN aware* para conectar VMs a las VLANs 10/20/30/40/50/60.
- Plantilla Debian 12 con cloud-init para crear VMs en minutos.
- Usuarios, API tokens y 2FA.
- Backups programados a PBS y verificación de los mismos.

## 2. Instalación base

### 2.1 Requisitos previos

- CPU con VT-x/AMD-V y VT-d/IOMMU habilitados en BIOS.
- Virtualización anidada **desactivada** salvo que se necesite (no es el caso).
- Dos discos del mismo tamaño para el mirror.
- IP fija reservada en DHCP o configurada manualmente: `10.10.10.10/24`, GW `10.10.10.1`.
- Hostname `pve01.empresa.local`.

### 2.2 Instalador

1. Arrancar el ISO de Proxmox VE 8.x en modo UEFI.
2. `Target disk`: seleccionar **ambos** discos y `zfs (RAID1)`.
3. `Management interface`: `eno1`, IP `10.10.10.10/24`, gateway `10.10.10.1`, DNS `10.10.20.10` (cuando exista) o `1.1.1.1` durante la instalación.
4. Email de root y contraseña robusta (guardar en el gestor de contraseñas).
5. Tras reiniciar, acceder a `https://10.10.10.10:8006`.

### 2.3 Post-instalación

```bash
# Consola local o SSH como root
apt update && apt full-upgrade -y
apt install -y vim htop tmux curl jq lsof iftop iotop ntpsec

# Repositorio no-subscription (elimina el enterprise que falla sin suscripción)
sed -i 's/^deb/#deb/' /etc/apt/sources.list.d/pve-enterprise.list 2>/dev/null || true
cat > /etc/apt/sources.list.d/pve-no-subscription.list <<'EOF'
deb http://download.proxmox.com/debian/pve bookworm pve-no-subscription
EOF

cat > /etc/apt/sources.list.d/ceph.list <<'EOF'
# Solo si se despliega Ceph (fase 2)
# deb http://download.proxmox.com/debian/ceph-quincy bookworm no-subscription
EOF

apt update && apt dist-upgrade -y
```

> **Aviso:** el mensaje "no subscription" en la web es esperado. No se recomienda usar scripts de terceros que modifican el JS de la interfaz.

### 2.4 Hostname y resolución

```bash
hostnamectl set-hostname pve01.empresa.local
cat >> /etc/hosts <<'EOF'
10.10.10.10  pve01.empresa.local pve01
EOF

# El nombre debe resolver a la IP de gestión, no a 127.0.1.1
hostname -f   # pve01.empresa.local
```

## 3. Almacenamiento

### 3.1 Estado

```bash
zpool status
zfs list
pvesm status
```

Salida esperada: pool `rpool` en `ONLINE`, sin errores, con `raidz`/`mirror`.

### 3.2 Añadir almacenamiento para backups e ISOs

```bash
# Ejemplo con NFS del NAS (VLAN 50)
pvesm add nfs nas-backup \
  --server 10.10.50.20 \
  --export /volume1/proxmox \
  --content backup,iso \
  --options vers=4.1

# Ejemplo con PBS
pvesm add pbs pbs01 \
  --server 10.10.50.15 \
  --datastore pbs-datastore \
  --username backup@pbs \
  --password 'CAMBIAR_PASSWORD' \
  --fingerprint 'CAMBIAR_FINGERPRINT'
```

### 3.3 Buenas prácticas

- Discos de VM en `local-zfs` (thin provisioning, checksums, snapshots).
- ISOs y plantillas en `local` o en un NFS compartido.
- Backups **nunca** en el mismo pool que las VMs.
- Activar `Discard` en el disco de la VM solo si el storage lo soporta y el FS invitado lo usa.
- No usar snapshots como estrategia de backup: no son independientes del pool.

## 4. Red: bridge VLAN aware

### 4.1 Esquema físico

```text
Switch (trunk 802.1Q) ── eno1 ── vmbr0 (VLAN aware)
                                  ├── VM fw01: net0 (trunk) ── VLANs 10/20/30/40/50/60
                                  ├── VM pve01 mgmt: VLAN 10 (tag=10)
                                  └── VMs: tag=20, 30, 40, 50
```

### 4.2 Configuración

```bash
cat > /etc/network/interfaces <<'EOF'
auto lo
iface lo inet loopback

iface eno1 inet manual
# Segundo puerto opcional para backup (evita competir con el tráfico de VMs)
iface eno2 inet manual

auto vmbr0
iface vmbr0 inet static
    address 10.10.10.10/24
    gateway 10.10.10.1
    bridge-ports eno1
    bridge-stp off
    bridge-fd 0
    bridge-vlan-aware yes
    bridge-vids 2-4094
    mtu 1500

# Bridge dedicado a backup (VLAN 50 sin tag, o con tag si el switch lo requiere)
auto vmbr1
iface vmbr1 inet static
    address 10.10.50.10/24
    bridge-ports eno2
    bridge-stp off
    bridge-fd 0
    bridge-vlan-aware yes
    bridge-vids 50
EOF

ifreload -a
ip -br a
bridge vlan show
```

> Si el switch entrega la VLAN 10 etiquetada, añadir `bridge-pvid 10` y crear la VM de gestión con `tag=10`. Documentar la decisión en el switch.

### 4.3 Crear una VM con VLAN

```bash
qm create 200 --name prueba --memory 1024 --cores 1 \
  --net0 virtio,bridge=vmbr0,tag=30
```

Comprobar desde dentro: `ip a` debe mostrar la IP del rango `10.10.30.0/24`.

## 5. Plantilla Debian 12 con cloud-init

### 5.1 Descargar la imagen

```bash
cd /var/lib/vz/template/iso
wget https://cloud.debian.org/images/cloud/bookworm/latest/debian-12-genericcloud-amd64.qcow2
```

### 5.2 Crear la VM plantilla

```bash
VMID=9000
qm create $VMID --name tpl-debian12 --memory 2048 --cores 2 --cpu host \
  --net0 virtio,bridge=vmbr0 --scsihw virtio-scsi-single \
  --ostype l26 --agent enabled=1 --serial0 socket --vga serial0

qm importdisk $VMID debian-12-genericcloud-amd64.qcow2 local-zfs
qm set $VMID --scsi0 local-zfs:vm-$VMID-disk-0,discard=on,ssd=1
qm set $VMID --ide2 local-zfs:cloudinit
qm set $VMID --boot order=scsi0
qm set $VMID --ipconfig0 ip=dhcp
qm template $VMID
```

### 5.3 Clonar y personalizar

```bash
qm clone 9000 210 --name srv-dc01 --full
qm set 210 --cores 2 --memory 4096 --balloon 0
qm set 210 --ipconfig0 ip=10.10.20.10/24,gw=10.10.20.1
qm set 210 --nameserver 10.10.20.10
qm set 210 --ciuser admin --sshkeys /root/.ssh/authorized_keys
qm set 210 --net0 virtio,bridge=vmbr0,tag=20
qm start 210
```

> En el DC, `--nameserver 10.10.20.10` apunta a un DNS que todavía no existe. Durante la instalación usar `1.1.1.1` y cambiarlo al provisionar Samba (`infra/samba/provision-ad.sh`). El script `crear-vm.sh` permite `NAMESERVER=1.1.1.1`.

El script [`infra/proxmox/crear-vm.sh`](../infra/proxmox/crear-vm.sh) automatiza estos pasos con validación de parámetros.

### 5.4 cloud-init de usuario

```yaml
#cloud-config
hostname: srv-dc01
manage_etc_hosts: true
timezone: Europe/Madrid
locale: es_ES.UTF-8
users:
  - name: admin
    groups: [sudo]
    shell: /bin/bash
    sudo: ["ALL=(ALL) NOPASSWD:ALL"]
    ssh_authorized_keys:
      - ssh-ed25519 AAAAC3... admin@empresa
package_update: true
packages: [qemu-guest-agent, chrony, vim, curl, htop]
runcmd:
  - systemctl enable --now qemu-guest-agent
  - timedatectl set-timezone Europe/Madrid
```

> El usuario `admin` es de conveniencia para el despliegue. En producción se elimina o se restringe y se usa un usuario nominal con MFA en el jump host.

## 6. Usuarios, permisos y API

### 6.1 Separar autenticación

```bash
# Realm PVE para cuentas locales del hipervisor
pveum user add admin@pve --comment "Administrador" --groups Administrators
pveum passwd admin@pve

# Realm PAM solo para root/break-glass
pveum user list

# Grupo y roles
pveum group add Administrators --comment "Administración completa"
pveum acl modify / --groups Administrators --roles PVEAdmin

pveum group add Operadores --comment "Solo operación"
pveum acl modify /vms --groups Operadores --roles PVEOperator
```

### 6.2 2FA y API tokens

```bash
# TOTP para el usuario admin (la web muestra el QR)
pveum user tfa add admin@pve --type totp

# Token para scripts de backup (sin privilegios de escritura)
pveum user token add backup@pve automation --privsep 1
# Guardar el valor: solo se muestra una vez
```

Buenas prácticas:

- `root@pam` solo para consola física/recuperación.
- Tokens con `privsep=1` y ACL mínimas.
- Deshabilitar el login por contraseña SSH de root (`PermitRootLogin prohibit-password`).
- Alertas de login fallido en el firewall o fail2ban en el host.

## 7. Backups de VMs

### 7.1 Backup manual

```bash
vzdump 210 --storage pbs01 --mode snapshot --compress zstd --notes-template '{{guestname}} pre-cambio'
```

### 7.2 Programado (CLI o GUI)

```bash
# Crear job vía API (equivalente a Datacenter -> Backup -> Add)
pvesh create /cluster/backup \
  --storage pbs01 \
  --schedule "02:30" \
  --mode snapshot \
  --compress zstd \
  --all 1 \
  --enabled 1 \
  --mailnotification always \
  --mailto admin@empresa.local \
  --prune-backups "keep-daily=7,keep-weekly=4,keep-monthly=6"

# Verificar
pvesh get /cluster/backup --output-format yaml
```

> No editar `/etc/pve/jobs.cfg` a mano: Proxmox lo reescribe y el cambio puede perderse. Usar la GUI o `pvesh`.

### 7.3 Restauración de prueba

```bash
# Listar backups
pvesm list pbs01

# Restaurar con otro VMID para no pisar la original
qmrestore pbs01:backup/vzdump-qemu-210-2026_01_15-02_30_03.vma.zst 910 \
  --storage local-zfs --unique

# Arrancar en una VLAN aislada para validar
qm set 910 --net0 virtio,bridge=vmbr0,tag=99
qm start 910
```

> La VLAN 99 es una red de laboratorio sin rutas. Nunca restaurar una VM infectada en la red de producción sin analizarla.

## 8. Operación del hipervisor

### 8.1 Rutina semanal

```bash
# Estado general
pvesm status
zpool status -x
qm list
pvesh get /nodes/pve01/status --output-format json | jq '.memory'

# Espacio y salud
df -h
zfs list -o space
smartctl -a /dev/nvme0n1 | grep -E 'Health|Errors'
```

### 8.2 Actualizaciones

```bash
# Ventana de mantenimiento, con snapshot previo de las VMs críticas
for vmid in 210 211 220 230; do qm snapshot $vmid pre-update-$(date +%F); done
apt update && apt dist-upgrade -y
# Si el kernel cambia, reiniciar en ventana acordada
```

### 8.3 Logs y diagnóstico

```bash
journalctl -u pvedaemon -u pveproxy --since "1 hour ago"
tail -f /var/log/syslog
pveperf           # rendimiento de disco
qm monitor 210    # consola QEMU
```

## 9. Problemas típicos

| Síntoma | Causa probable | Solución |
|---|---|---|
| La web no carga tras cambio de IP | `/etc/hosts` desactualizado o servicio `pveproxy` sin reiniciar | Corregir hosts, `systemctl restart pveproxy` |
| VM sin red en VLAN | `bridge-vlan-aware` no activo o tag incorrecto | `bridge vlan show`, revisar trunk del switch |
| Backup falla con timeout | PBS inaccesible por VLAN 50 o fingerprint | `ping`, `openssl s_client -connect 10.10.50.15:8007` |
| "No space left" en `local` | ISOs y dumps llenan el root | Mover contenido a NFS, `pvesm` con `content=iso` |
| Lock de VM tras backup | Snapshot huérfano | `qm unlock <id>`, revisar `zfs list -t snapshot` |
| Reloj desviado | NTP bloqueado | Permitir UDP/123 desde SRV y MGMT al pool NTP |

## 10. Checklist de aceptación

- [ ] `pve01` resuelve por nombre y la web responde por HTTPS.
- [ ] `zpool status` sin errores y `smartctl` sin sectores reasignados.
- [ ] Plantilla `9000` clona y arranca con cloud-init en < 3 min.
- [ ] Una VM en VLAN 30 obtiene IP del rango correcto.
- [ ] Backup programado visible en `jobs.cfg` y primera copia en PBS verificada.
- [ ] Restauración de una VM de prueba completada y documentada.
- [ ] `root@pam` sin acceso SSH por contraseña; 2FA activo para el admin.
