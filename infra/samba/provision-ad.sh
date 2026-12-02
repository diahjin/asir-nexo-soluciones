#!/usr/bin/env bash
# Provisiona un DC Samba AD en Debian 12.
# Uso: sudo ./provision-ad.sh
# Variables: REALM, DOMAIN, ADMINPASS (si no se pasan, se preguntan).
set -euo pipefail

REALM="${REALM:-EMPRESA.LOCAL}"
DOMAIN="${DOMAIN:-EMPRESA}"
DNS_FORWARDER="${DNS_FORWARDER:-1.1.1.1}"
IFACE="${IFACE:-ens18}"

log() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

[[ $EUID -eq 0 ]] || die "ejecutar como root"
[[ -f /etc/debian_version ]] || die "se esperaba Debian"

if [[ -z "${ADMINPASS:-}" ]]; then
  read -rsp "Contraseña para Administrator: " ADMINPASS
  echo
fi
[[ ${#ADMINPASS} -ge 12 ]] || die "la contraseña debe tener al menos 12 caracteres"

log "Instalando paquetes"
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y samba smbclient winbind libnss-winbind libpam-winbind \
  krb5-user acl attr quota dnsutils chrony

log "Deteniendo servicios antes del provisioning"
systemctl stop samba-ad-dc smbd nmbd winbind 2>/dev/null || true
systemctl disable samba-ad-dc smbd nmbd winbind 2>/dev/null || true
systemctl mask smbd nmbd winbind 2>/dev/null || true

if [[ -f /var/lib/samba/private/sam.ldb ]]; then
  die "ya existe un dominio provisionado en este host"
fi

log "Provisionando dominio $REALM"
samba-tool domain provision \
  --use-rfc2307 \
  --realm="$REALM" \
  --domain="$DOMAIN" \
  --server-role=dc \
  --dns-backend=SAMBA_INTERNAL \
  --adminpass="$ADMINPASS" \
  --option="dns forwarder = $DNS_FORWARDER" \
  --option="interfaces = lo $IFACE" \
  --option="bind interfaces only = yes"

log "Configurando Kerberos"
cp /var/lib/samba/private/krb5.conf /etc/krb5.conf

log "Arrancando Samba AD"
systemctl unmask samba-ad-dc
systemctl enable --now samba-ad-dc
sleep 3
systemctl --no-pager status samba-ad-dc | head -20

log "Creando estructura de OUs"
# Convierte "Empresa/Usuarios/Sistemas" en
# "OU=Sistemas,OU=Usuarios,OU=Empresa,DC=empresa,DC=local"
ou_dn() {
  local path="$1" dn=""
  local -a parts
  IFS='/' read -ra parts <<< "$path"
  for ((i=${#parts[@]}-1; i>=0; i--)); do
    dn+="OU=${parts[i]},"
  done
  printf '%sDC=empresa,DC=local\n' "$dn"
}

for ou in "Empresa" "Empresa/Usuarios" "Empresa/Usuarios/Direccion" \
          "Empresa/Usuarios/Sistemas" "Empresa/Usuarios/Comercial" \
          "Empresa/Usuarios/Servicio" "Empresa/Equipos" \
          "Empresa/Equipos/Puestos" "Empresa/Equipos/Servidores" \
          "Empresa/Equipos/Portatiles" "Empresa/Grupos" "Empresa/Servicios"; do
  samba-tool ou create "$(ou_dn "$ou")" 2>/dev/null || true
done
samba-tool ou create "OU=Quarantine,DC=empresa,DC=local" 2>/dev/null || true

log "Creando grupos base"
for g in Direccion Sistemas Comercial Servicio; do
  samba-tool group add "GG-$g" --groupou="OU=Grupos,OU=Empresa" 2>/dev/null || true
done
for g in DL-Datos-Sistemas DL-Datos-Comercial; do
  samba-tool group add "$g" --groupou="OU=Grupos,OU=Empresa" 2>/dev/null || true
done
samba-tool group add "AG-Servidores" --groupou="OU=Grupos,OU=Empresa" 2>/dev/null || true
samba-tool group addmembers "DL-Datos-Sistemas" "GG-Sistemas" 2>/dev/null || true
samba-tool group addmembers "AG-Servidores" "GG-Sistemas" 2>/dev/null || true

log "Aplicando política de contraseñas"
samba-tool domain passwordsettings set \
  --min-pwd-length=12 --complexity=on --history-length=24 \
  --min-pwd-age=1 --max-pwd-age=90 \
  --account-lockout-threshold=5 --account-lockout-duration=15 \
  --reset-account-lockout-after=15

log "Verificación"
samba-tool domain level show
host -t SRV "_kerberos._udp.${REALM,,}" 127.0.0.1 || true
smbclient -L localhost -U "administrator%${ADMINPASS}" | head -20

log "Provisioning completado. Siguiente: crear usuarios con usuarios-grupos.sh"
