# 12 · Runbook de operación

Este documento es el que se usa **cuando algo pasa**, no el que se lee una vez. Debe estar impreso o accesible sin depender de la infraestructura caída.

## 1. Catálogo de servicios

| Servicio | Host | Criticidad | Depende de | Responsable |
|---|---|---|---|---|
| Autenticación AD/DNS | `srv-dc01` | Crítica | Red, NTP | Sistemas |
| DHCP | `srv-net01` | Crítica | Red | Sistemas |
| Ficheros SMB | `srv-files01` | Alta | AD, DNS | Sistemas |
| Nextcloud | `srv-files01` | Alta | AD, BD, NPM | Sistemas |
| App + PostgreSQL | `srv-apps01` | Alta | NPM, BD | Desarrollo/Sistemas |
| Reverse proxy / TLS | `npm01` | Alta | Red, DNS | Sistemas |
| Monitorización | `srv-mon01` | Media | Red | Sistemas |
| Backup | `pbs01` + NAS | Crítica | VLAN 50 | Sistemas |
| Virtualización | `pve01` | Crítica | HW, red, UPS | Sistemas |
| Firewall/VPN | `fw01` | Crítica | Proxmox, red | Sistemas |

**Dependencias críticas:** si `pve01` cae, caen todos los servicios. Si `srv-dc01` cae, los usuarios ya autenticados siguen trabajando con caché, pero no hay nuevos logins ni resolución DNS nueva.

## 2. Rutinas

### 2.1 Diaria (10 min, 08:45)

```bash
# 1. Panel de Uptime Kuma: todo UP, sin alertas abiertas
# 2. Backup de la noche
ssh root@pbs01 'proxmox-backup-manager snapshot list pbs-datastore --output-format json' | jq -r '.[].backup-time' | tail -3
tail -20 /var/log/backup-nexo.log

# 3. Capacidad
df -h / /var /srv
zpool status -x

# 4. Logs con errores
journalctl --since "24 hours ago" -p err --no-pager | tail -30
```

| Comprobación | Umbral de actuación |
|---|---|
| Uso de disco | > 80 % → revisar y planificar |
| Backups fallidos | 1 → investigar el mismo día |
| Alertas de Kuma | Cualquier DOWN → abrir incidencia |
| Errores en logs | Repetitivos o nuevos → ticket |

### 2.2 Semanal (30 min, viernes)

- Revisar `restic check` y el informe de `restore-test.sh`.
- Aplicar parches de seguridad pendientes en ventana (si no son automáticos).
- Revisar usuarios inactivos, cuentas bloqueadas y altas/bajas pendientes.
- Comprobar certificados (caducidad < 30 días → renovar).
- Revisar top de denegaciones del firewall.
- Verificar espacio de PBS y que la sincronización offsite terminó.
- Actualizar el registro de cambios.

### 2.3 Mensual

- Prueba de restauración de un fichero y de una BD (no completa).
- Revisión de accesos: quién tiene `AG-Servidores`, sudo, tokens de API.
- Limpieza de snapshots antiguos y logs rotados.
- Revisión de capacidad y tendencia (RAM, disco, IOPS).
- Actualización de la documentación si cambió algo.
- Simulacro de incidente (15 min): "¿qué harías si el DC no arranca?".

### 2.4 Trimestral / anual

| Frecuencia | Tarea |
|---|---|
| Trimestral | Prueba de DR completa con RTO medido (ver `10-backups.md`) |
| Trimestral | Revisión de la matriz de firewall y reglas obsoletas |
| Semestral | Rotación de contraseñas de servicio y tokens |
| Anual | Revisión de la arquitectura, capacidad y plan de mejora |
| Anual | Restauración desde la copia offsite |

## 3. Gestión de cambios

Todo cambio sigue este flujo, incluso en un laboratorio:

1. **Solicitud:** qué, por qué, riesgo, ventana, rollback.
2. **Aprobación:** responsable técnico (y cliente si afecta a servicio).
3. **Preparación:** backup/snapshot, rama en Git, comandos revisados.
4. **Ejecución:** en ventana, con una persona ejecutando y otra verificando si es crítico.
5. **Verificación:** checklist del servicio afectado.
6. **Cierre:** registrar resultado, duración e incidencias.

```markdown
### CHG-2026-014 · Actualización de Nextcloud 29.0.7 → 29.0.8
- Riesgo: medio (BD y apps)
- Ventana: 2026-03-21 22:00–23:00
- Backup: PBS 21:30 + dump BD 21:45
- Rollback: `docker compose down && docker compose up -d` con tag anterior + restaurar BD
- Resultado: OK a las 22:35, sin incidencias
```

> Los cambios urgentes (parche crítico) pueden saltarse la aprobación previa, pero **no** el registro posterior.

## 4. Incidentes

### 4.1 Severidades

| Sev | Definición | Respuesta | Ejemplo |
|---|---|---|---|
| S1 | Servicio crítico caído para todos | Inmediata, 24/7 | DC caído, firewall caído, pérdida de datos |
| S2 | Servicio degradado o caído para un grupo | < 1 h en horario | Nextcloud lento, SMB intermitente |
| S3 | Afectación menor o usuario único | < 4 h | Un usuario sin acceso, cuota llena |
| S4 | Consulta o mejora | Siguiente sprint | Cambio de plantilla, nueva GPO |

### 4.2 Procedimiento general

1. **Detectar y confirmar** (monitor, usuario, log).
2. **Contener** el impacto (aislar VLAN, parar servicio, bloquear cuenta).
3. **Comunicar** al cliente/usuarios con plantilla y hora estimada.
4. **Diagnosticar** con evidencia (logs, `journalctl`, `tcpdump`, `pvesh`).
5. **Resolver** aplicando el cambio mínimo.
6. **Verificar** con el checklist del servicio.
7. **Documentar** en el registro de incidentes y, si aplica, post-mortem sin culpables.

### 4.3 Runbooks específicos

#### El DC no arranca o no autentica

```bash
# 1. Estado de la VM
qm status 210
qm config 210 | grep -E 'net|boot|scsi'

# 2. Consola y logs
qm terminal 210   # o consola web
journalctl -u samba-ad-dc -n 100 --no-pager

# 3. Comprobaciones dentro del DC
systemctl status samba-ad-dc
samba-tool domain level show
hostname -f
chronyc tracking

# 4. Si el FS está corrupto: restaurar desde PBS a VMID nuevo
qmrestore pbs01:backup/vzdump-qemu-210-... 910 --storage local-zfs --unique
# Arrancar en VLAN 99, validar, luego cambiar IP y arrancar en VLAN 20
```

> Si hay un segundo DC, promoverlo y reconstruir el primero. Sin segundo DC, el RTO depende del backup: documentarlo.

#### Nextcloud caído

```bash
cd /opt/nextcloud
docker compose ps
docker compose logs --tail=100 app db
curl -I http://10.10.20.20:8080/status.php
df -h /srv
docker compose exec -u www-data app php occ status
```

Causas habituales: disco lleno, BD caída, actualización a medias, certificado. Si el `occ upgrade` falló, restaurar BD + código del backup y volver a la versión anterior.

#### Disco lleno

```bash
du -xhd1 / | sort -h | tail
du -xhd1 /var | sort -h | tail
docker system df
journalctl --disk-usage
# Limpieza segura
journalctl --vacuum-time=7d
docker image prune -f
# Nunca borrar /var/lib/docker/overlay2 a mano
```

#### Certificado caducado

```bash
echo | openssl s_client -connect cloud.empresa.local:443 -servername cloud.empresa.local 2>/dev/null \
  | openssl x509 -noout -dates
# Renovar en NPM: SSL Certificates -> Renew
# Si es CA interna: regenerar wildcard y subir fullchain + key
```

#### Backup fallido

```bash
tail -100 /var/log/backup-nexo.log
source /etc/restic/env
restic snapshots --last
restic check
# Comprobar espacio, credenciales y conectividad a VLAN 50
nc -zv 10.10.50.20 22
```

#### Sospecha de ransomware

1. **Aislar** la VLAN afectada en el firewall (regla temporal de bloqueo).
2. **No apagar** los equipos: preservar memoria y evidencia.
3. Identificar el alcance (comparticiones, cuentas, backups).
4. Restaurar desde copia **inmutable** y con antivirus actualizado.
5. Rotar credenciales y revisar cuentas de servicio.
6. Comunicar según el protocolo legal (RGPD si hay datos personales).

## 5. Comunicación

### 5.1 Plantilla de incidencia

```text
Asunto: [S2] Nextcloud no accesible — investigación en curso

Inicio: 10:15
Impacto: usuarios de Nextcloud no pueden acceder; SMB funciona.
Acción: reinicio controlado del contenedor app; revisando BD.
ETA: 11:00
Actualización: se publicará a las 10:45 o antes si hay cambios.
```

### 5.2 Contactos

| Rol | Nombre | Teléfono | Horario |
|---|---|---|---|
| Responsable de sistemas | [Nombre] | [Tel] | L–V 08:00–17:00 |
| Backup técnico | [Nombre] | [Tel] | L–V 08:00–17:00 |
| Dirección | [Nombre] | [Tel] | 24/7 para S1 |
| Proveedor de Internet | [ISP] | [Tel] | 24/7 |
| Soporte hardware | [Proveedor] | [Tel] | L–V |

> Los contactos reales no se publican en GitHub: usar marcadores y mantener la copia operativa en el gestor de contraseñas.

## 6. Capacidad y tendencias

Revisar mensualmente:

| Métrica | Fuente | Umbral | Acción |
|---|---|---|---|
| CPU del host | Proxmox | > 70 % sostenido | Redistribuir VMs |
| RAM | Proxmox | > 85 % | Añadir RAM o reducir ballooning |
| Disco de datos | `df` | > 80 % | Ampliar o limpiar |
| IOPS/latencia | `zpool iostat` | latencia > 20 ms | Revisar discos/carga |
| PBS | GUI | > 80 % | Ajustar retención o ampliar |
| Usuarios activos | AD/Nextcloud | Crecimiento > 20 %/año | Revisar dimensionado |

## 7. Documentación viva

- Este repositorio es la fuente de verdad; los cambios se hacen por PR.
- Las credenciales **no** van en Git: van en el gestor de contraseñas.
- Cada incidente S1/S2 genera una entrada en `docs/evidencias/incidentes/`.
- Al cambiar un servicio, actualizar su documento y el checklist de aceptación.

## 8. Checklist del runbook

- [ ] Catálogo de servicios con dependencias y responsables.
- [ ] Rutinas diaria/semanal/mensual con comandos copiables.
- [ ] Procedimiento de cambio con plantilla.
- [ ] Runbooks de DC, Nextcloud, disco, certificado, backup y ransomware.
- [ ] Contactos y plantilla de comunicación (sin datos reales en Git).
- [ ] Registro de incidentes y lecciones aprendidas.
- [ ] Prueba anual del runbook por una persona distinta de quien lo escribió.
