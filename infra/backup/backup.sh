#!/usr/bin/env bash
# Backup diario: dumps de BD, datos de Nextcloud, configuración y restic.
# Uso: sudo ./backup.sh [--dry-run]
# Programar en /etc/cron.d/backup-nexo (ver docs/10-backups.md).
#
# Este script está pensado para ejecutarse EN CADA host que tenga datos:
#   - srv-apps01  -> dump de PostgreSQL
#   - srv-files01 -> dump de Nextcloud + rsync de /srv/nextcloud y /srv/datos
#   - srv-mon01   -> tar del volumen de Kuma
# Los bloques de servicios ausentes se omiten automáticamente. Si se centraliza
# en un solo host, montar los directorios por NFS/SSHFS o adaptar WEB_DIR/NC_DIR.
# Programar los hosts a horas distintas para no bloquear el repositorio restic.
set -Eeuo pipefail

ENV_FILE="${ENV_FILE:-/etc/restic/env}"
STAGING="${STAGING:-/var/backups/nexo}"
LOG="${LOG:-/var/log/backup-nexo.log}"
WEB_DIR="${WEB_DIR:-/opt/agenda}"
NC_DIR="${NC_DIR:-/opt/nextcloud}"
MON_DIR="${MON_DIR:-/opt/monitorizacion}"
KUMA_VOLUME="${KUMA_VOLUME:-monitorizacion_kuma-data}"
KUMA_PUSH_URL="${KUMA_PUSH_URL:-}"
ALERT_EMAIL="${ALERT_EMAIL:-}"
DRY_RUN=0
[[ "${1:-}" == "--dry-run" ]] && DRY_RUN=1

NC_MAINT=0
KUMA_STOPPED=0

log() { printf '%s %s\n' "$(date -Is)" "$*" | tee -a "$LOG"; }

notify() {
  local status="$1" msg="$2"
  if [[ -n "$KUMA_PUSH_URL" ]]; then
    curl -fsS --max-time 10 "${KUMA_PUSH_URL}?status=${status}&msg=${msg}" >/dev/null || true
  fi
}

cleanup() {
  if [[ $NC_MAINT -eq 1 ]]; then
    docker compose -f "$NC_DIR/docker-compose.yml" exec -T -u www-data app \
      php occ maintenance:mode --off >/dev/null 2>&1 || true
  fi
  if [[ $KUMA_STOPPED -eq 1 ]]; then
    docker compose -f "$MON_DIR/docker-compose.yml" start uptime-kuma >/dev/null 2>&1 || true
  fi
}

fail() {
  log "ERROR: $*"
  notify down "backup_failed"
  if [[ -n "$ALERT_EMAIL" ]] && command -v mail >/dev/null; then
    printf 'Backup fallido en %s: %s\n' "$(hostname)" "$*" | mail -s "[ALERTA] Backup Nexo" "$ALERT_EMAIL" || true
  fi
  exit 1
}

trap cleanup EXIT
trap 'fail "fallo en la línea $LINENO"' ERR

[[ $EUID -eq 0 ]] || fail "ejecutar como root"
command -v restic >/dev/null || fail "restic no instalado"
[[ -r "$ENV_FILE" ]] || fail "no se puede leer $ENV_FILE"
# shellcheck disable=SC1090
source "$ENV_FILE"

mkdir -p "$STAGING"/{postgres,nextcloud,kuma,config}
chmod 700 "$STAGING"

log "=== Inicio backup $(date +%F' '%T) (dry-run=$DRY_RUN) ==="
restic snapshots --last >/dev/null || fail "repositorio restic inaccesible"

# --- PostgreSQL de la app -------------------------------------------------
if [[ -f "$WEB_DIR/docker-compose.yml" ]]; then
  dump="$STAGING/postgres/agenda-$(date +%F-%H%M).dump"
  if [[ $DRY_RUN -eq 1 ]]; then
    log "DRY-RUN: pg_dump -> $dump"
  else
    docker compose -f "$WEB_DIR/docker-compose.yml" exec -T db \
      sh -c 'PGPASSWORD="$(cat /run/secrets/db_password)" pg_dump -U agenda -d agenda -Fc' > "$dump"
    [[ -s "$dump" ]] || fail "dump de PostgreSQL vacío"
    log "PostgreSQL: $(du -h "$dump" | cut -f1) en $dump"
  fi
else
  log "AVISO: $WEB_DIR no existe, se omite PostgreSQL"
fi

# --- Nextcloud: BD + datos ------------------------------------------------
if [[ -f "$NC_DIR/docker-compose.yml" ]]; then
  if [[ $DRY_RUN -eq 1 ]]; then
    log "DRY-RUN: mantenimiento Nextcloud + mariadb-dump + rsync de datos"
  else
    docker compose -f "$NC_DIR/docker-compose.yml" exec -T -u www-data app \
      php occ maintenance:mode --on >/dev/null
    NC_MAINT=1
    dump="$STAGING/nextcloud/nc-db-$(date +%F-%H%M).sql.gz"
    # La contraseña se lee del secreto montado: MARIADB_ROOT_PASSWORD_FILE no
    # queda exportada en las sesiones de `docker compose exec`.
    docker compose -f "$NC_DIR/docker-compose.yml" exec -T db \
      sh -c 'mariadb-dump -u root -p"$(cat /run/secrets/db_root)" --single-transaction --routines nextcloud' \
      | gzip > "$dump"
    [[ -s "$dump" ]] || fail "dump de Nextcloud vacío"
    # rsync de datos para tener una copia plana además de restic
    rsync -aHAX --delete /srv/nextcloud/ "$STAGING/nextcloud/data/"
    # El modo mantenimiento se desactiva al terminar restic (ver más abajo)
    log "Nextcloud: dump + datos sincronizados (mantenimiento activo)"
  fi
else
  log "AVISO: $NC_DIR no existe, se omite Nextcloud"
fi

# --- Uptime Kuma: parar, tar del volumen, arrancar ------------------------
if [[ -f "$MON_DIR/docker-compose.yml" ]]; then
  if [[ $DRY_RUN -eq 1 ]]; then
    log "DRY-RUN: tar del volumen $KUMA_VOLUME"
  else
    docker compose -f "$MON_DIR/docker-compose.yml" stop uptime-kuma >/dev/null
    KUMA_STOPPED=1
    docker run --rm -v "${KUMA_VOLUME}:/data:ro" -v "$STAGING/kuma:/backup" \
      alpine:3.20 tar czf "/backup/kuma-data-$(date +%F).tar.gz" -C /data . >/dev/null
    docker compose -f "$MON_DIR/docker-compose.yml" start uptime-kuma >/dev/null
    KUMA_STOPPED=0
    log "Kuma: volumen respaldado"
  fi
fi

# --- Configuración --------------------------------------------------------
if [[ $DRY_RUN -eq 0 ]]; then
  tar czf "$STAGING/config/etc-$(date +%F).tar.gz" \
    /etc/ssh/sshd_config.d /etc/restic/env /etc/cron.d/backup-nexo \
    /etc/network/interfaces /etc/nftables.conf 2>/dev/null || true
fi

# --- restic ---------------------------------------------------------------
BACKUP_PATHS=("$STAGING")
if [[ -d /srv/nextcloud ]]; then BACKUP_PATHS+=(/srv/nextcloud); fi
if [[ -d /srv/datos ]]; then BACKUP_PATHS+=(/srv/datos); fi

if [[ $DRY_RUN -eq 1 ]]; then
  log "DRY-RUN: restic backup ${BACKUP_PATHS[*]}"
else
  restic backup --tag "nexo" --host "$(hostname)" "${BACKUP_PATHS[@]}"
  restic forget --keep-daily 7 --keep-weekly 4 --keep-monthly 12 --prune
  restic check
  # Verificación profunda semanal (domingo)
  if [[ "$(date +%u)" == "7" ]]; then
    restic check --read-data-subset=5%
  fi
fi

# Desactivar mantenimiento de Nextcloud tras el backup
if [[ $NC_MAINT -eq 1 ]]; then
  docker compose -f "$NC_DIR/docker-compose.yml" exec -T -u www-data app \
    php occ maintenance:mode --off >/dev/null
  NC_MAINT=0
  log "Nextcloud: modo mantenimiento desactivado"
fi

notify up "backup_ok"
log "=== Fin backup $(date +%F' '%T) ==="
