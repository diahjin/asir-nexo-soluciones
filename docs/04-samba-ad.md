# 04 · Samba AD DC: dominio, usuarios, grupos y clientes

## 1. Objetivo

Montar `srv-dc01` como controlador de dominio de `EMPRESA.LOCAL` con:

- DNS integrado en AD (necesario para los registros SRV de Kerberos/LDAP).
- Estructura de OUs por departamento.
- Grupos de seguridad con convención clara (AGDLP simplificado).
- Política de contraseñas y bloqueo de cuentas.
- Unión de clientes Windows y Linux.
- Recursos SMB con permisos por grupo y cuotas.

> **Alcance:** un solo DC. Un segundo DC (`srv-dc02`) es la mejora natural y está documentado al final. No se implementan relaciones de confianza con otros bosques.

## 2. Requisitos

| Elemento | Valor |
|---|---|
| Hostname | `srv-dc01.empresa.local` |
| IP | `10.10.20.10/24`, GW `10.10.20.1` |
| DNS | él mismo (`10.10.20.10`) |
| Zona horaria | `Europe/Madrid` |
| RAM | 4 GB (no menos de 2 GB) |
| Disco | 40 GB |
| Puertos | 53, 88, 123, 135, 137-139, 389, 445, 464, 636, 3268-3269 |

El reloj debe estar sincronizado: Kerberos tolera 5 minutos de desviación. Si el DC es la referencia de tiempo del dominio, configurar `chrony` contra un pool externo y **no** contra sí mismo.

## 3. Instalación

```bash
apt update && apt install -y samba smbclient winbind libnss-winbind \
  libpam-winbind krb5-user acl attr quota dnsutils chrony

# Evitar que el servicio arranque antes del provisioning
systemctl stop samba-ad-dc smbd nmbd winbind 2>/dev/null || true
systemctl disable samba-ad-dc smbd nmbd winbind 2>/dev/null || true
systemctl mask smbd nmbd winbind
```

Durante la instalación de `krb5-user` se pide el realm: poner `EMPRESA.LOCAL` (se sobrescribe luego).

### 3.1 Provisioning

```bash
samba-tool domain provision \
  --use-rfc2307 \
  --realm=EMPRESA.LOCAL \
  --domain=EMPRESA \
  --server-role=dc \
  --dns-backend=SAMBA_INTERNAL \
  --adminpass='CAMBIAR_Admin_2026!' \
  --option="dns forwarder = 1.1.1.1" \
  --option="interfaces = lo ens18" \
  --option="bind interfaces only = yes"
```

Notas:

- `--use-rfc2307` añade atributos POSIX (uidNumber, gidNumber, homeDirectory) imprescindibles para Linux.
- La contraseña de Administrator debe cumplir complejidad y no caducar en el provisioning.
- El comando genera `/etc/samba/smb.conf` y `/var/lib/samba/private/krb5.conf`.

### 3.2 Kerberos y arranque

```bash
cp /var/lib/samba/private/krb5.conf /etc/krb5.conf
cat /etc/krb5.conf
```

```ini
[libdefaults]
    default_realm = EMPRESA.LOCAL
    dns_lookup_realm = false
    dns_lookup_kdc = true
```

```bash
systemctl unmask samba-ad-dc
systemctl enable --now samba-ad-dc
systemctl status samba-ad-dc --no-pager

# Verificación Kerberos
kinit administrator@EMPRESA.LOCAL
klist
```

### 3.3 Verificación DNS

```bash
samba-tool dns query localhost empresa.local @ ALL
host -t SRV _kerberos._udp.empresa.local 10.10.20.10
host -t SRV _ldap._tcp.empresa.local 10.10.20.10
host -t A srv-dc01.empresa.local 10.10.20.10
```

Deben aparecer los SRV de `_kerberos`, `_ldap`, `_gc`. Si no, revisar que el cliente use `10.10.20.10` como DNS y que la zona esté creada.

## 4. Estructura organizativa

```text
DC=empresa,DC=local
├── OU=Empresa
│   ├── OU=Usuarios
│   │   ├── OU=Direccion
│   │   ├── OU=Sistemas
│   │   ├── OU=Comercial
│   │   └── OU=Servicio
│   ├── OU=Equipos
│   │   ├── OU=Puestos
│   │   ├── OU=Servidores
│   │   └── OU=Portatiles
│   ├── OU=Grupos
│   └── OU=Servicios
└── OU=Quarantine        # equipos dados de baja / sospechosos
```

```bash
# Convierte "Empresa/Usuarios/Sistemas" en el DN correcto
# (el orden de los OU va del hijo al padre)
ou_dn() {
  local path="$1" dn=""
  local -a parts
  IFS='/' read -ra parts <<< "$path"
  for ((i=${#parts[@]}-1; i>=0; i--)); do
    dn+="OU=${parts[i]},"
  done
  printf '%sDC=empresa,DC=local\n' "$dn"
}

for ou in "Empresa" "Empresa/Usuarios" "Empresa/Usuarios/Direccion" \
          "Empresa/Usuarios/Sistemas" "Empresa/Usuarios/Comercial" \
          "Empresa/Usuarios/Servicio" "Empresa/Equipos" \
          "Empresa/Equipos/Puestos" "Empresa/Equipos/Servidores" \
          "Empresa/Equipos/Portatiles" "Empresa/Grupos" "Empresa/Servicios"; do
  samba-tool ou create "$(ou_dn "$ou")" 2>/dev/null || true
done

samba-tool ou create "OU=Quarantine,DC=empresa,DC=local"
samba-tool ou list
```

> `ou_dn "Empresa/Usuarios/Sistemas"` devuelve `OU=Sistemas,OU=Usuarios,OU=Empresa,DC=empresa,DC=local`. Invertir el orden es el error más común al crear OUs por script.

## 5. Grupos y convención de nombres

| Prefijo | Tipo | Ejemplo | Uso |
|---|---|---|---|
| `GG-` | Global (usuarios) | `GG-Sistemas` | Agrupa personas por función |
| `DL-` | Domain Local (recursos) | `DL-Datos-Sistemas` | Se asigna al recurso |
| `AG-` | Administración | `AG-Servidores` | Privilegios elevados |
| `SG-` | Servicio | `SG-Backup` | Cuentas de servicio |

Patrón **AGDLP**: cuentas → grupos globales → grupos de dominio local → permisos en el recurso.

```bash
# Grupos globales por departamento
for g in Direccion Sistemas Comercial Servicio; do
  samba-tool group add "GG-$g" --groupou="OU=Grupos,OU=Empresa"
done

# Grupos de recurso
samba-tool group add "DL-Datos-Sistemas" --groupou="OU=Grupos,OU=Empresa"
samba-tool group add "DL-Datos-Comercial" --groupou="OU=Grupos,OU=Empresa"

# Anidamiento: GG-Sistemas dentro de DL-Datos-Sistemas
samba-tool group addmembers "DL-Datos-Sistemas" "GG-Sistemas"

# Administración
samba-tool group add "AG-Servidores" --groupou="OU=Grupos,OU=Empresa"
samba-tool group addmembers "AG-Servidores" "GG-Sistemas"
```

> En Samba, los grupos de dominio local no siempre se comportan igual que en Windows para ACLs SMB. Para recursos SMB se recomienda usar grupos globales o universales y documentar la decisión. Ver §8.

## 6. Usuarios

### 6.1 Alta individual

```bash
samba-tool user create jperez 'CAMBIAR_Pass_2026!' \
  --given-name="Javier" --surname="Pérez" \
  --mail-address="jperez@empresa.local" \
  --job-title="Administrador de sistemas" \
  --department="Sistemas" \
  --userou="OU=Sistemas,OU=Usuarios,OU=Empresa" \
  --must-change-password
```

### 6.2 Alta masiva desde CSV

`infra/samba/usuarios-grupos.sh` lee un CSV con cabecera. El repositorio incluye
`infra/samba/altas-ejemplo.csv` como plantilla:

```csv
nombre,apellidos,usuario,departamento,puesto,email
Ana,López,alopez,Comercial,Comercial,alopez@empresa.local
```

```bash
# Validar sin crear nada
bash infra/samba/usuarios-grupos.sh infra/samba/altas-ejemplo.csv --dry-run
# Alta real (genera credenciales-AAAA-MM-DD.csv con permisos 600)
bash infra/samba/usuarios-grupos.sh infra/samba/altas-ejemplo.csv
```

### 6.3 Baja y suspensión

```bash
# Baja: deshabilitar, quitar de grupos, mover a Quarantine y conservar datos 30 días
samba-tool user disable jperez
samba-tool group removemembers "GG-Sistemas" jperez
samba-tool user move jperez "OU=Quarantine,DC=empresa,DC=local"
# Tras 30 días:
samba-tool user delete jperez
```

> Nunca borrar el usuario el mismo día de la baja: se pierden el perfil y la trazabilidad. El procedimiento está en el runbook.

### 6.4 Cuentas de servicio

```bash
samba-tool user create svc-ldap 'CAMBIAR_...' --description="Bind LDAP Nextcloud" \
  --userou="OU=Servicios,OU=Empresa" --random-password
samba-tool user setexpiry svc-ldap --noexpiry
```

- Contraseña de 32+ caracteres aleatoria, guardada en el gestor.
- Sin login interactivo: no añadir a grupos de escritorio.
- Permisos mínimos: solo lectura del directorio para el bind de Nextcloud.

## 7. Políticas de contraseñas y bloqueo

```bash
samba-tool domain passwordsettings show

samba-tool domain passwordsettings set \
  --min-pwd-length=12 \
  --complexity=on \
  --history-length=24 \
  --min-pwd-age=1 \
  --max-pwd-age=90 \
  --account-lockout-threshold=5 \
  --account-lockout-duration=15 \
  --reset-account-lockout-after=15
```

| Parámetro | Valor | Razón |
|---|---|---|
| Longitud mínima | 12 | Equilibrio seguridad/usabilidad sin MFA en todos los puestos |
| Historial | 24 | Evita reutilización |
| Caducidad | 90 días | Requisito interno; revisar si se implanta MFA |
| Bloqueo | 5 intentos / 15 min | Mitiga fuerza bruta sin bloquear teclados erróneos |

> La política de contraseñas de Samba se aplica al dominio. Para políticas granulares por grupo (PSO) se necesita Windows Server; se documenta como limitación.

## 8. Recursos SMB en `srv-files01`

`srv-files01` es un **member server** unido al dominio, no un DC.

### 8.1 Unión al dominio

```bash
apt install -y samba smbclient winbind libnss-winbind libpam-winbind \
  krb5-user acl attr quota

# /etc/krb5.conf igual que en el DC (o copiar el generado)
kinit administrator@EMPRESA.LOCAL
realm join --user=administrator empresa.local
```

```bash
cat > /etc/samba/smb.conf <<'EOF'
[global]
   workgroup = EMPRESA
   realm = EMPRESA.LOCAL
   security = ADS
   kerberos method = secrets and keytab
   dedicated keytab file = /etc/krb5.keytab

   idmap config * : backend = tdb
   idmap config * : range = 3000-7999
   idmap config EMPRESA : backend = rid
   idmap config EMPRESA : range = 10000-999999

   template homedir = /home/%U@%D
   template shell = /bin/bash
   winbind use default domain = yes
   winbind offline logon = yes
   winbind enum users = no
   winbind enum groups = no

   server role = member server
   server string = Servidor de ficheros Nexo
   log file = /var/log/samba/log.%m
   max log size = 1000
   logging = file
   panic action = /usr/share/samba/panic-action %d

   # ACLs Windows almacenadas en xattrs
   vfs objects = acl_xattr
   map acl inherit = yes
   store dos attributes = yes

   # Seguridad
   server min protocol = SMB2_10
   server signing = mandatory
   smb encrypt = required
   restrict anonymous = 2
   disable netbios = yes
   ntlm auth = ntlmv2-only

   # Impresión deshabilitada (no se usa)
   load printers = no
   printing = bsd
   printcap name = /dev/null
   disable spoolss = yes
EOF

testparm -s
systemctl restart smbd winbind
wbinfo -t
wbinfo -u | head
getent passwd jperez@empresa.local
```

### 8.2 Estructura de datos y permisos

```bash
# Directorios base
mkdir -p /srv/datos/{sistemas,comercial,direccion,publico,perfiles}
chown root:root /srv/datos
chmod 755 /srv/datos

# Permisos POSIX por grupo (los gid se obtienen con getent)
SISTEMAS_GID=$(getent group "EMPRESA\\GG-Sistemas" | cut -d: -f3)
COMERCIAL_GID=$(getent group "EMPRESA\\GG-Comercial" | cut -d: -f3)

chgrp "$SISTEMAS_GID" /srv/datos/sistemas
chmod 2770 /srv/datos/sistemas          # setgid: nuevos ficheros heredan grupo
setfacl -d -m g:"$SISTEMAS_GID":rwx /srv/datos/sistemas

chgrp "$COMERCIAL_GID" /srv/datos/comercial
chmod 2770 /srv/datos/comercial
setfacl -d -m g:"$COMERCIAL_GID":rwx /srv/datos/comercial
```

### 8.3 Comparticiones

```ini
[datos-sistemas]
   path = /srv/datos/sistemas
   browseable = yes
   read only = no
   valid users = @"EMPRESA\GG-Sistemas"
   create mask = 0660
   directory mask = 2770
   inherit permissions = yes
   vfs objects = acl_xattr full_audit
   full_audit:prefix = %u|%I|%m|%S
   full_audit:success = connect open close write unlink rename
   full_audit:failure = connect open
   full_audit:facility = local5
   full_audit:priority = notice

[datos-comercial]
   path = /srv/datos/comercial
   valid users = @"EMPRESA\GG-Comercial"
   read only = no
   create mask = 0660
   directory mask = 2770

[publico]
   path = /srv/datos/publico
   read only = no
   guest ok = no
   valid users = @"EMPRESA\Domain Users"
   create mask = 0664

[perfiles]
   path = /srv/datos/perfiles
   read only = no
   valid users = @"EMPRESA\Domain Users"
   create mask = 0600
   directory mask = 0700
   profile acls = yes
```

```bash
testparm -s && systemctl reload smbd
smbclient -L localhost -U jperez
smbclient //localhost/datos-sistemas -U jperez -c 'ls'
```

### 8.4 Auditoría de accesos

`full_audit` escribe en `local5`. Enviar a un fichero propio:

```bash
cat > /etc/rsyslog.d/30-samba-audit.conf <<'EOF'
local5.*    /var/log/samba/audit.log
& stop
EOF
systemctl restart rsyslog
logrotate --debug /etc/logrotate.d/samba 2>/dev/null || true
```

### 8.5 Cuotas en el servidor de ficheros

```bash
# /srv en ext4 con usrquota,grpquota
quotacheck -cugm /srv && quotaon -vug /srv
# 20 GB por usuario del dominio (uid mapeado por winbind)
setquota -u "$(id -u jperez@empresa.local)" 20G 22G 0 0 /srv
repquota -s /srv
```

> Con `idmap rid`, el uid es determinista (`10000 + RID`), lo que facilita scripts y cuotas. Documentar el rango y no cambiarlo después.

## 9. Clientes

### 9.1 Windows 10/11 Pro

1. Configurar DNS del equipo a `10.10.20.10` (por DHCP).
2. `Configuración → Sistema → Información → Dominio o grupo de trabajo → Cambiar`.
3. Dominio: `empresa.local`. Credenciales: `EMPRESA\administrator`.
4. Reiniciar. Iniciar sesión con `EMPRESA\jperez`.
5. Verificar: `whoami /fqdn`, `gpresult /r`, `nltest /dsgetdc:empresa.local`.

### 9.2 Linux con SSSD

```bash
apt install -y sssd sssd-tools libnss-sss libpam-sss adcli \
  samba-common-bin oddjob oddjob-mkhomedir packagekit

realm discover empresa.local
realm join --user=administrator empresa.local
```

```ini
# /etc/sssd/sssd.conf
[sssd]
domains = empresa.local
config_file_version = 2
services = nss, pam, ssh

[domain/empresa.local]
id_provider = ad
auth_provider = ad
access_provider = ad
ad_domain = empresa.local
krb5_realm = EMPRESA.LOCAL
realmd_tags = manages-system joined-with-adcli
cache_credentials = True
krb5_store_password_if_offline = True
default_shell = /bin/bash
ldap_id_mapping = True
use_fully_qualified_names = False
fallback_homedir = /home/%u
access_provider = ad
ad_gpo_access_control = permissive
```

```bash
chmod 600 /etc/sssd/sssd.conf
systemctl enable --now sssd oddjobd
pam-auth-update --enable mkhomedir
id jperez
su - jperez
```

> `use_fully_qualified_names = False` simplifica el login (`jperez` en vez de `jperez@empresa.local`), pero exige que no existan colisiones con usuarios locales.

## 10. GPO

Samba soporta un subconjunto de GPO. Las que se implementan:

| GPO | Contenido | Método |
|---|---|---|
| Mapa de unidades | `H:` → `\\srv-files01\perfiles\%USERNAME%` | RSAT / `samba-tool gpo` |
| Fondo corporativo | Imagen en `\\srv-dc01\netlogon` | Script de inicio |
| Bloqueo de pantalla | 10 min | Plantilla ADMX vía RSAT |
| Instalación de CA raíz | Certificado interno | GPO de certificados |
| Restricción USB | Opcional | Plantilla administrativa |

```bash
# Crear GPO y enlazarla a la OU de usuarios
samba-tool gpo create "Mapa unidades" -U administrator
samba-tool gpo listall
samba-tool gpo link "OU=Usuarios,OU=Empresa,DC=empresa,DC=local" \
  --gpo="{GUID}" -U administrator
```

Para editar plantillas avanzadas se usa **RSAT** desde un Windows unido al dominio (`gpmc.msc`). Documentar que las GPO no soportadas (p. ej. algunas de Windows Defender) no se aplican.

## 11. Segundo DC (mejora)

```bash
# En srv-dc02, misma versión de Samba, DNS apuntando al DC1
samba-tool domain join empresa.local DC \
  --username=administrator \
  --dns-backend=SAMBA_INTERNAL \
  --option="dns forwarder = 1.1.1.1"
```

Después:

- Añadir `srv-dc02` como DNS secundario en DHCP.
- Verificar replicación: `samba-tool drs showrepl`.
- Monitorizar ambos con Uptime Kuma (puerto 389 y 53).

## 12. Problemas típicos

| Síntoma | Causa | Solución |
|---|---|---|
| `kinit` falla con "Clock skew" | Reloj desviado | `chronyc makestep`, revisar NTP |
| `realm join` error de DNS | Cliente no usa el DC como DNS | Corregir `/etc/resolv.conf` |
| `wbinfo -t` falla | Keytab o secreto de máquina | `net ads keytab create`, `systemctl restart winbind` |
| Usuarios sin uid | Falta `--use-rfc2307` o idmap mal | Revisar `idmap config`, `getent passwd` |
| No resuelve nombres externos | Forwarder mal o bloqueado | `samba-tool dns query` + firewall UDP/53 |
| GPO no aplica | OU incorrecta o permisos SYSVOL | `gpresult /r`, revisar `sysvol` |
| SMB pide contraseña y falla | Hora, Kerberos o `smb encrypt` | `klist`, `smbclient -d3` |

## 13. Checklist de aceptación

- [ ] `samba-tool domain level show` y `samba-tool drs showrepl` sin errores.
- [ ] `host -t SRV _kerberos._udp.empresa.local` responde.
- [ ] OUs y grupos creados según la estructura.
- [ ] Alta de usuario desde CSV y login en Windows y Linux.
- [ ] Política de contraseñas aplicada (`samba-tool domain passwordsettings show`).
- [ ] `srv-files01` unido, `wbinfo -t` OK y shares accesibles por grupo.
- [ ] Auditoría de accesos escribiendo en `/var/log/samba/audit.log`.
- [ ] Baja de usuario: deshabilitado, movido a Quarantine y sin acceso.
