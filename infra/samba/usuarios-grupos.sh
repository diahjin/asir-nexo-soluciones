#!/usr/bin/env bash
# Alta masiva de usuarios en Samba AD desde CSV.
# Formato: nombre,apellidos,usuario,departamento,puesto,email
# Uso: ./usuarios-grupos.sh altas.csv [--dry-run]
set -euo pipefail

CSV="${1:-}"
DRY_RUN=0
[[ "${2:-}" == "--dry-run" ]] && DRY_RUN=1
BASE_OU="OU=Usuarios,OU=Empresa"
OUT="credenciales-$(date +%F).csv"

log() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

[[ -n "$CSV" && -f "$CSV" ]] || die "uso: $0 <altas.csv> [--dry-run]"

# Normaliza el departamento a una OU existente
ou_for() {
  case "${1,,}" in
    direccion|dirección) echo "Direccion" ;;
    sistemas|sistemas\ ti) echo "Sistemas" ;;
    comercial) echo "Comercial" ;;
    servicio|servicio\ tecnico) echo "Servicio" ;;
    *) return 1 ;;
  esac
}

# Contraseña temporal con mayúscula, minúscula, dígito y símbolo
gen_pass() {
  local base
  base="$(openssl rand -base64 24 | tr -dc 'A-Za-z0-9' | cut -c1-12)"
  printf '%sAa1!' "$base"
}

[[ $DRY_RUN -eq 1 ]] || : > "$OUT"
[[ $DRY_RUN -eq 1 ]] || chmod 600 "$OUT"

log "Procesando $CSV (dry-run=$DRY_RUN)"
tail -n +2 "$CSV" | tr -d '\r' | while IFS=, read -r nombre apellidos usuario dept puesto email; do
  [[ -z "${usuario:-}" ]] && continue
  [[ "$usuario" =~ ^[a-z][a-z0-9.]{2,19}$ ]] || { log "SKIP usuario inválido: $usuario"; continue; }
  [[ "$email" =~ ^[^@]+@[^@]+\.[a-z]+$ ]] || { log "SKIP email inválido: $email"; continue; }

  if ! ou="$(ou_for "$dept")"; then
    log "SKIP departamento desconocido: $dept ($usuario)"
    continue
  fi

  if samba-tool user show "$usuario" >/dev/null 2>&1; then
    log "EXISTE $usuario, se omite"
    continue
  fi

  pass="$(gen_pass)"
  userou="OU=${ou},${BASE_OU}"
  cmd=(samba-tool user create "$usuario" "$pass"
       --given-name="$nombre" --surname="$apellidos"
       --mail-address="$email" --job-title="$puesto"
       --department="$ou" --userou="$userou"
       --must-change-password)

  if [[ $DRY_RUN -eq 1 ]]; then
    printf 'DRY-RUN: %q ' "${cmd[@]}"; echo
    continue
  fi

  if "${cmd[@]}" >/dev/null; then
    samba-tool group addmembers "GG-${ou}" "$usuario" >/dev/null 2>&1 || true
    printf '%s,%s,%s\n' "$usuario" "$pass" "$email" >> "$OUT"
    log "OK $usuario -> OU=$ou, grupo GG-$ou"
  else
    log "ERROR creando $usuario"
  fi
done

if [[ $DRY_RUN -eq 0 ]]; then
  log "Credenciales temporales en $OUT (permisos 600). Entregar y BORRAR."
fi
