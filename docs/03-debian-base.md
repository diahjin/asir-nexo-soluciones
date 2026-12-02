# 03 · Debian 12 base: sistema, usuarios, permisos y cuotas

Este documento se aplica a **todas** las VMs Debian antes de instalar el servicio correspondiente. El objetivo es que cualquier host tenga la misma base: reloj, DNS, SSH, parcheo, logs y cuotas.

## 1. Instalación

### 1.1 Particionado recomendado

| Punto de montaje | Tamaño | Sistema | Motivo |
|---|---:|---|---|
| `/` | 20 GB | ext4 | SO y paquetes |
| `/var` | 15 GB | ext4 | Logs, colas, Docker (si aplica) |
| `/var/log` | 5 GB | ext4 | Evita que un log llene `/var` |
| `/home` | 5 GB | ext4 | Cuotas de usuario locales |
| `/srv` | resto | ext4/XFS | Datos de servicio (Nextcloud, shares) |
| `swap` | 2 GB | swap | No usar swapfile en VM con ballooning |

Para `/srv` con cuotas de proyecto se recomienda **XFS** (`prjquota`) o ext4 (`usrquota,grpquota`). En este proyecto se usa ext4 por simplicidad y compatibilidad con `quota`.

### 1.2 Post-instalación mínima

```bash
apt update && apt full-upgrade -y
apt install -y sudo vim htop curl wget git unzip rsync chrony \
  qemu-guest-agent fail2ban unattended-upgrades apt-listchanges \
  acl attr quota lsof tcpdump nmap net-tools dnsutils

systemctl enable --now qemu-guest-agent chrony fail2ban
timedatectl set-timezone Europe/Madrid
```

### 1.3 Hostname y hosts

```bash
hostnamectl set-hostname srv-dc01.empresa.local
cat > /etc/hosts <<'EOF'
127.0.0.1       localhost
10.10.20.10     srv-dc01.empresa.local srv-dc01
EOF
hostname -f
```

> No dejar `127.0.1.1` apuntando al hostname: rompe Samba, Kerberos y algunos servicios Java.

## 2. Red

### 2.1 Configuración estática (VMs de infraestructura)

```bash
cat > /etc/network/interfaces <<'EOF'
auto lo
iface lo inet loopback

auto ens18
iface ens18 inet static
    address 10.10.20.10/24
    gateway 10.10.20.1
    dns-nameservers 10.10.20.10 10.10.20.11
    dns-search empresa.local
EOF

systemctl restart networking
ip -br a
ip route
resolvectl status 2>/dev/null || cat /etc/resolv.conf
```

### 2.2 Parámetros de kernel

```bash
cat > /etc/sysctl.d/99-hardening.conf <<'EOF'
# No aceptar redirecciones ICMP (router no)
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv6.conf.all.accept_redirects = 0
# No enrutar
net.ipv4.ip_forward = 0
# Protección SYN flood
net.ipv4.tcp_syncookies = 1
net.ipv4.tcp_max_syn_backlog = 2048
# No aceptar paquetes con origen inválido
net.ipv4.conf.all.rp_filter = 1
net.ipv4.conf.default.rp_filter = 1
# Ignorar ICMP broadcast
net.ipv4.icmp_echo_ignore_broadcasts = 1
net.ipv4.icmp_ignore_bogus_error_responses = 1
# ASLR
kernel.randomize_va_space = 2
# Enlaces simbólicos y FIFOs en /tmp
fs.protected_hardlinks = 1
fs.protected_symlinks = 1
EOF
sysctl --system
```

> En `fw01` (router) `ip_forward=1` y `rp_filter=0` o `2` según topología. No aplicar este fichero tal cual al firewall.

## 3. Usuarios, grupos y sudo

### 3.1 Modelo

| Tipo | Cuenta | Uso | Shell |
|---|---|---|---|
| Break-glass | `root` | Consola de Proxmox, recuperación | `/bin/bash` |
| Administración nominal | `jperez`, `mgarcia` | SSH con clave + sudo | `/bin/bash` |
| Servicio | `svc-backup`, `svc-ldap` | Tareas automatizadas | `/usr/sbin/nologin` |
| Aplicación | `www-data`, `nextcloud` | Creados por el paquete | nologin |

Reglas:

- Ninguna cuenta de servicio tiene sudo.
- Ninguna cuenta humana comparte credenciales.
- Las claves SSH son ed25519 y tienen passphrase en el puesto, no en el servidor.
- `root` no inicia sesión por SSH.

### 3.2 Crear usuarios y grupos

```bash
# Grupos operativos
groupadd -g 2000 adminsis
groupadd -g 2001 helpdesk
groupadd -g 2002 backup

# Usuario nominal
useradd -m -s /bin/bash -G adminsis,sudo jperez
passwd jperez
chage -d 0 jperez          # obliga a cambiar contraseña en el primer login

# Cuenta de servicio sin login
useradd -r -s /usr/sbin/nologin -G backup svc-backup
```

### 3.3 sudoers por fichero

```bash
cat > /etc/sudoers.d/10-adminsis <<'EOF'
# Los administradores pueden todo, pero con contraseña
%adminsis ALL=(ALL:ALL) ALL

# Helpdesk: solo lectura de logs y reinicio de servicios concretos
%helpdesk ALL=(root) NOPASSWD: /usr/bin/systemctl restart nginx, \
                               /usr/bin/systemctl restart php8.2-fpm, \
                               /usr/bin/journalctl -u nginx
EOF
chmod 440 /etc/sudoers.d/10-adminsis
visudo -c
```

> `NOPASSWD` solo para comandos acotados y sin comodines que permitan escape (`systemctl` con `*` es peligroso).

### 3.4 SSH endurecido

```bash
cat > /etc/ssh/sshd_config.d/99-hardening.conf <<'EOF'
PermitRootLogin prohibit-password
PasswordAuthentication no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
AllowGroups adminsis helpdesk
MaxAuthTries 3
LoginGraceTime 20
ClientAliveInterval 300
ClientAliveCountMax 2
X11Forwarding no
AllowAgentForwarding no
AllowTcpForwarding no
EOF

sshd -t && systemctl restart ssh
```

> Antes de desactivar `PasswordAuthentication`, comprobar que la clave pública del usuario administrador funciona en una sesión nueva. Si no hay claves, mantener `yes` hasta distributarlas para no perder el acceso.

Distribuir claves:

```bash
install -d -m 700 -o jperez -g jperez /home/jperez/.ssh
cat >> /home/jperez/.ssh/authorized_keys <<'EOF'
ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAA... jperez@empresa
EOF
chown jperez:jperez /home/jperez/.ssh/authorized_keys
chmod 600 /home/jperez/.ssh/authorized_keys
```

## 4. Cuotas de disco

### 4.1 Activar cuotas en `/home` y `/srv/datos`

```bash
# 1. Editar fstab
cp /etc/fstab /etc/fstab.bak
sed -i 's|\(.* /home .*\) defaults|\1 defaults,usrquota,grpquota|' /etc/fstab
# Ejemplo resultante:
# UUID=... /home ext4 defaults,usrquota,grpquota 0 2

mount -o remount /home
apt install -y quota

# 2. Crear ficheros de cuota
quotacheck -cugm /home
quotaon -vug /home

# 3. Verificar
quotaon -p /home
repquota -s /home
```

### 4.2 Asignar cuotas

```bash
# 20 GB soft / 22 GB hard, 4000 inodos soft / 4500 hard
setquota -u jperez 20G 22G 4000 4500 /home
setquota -g adminsis 50G 55G 0 0 /home

# Consultar
quota -s jperez
repquota -s /home
```

### 4.3 Cuotas por proyecto en XFS (alternativa para `/srv`)

```bash
# fstab: /dev/sdb1 /srv xfs defaults,prjquota 0 2
mount -o remount /srv
xfs_quota -x -c 'project -s -p /srv/nextcloud/data 1001' /srv
xfs_quota -x -c 'limit -p bhard=500g 1001' /srv
xfs_quota -x -c 'report -h' /srv
```

> En Nextcloud la cuota se gestiona además a nivel de aplicación. La cuota del sistema es la red de seguridad; la de Nextcloud es la que ve el usuario.

### 4.4 Avisos

```bash
# /etc/warnquota.conf: enviar aviso al 90 %
cat > /etc/warnquota.conf <<'EOF'
MAIL_CMD = "/usr/sbin/sendmail -t"
FROM = "cuotas@empresa.local"
SUBJECT = "Uso de disco alto en %s"
CC_TO = "sistemas@empresa.local"
MESSAGE = "Estimado/a %s,\n\nSu directorio personal supera el 90%% de la cuota.\nUso actual: %s de %s.\n\nDepartamento de Sistemas"
EOF
```

## 5. Actualizaciones automáticas

```bash
cat > /etc/apt/apt.conf.d/20auto-upgrades <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
EOF

cat > /etc/apt/apt.conf.d/50unattended-upgrades <<'EOF'
Unattended-Upgrade::Origins-Pattern {
    "origin=Debian,codename=${distro_codename},label=Debian-Security";
    "origin=Debian,codename=${distro_codename}-security,label=Debian-Security";
};
Unattended-Upgrade::Remove-Unused-Kernel-Packages "true";
Unattended-Upgrade::Remove-Unused-Dependencies "true";
Unattended-Upgrade::Automatic-Reboot "false";
Unattended-Upgrade::Mail "admin@empresa.local";
EOF

systemctl enable --now unattended-upgrades
unattended-upgrade --dry-run --debug
```

> Solo se automatizan parches de **seguridad**. Los cambios de versión mayor se planifican en ventana.

## 6. Reloj y logs

### 6.1 NTP

```bash
cat > /etc/chrony/chrony.conf <<'EOF'
pool 2.debian.pool.ntp.org iburst
# Servidor interno si existe
# server 10.10.20.11 iburst prefer
driftfile /var/lib/chrony/chrony.drift
makestep 1.0 3
rtcsync
logdir /var/log/chrony
EOF
systemctl restart chrony
chronyc tracking
chronyc sources -v
```

### 6.2 journald con límites

```bash
mkdir -p /etc/systemd/journald.conf.d
cat > /etc/systemd/journald.conf.d/99-size.conf <<'EOF'
[Journal]
Storage=persistent
SystemMaxUse=2G
SystemMaxFileSize=200M
MaxRetentionSec=30day
ForwardToSyslog=yes
EOF
systemctl restart systemd-journald
journalctl --disk-usage
```

### 6.3 Envío a rsyslog central

```bash
apt install -y rsyslog
cat > /etc/rsyslog.d/50-central.conf <<'EOF'
# Enviar todo a srv-net01 (VLAN 20)
*.* @@10.10.20.11:514
EOF
systemctl restart rsyslog
logger -t prueba "test de log central"
# En srv-net01: tail -f /var/log/syslog | grep prueba
```

## 7. Fail2ban

```bash
cat > /etc/fail2ban/jail.d/sshd.local <<'EOF'
[sshd]
enabled = true
port = ssh
filter = sshd
logpath = /var/log/auth.log
maxretry = 4
findtime = 10m
bantime = 1h
bantime.increment = true
EOF
systemctl restart fail2ban
fail2ban-client status sshd
```

## 8. Auditoría básica

```bash
apt install -y auditd audispd-plugins
cat > /etc/audit/rules.d/10-base.rules <<'EOF'
# Cambios de identidad
-w /etc/passwd -p wa -k identity
-w /etc/group -p wa -k identity
-w /etc/sudoers -p wa -k sudoers
-w /etc/sudoers.d/ -p wa -k sudoers
-w /etc/ssh/sshd_config -p wa -k sshd
# Ejecución de privilegios
-a always,exit -F arch=b64 -S execve -C uid!=euid -F euid=0 -k setuid
# Módulos del kernel
-w /sbin/insmod -p x -k modules
-w /sbin/rmmod -p x -k modules
EOF
augenrules --load
auditctl -l
```

## 9. Checklist de aceptación

- [ ] `hostname -f` devuelve el FQDN correcto y `/etc/hosts` no tiene `127.0.1.1`.
- [ ] `chronyc tracking` con offset < 50 ms.
- [ ] SSH solo por clave; `root` no puede entrar con contraseña.
- [ ] `sudo -l` de cada grupo devuelve lo esperado.
- [ ] `quotaon -p /home` activo y `setquota` aplicado a un usuario de prueba.
- [ ] `unattended-upgrades` activo y con email configurado.
- [ ] Logs llegan a `srv-net01` (probar con `logger`).
- [ ] `fail2ban-client status sshd` muestra el jail activo.
