# ADR-0003 · DHCP separado del controlador de dominio

- **Estado:** aceptada
- **Fecha:** 2026-01-26
- **Decisores:** Alumno

## Contexto

El controlador de dominio (`srv-dc01`) es crítico: sirve Kerberos, LDAP y DNS. Si además aloja el
servidor DHCP, cualquier reinicio o mantenimiento del DC deja a los clientes sin renovar su concesión
y, en la práctica, sin red utilizable al caducar el lease.

## Decisión

Ejecutaremos **ISC DHCP en `srv-net01`** (`10.10.20.11`), con **DHCP relay** en el firewall para las
VLANs de clientes e invitados. El DC no atiende DHCP.

## Alternativas consideradas

| Alternativa | Pros | Contras | Motivo de descarte |
|-------------|------|---------|--------------------|
| DHCP en el DC | Un solo host, configuración sencilla | Reiniciar el DC corta la red | Disponibilidad |
| DHCP en el firewall (OPNsense) | Sin VM adicional | Mezcla funciones de perímetro y servicio interno; menos didáctico | Separación de roles |
| DHCP en cada VLAN (varios servidores) | Aislamiento | Más hosts que mantener | Complejidad |

## Consecuencias

### Positivas
- Un reinicio del DC no impide que los clientes mantengan o renueven su dirección.
- El relay centraliza las reglas y facilita el diagnóstico (`dhcp-lease-list`, logs).
- Separación de responsabilidades clara para la documentación y la defensa.

### Negativas / riesgos
- Un servicio más que mantener y respaldar.
- Dependencia del relay del firewall: si se rompe, los clientes de otras VLANs no obtienen IP.
- Sin failover DHCP en la primera fase (documentado como mejora).

### Neutras
- El servidor DHCP también puede asumir syslog y NTP secundario.

## Seguimiento

- Revisión: al plantear DHCP failover o un segundo servidor.
- Métrica: renovación correcta de leases tras reiniciar el DC.
