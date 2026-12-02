# ADR-0002 · Samba AD en lugar de Windows Server AD

- **Estado:** aceptada
- **Fecha:** 2026-01-22
- **Decisores:** Alumno, tutor

## Contexto

La empresa necesita identidad centralizada (usuarios, equipos, grupos y políticas) para puestos
Windows y Linux. El resto del stack es Linux y no hay licencias de Windows Server ni CALs.

## Decisión

Desplegaremos **Samba 4 como Active Directory Domain Controller** en `srv-dc01`
(dominio `empresa.local`, NetBIOS `EMPRESA`), con DNS interno de Samba. Los clientes Linux se unen
con **realmd/SSSD** y los Windows con el asistente o PowerShell.

## Alternativas consideradas

| Alternativa | Pros | Contras | Motivo de descarte |
|-------------|------|---------|--------------------|
| Windows Server AD | Soporte completo de GPO, herramientas nativas | Licencias CAL, hardware, parches | Coste y coherencia Linux |
| FreeIPA | Excelente en Linux, Kerberos/LDAP integrados | Integración pobre con Windows | Puestos Windows |
| LDAP + Kerberos manual | Control absoluto | Complejidad y mantenimiento | No sostenible para una persona |
| Cuentas locales | Cero infraestructura | Sin control ni políticas | No cumple RF-01 |

## Consecuencias

### Positivas
- Compatible con AD: unión de Windows, Kerberos, LDAP, SMB y GPO básicas.
- Sin coste de licencias y coherente con Debian.
- Permite autenticación de Nextcloud contra el directorio.

### Negativas / riesgos
- Algunas GPO avanzadas no están soportadas; se compensa con SSSD y políticas locales.
- Menos herramientas gráficas: se usa `samba-tool` y RSAT.
- Un solo DC es un SPOF documentado; el RTO del DC es de 8 h.

### Neutras
- El dominio interno `empresa.local` no se publica en Internet.

## Seguimiento

- Revisión: al plantear un DC secundario.
- Métrica: alta o baja de usuario completada en menos de 15 min.
