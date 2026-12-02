# 07 · Docker: aplicación web y base de datos

## 1. Objetivo

Desplegar en `srv-apps01` una aplicación web interna (`app.empresa.local`) con:

- Stack reproducible con Docker Compose y versiones fijadas.
- Base de datos PostgreSQL con volumen persistente y healthcheck.
- Secretos fuera de la imagen y del repositorio.
- Contenedores sin privilegios, con límites de recursos y logs rotados.
- Copia de seguridad de la BD y procedimiento de restauración.
- Publicación exclusivamente a través de NPM.

La aplicación de ejemplo es una pequeña agenda de incidencias (PHP + PDO + PostgreSQL). Sirve para demostrar el ciclo completo: código, imagen, BD, proxy, backup y monitorización.

## 2. Estructura

```text
infra/docker/web/
├── docker-compose.yml
├── .env.example
├── app/
│   ├── Dockerfile
│   ├── public/index.php
│   └── src/db.php
└── db/
    └── init/01-schema.sql
```

## 3. Imagen de la aplicación

```dockerfile
# infra/docker/web/app/Dockerfile
FROM php:8.3-apache-bookworm

# Extensiones necesarias
RUN apt-get update && apt-get install -y --no-install-recommends \
        libpq-dev curl \
    && docker-php-ext-install pdo_pgsql opcache \
    && a2enmod headers remoteip \
    && rm -rf /var/lib/apt/lists/*

# Configuración de PHP para producción
COPY php.ini /usr/local/etc/php/conf.d/zz-app.ini

# Código
COPY public/ /var/www/html/
COPY src/ /var/www/src/

# Usuario sin privilegios: Apache ya corre como www-data para el worker,
# el master necesita root para abrir el puerto 80. Se mitiga con cap_drop.
RUN chown -R www-data:www-data /var/www

HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD curl -fsS http://localhost/health.php || exit 1

EXPOSE 80
```

```ini
; php.ini
expose_php = Off
display_errors = Off
log_errors = On
error_log = /dev/stderr
memory_limit = 256M
upload_max_filesize = 16M
post_max_size = 16M
session.cookie_httponly = 1
session.cookie_secure = 1
session.cookie_samesite = Lax
opcache.enable = 1
opcache.validate_timestamps = 0
```

> `opcache.validate_timestamps=0` obliga a reiniciar el contenedor tras cambiar código. En este proyecto el código se hornea en la imagen, así que es correcto.

## 4. Docker Compose

```yaml
# infra/docker/web/docker-compose.yml
name: agenda

services:
  db:
    image: postgres:16-alpine
    restart: unless-stopped
    environment:
      POSTGRES_DB: agenda
      POSTGRES_USER: agenda
      POSTGRES_PASSWORD_FILE: /run/secrets/db_password
    volumes:
      - pgdata:/var/lib/postgresql/data
      - ./db/init:/docker-entrypoint-initdb.d:ro
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U agenda -d agenda"]
      interval: 10s
      timeout: 5s
      retries: 10
    networks: [backend]
    security_opt: ["no-new-privileges:true"]
    logging:
      driver: json-file
      options: { max-size: "10m", max-file: "3" }

  app:
    build:
      context: ./app
    image: ghcr.io/<usuario>/agenda:1.0.0
    restart: unless-stopped
    depends_on:
      db:
        condition: service_healthy
    environment:
      APP_ENV: production
      DB_HOST: db
      DB_NAME: agenda
      DB_USER: agenda
      DB_PASSWORD_FILE: /run/secrets/db_password
      APP_URL: https://app.empresa.local
    ports:
      - "10.10.20.30:8080:80"
    volumes:
      - ./app/public:/var/www/html:ro
    secrets: [db_password]
    networks: [backend]
    read_only: true
    tmpfs:
      - /tmp
      - /var/run/apache2
      - /var/lock/apache2
    cap_drop: [ALL]
    cap_add: [CHOWN, SETUID, SETGID, DAC_OVERRIDE, NET_BIND_SERVICE]
    security_opt: ["no-new-privileges:true"]
    deploy:
      resources:
        limits:
          cpus: "1.0"
          memory: 512M
    healthcheck:
      test: ["CMD", "curl", "-fsS", "http://localhost/health.php"]
      interval: 30s
      timeout: 5s
      retries: 3
      start_period: 20s
    logging:
      driver: json-file
      options: { max-size: "10m", max-file: "3" }

volumes:
  pgdata:

networks:
  backend:
    driver: bridge

secrets:
  db_password:
    file: ./secrets/db_password.txt
```

### 4.1 `.env.example`

```dotenv
# Copiar a .env y completar. Nunca subir .env al repositorio.
COMPOSE_PROJECT_NAME=agenda
APP_VERSION=1.0.0
TZ=Europe/Madrid
```

### 4.2 Secretos

```bash
mkdir -p secrets
openssl rand -base64 32 > secrets/db_password.txt
chmod 600 secrets/db_password.txt
```

> En un entorno con Swarm/K8s se usarían secretos nativos. Con Compose, el secreto es un fichero montado en `/run/secrets`; el proceso lo lee de ahí, nunca de una variable de entorno visible en `docker inspect`.

## 5. Aplicación de ejemplo

```php
<?php
// app/public/index.php
declare(strict_types=1);
require __DIR__ . '/../src/db.php';

$pdo = db();
$incidencias = $pdo->query(
    'SELECT id, titulo, estado, creada_en FROM incidencias ORDER BY creada_en DESC LIMIT 20'
)->fetchAll();
?>
<!doctype html>
<html lang="es">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Agenda de incidencias</title>
  <style>
    body{font-family:system-ui,sans-serif;margin:2rem;background:#f6f7f9}
    table{border-collapse:collapse;width:100%;background:#fff}
    th,td{padding:.6rem .8rem;border-bottom:1px solid #e5e7eb;text-align:left}
    .ok{color:#166534}.ko{color:#b91c1c}
  </style>
</head>
<body>
  <h1>Agenda de incidencias</h1>
  <p>Servicio interno de Nexo Soluciones. Datos en PostgreSQL.</p>
  <table>
    <thead><tr><th>#</th><th>Título</th><th>Estado</th><th>Creada</th></tr></thead>
    <tbody>
    <?php foreach ($incidencias as $i): ?>
      <tr>
        <td><?= htmlspecialchars((string)$i['id']) ?></td>
        <td><?= htmlspecialchars($i['titulo']) ?></td>
        <td class="<?= $i['estado'] === 'abierta' ? 'ko' : 'ok' ?>">
          <?= htmlspecialchars($i['estado']) ?>
        </td>
        <td><?= htmlspecialchars($i['creada_en']) ?></td>
      </tr>
    <?php endforeach; ?>
    </tbody>
  </table>
</body>
</html>
```

```php
<?php
// app/src/db.php
declare(strict_types=1);

function db(): PDO
{
    static $pdo = null;
    if ($pdo instanceof PDO) {
        return $pdo;
    }

    $password = trim((string)file_get_contents(getenv('DB_PASSWORD_FILE') ?: '/run/secrets/db_password'));
    $dsn = sprintf(
        'pgsql:host=%s;dbname=%s',
        getenv('DB_HOST') ?: 'db',
        getenv('DB_NAME') ?: 'agenda'
    );

    $pdo = new PDO($dsn, getenv('DB_USER') ?: 'agenda', $password, [
        PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
        PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
        PDO::ATTR_EMULATE_PREPARES => false,
    ]);
    return $pdo;
}
```

```sql
-- db/init/01-schema.sql
CREATE TABLE IF NOT EXISTS incidencias (
    id        SERIAL PRIMARY KEY,
    titulo    TEXT NOT NULL,
    estado    TEXT NOT NULL DEFAULT 'abierta'
              CHECK (estado IN ('abierta', 'en_curso', 'cerrada')),
    creada_en TIMESTAMPTZ NOT NULL DEFAULT now()
);

INSERT INTO incidencias (titulo, estado) VALUES
  ('Alta de usuario en AD', 'cerrada'),
  ('Revisar backup de Nextcloud', 'en_curso'),
  ('Actualizar certificado del proxy', 'abierta')
ON CONFLICT DO NOTHING;
```

```php
<?php
// app/public/health.php
header('Content-Type: application/json');
try {
    require __DIR__ . '/../src/db.php';
    db()->query('SELECT 1');
    echo json_encode(['status' => 'ok', 'db' => 'ok']);
} catch (Throwable $e) {
    http_response_code(503);
    echo json_encode(['status' => 'error', 'db' => 'ko']);
}
```

## 6. Puesta en marcha

```bash
# En srv-apps01: copiar infra/docker/web a /opt/agenda
sudo mkdir -p /opt/agenda && sudo cp -a infra/docker/web/. /opt/agenda/
cd /opt/agenda
cp .env.example .env
docker compose build --pull
docker compose up -d
docker compose ps
curl -fsS http://10.10.20.30:8080/health.php | jq
docker compose logs --tail=50 app db
```

> `backup.sh` espera los stacks en `/opt/agenda`, `/opt/nextcloud` y `/opt/monitorizacion`. Si los
> despliegas en otra ruta, exporta `WEB_DIR`, `NC_DIR` o `MON_DIR` antes de ejecutarlo.

### 6.1 Publicar la imagen en GHCR (opcional)

```bash
echo "$GHCR_TOKEN" | docker login ghcr.io -u <usuario> --password-stdin
docker build -t ghcr.io/<usuario>/agenda:1.0.0 ./app
docker push ghcr.io/<usuario>/agenda:1.0.0
```

El workflow de CI (`.github/workflows/ci.yml`) valida sintaxis, `docker compose config` y, si hay token, construye la imagen sin publicarla.

## 7. Endurecimiento

| Medida | Implementación |
|---|---|
| Sin privilegios extra | `security_opt: no-new-privileges`, `cap_drop: ALL` + mínimas |
| Root FS de solo lectura | `read_only: true` + `tmpfs` para rutas de escritura |
| Límites | `deploy.resources.limits` (CPU/RAM) |
| Logs acotados | `json-file` con `max-size` y `max-file` |
| Red interna | `backend` sin exposición; solo `app` publica |
| Secretos | ficheros en `/run/secrets`, permisos 600 |
| Imágenes fijadas | tags concretos, no `latest` |
| Actualizaciones | `docker scout` / `trivy image` en CI |

```bash
# Escaneo de vulnerabilidades (local)
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock \
  aquasec/trivy:latest image ghcr.io/<usuario>/agenda:1.0.0
```

## 8. Base de datos: operación

### 8.1 Acceso

```bash
docker compose exec db psql -U agenda -d agenda
# \dt  \d incidencias  \q
```

### 8.2 Backup lógico

```bash
mkdir -p /backup/postgres
docker compose exec -T db pg_dump -U agenda -d agenda -Fc \
  > /backup/postgres/agenda-$(date +%F-%H%M).dump
```

### 8.3 Restauración

```bash
# Nunca sobre la BD en caliente sin avisar. Crear una BD de verificación:
docker compose exec -T db createdb -U agenda agenda_restore
docker compose exec -T db pg_restore -U agenda -d agenda_restore --clean --if-exists \
  < /backup/postgres/agenda-2026-01-15-0230.dump
docker compose exec db psql -U agenda -d agenda_restore -c 'SELECT count(*) FROM incidencias;'
```

### 8.4 Migraciones

El proyecto usa un esquema inicial idempotente (`CREATE TABLE IF NOT EXISTS`). Para cambios posteriores:

- Versionar los `.sql` en `db/init/` con prefijo numérico.
- En producción, aplicar con una herramienta (Flyway, Liquibase) o un job controlado; **no** confiar en `docker-entrypoint-initdb.d`, que solo se ejecuta con el volumen vacío.

## 9. Problemas típicos

| Síntoma | Causa | Solución |
|---|---|---|
| `app` reinicia en bucle | BD no lista | Revisar `depends_on` con `condition: service_healthy` |
| 500 al cargar | Credenciales o host BD | `docker compose logs app`, probar `psql` desde `db` |
| 502 en NPM | Puerto o firewall | `curl http://10.10.20.30:8080/health.php` desde NPM |
| `read_only` rompe Apache | Rutas no cubiertas por tmpfs | Añadir `tmpfs` para `run/lock`, `var/run` |
| Disco lleno | Volumen o logs | `docker system df`, límites de log, alerta de disco |
| Cambios de código no se ven | Código horneado + opcache | Rebuild de imagen y recrear |

## 10. Checklist de aceptación

- [ ] `docker compose config` sin errores y `ps` con `healthy`.
- [ ] `https://app.empresa.local` responde y muestra datos de PostgreSQL.
- [ ] `secrets/` y `.env` fuera de Git (verificar `git status`).
- [ ] Contenedor `app` con `read_only`, `cap_drop` y límites aplicados.
- [ ] Dump y restauración en `agenda_restore` verificados.
- [ ] Monitor de Uptime Kuma sobre `/health.php` en estado UP.
- [ ] Imagen escaneada sin vulnerabilidades críticas.
