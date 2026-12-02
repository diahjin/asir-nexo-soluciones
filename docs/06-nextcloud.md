# 06 · Nextcloud: ficheros, cuotas e integración con AD

## 1. Objetivo

Proporcionar a los 18 usuarios un espacio de colaboración con:

- Autenticación contra Samba AD (sin cuentas duplicadas).
- Cuota por usuario (20 GB) y por grupo.
- Acceso por HTTPS a través de NPM (`cloud.empresa.local`).
- Copia de seguridad coherente (BD + datos) y restauración probada.
- Sincronización de escritorio y acceso web/móvil.

## 2. Dimensionado y ubicación

| Recurso | Valor |
|---|---|
| Host | `srv-files01` (`10.10.20.20`) |
| vCPU / RAM | 4 / 8 GB |
| Disco SO | 40 GB |
| Datos | `/srv/nextcloud` en disco separado de 500 GB (ext4) |
| BD | MariaDB 10.11 en contenedor, volumen propio |
| Cache | Redis 7 |
| Publicación | NPM → `http://10.10.20.20:8080` |

> Nextcloud **no** se publica directamente. Solo acepta tráfico desde `10.10.40.10` (regla de firewall) y confía en las cabeceras del proxy.

## 3. Despliegue con Docker Compose

Fichero completo en [`infra/docker/nextcloud/docker-compose.yml`](../infra/docker/nextcloud/docker-compose.yml).

```yaml
services:
  db:
    image: mariadb:10.11
    restart: unless-stopped
    command: >
      --transaction-isolation=READ-COMMITTED
      --log-bin=binlog
      --binlog-format=ROW
      --innodb-buffer-pool-size=1G
    environment:
      MARIADB_ROOT_PASSWORD_FILE: /run/secrets/db_root
      MARIADB_DATABASE: nextcloud
      MARIADB_USER: nextcloud
      MARIADB_PASSWORD_FILE: /run/secrets/db_pass
    volumes:
      - db:/var/lib/mysql
    healthcheck:
      test: ["CMD", "healthcheck.sh", "--connect", "--innodb_initialized"]
      interval: 10s
      timeout: 5s
      retries: 12

  redis:
    image: redis:7-alpine
    restart: unless-stopped
    command: redis-server --requirepass ${REDIS_PASSWORD}
    volumes:
      - redis:/data

  app:
    image: nextcloud:29-apache
    restart: unless-stopped
    depends_on:
      db: { condition: service_healthy }
      redis: { condition: service_started }
    ports:
      - "10.10.20.20:8080:80"
    environment:
      MYSQL_HOST: db
      MYSQL_DATABASE: nextcloud
      MYSQL_USER: nextcloud
      MYSQL_PASSWORD_FILE: /run/secrets/db_pass
      REDIS_HOST: redis
      REDIS_HOST_PASSWORD: ${REDIS_PASSWORD}
      NEXTCLOUD_ADMIN_USER: admin
      NEXTCLOUD_ADMIN_PASSWORD_FILE: /run/secrets/nc_admin
      NEXTCLOUD_TRUSTED_DOMAINS: "cloud.empresa.local npm01 10.10.20.20"
      OVERWRITEPROTOCOL: https
      OVERWRITECLIURL: https://cloud.empresa.local
      TRUSTED_PROXIES: 10.10.40.10
      PHP_MEMORY_LIMIT: 1G
      PHP_UPLOAD_LIMIT: 10G
    volumes:
      - /srv/nextcloud/html:/var/www/html
      - /srv/nextcloud/data:/var/www/html/data
      - ./config/php-custom.ini:/usr/local/etc/php/conf.d/zz-custom.ini:ro
    healthcheck:
      test: ["CMD", "curl", "-fsS", "http://localhost/status.php"]
      interval: 30s
      timeout: 10s
      retries: 5

  cron:
    image: nextcloud:29-apache
    restart: unless-stopped
    depends_on: [app]
    entrypoint: /cron.sh
    volumes:
      - /srv/nextcloud/html:/var/www/html
      - /srv/nextcloud/data:/var/www/html/data

volumes:
  db:
  redis:

secrets:
  db_root:
    file: ./secrets/db_root.txt
  db_pass:
    file: ./secrets/db_pass.txt
  nc_admin:
    file: ./secrets/nc_admin.txt
```

### 3.1 Preparación

```bash
# En srv-files01, como root: copiar infra/docker/nextcloud a /opt/nextcloud
mkdir -p /opt/nextcloud && cd /opt/nextcloud
mkdir -p /srv/nextcloud/{html,data} secrets
chown -R www-data:www-data /srv/nextcloud

# Secretos (nunca en Git)
openssl rand -base64 32 > secrets/db_root.txt
openssl rand -base64 32 > secrets/db_pass.txt
openssl rand -base64 24 > secrets/nc_admin.txt
chmod 600 secrets/*.txt

# .env con configuración local (tampoco se versiona)
cp .env.example .env
sed -i "s/CAMBIAR_redis/$(openssl rand -hex 16)/" .env
chmod 600 .env

docker compose up -d
docker compose ps
docker compose logs -f app
```

### 3.2 Verificación inicial

```bash
curl -I http://10.10.20.20:8080/status.php
docker compose exec -u www-data app php occ status
docker compose exec -u www-data app php occ config:list system | jq '.system.trusted_domains'
```

## 4. Integración con Samba AD

### 4.1 Crear cuenta de bind

```bash
# En srv-dc01
samba-tool user create svc-nextcloud 'CAMBIAR_...' \
  --description="Bind LDAP Nextcloud" \
  --userou="OU=Servicios,OU=Empresa" \
  --random-password
samba-tool user setexpiry svc-nextcloud --noexpiry
```

La cuenta solo necesita leer el directorio. No añadir a grupos privilegiados.

### 4.2 Instalar y configurar la app LDAP

```bash
docker compose exec -u www-data app php occ app:enable user_ldap
docker compose exec -u www-data app php occ ldap:create-empty-config
```

| Parámetro | Valor |
|---|---|
| Host | `ldap://10.10.20.10:389` |
| Base DN | `dc=empresa,dc=local` |
| Bind DN | `cn=svc-nextcloud,ou=Servicios,ou=Empresa,dc=empresa,dc=local` |
| Bind password | (secreto) |
| Filtro de usuarios | `(&(objectClass=user)(!(objectClass=computer))(!(userAccountControl:1.2.840.113556.1.4.803:=2)))` |
| Atributo usuario | `sAMAccountName` |
| Atributo login | `uid` (fallback `sAMAccountName`) |
| Atributo email | `mail` |
| Atributo nombre | `displayName` |
| Filtro de grupos | `(objectClass=group)` |
| Atributo grupo | `cn` |
| Atributo miembro | `member` |

```bash
# Aplicar por CLI (los IDs de configuración empiezan en s01)
docker compose exec -u www-data app php occ ldap:set-config s01 ldapHost "ldap://10.10.20.10"
docker compose exec -u www-data app php occ ldap:set-config s01 ldapBase "dc=empresa,dc=local"
docker compose exec -u www-data app php occ ldap:set-config s01 ldapAgentName "cn=svc-nextcloud,ou=Servicios,ou=Empresa,dc=empresa,dc=local"
docker compose exec -u www-data app php occ ldap:set-config s01 ldapAgentPassword "CAMBIAR_..."
docker compose exec -u www-data app php occ ldap:set-config s01 ldapUserFilter "(&(objectClass=user)(!(objectClass=computer))(!(userAccountControl:1.2.840.113556.1.4.803:=2)))"
docker compose exec -u www-data app php occ ldap:set-config s01 ldapLoginFilter "(&(objectClass=user)(sAMAccountName=%uid))"
docker compose exec -u www-data app php occ ldap:set-config s01 ldapGroupFilter "(objectClass=group)"
docker compose exec -u www-data app php occ ldap:set-config s01 ldapGroupMemberAssocAttr "member"
docker compose exec -u www-data app php occ ldap:set-config s01 ldapExpertUUIDUserAttr "objectGUID"
docker compose exec -u www-data app php occ ldap:set-config s01 ldapExpertUUIDGroupAttr "objectGUID"
docker compose exec -u www-data app php occ ldap:test-config s01
```

Resultado esperado: `The configuration is valid and the connection could be established!`

### 4.3 Grupos y administración

```bash
# El grupo de AD AG-Nextcloud-Admin pasa a ser admin de Nextcloud
docker compose exec -u www-data app php occ group:add "Nextcloud-Admins"
docker compose exec -u www-data app php occ group:adduser "Nextcloud-Admins" admin
```

En la interfaz: `Administración → LDAP → Grupos → Group admin` y mapear `AG-Nextcloud-Admin`.

> Cuidado con el filtro de usuarios: si se incluyen equipos, Nextcloud crea cuentas para las máquinas. El filtro anterior excluye `objectClass=computer` y cuentas deshabilitadas (`userAccountControl` bit 2).

## 5. Cuotas

### 5.1 Cuota por defecto

```bash
docker compose exec -u www-data app php occ config:app:set files default_quota --value="20 GB"
```

### 5.2 Cuota por grupo

`Administración → Usuarios → Grupos → [grupo] → Cuota` permite asignar cuota al grupo. Para dirección/comercial se puede subir a 50 GB.

### 5.3 Cuota en el sistema

Nextcloud no siempre respeta la cuota al 100 % en todos los flujos (versiones, papelera, caché). La cuota del sistema (`/srv/nextcloud/data`) actúa como límite duro:

```bash
# ext4 con usrquota en /srv
setquota -u www-data 450G 480G 0 0 /srv
repquota -s /srv
```

> La papelera y las versiones consumen cuota. Configurar retención:

```bash
docker compose exec -u www-data app php occ config:system:set trashbin_retention_obligation --value="auto, 30"
docker compose exec -u www-data app php occ config:system:set versions_retention_obligation --value="auto, 90"
```

## 6. Publicación HTTPS

1. En NPM crear `Proxy Host`:
   - Domain: `cloud.empresa.local`
   - Forward: `http://10.10.20.20:8080`
   - Websockets: on
   - Block common exploits: on
   - SSL: certificado wildcard, Force SSL, HSTS.
2. Añadir `10.10.40.10` a `TRUSTED_PROXIES` y `cloud.empresa.local` a `trusted_domains`.
3. Comprobar cabeceras:

```bash
curl -I https://cloud.empresa.local
curl -s https://cloud.empresa.local/status.php | jq
```

Debe devolver `installed:true`, `https:true` y `versionstring`.

### 6.1 Ajustes detrás de proxy

```bash
docker compose exec -u www-data app php occ config:system:set overwriteprotocol --value="https"
docker compose exec -u www-data app php occ config:system:set overwrite.cli.url --value="https://cloud.empresa.local"
docker compose exec -u www-data app php occ config:system:set trusted_proxies 0 --value="10.10.40.10"
docker compose exec -u www-data app php occ config:system:set forwarded_for_headers 0 --value="HTTP_X_FORWARDED_FOR"
```

## 7. Operación

### 7.1 Cron

El contenedor `cron` ejecuta `cron.php` cada 5 minutos. Verificar:

```bash
docker compose logs --tail=20 cron
docker compose exec -u www-data app php occ background-job:list | head
```

En `Administración → Ajustes básicos` debe indicar **Cron** (no AJAX).

### 7.2 Mantenimiento

```bash
# Modo mantenimiento para backup o actualización
docker compose exec -u www-data app php occ maintenance:mode --on
# ... backup ...
docker compose exec -u www-data app php occ maintenance:mode --off

# Actualizar imagen (fijar versión, no usar latest en producción)
docker compose pull app cron
docker compose up -d app cron
docker compose exec -u www-data app php occ upgrade
docker compose exec -u www-data app php occ maintenance:repair
```

### 7.3 Escaneo de ficheros y limpieza

```bash
docker compose exec -u www-data app php occ files:scan --all
docker compose exec -u www-data app php occ files:cleanup
docker compose exec -u www-data app php occ trashbin:cleanup --all-users
docker compose exec -u www-data app php occ versions:cleanup --all-users
```

### 7.4 Logs

```bash
docker compose exec app tail -f /var/www/html/data/nextcloud.log
docker compose logs --tail=100 app
```

Nivel de log temporal para diagnosticar:

```bash
docker compose exec -u www-data app php occ config:system:set loglevel --value=1
# volver a 2 (warning) después
```

## 8. Copia de seguridad

Nextcloud requiere **tres** elementos coherentes: base de datos, datos y configuración.

```bash
# 1. Modo mantenimiento
docker compose exec -u www-data app php occ maintenance:mode --on

# 2. Dump de BD
docker compose exec -T db mariadb-dump --single-transaction --routines \
  -u root -p"$(cat secrets/db_root.txt)" nextcloud | gzip > /backup/nc-db-$(date +%F).sql.gz

# 3. Datos y configuración (rsync o restic)
rsync -aHAX --delete /srv/nextcloud/ /backup/nc-data/

# 4. Fin
docker compose exec -u www-data app php occ maintenance:mode --off
```

La integración con restic y la prueba de restauración están en [10-backups.md](10-backups.md).

## 9. Problemas típicos

| Síntoma | Causa | Solución |
|---|---|---|
| "Access through untrusted domain" | `trusted_domains` incompleto | Añadir dominio y reiniciar app |
| Bucle de redirección HTTPS | `overwriteprotocol` o proxy mal | Revisar `TRUSTED_PROXIES` y cabeceras |
| LDAP conecta pero no lista usuarios | Filtro o base DN incorrectos | `ldap:test-config`, revisar `objectClass` |
| Subidas grandes fallan | Límites PHP/nginx | `PHP_UPLOAD_LIMIT`, `client_max_body_size` en NPM |
| Sincronización lenta | Cron AJAX o Redis ausente | Activar cron y Redis |
| "MySQL server has gone away" | `max_allowed_packet` bajo | Subir a 64M en MariaDB |
| Errores 502 en NPM | Backend caído o puerto mal | `curl` al backend, `docker compose ps` |

## 10. Checklist de aceptación

- [ ] `occ status` muestra `installed: true` y sin errores de integridad.
- [ ] Login con un usuario de AD y creación automática de su carpeta.
- [ ] Cuota de 20 GB visible en el perfil del usuario.
- [ ] `https://cloud.empresa.local` con certificado válido y HSTS.
- [ ] Cron en modo Cron y sin trabajos atascados.
- [ ] Dump de BD + rsync de datos completados y restaurados en un entorno de prueba.
- [ ] El usuario deshabilitado en AD no puede iniciar sesión en Nextcloud.
