# 08 · Nginx Proxy Manager: HTTPS y publicación de servicios

## 1. Objetivo

Concentrar la entrada HTTPS de todos los servicios internos en `npm01` (`10.10.40.10`):

- Un único punto donde se gestionan certificados y cabeceras.
- Backends aislados en VLAN 20, accesibles solo desde la DMZ.
- Renovación automática de certificados.
- Sin exponer Proxmox, SSH ni paneles de administración a Internet.

## 2. Por qué NPM y no Nginx a mano

| Criterio | NPM | Nginx manual |
|---|---|---|
| Gestión de certificados | UI + renovación automática | Certbot + cron + recarga |
| Curva de aprendizaje | Baja | Media |
| Reproducibilidad | Compose + BD SQLite | Ficheros versionados |
| Flexibilidad | Suficiente para este caso | Total |
| Auditoría | Config en BD, backup necesario | `git diff` directo |

Se elige NPM por rapidez y porque el objetivo del proyecto no es aprender sintaxis de Nginx, sino **publicar con TLS de forma segura y operable**. La configuración avanzada (rate limiting fino, WAF) se documenta como mejora con Nginx/Caddy.

## 3. Despliegue

### 3.0 Segunda interfaz para el panel (MGMT)

El panel de NPM no se publica en la DMZ. `npm01` lleva dos interfaces: `10.10.40.10/24` (DMZ, tráfico web) y `10.10.10.20/24` (MGMT, solo panel 81). En Proxmox:

```bash
# Añadir NIC en la VLAN de gestión (ajustar vmid)
qm set <vmid> --net1 virtio,bridge=vmbr0,tag=10

# Dentro de la VM, añadir la IP sin gateway por defecto
ip addr add 10.10.10.20/24 dev ens19   # confirmar nombre con `ip -br link`
```

La interfaz MGMT **no** debe llevar `default via`: la ruta por defecto sigue siendo la DMZ. Si el host solo tiene una NIC, publicar el 81 en `127.0.0.1` y acceder por túnel SSH.

```yaml
# infra/docker/proxy/docker-compose.yml
name: npm

services:
  npm:
    image: jc21/nginx-proxy-manager:2.11.3
    restart: unless-stopped
    ports:
      - "10.10.40.10:80:80"
      - "10.10.40.10:443:443"
      - "10.10.10.20:81:81"      # panel solo accesible desde MGMT/VPN
    environment:
      TZ: Europe/Madrid
      DISABLE_IPV6: "true"
    volumes:
      - npm-data:/data
      - npm-letsencrypt:/etc/letsencrypt
    healthcheck:
      test: ["CMD", "curl", "-fsS", "http://localhost:81/api/"]
      interval: 30s
      timeout: 5s
      retries: 5
    networks: [dmz]
    logging:
      driver: json-file
      options: { max-size: "10m", max-file: "5" }

volumes:
  npm-data:
  npm-letsencrypt:

networks:
  dmz:
    driver: bridge
```

> El puerto 81 se publica en una IP de la VLAN de gestión (`10.10.10.20`) asignada a `npm01` como segunda interfaz. Si solo hay una interfaz, se publica en `127.0.0.1:81` y se accede por túnel SSH. **Nunca** en `0.0.0.0:81`.

```bash
docker compose up -d
docker compose logs -f npm
# Primer acceso: http://10.10.10.20:81
# Usuario inicial: admin@example.com / changeme  -> cambiar de inmediato
```

### 3.1 Primeros pasos en la UI

1. Cambiar email y contraseña del administrador; activar 2FA.
2. `Settings → Default Site` → 404 (no mostrar nada por defecto).
3. `Settings → Advanced` → desactivar `X-Frame-Options` global si algún backend lo necesita (mejor por host).
4. Revisar `Settings → Security` y las listas de acceso.

## 4. Certificados

### 4.1 Opción A — Let's Encrypt con DNS-01 (recomendada si hay dominio público)

Ventajas: certificado wildcard `*.empresa.local`, sin abrir el puerto 80, renovación sin intervención.

Requisitos:

- Un dominio real (ej. `empresa.example`) delegado a Cloudflare.
- Token de API con permiso `Zone.DNS:Edit` limitado a la zona.
- Los nombres internos (`cloud.empresa.local`) deben ser subdominios del dominio público o usar un dominio interno propio delegado.

En NPM: `SSL Certificates → Add Certificate → Let's Encrypt`:

| Campo | Valor |
|---|---|
| Domain names | `*.empresa.example`, `empresa.example` |
| DNS Challenge | Cloudflare |
| Credentials | token con permisos mínimos |
| Propagation seconds | 30 |
| Agree to TOS | sí |

> El token se guarda cifrado en la BD de NPM. Restringirlo por IP y rotarlo si se sospecha fuga. La cuenta de Cloudflare debe tener 2FA.

### 4.2 Opción B — CA interna (si no hay dominio público)

```bash
# En una máquina de administración (no en NPM), crear CA y certificado wildcard
mkdir -p ~/ca && cd ~/ca

openssl req -x509 -newkey rsa:4096 -sha256 -days 3650 -nodes \
  -keyout ca.key -out ca.crt \
  -subj "/C=ES/O=Nexo Soluciones/CN=Nexo Internal CA"

cat > san.cnf <<'EOF'
[req]
distinguished_name = dn
req_extensions = ext
prompt = no
[dn]
CN = *.empresa.local
O = Nexo Soluciones
[ext]
subjectAltName = @alt
keyUsage = digitalSignature, keyEncipherment
extendedKeyUsage = serverAuth
[alt]
DNS.1 = *.empresa.local
DNS.2 = empresa.local
DNS.3 = npm.empresa.local
EOF

openssl req -new -newkey rsa:2048 -nodes -keyout wildcard.key -out wildcard.csr -config san.cnf
openssl x509 -req -in wildcard.csr -CA ca.crt -CAkey ca.key -CAcreateserial \
  -out wildcard.crt -days 825 -sha256 -extfile san.cnf -extensions ext

# Cadena para NPM
cat wildcard.crt ca.crt > fullchain.crt
```

En NPM: `SSL Certificates → Add Certificate → Custom Certificate`, pegar `fullchain.crt` y `wildcard.key`.

Distribuir `ca.crt` a los clientes:

- Windows: GPO `Equipos → Configuración → Directivas → Configuración de Windows → Seguridad → Directivas de clave pública → Entidades de certificación raíz de confianza`.
- Linux: `/usr/local/share/ca-certificates/nexo-ca.crt` + `update-ca-certificates`.
- Firefox: importar manualmente o política `Certificates`/`SecurityDevices`.

> La CA interna no es válida para el público, pero elimina los avisos en la red corporativa. Documentar la fecha de caducidad y renovar antes.

### 4.3 Renovación

- Let's Encrypt: NPM renueva a los 30 días; verificar con el monitor de expiración de Uptime Kuma.
- CA interna: renovar el wildcard cada 825 días como máximo; agendar en el calendario de operaciones.

```bash
# Comprobar caducidad desde cualquier host
echo | openssl s_client -connect cloud.empresa.local:443 -servername cloud.empresa.local 2>/dev/null \
  | openssl x509 -noout -dates -subject
```

## 5. Proxy hosts

| Dominio | Backend | Websockets | Notas |
|---|---|---|---|
| `cloud.empresa.local` | `http://10.10.20.20:8080` | Sí | Nextcloud; subidas grandes |
| `app.empresa.local` | `http://10.10.20.30:8080` | No | Cabeceras de seguridad |
| `status.empresa.local` | `http://10.10.20.50:3001` | Sí | Uptime Kuma |

> El panel de administración **no se publica a través de sí mismo**. Se accede directamente a `http://10.10.10.20:81` desde la VLAN de gestión o por VPN. Proxyar `127.0.0.1:81` desde NPM es un antipatrón: un fallo de configuración puede dejar el panel inaccesible.

### 5.1 Ajustes por host

**Nextcloud:**

```nginx
# Advanced
client_max_body_size 10G;
proxy_request_buffering off;
proxy_read_timeout 3600;
proxy_send_timeout 3600;
add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;
```

**App:**

```nginx
add_header X-Content-Type-Options "nosniff" always;
add_header X-Frame-Options "DENY" always;
add_header Referrer-Policy "strict-origin-when-cross-origin" always;
add_header Content-Security-Policy "default-src 'self'; style-src 'self' 'unsafe-inline'" always;
```

> HSTS solo cuando todos los subdominios sean HTTPS. Si algún servicio interno sigue en HTTP, `includeSubDomains` romperá el acceso.

### 5.2 Cabeceras de proxy

NPM envía por defecto `X-Forwarded-For`, `X-Forwarded-Proto` y `Host`. Los backends deben confiar solo en `10.10.40.10`:

- Nextcloud: `TRUSTED_PROXIES=10.10.40.10`.
- Aplicación propia: leer `X-Forwarded-Proto` solo si la IP remota es la del proxy.

## 6. Control de acceso

### 6.1 Listas de acceso

`Access Lists → Add`:

| Nombre | Regla | Uso |
|---|---|---|
| `solo-mgmt` | Allow `10.10.10.0/24`; Deny all | Panel NPM (`10.10.10.20:81`), paneles |
| `solo-lan` | Allow `10.10.0.0/16`; Deny all | Servicios internos |
| `bloqueo-paises` | Allow Spain; Deny all | Solo si se publica a Internet |

Aplicar en `Proxy Host → Access List`.

### 6.2 Publicación a Internet

**Recomendación:** no publicar nada. El acceso remoto se hace por WireGuard al firewall y desde ahí a la VLAN 20/10.

Si el cliente exige publicar `cloud.empresa.local`:

1. NAT en `fw01`: WAN:443 → `10.10.40.10:443`.
2. Regla DMZ → FILES:8080.
3. Lista de acceso con rate limiting y geobloqueo.
4. Monitorizar intentos fallidos y activar fail2ban en NPM (con cuidado de no bloquear al proxy del ISP).

## 7. Operación

### 7.1 Backup de NPM

La configuración vive en `/data` (SQLite) y los certificados en `/etc/letsencrypt`:

```bash
docker run --rm -v npm_npm-data:/data -v /backup/npm:/backup alpine \
  tar czf /backup/npm-data-$(date +%F).tar.gz -C /data .
docker run --rm -v npm_npm-letsencrypt:/etc/letsencrypt -v /backup/npm:/backup alpine \
  tar czf /backup/npm-letsencrypt-$(date +%F).tar.gz -C /etc/letsencrypt .
```

Restauración: parar el contenedor, extraer en los volúmenes, arrancar. Probar en un entorno aislado antes de confiar en el backup.

### 7.2 Logs

```bash
docker compose logs --tail=200 npm
docker exec -it npm tail -f /data/logs/fallback_error.log
```

Los logs de acceso están en `/data/logs/`. Enviarlos a rsyslog o rotarlos; por defecto pueden crecer.

### 7.3 Actualización

```bash
# Fijar versión, no latest
docker compose pull
docker compose up -d
# Verificar UI y todos los hosts después
```

Antes de actualizar: backup de `/data` y anotar la versión. Las migraciones de BD de NPM no siempre son reversibles.

## 8. Problemas típicos

| Síntoma | Causa | Solución |
|---|---|---|
| 502 Bad Gateway | Backend caído o puerto mal | `curl` desde el contenedor NPM al backend |
| 504 en subidas | Timeout del proxy | Subir `proxy_read_timeout` y `client_max_body_size` |
| Certificado no renueva | DNS-01 mal o token caducado | Probar credenciales, revisar logs de NPM |
| Bucle de redirección | Backend fuerza HTTPS | Ajustar `overwriteprotocol` en el backend |
| "Welcome to Nginx" en dominio | Proxy host no coincide | Revisar dominio exacto y orden |
| Panel 81 accesible desde clientes | Puerto publicado en 0.0.0.0 | Publicar solo en IP de MGMT o localhost |
| WebSocket falla | Falta cabecera Upgrade | Activar Websockets en el host |

## 9. Checklist de aceptación

- [ ] Panel accesible solo desde MGMT/VPN, con contraseña cambiada y 2FA.
- [ ] Certificado válido para los cuatro dominios, sin avisos en un cliente con la CA instalada.
- [ ] `curl -I https://app.empresa.local` devuelve HSTS y cabeceras de seguridad.
- [ ] Backends no accesibles directamente desde VLAN 30 (solo a través de NPM).
- [ ] Renovación automática comprobada (o calendario de renovación de CA interna).
- [ ] Backup de `/data` y `/etc/letsencrypt` incluido en el plan de copias.
- [ ] Monitor de expiración del certificado en Uptime Kuma.
