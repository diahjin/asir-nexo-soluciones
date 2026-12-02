#!/usr/bin/env bash
# Hook de DHCP para registrar el nombre del cliente en el DNS de Samba.
# Invocado desde dhcpd.conf (on commit) o manualmente para pruebas.
# Requiere un keytab con una cuenta de máquina autorizada a actualizar la zona.
#
# Instalación:
#   install -m 750 dhcp-ddns-hook.sh /usr/local/sbin/
#   chown root:root /usr/local/sbin/dhcp-ddns-hook.sh
#
# El keytab debe pertenecer a una cuenta con permisos de actualización DNS.
# Ver docs/05-dns-dhcp.md §4.
set -euo pipefail

NAME="${1:-}"
IP="${2:-}"
DNS_SERVER="${DNS_SERVER:-10.10.20.10}"
ZONE="${ZONE:-empresa.local}"
KEYTAB="${KEYTAB:-/etc/dhcp/dhcpd.keytab}"
LOG="${LOG:-/var/log/dhcp-ddns.log}"

log() { printf '%s %s\n' "$(date -Is)" "$*" >> "$LOG"; }

if [[ -z "$NAME" || -z "$IP" ]]; then
  log "ERROR: uso $0 <nombre> <ip>"
  exit 1
fi
if [[ ! "$NAME" =~ ^[a-zA-Z0-9][a-zA-Z0-9-]{0,62}$ ]]; then
  log "ERROR: nombre inválido '$NAME'"
  exit 1
fi
if [[ ! "$IP" =~ ^10\.10\.[0-9]{1,3}\.[0-9]{1,3}$ ]]; then
  log "ERROR: IP fuera del plan '$IP'"
  exit 1
fi
if [[ ! -r "$KEYTAB" ]]; then
  log "ERROR: keytab no legible $KEYTAB"
  exit 1
fi

export KRB5_KTNAME="$KEYTAB"

if nsupdate -g <<EOF
server ${DNS_SERVER}
zone ${ZONE}
update delete ${NAME}.${ZONE}. A
update add ${NAME}.${ZONE}. 3600 A ${IP}
send
EOF
then
  log "OK ${NAME} -> ${IP}"
else
  log "ERROR actualizando ${NAME} -> ${IP}"
  exit 1
fi
