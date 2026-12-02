# 09 · Uptime Kuma: monitorización y alertado

## 1. Objetivo

Detectar una caída **antes** que el usuario y dejar evidencia de disponibilidad:

- Monitorización de disponibilidad (ping, HTTP, TCP, palabra clave).
- Alertas por email y Telegram con escalado.
- Página de estado interna para el cliente.
- Monitor pasivo (*push*) para tareas de backup y cron.
- Retención y backup de la propia herramienta.

## 2. Despliegue

```yaml
# infra/docker/monitorizacion/docker-compose.yml
name: monitorizacion

services:
  uptime-kuma:
    image: louislam/uptime-kuma:1.23.16
    restart: unless-stopped
    ports:
      - "10.10.20.50:3001:3001"
    volumes:
      - kuma-data:/app/data
    environment:
      TZ: Europe/Madrid
      UPTIME_KUMA_DISABLE_STATS: "true"
    healthcheck:
      test: ["CMD", "extra/healthcheck"]
      interval: 60s
      timeout: 10s
      retries: 3
    security_opt: ["no-new-privileges:true"]
    logging:
      driver: json-file
      options: { max-size: "10m", max-file: "3" }

volumes:
  kuma-data:
```

```bash
docker compose up -d
docker compose logs -f
# http://10.10.20.50:3001 -> crear admin y activar 2FA
```

> Kuma usa SQLite en `/app/data/kuma.db`. Es un punto único: backup diario del volumen y prueba de restauración.

## 3. Catálogo de monitores

| Servicio | Tipo | Destino | Intervalo | Reintentos | Alerta |
|---|---|---|---:|---:|---|
| `srv-dc01` ICMP | Ping | `10.10.20.10` | 60 s | 3 | Crítica |
| `srv-dc01` LDAP | TCP | `10.10.20.10:389` | 60 s | 3 | Crítica |
| `srv-dc01` DNS | DNS | `empresa.local` vía `10.10.20.10` | 60 s | 3 | Crítica |
| `srv-files01` SMB | TCP | `10.10.20.20:445` | 60 s | 3 | Alta |
| Nextcloud | HTTP(s) keyword | `https://cloud.empresa.local/status.php` contiene `"installed":true` | 60 s | 3 | Alta |
| App | HTTP(s) keyword | `https://app.empresa.local/health.php` contiene `"status":"ok"` | 60 s | 3 | Alta |
| NPM | TCP | `10.10.40.10:443` | 60 s | 3 | Alta |
| PostgreSQL (indirecto) | HTTP(s) keyword | `https://app.empresa.local/health.php` contiene `"db":"ok"` | 120 s | 2 | Media |
| Backup restic | Push | token de `backup.sh` | 24 h + gracia 2 h | — | Crítica |
| Certificado | HTTP(s) | `https://cloud.empresa.local` + expiry | 12 h | 1 | Media (30 días) |
| PBS | HTTP(s) | `https://10.10.50.15:8007` | 300 s | 2 | Alta |
| Proxmox | HTTP(s) | `https://10.10.10.10:8006` | 120 s | 3 | Crítica |

> No monitorizar `localhost` desde el propio servicio: si el host cae, el monitor también. Kuma debe estar en un host distinto de los monitorizados (por eso `srv-mon01`).

### 3.1 Crear monitores por API (opcional)

Kuma no tiene API pública completa para crear monitores; se puede automatizar con la API de socket o importar un backup JSON. Para este proyecto se documenta la creación manual y se versiona el backup de la configuración.

## 4. Notificaciones

### 4.1 Email (SMTP)

`Settings → Notifications → Setup Email`:

| Campo | Valor |
|---|---|
| SMTP Host | `smtp.proveedor.example` |
| Port | `587` (STARTTLS) |
| Security | TLS |
| Username | `alertas@empresa.example` |
| From | `uptime@empresa.example` |
| To | `sistemas@empresa.example` |

> Probar con `Test` antes de asignar a los monitores. Si el proveedor exige SPF/DKIM, usar el dominio corporativo.

### 4.2 Telegram

1. Crear bot con `@BotFather` → token.
2. Obtener `chat_id` del grupo (`getUpdates`).
3. En Kuma: `Telegram` → token + chat id → `Test`.

### 4.3 Escalado

| Nivel | Condición | Destino | Tiempo |
|---|---|---|---|
| L1 | Caída confirmada (3 fallos) | Grupo Telegram sistemas | 3 min |
| L2 | 15 min sin recuperar | Email + llamada al responsable | 15 min |
| L3 | 60 min o servicio crítico | Dirección + activación de DR | 60 min |

Kuma no gestiona escalado nativo; se implementa con dos monitores del mismo servicio (uno con notificación L1 y otro con retardo/`retries` mayor para L2) o con un webhook a un pequeño script. Documentar la limitación.

## 5. Página de estado

`Status Pages → New`:

- Título: "Estado de los servicios — Nexo Soluciones".
- Slug: `status`.
- Monitores: solo los de cara al usuario (Nextcloud, app, DNS). **No** mostrar Proxmox, PBS ni el DC.
- Dominio personalizado: `status.empresa.local` vía NPM.
- Branding: logo y color corporativo.

> La página de estado no debe revelar topología interna ni versiones. Un atacante no necesita saber que el DC está en `10.10.20.10`.

## 6. Heartbeat para backups

Los backups silenciosos son backups que no existen. `backup.sh` hace una petición a una URL push de Kuma al terminar correctamente:

```bash
# En Kuma: Add New Monitor -> Push -> copiar URL
# https://status.empresa.local/api/push/XXXXXXXX?status=up&msg=OK
```

```bash
# Fragmento de infra/backup/backup.sh
if [[ -n "${KUMA_PUSH_URL:-}" ]]; then
  curl -fsS --max-time 10 "${KUMA_PUSH_URL}?status=up&msg=backup_ok" >/dev/null || true
fi
```

Si el backup no se ejecuta en 26 h, Kuma marca el monitor como DOWN y alerta. Esto detecta el fallo más peligroso: el cron que dejó de correr.

## 7. Mantenimiento y retención

- `Settings → Maintenance`: ventanas para parcheo (por ejemplo, último viernes de mes 22:00–00:00) y para restauraciones de prueba.
- Retención de heartbeats: 180 días para disponibilidad mensual; exportar métricas si se necesita histórico mayor.
- Revisar mensualmente monitores huérfanos (servicios retirados) y ajustar umbrales.

## 8. Backup de Kuma

```bash
# Backup en caliente (SQLite en modo WAL: usar .backup)
docker compose exec uptime-kuma sqlite3 /app/data/kuma.db ".backup '/app/data/backup.db'"
docker compose cp uptime-kuma:/app/data/backup.db /backup/kuma/kuma-$(date +%F).db

# Restauración
docker compose stop uptime-kuma
docker compose cp /backup/kuma/kuma-2026-01-15.db uptime-kuma:/app/data/kuma.db
docker compose start uptime-kuma
```

> No copiar `kuma.db` con `cp` mientras el servicio escribe: puede quedar corrupto. Usar `.backup` o parar el contenedor.

## 9. Problemas típicos

| Síntoma | Causa | Solución |
|---|---|---|
| Falsos positivos cada noche | Backup o tarea que reinicia servicios | Ventana de mantenimiento |
| Monitor HTTP 401 | Servicio con autenticación | Usar keyword en `/status.php` o cabecera |
| No llegan alertas | SMTP/Telegram mal o firewall | `Test` en notificaciones, revisar logs |
| Kuma no arranca tras actualizar | BD incompatible | Restaurar backup, fijar versión anterior |
| Muchos heartbeats y disco lleno | Retención larga | Ajustar retención y backup |
| Status page expone datos | Monitores internos publicados | Revisar selección de monitores |

## 10. Checklist de aceptación

- [ ] Kuma en `srv-mon01`, accesible por HTTPS a través de NPM.
- [ ] Al menos 10 monitores con umbrales justificados.
- [ ] Alerta de prueba recibida por email y Telegram.
- [ ] Apagar `srv-apps01` genera DOWN en < 5 min y UP al arrancar.
- [ ] Backup diario con monitor push y prueba de restauración de `kuma.db`.
- [ ] Status page pública interna sin datos sensibles.
- [ ] Ventana de mantenimiento configurada para el parcheo mensual.
