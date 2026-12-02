#!/usr/bin/env bash
# Base común para VMs Debian 12 del laboratorio.
# Aplica paquetes, sysctl, SSH, chrony, journald y fail2ban.
# Uso: sudo ./instalar-base.sh
# IMPORTANTE: instalar antes la clave pública SSH; el script desactiva el login por contraseña.
set -euo pipefail

log() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
[[ $EUID -eq 0 ]] || { echo "ejecutar como root" >&2; exit 1; }

log "Instalando paquetes base"
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y sudo vim htop curl wget git unzip rsync chrony \
  qemu-guest-agent fail2ban unattended-upgrades apt-listchanges \
  acl attr quota lsof tcpdump nmap net-tools dnsutils rsyslog

log "Sysctl de hardening"
cat > /etc/sysctl.d/99-hardening.conf <<'EOF'
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv6.conf.all.accept_redirects = 0
net.ipv4.ip_forward = 0
net.ipv4.tcp_syncookies = 1
net.ipv4.conf.all.rp_filter = 1
net.ipv4.conf.default.rp_filter = 1
net.ipv4.icmp_echo_ignore_broadcasts = 1
kernel.randomize_va_space = 2
fs.protected_hardlinks = 1
fs.protected_symlinks = 1
EOF
sysctl --system >/dev/null

log "SSH endurecido"
if ! grep -rqs . /root/.ssh/authorized_keys /home/*/.ssh/authorized_keys 2>/dev/null; then
  log "AVISO: no se han encontrado claves SSH. Se mantiene el login por contraseña."
  SSH_PASS="yes"
else
  SSH_PASS="no"
fi
cat > /etc/ssh/sshd_config.d/99-hardening.conf <<EOF
PermitRootLogin prohibit-password
PasswordAuthentication ${SSH_PASS}
KbdInteractiveAuthentication no
PubkeyAuthentication yes
MaxAuthTries 3
LoginGraceTime 20
X11Forwarding no
AllowAgentForwarding no
EOF
sshd -t
systemctl restart ssh

log "journald con límites"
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

log "fail2ban para SSH"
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
systemctl enable --now fail2ban
systemctl restart fail2ban

log "Actualizaciones de seguridad automáticas"
cat > /etc/apt/apt.conf.d/20auto-upgrades <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
EOF

log "Servicios habilitados"
systemctl enable --now qemu-guest-agent chrony

log "Base aplicada. Revisar /etc/network/interfaces y /etc/hosts antes de reiniciar."
