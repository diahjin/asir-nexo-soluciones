# 13 · Seguridad y hardening

## 1. Modelo de amenazas

| Amenaza | Vector | Impacto | Control principal |
|---|---|---|---|
| Ransomware en un puesto | Phishing, USB | Cifrado de shares | Segmentación, permisos mínimos, backups inmutables |
| Robo de credenciales | Fuerza bruta, reutilización | Acceso a datos | Contraseñas robustas, bloqueo, MFA en VPN |
| Movimiento lateral | SMB abierto entre VLANs | Compromiso total | Default deny, VLANs, cuentas de servicio |
| Servicio expuesto | Puerto abierto en WAN | Explotación | Sin NAT entrante, VPN |
| Fuga de secretos | Commit en Git | Acceso a sistemas | `.gitignore`, gitleaks, rotación |
| Backup corrupto | Fallo silencioso | Pérdida de datos | Verificación y restauración probada |
| Insider | Cuenta con privilegios | Exfiltración | Mínimo privilegio, auditoría, separación de funciones |
| Caducidad de certificado | Falta de seguimiento | Caída de HTTPS | Renovación automática + monitor |

## 2. Checklist por host

Aplicar a todas las VMs Debian (ver también `03-debian-base.md`):

- [ ] Sistema actualizado; solo repos oficiales.
- [ ] SSH solo por clave, `PermitRootLogin prohibit-password`, `AllowGroups`.
- [ ] `fail2ban` activo para SSH.
- [ ] Cortafuegos local (`nftables`) permitiendo solo lo necesario, aunque haya firewall perimetral.
- [ ] `unattended-upgrades` para parches de seguridad.
- [ ] NTP sincronizado; Kerberos depende de ello.
- [ ] Logs centralizados y retenidos 30 días mínimo.
- [ ] Usuarios de servicio sin shell y sin sudo.
- [ ] `/tmp` y `/var/tmp` con `nosuid,nodev,noexec` (si no rompe servicios).
- [ ] Auditoría (`auditd`) de identidad y sudoers.
- [ ] Backup incluido y verificado.
- [ ] Documentación del host actualizada.

### 2.1 Cortafuegos local con nftables

```bash
cat > /etc/nftables.conf <<'EOF'
#!/usr/sbin/nft -f
flush ruleset

table inet host {
  chain input {
    type filter hook input priority 0; policy drop;
    ct state established,related accept
    ct state invalid drop
    iif lo accept

    # SSH solo desde MGMT y SRV
    ip saddr { 10.10.10.0/24, 10.10.20.0/24 } tcp dport 22 accept

    # Servicios del host (ajustar por rol)
    tcp dport { 53, 88, 389, 445, 636, 3268, 3269 } accept   # solo en DC
    udp dport { 53, 123 } accept
    icmp type echo-request limit rate 5/second accept

    log prefix "host-drop: " limit rate 5/minute
  }
  chain forward { type filter hook forward priority 0; policy drop; }
  chain output  { type filter hook output priority 0; policy accept; }
}
EOF
systemctl enable --now nftables
nft -f /etc/nftables.conf
```

> Ajustar los puertos por rol. En un servidor de aplicaciones no se abre 445; en el DC sí. Un `nftables.conf` copiado sin revisar es peor que no tenerlo.

## 3. Directorio activo

### 3.1 Mínimo privilegio

| Grupo | Miembros | Permisos |
|---|---|---|
| `Domain Admins` | 1 cuenta de emergencia | Administración del dominio |
| `AG-Servidores` | 2 administradores | Administración de servidores |
| `AG-Helpdesk` | 1–2 técnicos | Reset de contraseñas, desbloqueo |
| `GG-*` | Usuarios por departamento | Acceso a recursos |

Reglas:

- Las cuentas de administrador **no** se usan para correo ni navegación.
- Dos cuentas por administrador: `jperez` (diaria) y `adm-jperez` (administración).
- `Domain Admins` solo para cambios de dominio; el día a día con `AG-Servidores`.
- Revisar miembros trimestralmente y registrar la revisión.

```bash
samba-tool group listmembers "Domain Admins"
samba-tool group listmembers "AG-Servidores"
samba-tool user list | wc -l
# Cuentas sin login reciente (requiere lastlog o script con pwdLastSet)
```

### 3.2 Cuentas de servicio

- Contraseña aleatoria de 32+ caracteres, custodiada en el gestor.
- Sin caducidad, pero rotación anual documentada.
- Permisos mínimos (solo lectura LDAP para Nextcloud).
- Una cuenta por servicio, nunca compartida.

### 3.3 Protección adicional

- Deshabilitar NTLMv1 (`ntlm auth = ntlmv2-only`).
- Firmar y cifrar SMB (`server signing = mandatory`, `smb encrypt = required`).
- Restringir `Domain Admins` a inicio de sesión en DCs (GPO `Deny log on locally` en servidores miembro).
- Activar auditoría de inicios de sesión fallidos y cambios de grupo.

## 4. TLS y cabeceras

### 4.1 Configuración TLS

En NPM, `Advanced` por host:

```nginx
ssl_protocols TLSv1.2 TLSv1.3;
ssl_ciphers 'ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384';
ssl_prefer_server_ciphers off;
ssl_session_timeout 1d;
ssl_session_cache shared:SSL:10m;
```

Comprobar:

```bash
nmap --script ssl-enum-ciphers -p 443 cloud.empresa.local
testssl.sh https://cloud.empresa.local
```

Objetivo: solo TLS 1.2/1.3, sin RC4/3DES, sin TLS 1.0/1.1.

### 4.2 Cabeceras

| Cabecera | Valor | Servicio |
|---|---|---|
| `Strict-Transport-Security` | `max-age=31536000; includeSubDomains` | NPM |
| `X-Content-Type-Options` | `nosniff` | Todos |
| `X-Frame-Options` | `DENY` o `SAMEORIGIN` | Todos |
| `Referrer-Policy` | `strict-origin-when-cross-origin` | Todos |
| `Content-Security-Policy` | según app | App propia |
| `Permissions-Policy` | `geolocation=(), camera=(), microphone=()` | Todos |

> HSTS es difícil de revertir: empezar con `max-age=300`, subir gradualmente y solo añadir `includeSubDomains` cuando todo el dominio sea HTTPS.

## 5. Secretos

| Secreto | Dónde vive | Rotación |
|---|---|---|
| Contraseña de Administrator AD | Gestor + sobre sellado | Anual / ante incidente |
| Contraseñas de servicio | Gestor | Anual |
| `db_password` (Postgres) | `/run/secrets` + gestor | Anual |
| `RESTIC_PASSWORD` | Gestor + sobre sellado | Anual (repositorio nuevo) |
| Token Cloudflare | Gestor | 6 meses |
| Claves SSH | Puesto + agente | 2 años |
| Token API Proxmox | Gestor | Anual |

Reglas:

- Nada de secretos en Git, ni siquiera en ramas privadas.
- `.env` y `secrets/` en `.gitignore`; CI ejecuta `gitleaks` para verificarlo.
- Variables de entorno solo para configuración no sensible; secretos por fichero o gestor.
- No imprimir secretos en logs (`docker compose config` los muestra: no volcar en tickets).

## 6. Vulnerabilidades y parcheo

| Tipo | SLA de aplicación |
|---|---|
| Crítica explotada activamente | 24 h |
| Crítica | 7 días |
| Alta | 30 días |
| Media | 90 días |
| Baja | Próximo ciclo |

Herramientas:

```bash
# Debian
apt list --upgradable
debsecan --suite bookworm

# Contenedores
trivy image ghcr.io/<usuario>/agenda:1.0.0

# Red (desde MGMT, con autorización)
nmap -sV -Pn 10.10.20.0/24
```

- Revisar avisos de seguridad de Debian, Samba, Nextcloud y NPM.
- Suscribirse a los boletines de Proxmox y OPNsense.
- No actualizar en producción sin backup y ventana.

## 7. Registro y detección

| Fuente | Destino | Retención |
|---|---|---|
| `auth.log` / SSH | rsyslog `srv-net01` | 90 días |
| Samba audit | rsyslog + fichero | 90 días |
| NPM access/error | rsyslog / fichero | 30 días |
| Firewall (denegaciones) | rsyslog | 90 días |
| Proxmox tasks | Proxmox + syslog | 30 días |
| Aplicación | stdout → json-file (10 MB × 3) | 7 días |

Alertas mínimas:

- 5+ fallos SSH en 10 min desde una IP.
- Login de `Administrator` fuera de horario.
- Cambio en grupos privilegiados.
- Backup no ejecutado en 26 h.
- Certificado a < 30 días.
- Uso de disco > 85 %.

## 8. Respuesta a incidentes

```text
1. Preparación  → runbook, contactos, backups probados
2. Detección    → monitorización, usuarios, logs
3. Contención   → aislar VLAN, bloquear cuenta, parar servicio
4. Erradicación → parchear, limpiar, rotar credenciales
5. Recuperación → restaurar, verificar, monitorizar de cerca
6. Lecciones    → post-mortem sin culpables, acciones con fecha
```

Evidencias: no borrar logs, calcular hashes (`sha256sum`), guardar capturas y cadena de custodia si el incidente puede tener consecuencias legales.

## 9. Cumplimiento y privacidad (RGPD)

- Nextcloud y SMB contienen datos personales: aplicar minimización y control de acceso.
- Informar a los empleados de la monitorización (logs, auditoría).
- Retención: no conservar datos personales más de lo necesario; la papelera de Nextcloud a 30 días.
- Registro de actividades de tratamiento y base jurídica (lo aporta la empresa, no el técnico).
- Ante brecha: notificar a la AEPD en 72 h si hay riesgo para los derechos.

> Este proyecto es formativo; en producción, el responsable del tratamiento es la empresa.

## 10. Checklist global de seguridad

- [ ] Todos los hosts con SSH por clave y firewall local.
- [ ] AD con mínimo privilegio y revisión trimestral de grupos.
- [ ] SMB firmado y cifrado; NTLMv1 deshabilitado.
- [ ] TLS 1.2/1.3, HSTS y cabeceras en todos los servicios.
- [ ] Sin secretos en Git; `gitleaks` en CI.
- [ ] Backups cifrados, fuera del sitio y probados.
- [ ] VLAN 50 y MGMT inaccesibles desde clientes.
- [ ] Panel de NPM y Proxmox solo por VPN/MGMT con MFA.
- [ ] Parcheo con SLA y registro.
- [ ] Logs centralizados y alertas configuradas.
- [ ] Runbook de incidentes probado.
- [ ] Documentación de privacidad y retención revisada.
