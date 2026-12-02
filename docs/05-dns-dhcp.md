# 05 · DNS y DHCP

## 1. Diseño

| Servicio | Dónde | Rol |
|---|---|---|
| DNS autoritativo de `empresa.local` | `srv-dc01` (Samba internal DNS) | Zona AD, SRV de Kerberos/LDAP, registros de hosts y servicios |
| Reenvío DNS | `srv-dc01` → `10.10.40.1` (firewall) o `1.1.1.1` | Resolución de Internet |
| DHCP | `srv-net01` (ISC DHCP) | Concesión de IP a VLAN 30/60, reservas de VLAN 20 |
| Relay DHCP | `fw01` | Reenvía los broadcast de VLAN 30/60 al servidor |
| DNS secundario (opcional) | `srv-net01` (dnsmasq forwarder) | Cache y continuidad si el DC cae |

**Por qué no DHCP en el DC:** un reinicio del DC (parches, restauración) dejaría a los clientes sin renovar IP y sin DNS. Separarlo convierte el fallo del DC en una degradación, no en una caída total.

**Por qué no BIND separado para el dominio AD:** los registros SRV y las actualizaciones seguras las gestiona Samba de forma nativa. Un BIND esclavo añade complejidad y un punto de fallo sin beneficio en este tamaño.

## 2. DNS en Samba

### 2.1 Zonas

```bash
samba-tool dns zonelist 10.10.20.10 -U administrator
```

Deben existir:

- `empresa.local` (directa, AD-integrada)
- `20.10.10.in-addr.arpa` (inversa VLAN 20)
- `30.10.10.in-addr.arpa` (inversa VLAN 30)
- `40.10.10.in-addr.arpa` (inversa DMZ)
- `50.10.10.in-addr.arpa` (inversa backup)
- `_msdcs.empresa.local`

Crear las inversas que falten:

```bash
for z in 20.10.10 30.10.10 40.10.10 50.10.10 60.10.10; do
  samba-tool dns zonecreate 10.10.20.10 ${z}.in-addr.arpa -U administrator || true
done
```

### 2.2 Registros de infraestructura

```bash
DNS="10.10.20.10"
Z="empresa.local"

add_a() { samba-tool dns add "$DNS" "$Z" "$1" A "$2" -U administrator; }
add_ptr() {
  local name="$1" octet="$2"
  samba-tool dns add "$DNS" "20.10.10.in-addr.arpa" "$octet" PTR "$name.$Z" -U administrator
}

add_a pve01 10.10.10.10
add_a pbs01 10.10.50.15
add_a srv-dc01 10.10.20.10
add_a srv-net01 10.10.20.11
add_a srv-files01 10.10.20.20
add_a srv-apps01 10.10.20.30
add_a srv-mon01 10.10.20.50
add_a npm01 10.10.40.10
add_a fw01 10.10.10.1

# Nombres de servicio -> reverse proxy (no al backend)
add_a cloud 10.10.40.10
add_a app 10.10.40.10
add_a status 10.10.40.10

# CNAME útiles
samba-tool dns add "$DNS" "$Z" www CNAME "app.$Z" -U administrator

# PTR de la VLAN 20
add_ptr srv-dc01 10
add_ptr srv-net01 11
add_ptr srv-files01 20
add_ptr srv-apps01 30
add_ptr srv-mon01 50
```

> Los `PTR` se crean con la IP como último octeto y la zona invertida correspondiente. Verificar con `dig -x 10.10.20.10`.

### 2.3 Reenvío y resolución externa

```bash
samba-tool dns query 10.10.20.10 . @ ALL -U administrator 2>/dev/null | head
# Ver forwarders configurados
grep -i "dns forwarder" /etc/samba/smb.conf

dig @10.10.20.10 cloud.empresa.local +short     # 10.10.40.10
dig @10.10.20.10 www.google.com +short          # resuelve por reenvío
```

Si el firewall bloquea la salida UDP/53 del DC, la resolución externa falla aunque la interna funcione. Regla necesaria: `SRV → Internet:53` solo desde `srv-dc01`.

### 2.4 Registros dinámicos de clientes

Los clientes Windows unidos al dominio registran su A/PTR con GSS-TSIG. Para que funcione:

```bash
# En el DC: permitir actualizaciones seguras en la zona
samba-tool dns zonecreate ... # ya creada
# Comprobar que el cliente está unido y que su DNS apunta al DC
# En el cliente Windows:
ipconfig /registerdns
```

Para clientes Linux unidos con SSSD/realmd:

```bash
# /etc/dhcp/dhclient.conf o NetworkManager
send host-name = gethostname();
# El registro dinámico se hace con nsupdate -g (keytab de la máquina)
```

### 2.5 DNS secundario con dnsmasq (recomendado)

El DHCP entrega `10.10.20.10` y `10.10.20.11` como DNS. El segundo debe reenviar al primero para no romper la resolución si el cliente lo usa:

```bash
apt install -y dnsmasq
cat > /etc/dnsmasq.d/nexo.conf <<'EOF'
port=53
listen-address=127.0.0.1,10.10.20.11
bind-interfaces
domain-needed
bogus-priv
no-resolv
server=10.10.20.10
server=/empresa.local/10.10.20.10
cache-size=1000
log-queries
log-facility=/var/log/dnsmasq.log
EOF

# dnsmasq no gestiona DHCP: lo hace isc-dhcp-server
systemctl enable --now dnsmasq
dig @10.10.20.11 cloud.empresa.local +short
dig @10.10.20.11 www.debian.org +short
```

Si no se instala dnsmasq, **quitar `10.10.20.11` del DHCP** hasta que exista: un DNS secundario que no responde provoca timeouts intermitentes difíciles de diagnosticar.

## 3. DHCP con ISC DHCP

### 3.1 Instalación en `srv-net01`

```bash
apt install -y isc-dhcp-server
# Interfaz de escucha
sed -i 's/^INTERFACESv4=.*/INTERFACESv4="ens18"/' /etc/default/isc-dhcp-server
```

### 3.2 Configuración

```conf
# /etc/dhcp/dhcpd.conf
authoritative;
ddns-update-style none;          # ver §4 para DDNS opcional
option domain-name "empresa.local";
option domain-search "empresa.local";
option domain-name-servers 10.10.20.10, 10.10.20.11;
option ntp-servers 10.10.20.11, 10.10.20.10;
default-lease-time 43200;        # 12 h
max-lease-time 86400;            # 24 h
log-facility local7;

# --- VLAN 20: servidores (solo reservas) ---
subnet 10.10.20.0 netmask 255.255.255.0 {
  option routers 10.10.20.1;
  range 10.10.20.200 10.10.20.210;   # margen mínimo para pruebas
}

host srv-dc01 {
  hardware ethernet 52:54:00:aa:00:10;
  fixed-address 10.10.20.10;
  option host-name "srv-dc01";
}
host srv-net01 {
  hardware ethernet 52:54:00:aa:00:11;
  fixed-address 10.10.20.11;
}
host srv-files01 {
  hardware ethernet 52:54:00:aa:00:20;
  fixed-address 10.10.20.20;
}
host srv-apps01 {
  hardware ethernet 52:54:00:aa:00:30;
  fixed-address 10.10.20.30;
}
host srv-mon01 {
  hardware ethernet 52:54:00:aa:00:50;
  fixed-address 10.10.20.50;
}

# --- VLAN 30: clientes ---
subnet 10.10.30.0 netmask 255.255.255.0 {
  option routers 10.10.30.1;
  range 10.10.30.100 10.10.30.200;
  option domain-name-servers 10.10.20.10, 10.10.20.11;
}

# --- VLAN 60: invitados (solo Internet) ---
subnet 10.10.60.0 netmask 255.255.255.0 {
  option routers 10.10.60.1;
  range 10.10.60.100 10.10.60.200;
  # DNS público: no entregar el DNS interno a invitados (revelaría nombres internos)
  option domain-name "invitados.local";
  option domain-name-servers 1.1.1.1, 9.9.9.9;
  default-lease-time 3600;
  max-lease-time 7200;
}

# Reserva de ejemplo (impresora)
host impresora-comercial {
  hardware ethernet 00:1b:a9:11:22:33;
  fixed-address 10.10.30.50;
}
```

> Las MAC de las VMs se fijan en Proxmox (`qm set <id> --net0 virtio=52:54:00:aa:00:10,bridge=vmbr0,tag=20`) para que las reservas sean estables.

### 3.3 Relay en el firewall

En OPNsense: `Servicios → DHCPv4 → Relay` y añadir `10.10.20.11` como destino para las interfaces VLAN 30 y 60. Equivalente en Debian:

```bash
apt install -y isc-dhcp-relay
cat > /etc/default/isc-dhcp-relay <<'EOF'
SERVERS="10.10.20.11"
INTERFACES="eth1.30 eth1.60"
OPTIONS=""
EOF
systemctl enable --now isc-dhcp-relay
```

### 3.4 Verificación

```bash
dhcpd -t -cf /etc/dhcp/dhcpd.conf
systemctl restart isc-dhcp-server
journalctl -u isc-dhcp-server -f

# Desde un cliente de la VLAN 30
sudo dhclient -v ens18
ip -br a
ip route
cat /etc/resolv.conf
```

En Windows:

```powershell
ipconfig /release
ipconfig /renew
ipconfig /all
nslookup cloud.empresa.local
```

### 3.5 Concesiones

```bash
# Ver leases activos
dhcp-lease-list --parsable
grep -E 'lease|binding' /var/lib/dhcp/dhcpd.leases | tail -40
```

## 4. DDNS opcional (registro automático en Samba DNS)

Samba no acepta actualizaciones con TSIG clásico de BIND; requiere GSS-TSIG. La forma robusta en un laboratorio es que el propio cliente registre su nombre (Windows lo hace; Linux con `nsupdate -g` usando el keytab de la máquina). Si se necesita que el DHCP registre por él, se usa un hook con una cuenta de máquina y `nsupdate -g`:

```bash
# En srv-net01: keytab de una cuenta de máquina dedicada
# (crear en el DC: samba-tool user create dhcpd-account --random-password ...)
# y exportar el keytab; el detalle está en infra/dns-dhcp/dhcp-ddns-hook.sh

# En dhcpd.conf:
# ddns-update-style interim;
# ddns-updates on;
# on commit {
#   set client_ip = binary-to-ascii(10, 8, ".", leased-address);
#   set client_name = pick-first-value(option host-name, concat("dhcp-", binary-to-ascii(16, 8, "-", hardware)));
#   execute("/usr/local/sbin/dhcp-ddns-hook.sh", client_name, client_ip);
# }
```

```bash
#!/usr/bin/env bash
# /usr/local/sbin/dhcp-ddns-hook.sh
set -euo pipefail
NAME="$1"; IP="$2"
KEYTAB=/etc/dhcp/dhcpd.keytab
export KRB5_KTNAME="$KEYTAB"
printf 'server 10.10.20.10\nupdate delete %s.empresa.local A\nupdate add %s.empresa.local 3600 A %s\nsend\n' \
  "$NAME" "$NAME" "$IP" | nsupdate -g
```

> **Recomendación:** en este proyecto se usan **reservas estáticas** para toda la infraestructura y se deja el DDNS como mejora. Es más simple de auditar y elimina una fuente de registros obsoletos. Si se activa, monitorizar que no queden registros huérfanos y limpiar con `samba-tool dns delete`.

## 5. Diagnóstico

| Comprobación | Comando | Resultado esperado |
|---|---|---|
| Zona cargada | `samba-tool dns zonelist 10.10.20.10 -U administrator` | `empresa.local` y las inversas |
| SRV de Kerberos | `dig @10.10.20.10 -t SRV _kerberos._udp.empresa.local` | prioridad/peso/puerto 88 |
| Resolución interna | `dig @10.10.20.10 cloud.empresa.local +short` | `10.10.40.10` |
| Resolución externa | `dig @10.10.20.10 www.debian.org +short` | una IP pública |
| PTR | `dig @10.10.20.10 -x 10.10.20.10 +short` | `srv-dc01.empresa.local.` |
| DHCP | `dhcpd -t` | sintaxis OK |
| Relay | `tcpdump -ni eth1.30 port 67 or 68` | DISCOVER/REQUEST y OFFER/ACK |
| Cliente | `ipconfig /all` | DNS y GW correctos |

### Errores frecuentes

- **El cliente recibe IP pero no resuelve:** el DHCP entrega `10.10.20.11` como DNS secundario y ese host no reenvía. Solución: instalar dnsmasq forwarder o quitar el secundario del DHCP hasta que exista.
- **`dig` funciona en el DC pero no en el cliente:** firewall bloqueando UDP/53 desde VLAN 30 al DC, o el cliente tiene DNS manual.
- **Dos servidores DHCP en la misma VLAN:** revisar que el router no tenga DHCP activo en esa interfaz.
- **Leases duplicados tras restaurar una VM:** restaurar también `/var/lib/dhcp/dhcpd.leases` o limpiar el fichero y reiniciar el servicio.

## 6. Checklist de aceptación

- [ ] Zonas directa e inversas existen y los SRV de AD responden.
- [ ] `cloud/app/status.empresa.local` apuntan a `10.10.40.10`.
- [ ] Un cliente de VLAN 30 obtiene IP del rango `.100–.200`, GW `.1` y DNS `10.10.20.10`.
- [ ] Un cliente de VLAN 60 obtiene IP y solo navega por Internet.
- [ ] Las reservas de los servidores son estables tras reiniciar.
- [ ] `dig -x` devuelve el PTR correcto para al menos 5 hosts.
- [ ] `dhcpd -t` sin errores y logs en `local7`.
