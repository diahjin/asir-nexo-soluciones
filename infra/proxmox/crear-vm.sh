#!/usr/bin/env bash
# Clona la plantilla Debian 12 y configura red, CPU, RAM y disco vía cloud-init.
# Uso: ./crear-vm.sh <nombre> <ip> [vcpu] [ram_mb] [disco_gb] [vlan]
# Ejemplo: ./crear-vm.sh srv-dc01 10.10.20.10 2 4096 40 20
set -euo pipefail

TEMPLATE="${TEMPLATE:-9000}"
STORAGE="${STORAGE:-local-zfs}"
BRIDGE="${BRIDGE:-vmbr0}"
CIDR="${CIDR:-24}"
SSH_KEY="${SSH_KEY:-/root/.ssh/id_ed25519.pub}"
CIUSER="${CIUSER:-admin}"
# El DC se apunta a sí mismo una vez provisionado; durante la instalación usar NAMESERVER=1.1.1.1.
NAMESERVER="${NAMESERVER:-10.10.20.10}"

log() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
usage() { sed -n '2,4p' "$0"; exit 1; }

[[ $# -ge 2 ]] || usage
NAME="$1"
IP="$2"
VCPU="${3:-2}"
RAM="${4:-2048}"
DISK="${5:-20}"
VLAN="${6:-20}"
GATEWAY="${GATEWAY:-10.10.${VLAN}.1}"

[[ $EUID -eq 0 ]] || die "ejecutar como root"
command -v qm >/dev/null || die "qm no encontrado"
[[ -f "$SSH_KEY" ]] || die "no existe la clave pública $SSH_KEY"
[[ "$NAME" =~ ^[a-z0-9-]+$ ]] || die "nombre inválido (minúsculas, números y guiones)"
[[ "$IP" =~ ^10\.10\.[0-9]{1,3}\.[0-9]{1,3}$ ]] || die "IP fuera del plan 10.10.0.0/16"

VMID="$(pvesh get /cluster/nextid)"
log "VM $NAME -> VMID $VMID (${VCPU} vCPU, ${RAM} MB, ${DISK} GB, VLAN ${VLAN})"

qm clone "$TEMPLATE" "$VMID" --name "$NAME" --full --storage "$STORAGE"
qm set "$VMID" \
  --cores "$VCPU" \
  --memory "$RAM" \
  --balloon 0 \
  --net0 "virtio,bridge=${BRIDGE},tag=${VLAN}" \
  --ipconfig0 "ip=${IP}/${CIDR},gw=${GATEWAY}" \
  --nameserver "$NAMESERVER" \
  --searchdomain "empresa.local" \
  --ciuser "$CIUSER" \
  --sshkeys "$SSH_KEY" \
  --tags "asir,${NAME}"

# Redimensionar solo si el disco solicitado es mayor que el de la plantilla (8G)
if [[ "$DISK" -gt 8 ]]; then
  qm resize "$VMID" scsi0 "${DISK}G"
fi

qm start "$VMID"
log "Arrancada. Consola: qm terminal $VMID"
log "Comprobar IP: qm guest cmd $VMID network-get-interfaces | jq"
