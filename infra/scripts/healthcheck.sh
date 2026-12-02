#!/usr/bin/env bash
# Comprobación rápida del laboratorio. Devuelve 0 si todo está OK.
# Uso: ./healthcheck.sh
set -uo pipefail

FAIL=0
CA_FILE="${CA_FILE:-}"
CURL_OPTS=(-fsS --max-time 6)
[[ -n "$CA_FILE" ]] && CURL_OPTS+=(--cacert "$CA_FILE")

pass() { printf '  OK    %s\n' "$*"; }
fail() { printf '  FALLO %s\n' "$*"; FAIL=$((FAIL + 1)); }

check_http() {
  local name="$1" url="$2"
  if curl "${CURL_OPTS[@]}" "$url" >/dev/null 2>&1; then pass "$name ($url)"; else fail "$name ($url)"; fi
}

check_tcp() {
  local name="$1" host="$2" port="$3"
  if timeout 5 bash -c "</dev/tcp/${host}/${port}" 2>/dev/null; then
    pass "$name ${host}:${port}"
  else
    fail "$name ${host}:${port}"
  fi
}

check_dns() {
  local name="$1" fqdn="$2" expected="$3" got
  got="$(dig +short "$fqdn" @10.10.20.10 2>/dev/null | head -1)"
  if [[ "$got" == "$expected" ]]; then pass "$name ($fqdn -> $got)"; else fail "$name ($fqdn -> '${got:-vacío}', esperado $expected)"; fi
}

check_disk() {
  local path="$1" limit=85 usage
  if [[ ! -d "$path" ]]; then
    printf '  SKIP  disco %s (no existe en este host)\n' "$path"
    return 0
  fi
  usage="$(df --output=pcent "$path" 2>/dev/null | tail -1 | tr -dc '0-9')"
  if [[ -n "$usage" && "$usage" -lt "$limit" ]]; then pass "disco $path (${usage}%)"; else fail "disco $path (${usage:-?}%, límite ${limit}%)"; fi
}

echo "== DNS =="
check_dns "DC" "srv-dc01.empresa.local" "10.10.20.10"
check_dns "Nextcloud" "cloud.empresa.local" "10.10.40.10"
check_dns "App" "app.empresa.local" "10.10.40.10"

echo "== Servicios TCP =="
check_tcp "LDAP" 10.10.20.10 389
check_tcp "SMB" 10.10.20.20 445
check_tcp "Nextcloud HTTP" 10.10.20.20 8080
check_tcp "App HTTP" 10.10.20.30 8080
check_tcp "PBS" 10.10.50.15 8007

echo "== HTTP =="
check_http "Nextcloud" "https://cloud.empresa.local/status.php"
check_http "App" "https://app.empresa.local/health.php"
check_http "Kuma" "https://status.empresa.local"

echo "== Disco =="
check_disk /
check_disk /srv

echo
if [[ $FAIL -eq 0 ]]; then
  echo "Resultado: OK"
  exit 0
fi
echo "Resultado: $FAIL comprobaciones fallidas"
exit 1
