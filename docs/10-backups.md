# 10 · Copias de seguridad, restauración y continuidad

## 1. Principios

Se aplica **3-2-1-1-0**:

- **3** copias de cada dato (original + 2 backups).
- **2** medios distintos (PBS en disco local + NAS/cloud).
- **1** copia fuera del sitio (NAS de otra ubicación o almacenamiento cloud).
- **1** copia inmutable o *air-gapped* (objeto con retención o disco desconectado).
- **0** errores verificados: una copia no cuenta hasta que se ha restaurado.

| Métrica | Objetivo | Cómo |
|---|---|---|
| RPO (pérdida máxima de datos) | ≤ 24 h en VMs; ≤ 6 h en BD de aplicación | Backup diario de VMs + dump de PostgreSQL cada 6 h |
| RTO (tiempo de recuperación) | ≤ 4 h por servicio; ≤ 8 h del DC | PBS en VLAN 50, runbook probado, plantillas listas |
| Retención | 7 diarios, 4 semanales, 6 mensuales | PBS prune + restic `--keep-*` |
| Verificación | Semanal automática, trimestral con restauración real | PBS verify + `restore-test.sh` |

## 2. Inventario de backups

| Capa | Qué | Herramienta | Destino | Frecuencia | Retención |
|---|---|---|---|---|---|
| 1 | VMs completas | Proxmox `vzdump` → PBS | `pbs01` (VLAN 50) | Diario 02:30 | 7d/4w/6m |
| 1b | VMs (copia offsite) | PBS sync | NAS remoto | Diario 04:00 | 4w/6m |
| 2 | Datos Nextcloud + BD | restic | NAS + cloud | Diario 03:00 | 7d/4w/12m |
| 2b | Dump PostgreSQL | `pg_dump` + restic | NAS | Cada 6 h | 14d |
| 2c | Config NPM / Kuma | tar + restic | NAS | Diario | 30d |
| 3 | Configuración e IaC | Git (este repo) | GitHub | Cada cambio | Histórico |
| 3b | Secretos | Gestor de contraseñas + sobre sellado | Fuera de línea | Cada cambio | — |

> La capa 3 no sustituye a un backup: Git no guarda los datos de usuario ni las claves de cifrado.

## 3. Proxmox Backup Server

### 3.1 Instalación (resumen)

1. Instalar PBS 3.x en `pbs01`, IP `10.10.50.15/24`, GW `10.10.50.1`.
**Paso 2.** Crear datastore en un disco dedicado:

```bash
mkdir -p /mnt/datastore/pbs
# Añadir el disco a /etc/fstab por UUID y montar
pbs-datastore-add pbs-datastore /mnt/datastore/pbs
```

**Paso 3.** Crear usuario y token para Proxmox:

```bash
proxmox-backup-manager user create backup@pbs --password 'CAMBIAR_...'
proxmox-backup-manager user generate-token backup@pbs pve
proxmox-backup-manager acl update /datastore/pbs-datastore Admin --auth-id 'backup@pbs!pve'
```

**Paso 4.** En Proxmox, añadir storage PBS con fingerprint:

```bash
openssl s_client -connect 10.10.50.15:8007 </dev/null 2>/dev/null | \
  openssl x509 -noout -fingerprint -sha256
pvesm add pbs pbs01 --server 10.10.50.15 --datastore pbs-datastore \
  --username 'backup@pbs!pve' --password 'CAMBIAR_...' --fingerprint 'AA:BB:...'
```

### 3.2 Verificación programada

```bash
# Verificar la última copia (detecta corrupción silenciosa)
proxmox-backup-client verify ...

# O desde la GUI: Datastore -> Verify Jobs -> Add
# Semanal, domingos 05:00, todos los grupos
```

### 3.3 Retención (prune)

```bash
proxmox-backup-manager prune-job create prune-diario \
  --store pbs-datastore --schedule 'daily' \
  --keep-daily 7 --keep-weekly 4 --keep-monthly 6 --keep-last 3
```

> **Cuidado:** el prune borra. Probar primero con `--dry-run` y confirmar que la copia offsite ya está sincronizada.

### 3.4 Sync offsite

```bash
proxmox-backup-manager sync-job create sync-offsite \
  --store pbs-datastore --remote-store nas-remoto:pbs \
  --schedule 'daily' --rate-limit 50M
```

Si no hay segunda sede, usar un NAS con `rsync`/`restic` o almacenamiento S3 con object lock.

## 4. restic para datos y configuración

### 4.1 Preparación

```bash
apt install -y restic
mkdir -p /etc/restic /backup
cat > /etc/restic/env <<'EOF'
export RESTIC_REPOSITORY="sftp:backup@10.10.50.20:/srv/restic/nexo"
export RESTIC_PASSWORD_FILE="/etc/restic/password"
export AWS_ACCESS_KEY_ID="CAMBIAR"
export AWS_SECRET_ACCESS_KEY="CAMBIAR"
EOF
chmod 600 /etc/restic/env
openssl rand -base64 48 > /etc/restic/password
chmod 600 /etc/restic/password

# Inicializar (solo una vez)
source /etc/restic/env
restic init
```

> La contraseña de restic es **irrecuperable**. Guardarla en el gestor de contraseñas y en un sobre sellado en la caja fuerte. Sin ella, los backups no sirven.

### 4.2 Script de backup

[`infra/backup/backup.sh`](../infra/backup/backup.sh) hace, en orden:

1. Comprobar que el repositorio está accesible.
2. Dump de PostgreSQL de la app.
3. Dump de MariaDB de Nextcloud (modo mantenimiento).
4. `restic backup` de `/var/backups/nexo` (staging), `/srv/nextcloud` y `/srv/datos`.
5. `restic forget --prune` con política GFS.
6. `restic check` (metadatos) y, semanalmente, `--read-data-subset=5%`.
7. Notificar a Uptime Kuma (push) y por email en caso de fallo.

> El script se instala en **cada host con datos** (`srv-apps01`, `srv-files01`, `srv-mon01`) y omite los bloques cuyo servicio no existe. Programar cada host a una hora distinta (03:00, 03:30, 04:00) para no bloquear el repositorio restic. Si se prefiere un único punto, montar los directorios por NFS/SSHFS y ajustar `WEB_DIR`/`NC_DIR`.

```bash
sudo install -m 750 infra/backup/backup.sh /usr/local/sbin/backup-nexo
sudo /usr/local/sbin/backup-nexo --dry-run
sudo /usr/local/sbin/backup-nexo

# Rutas por defecto de los stacks en los servidores:
#   /opt/agenda, /opt/nextcloud, /opt/monitorizacion
# Si usas otra ruta, sobreescribe las variables:
sudo WEB_DIR=/srv/agenda NC_DIR=/srv/nextcloud /usr/local/sbin/backup-nexo --dry-run
```

Cron:

```cron
# /etc/cron.d/backup-nexo — ajustar la hora en cada host
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
0 3 * * * root /usr/local/sbin/backup-nexo >> /var/log/backup-nexo.log 2>&1
```

### 4.3 Retención

```bash
restic forget --keep-daily 7 --keep-weekly 4 --keep-monthly 12 --prune
```

| Nivel | Copias | Cobertura |
|---|---:|---|
| Diario | 7 | Última semana |
| Semanal | 4 | Último mes |
| Mensual | 12 | Un año |

> `--prune` reescribe el repositorio y consume IO. Programarlo fuera del horario de backup y nunca a la vez que un `check --read-data`.

## 5. Prueba de restauración

### 5.1 Prueba automática semanal

`infra/backup/restore-test.sh`:

- `restic check` completo de metadatos.
- Restaura el último dump de PostgreSQL a una BD temporal.
- Restaura 10 ficheros aleatorios de Nextcloud y compara checksums.
- Restaura el `kuma.db` y comprueba que abre.
- Escribe un informe en `docs/evidencias/restore-YYYY-MM-DD.md`.
- Devuelve código 0 solo si todo pasa.

```bash
sudo bash infra/backup/restore-test.sh
cat docs/evidencias/restore-$(date +%F).md
```

### 5.2 Prueba trimestral completa (DR)

| Paso | Acción | Tiempo objetivo | Evidencia |
|---|---|---|---|
| 1 | Restaurar `srv-apps01` desde PBS con VMID nuevo | 30 min | Captura de `qmrestore` y `qm list` |
| 2 | Arrancar en VLAN 99 aislada | 5 min | `ip a`, `curl` local |
| 3 | Restaurar BD y arrancar app | 30 min | `health.php` OK |
| 4 | Restaurar Nextcloud (BD + datos) en host de prueba | 90 min | Login y fichero de prueba |
| 5 | Restaurar una VM del DC y validar `samba-tool` | 60 min | `samba-tool domain level show` |
| 6 | Medir RTO real y anotar desviaciones | — | Tabla en el informe |
| 7 | Destruir el entorno de prueba | 15 min | `qm destroy` |

> La prueba se hace en una **VLAN 99 sin rutas** y con las IPs cambiadas para no colisionar. Nunca restaurar sobre producción para "probar".

### 5.3 Prueba de restauración de fichero individual

```bash
source /etc/restic/env
restic snapshots --last
restic ls latest /srv/nextcloud/data/jperez/files | head
restic restore latest --target /tmp/restore --include /srv/nextcloud/data/jperez/files/informe.docx
ls -l /tmp/restore/srv/nextcloud/data/jperez/files/
```

## 6. Escenarios de recuperación

| Escenario | Procedimiento | RTO estimado |
|---|---|---|
| Borrado accidental de un fichero | `restic restore --include` | 15 min |
| Corrupción de BD | Restaurar dump en BD nueva, cambiar conexión | 1 h |
| VM corrupta | `qmrestore` desde PBS a VMID nuevo | 30–60 min |
| Fallo del pool ZFS | Reinstalar Proxmox, conectar PBS, restaurar VMs | 4–8 h |
| Ransomware | Aislar VLAN, restaurar desde copia inmutable, revisar IOC | 8–24 h |
| Pérdida del sitio | Reconstruir en hardware nuevo desde PBS offsite + restic cloud | 24–48 h |
| Pérdida del DC | Restaurar VM del DC o crear DC nuevo y unir | 2–8 h |

## 7. Seguridad de los backups

- **Cifrado:** restic cifra en cliente; PBS cifra en reposo si se configura.
- **Credenciales:** el usuario de backup solo puede escribir en su datastore, no borrar arbitrariamente.
- **Inmutabilidad:** en S3, object lock en modo compliance; en PBS, evitar que el token de Proxmox tenga permisos de prune.
- **Aislamiento:** VLAN 50 solo accesible desde SRV/MGMT; ningún cliente puede alcanzarla.
- **Rotación:** claves de restic y tokens de PBS cada 12 meses o ante sospecha.
- **Monitorización:** el fallo de backup es una alerta crítica, no un aviso.

## 8. Evidencias

Plantilla en `docs/evidencias/README.md`. Para cada prueba:

```markdown
## Prueba de restauración — 2026-03-15

- Alcance: srv-apps01 + BD agenda + 10 ficheros Nextcloud
- Backup origen: PBS 2026-03-14 02:30, restic 2026-03-15 03:00
- Inicio: 10:05 · Fin: 10:52 · **RTO real: 47 min**
- Incidencias: el contenedor app no arrancó por falta de `tmpfs` en `/var/run/apache2`
- Corrección aplicada: compose actualizado y commit `abc1234`
- Verificación: `health.php` OK, 1.842 incidencias, checksums OK
- Responsable: [nombre]
```

## 9. Checklist de aceptación

- [ ] PBS recibe backup diario de todas las VMs y la verificación semanal pasa.
- [ ] restic tiene copia diaria de datos, BD y configuración; `check` sin errores.
- [ ] Existe copia offsite y se ha probado al menos una restauración desde ella.
- [ ] Contraseña de restic custodiada en dos ubicaciones seguras.
- [ ] `restore-test.sh` programado y con informe firmado.
- [ ] Prueba trimestral de DR realizada con RTO medido.
- [ ] Uptime Kuma alerta si un backup no se ejecuta en 26 h.
- [ ] VLAN 50 inaccesible desde VLAN 30 (verificado con `nc`/`nmap`).
