#!/usr/bin/env bash
# Verifica la integridad de los backups y restaura una muestra.
# Uso: sudo ./restore-test.sh
# Genera un informe en docs/evidencias/restore-YYYY-MM-DD.md
set -Eeuo pipefail

ENV_FILE="${ENV_FILE:-/etc/restic/env}"
REPORT_DIR="${REPORT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/docs/evidencias}"
TMP="$(mktemp -d /var/tmp/restore-test.XXXXXX)"
DATE="$(date +%F)"
REPORT="$REPORT_DIR/restore-$DATE.md"
RESTIC_HOST="${RESTIC_HOST:-$(hostname)}"
FAILS=0

log() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
ok()  { log "OK   $*"; }
ko()  { log "FALLO $*"; FAILS=$((FAILS + 1)); }

cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

[[ $EUID -eq 0 ]] || { echo "ejecutar como root" >&2; exit 1; }
command -v restic >/dev/null || { echo "restic no instalado" >&2; exit 1; }
[[ -r "$ENV_FILE" ]] || { echo "no se puede leer $ENV_FILE" >&2; exit 1; }
# shellcheck disable=SC1090
source "$ENV_FILE"

mkdir -p "$REPORT_DIR"
{
  echo "# Prueba de restauración — $DATE"
  echo
  echo "- Host: $(hostname)"
  echo "- Repositorio: ${RESTIC_REPOSITORY%%:*}"
  echo "- Inicio: $(date +%H:%M:%S)"
  echo
} > "$REPORT"

log "1/5 restic check"
if restic check >/dev/null 2>&1; then ok "integridad de metadatos"; else ko "restic check"; fi

log "2/5 últimas snapshots"
restic snapshots --last --host "$RESTIC_HOST" | tee -a "$REPORT" || ko "listar snapshots"

log "3/5 restaurar y validar dump de PostgreSQL"
PG_PATH="$(restic ls latest --host "$RESTIC_HOST" 2>/dev/null | grep -E '/postgres/.*\.dump$' | tail -1 || true)"
if [[ -n "$PG_PATH" ]]; then
  if restic dump --host "$RESTIC_HOST" latest "$PG_PATH" > "$TMP/db.dump" 2>/dev/null && [[ -s "$TMP/db.dump" ]]; then
    if command -v pg_restore >/dev/null; then
      if pg_restore --list "$TMP/db.dump" >/dev/null 2>&1; then
        ok "dump PostgreSQL válido ($(du -h "$TMP/db.dump" | cut -f1))"
        echo "- PostgreSQL: OK ($PG_PATH)" >> "$REPORT"
      else
        ko "pg_restore --list falló"
      fi
    else
      ok "dump descargado; pg_restore no instalado, no se valida"
    fi
  else
    ko "no se pudo extraer el dump"
  fi
else
  ko "no se encontró dump de PostgreSQL en la snapshot"
fi

log "4/5 restaurar un fichero de Nextcloud y comparar checksum"
NC_FILE="$(restic ls latest --host "$RESTIC_HOST" 2>/dev/null | grep -E '/nextcloud/data/.*/files/[^/]+$' | head -1 || true)"
if [[ -n "$NC_FILE" ]]; then
  if restic dump --host "$RESTIC_HOST" latest "$NC_FILE" > "$TMP/muestra" 2>/dev/null && [[ -s "$TMP/muestra" ]]; then
    if [[ -r "$NC_FILE" ]]; then
      if [[ "$(sha256sum "$TMP/muestra" | cut -d' ' -f1)" == "$(sha256sum "$NC_FILE" | cut -d' ' -f1)" ]]; then
        ok "checksum coincide: $NC_FILE"
        echo "- Nextcloud: OK ($NC_FILE)" >> "$REPORT"
      else
        ko "checksum distinto: $NC_FILE"
      fi
    else
      ok "fichero restaurado (original no accesible): $NC_FILE"
    fi
  else
    ko "no se pudo restaurar $NC_FILE"
  fi
else
  ko "no se encontró ningún fichero de Nextcloud"
fi

log "5/5 validar tar de Kuma"
KUMA_TAR="$(restic ls latest --host "$RESTIC_HOST" 2>/dev/null | grep -E 'kuma-data-.*\.tar\.gz$' | tail -1 || true)"
if [[ -n "$KUMA_TAR" ]]; then
  if restic dump --host "$RESTIC_HOST" latest "$KUMA_TAR" > "$TMP/kuma.tar.gz" 2>/dev/null && tar tzf "$TMP/kuma.tar.gz" >/dev/null 2>&1; then
    ok "tar de Kuma íntegro"
    echo "- Kuma: OK" >> "$REPORT"
  else
    ko "tar de Kuma corrupto"
  fi
else
  ko "no se encontró tar de Kuma"
fi

{
  echo
  echo "- Fin: $(date +%H:%M:%S)"
  echo "- Resultado: $([[ $FAILS -eq 0 ]] && echo 'OK' || echo "KO ($FAILS fallos)")"
  echo "- Responsable: ${SUDO_USER:-root}"
} >> "$REPORT"

log "Informe: $REPORT"
[[ $FAILS -eq 0 ]] || exit 1
