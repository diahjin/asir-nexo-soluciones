#!/usr/bin/env bash
# Crea la plantilla Debian 12 cloud-init en Proxmox VE.
# Uso: ./crear-plantilla.sh [vmid] [storage]
# Requisitos: ejecutar como root en el nodo Proxmox con acceso a Internet.
set -euo pipefail

VMID="${1:-9000}"
STORAGE="${2:-local-zfs}"
TEMPLATE_NAME="${TEMPLATE_NAME:-tpl-debian12}"
IMAGE_URL="https://cloud.debian.org/images/cloud/bookworm/latest/debian-12-genericcloud-amd64.qcow2"
ISO_DIR="/var/lib/vz/template/iso"
IMAGE="${ISO_DIR}/debian-12-genericcloud-amd64.qcow2"

log() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

[[ $EUID -eq 0 ]] || die "ejecutar como root"
command -v qm >/dev/null || die "qm no encontrado: ¿estás en un nodo Proxmox?"
qm status "$VMID" >/dev/null 2>&1 && die "el VMID $VMID ya existe"

mkdir -p "$ISO_DIR"
if [[ ! -f "$IMAGE" ]]; then
  log "Descargando imagen cloud de Debian 12..."
  if command -v wget >/dev/null; then
    wget -q --show-progress -O "${IMAGE}.part" "$IMAGE_URL"
  elif command -v curl >/dev/null; then
    curl -fL --progress-bar -o "${IMAGE}.part" "$IMAGE_URL"
  else
    die "instala wget o curl para descargar la imagen"
  fi
  mv "${IMAGE}.part" "$IMAGE"
else
  log "Imagen ya presente: $IMAGE"
fi

log "Creando VM $VMID ($TEMPLATE_NAME)"
qm create "$VMID" \
  --name "$TEMPLATE_NAME" \
  --memory 2048 --cores 2 --cpu host \
  --net0 virtio,bridge=vmbr0 \
  --scsihw virtio-scsi-single \
  --ostype l26 \
  --agent enabled=1 \
  --serial0 socket \
  --vga serial0

log "Importando disco en $STORAGE"
qm importdisk "$VMID" "$IMAGE" "$STORAGE"

log "Configurando disco, cloud-init y arranque"
qm set "$VMID" --scsi0 "${STORAGE}:vm-${VMID}-disk-0,discard=on,ssd=1"
qm set "$VMID" --ide2 "${STORAGE}:cloudinit"
qm set "$VMID" --boot order=scsi0
qm set "$VMID" --ipconfig0 ip=dhcp
qm set "$VMID" --ciuser admin
qm set "$VMID" --tags plantilla,debian12

log "Convirtiendo en plantilla"
qm template "$VMID"

log "Listo. Clona con: qm clone $VMID <nuevo-id> --name <host> --full"
