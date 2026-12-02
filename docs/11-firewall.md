# 11 · Firewall, segmentación y acceso remoto

## 1. Objetivo

Impedir movimiento lateral y reducir la superficie de ataque:

- VLANs separadas por función (gestión, servidores, clientes, DMZ, backup, invitados).
- **Default deny** entre zonas; solo flujos documentados.
- NAT de salida y sin publicación de servicios internos.
- Acceso remoto exclusivamente por VPN con MFA.
- Registro de denegaciones para detectar anomalías.

## 2. Topología

```text
Internet
   │
 [WAN] fw01 (OPNsense, VM en Proxmox; una NIC por VLAN o trunk)
   ├── [MGMT 10.10.10.1]  Proxmox, switch, jump host
   ├── [SRV  10.10.20.1]  DC, ficheros, apps, monitor
   ├── [CLI  10.10.30.1]  puestos y WiFi corporativa
   ├── [DMZ  10.10.40.1]  NPM
   ├── [BKP  10.10.50.1]  PBS, NAS
   └── [INV  10.10.60.1]  invitados
```

El firewall es una VM con **una interfaz por VLAN** conectadas a `vmbr0` con `tag` distinto. Alternativa: una sola NIC trunk y VLANs en OPNsense (`lagg`/`vlan`). En laboratorio, una NIC por VLAN simplifica el diagnóstico; en producción, trunk con VLANs es más habitual.

> Si el firewall es una VM, el host Proxmox debe estar en una VLAN de gestión **fuera** del camino del firewall, o se corre el riesgo de perder la gestión al reiniciar `fw01`. Documentar el orden de arranque y el acceso por consola.

## 3. Matriz de reglas

Orden: primero reglas de gestión, luego servicios, finalmente bloqueo y log.

| # | Interfaz | Origen | Destino | Puerto | Acción | Log | Comentario |
|---:|---|---|---|---|---|---|---|
| 1 | MGMT | `10.10.10.0/24` | any | any | Allow | No | Administración |
| 2 | MGMT | `10.10.10.0/24` | `10.10.10.20` | 81 | Allow | Sí | Panel NPM (2.ª interfaz MGMT) |
| 3 | SRV | `10.10.20.10` | any | 53 | Allow | No | DNS forwarder |
| 4 | SRV | `10.10.20.0/24` | `10.10.50.0/24` | 8007, 8000 | Allow | No | Backup |
| 5 | SRV | `10.10.20.0/24` | `10.10.40.10` | 443 | Allow | No | Salida HTTPS (actualizaciones) |
| 6 | SRV | `10.10.20.0/24` | any | 80, 443 | Allow | No | Parches y APIs |
| 7 | CLI | `10.10.30.0/24` | `10.10.20.10` | 53, 88, 389, 445, 636, 3268 | Allow | No | AD/DNS |
| 8 | CLI | `10.10.30.0/24` | `10.10.20.20` | 445 | Allow | No | Recurso SMB de ficheros |
| 9 | CLI | `10.10.30.0/24` | `10.10.20.11` | 67, 68, 514 | Allow | No | DHCP/syslog |
| 10 | CLI | `10.10.30.0/24` | `10.10.40.10` | 443 | Allow | No | Servicios web |
| 11 | CLI | `10.10.30.0/24` | any | 80, 443 | Allow | No | Internet |
| 12 | SRV | `10.10.20.50` | `10.10.10.10` | 8006 | Allow | No | Kuma → Proxmox |
| 13 | DMZ | `10.10.40.10` | `10.10.20.30` | 8080 | Allow | Sí | NPM → app |
| 14 | DMZ | `10.10.40.10` | `10.10.20.20` | 8080 | Allow | Sí | NPM → Nextcloud |
| 15 | DMZ | `10.10.40.10` | `10.10.20.50` | 3001 | Allow | Sí | NPM → Kuma |
| 16 | INV | `10.10.60.0/24` | Internet | 80, 443, 53 | Allow | No | Solo Internet; DNS público |
| 17 | any | any | any | any | **Block** | Sí | Default deny |

Reglas implícitas que **no** se permiten:

- CLIENTES → BKP (ni ping).
- CLIENTES → MGMT.
- DMZ → SRV en cualquier puerto que no sea 8080/3001.
- SRV → CLIENTES (salvo respuesta a conexiones establecidas).
- INV → SRV/DMZ/MGMT.
- INV → DNS interno (`10.10.20.10/11`): los invitados usan resolutores públicos.

### 3.1 Tabla de verificación

| Prueba desde | Comando | Esperado |
|---|---|---|
| Cliente VLAN 30 | `nc -zv 10.10.50.15 8007` | timeout / refused |
| Cliente VLAN 30 | `nc -zv 10.10.10.10 8006` | timeout |
| Cliente VLAN 30 | `curl -I https://app.empresa.local` | 200/302 |
| Cliente VLAN 30 | `nmap -Pn -p 445 10.10.20.20` | open (SMB) |
| DMZ | `curl -I http://10.10.20.30:8080` | 200 |
| DMZ | `nc -zv 10.10.20.30 5432` | refused/timeout |
| Invitado | `curl -I https://cloud.empresa.local` | timeout |
| MGMT | `ssh admin@10.10.20.10` | OK |

## 4. OPNsense: configuración

### 4.1 Interfaces

`Interfaces → Assignments`: asignar `vtnet0..vtnet5` a WAN, MGMT, SRV, CLI, DMZ, BKP, INV. Configurar IP estática en cada una y `Block private networks` en WAN.

### 4.2 Aliases

`Firewall → Aliases`:

| Nombre | Tipo | Contenido |
|---|---|---|
| `NET_MGMT` | network | `10.10.10.0/24` |
| `NET_SRV` | network | `10.10.20.0/24` |
| `NET_CLI` | network | `10.10.30.0/24` |
| `NET_DMZ` | network | `10.10.40.0/24` |
| `NET_BKP` | network | `10.10.50.0/24` |
| `NET_INV` | network | `10.10.60.0/24` |
| `SRV_DC` | host | `10.10.20.10` |
| `SRV_FILES` | host | `10.10.20.20` |
| `SRV_APPS` | host | `10.10.20.30` |
| `SRV_MON` | host | `10.10.20.50` |
| `NPM` | host | `10.10.40.10` |
| `PBS` | host | `10.10.50.15` |

### 4.3 Reglas

Crear en `Firewall → Rules` por interfaz, en el orden de la matriz. Ejemplo para CLI:

```text
Action: Pass
Interface: CLI
Protocol: TCP/UDP
Source: NET_CLI
Destination: SRV_DC
Destination port: 53,88,389,445,636,3268
Description: AD/DNS/SMB para clientes
```

Y al final de cada interfaz:

```text
Action: Block
Interface: CLI
Source: any
Destination: any
Log: yes
Description: Default deny
```

> OPNsense ya bloquea por defecto; la regla explícita con log sirve para auditoría y troubleshooting.

### 4.4 NAT

- **Outbound:** `Hybrid` o `Automatic` para permitir salida a Internet desde SRV/CLI/INV.
- **Port forward:** solo si se publica Nextcloud: `WAN:443 → 10.10.40.10:443`. Crear también la regla DMZ → FILES:8080.
- **Reflection:** activar NAT reflection solo si los clientes internos usan el nombre público; en este diseño usan DNS interno, así que no es necesario.

### 4.5 DHCP relay

`Services → DHCPv4 → Relay`: interfaz CLI e INV → `10.10.20.11`.

## 5. Acceso remoto con WireGuard

### 5.1 En OPNsense

`VPN → WireGuard → Instances → Add`:

| Campo | Valor |
|---|---|
| Name | `wg-roadwarrior` |
| Listen port | `51820` |
| Tunnel address | `10.99.0.1/24` |
| Peers | uno por usuario |

`Firewall → Rules → WAN`: permitir UDP/51820 solo desde las IPs de los usuarios (si son fijas) o con alias dinámico.

`Firewall → Rules → WireGuard`: permitir `10.99.0.0/24` → `NET_MGMT` y `NET_SRV` en los puertos de administración (22, 8006, 81). **No** dar acceso a BKP ni a CLI por defecto.

### 5.2 Cliente

```ini
[Interface]
PrivateKey = <clave-privada>
Address = 10.99.0.2/32
DNS = 10.10.20.10

[Peer]
PublicKey = <clave-publica-servidor>
Endpoint = vpn.empresa.example:51820
AllowedIPs = 10.10.0.0/16, 10.99.0.0/24
PersistentKeepalive = 25
```

### 5.3 MFA

WireGuard no tiene MFA nativo. Opciones:

- Portal de autenticación previo (Authelia/Authentik) delante del panel de administración.
- VPN con OpenVPN + TOTP (menos rendimiento, más control).
- Restringir por certificado de cliente + IP de origen y exigir MFA en el jump host (`ssh` con TOTP).

En este proyecto se documenta **WireGuard + jump host con MFA** como solución equilibrada.

## 6. Alternativa: router Debian con nftables

Si no se usa OPNsense, `fw01` puede ser Debian 12 con `nftables`. Fichero completo en [`infra/firewall/nftables.conf`](../infra/firewall/nftables.conf).

```bash
apt install -y nftables
systemctl enable --now nftables
nft -f /etc/nftables.conf
nft list ruleset
```

Esquema:

```nft
table inet filter {
  set NET_MGMT { type ipv4_addr; flags interval; elements = { 10.10.10.0/24 } }
  set NET_SRV  { type ipv4_addr; flags interval; elements = { 10.10.20.0/24 } }
  set NET_CLI  { type ipv4_addr; flags interval; elements = { 10.10.30.0/24 } }
  set NET_DMZ  { type ipv4_addr; flags interval; elements = { 10.10.40.0/24 } }
  set NET_BKP  { type ipv4_addr; flags interval; elements = { 10.10.50.0/24 } }
  set NET_INV  { type ipv4_addr; flags interval; elements = { 10.10.60.0/24 } }

  chain forward {
    type filter hook forward priority filter; policy drop;

    ct state established,related accept
    ct state invalid drop

    # MGMT -> todo (administración)
    iifname "mgmt0" accept

    # SRV -> backup
    iifname "srv0" ip daddr @NET_BKP tcp dport { 8007, 8000 } accept
    iifname "srv0" accept

    # CLI -> AD/DNS
    iifname "cli0" ip daddr 10.10.20.10 tcp dport { 53, 88, 389, 445, 636, 3268 } accept
    iifname "cli0" ip daddr 10.10.20.10 udp dport 53 accept
    iifname "cli0" ip daddr 10.10.20.11 udp dport { 67, 68 } accept
    iifname "cli0" ip daddr 10.10.20.11 tcp dport 514 accept
    iifname "cli0" ip daddr 10.10.40.10 tcp dport 443 accept
    iifname "cli0" tcp dport { 80, 443 } accept

    # DMZ -> backends
    iifname "dmz0" ip saddr 10.10.40.10 ip daddr 10.10.20.30 tcp dport 8080 accept
    iifname "dmz0" ip saddr 10.10.40.10 ip daddr 10.10.20.20 tcp dport 8080 accept
    iifname "dmz0" ip saddr 10.10.40.10 ip daddr 10.10.20.50 tcp dport 3001 accept

    # Invitados -> Internet (DNS solo a resolutores públicos)
    iifname "inv0" tcp dport { 80, 443 } accept
    iifname "inv0" ip daddr { 1.1.1.1, 9.9.9.9 } tcp dport 53 accept
    iifname "inv0" ip daddr { 1.1.1.1, 9.9.9.9 } udp dport 53 accept

    # Log y drop implícito (policy drop)
    log prefix "nft-drop: " limit rate 10/minute
  }
}
```

> El bloque anterior es un **extracto didáctico**: el fichero [`nftables.conf`](../infra/firewall/nftables.conf) es la versión autoritativa, aplica mínimo privilegio (sin `iifname "srv0" accept`) e incluye las reglas de monitorización, SMB y VPN. Valida siempre con `nft -c -f`.

## 7. Registro y detección

- Enviar logs del firewall a `srv-net01` (rsyslog) y rotarlos.
- Crear alertas para:
  - Intentos repetidos a puertos de administración desde VLAN 30/60.
  - Tráfico desde DMZ a puertos de BD.
  - Conexiones salientes a IPs en listas de reputación (opcional, Suricata).
- Revisar semanalmente el top de denegaciones:

```bash
grep 'nft-drop' /var/log/syslog | awk '{print $NF}' | sort | uniq -c | sort -rn | head
```

## 8. Hardening del firewall

- Cambiar contraseña por defecto y activar 2FA en OPNsense.
- Deshabilitar administración por WAN (`Firewall → Rules → WAN` sin reglas a 443/80 del firewall).
- SSH solo desde MGMT, con clave.
- Actualizar OPNsense en ventana; hacer backup de la configuración (`Diagnostics → Backup`) antes.
- Deshabilitar servicios no usados (UPnP, NAT-PMP, DNS resolver en WAN).
- Limitar ICMP desde WAN (permitir solo echo-request con rate limit).

## 9. Problemas típicos

| Síntoma | Causa | Solución |
|---|---|---|
| Cliente sin IP | Relay mal o DHCP caído | `tcpdump` en CLI, revisar relay |
| Nextcloud 502 | Regla DMZ→FILES ausente | Añadir 8080 desde NPM |
| AD no autentica | Puertos 88/389/445 bloqueados | Revisar matriz CLI→DC |
| Backup lento | Tráfico compitiendo en vmbr0 | Usar vmbr1/VLAN 50 |
| Se pierde la gestión al reiniciar fw01 | Proxmox detrás del firewall | Acceso por consola y orden de arranque |
| WireGuard conecta pero no navega | `AllowedIPs` o DNS | Ajustar `AllowedIPs` y DNS interno |
| Reglas no aplican | Orden o interfaz incorrecta | `Firewall → Rules` orden, logs |

## 10. Checklist de aceptación

- [ ] Matriz de reglas implementada y verificada con la tabla §3.1.
- [ ] Default deny con log en cada interfaz.
- [ ] Cliente no alcanza `10.10.50.0/24` ni `10.10.10.10:8006`.
- [ ] DMZ solo alcanza los tres backends autorizados.
- [ ] Invitados solo salen a Internet; no resuelven nombres internos.
- [ ] VPN funciona con un peer de prueba y acceso limitado a MGMT/SRV.
- [ ] Backup de la configuración de OPNsense incluido en el plan.
- [ ] Logs de denegación llegan a `srv-net01`.
