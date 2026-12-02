# ADR-0009 · Segmentación por VLAN y DMZ dedicada

- **Estado:** aceptada
- **Fecha:** 2026-02-22
- **Decisores:** Alumno, tutor

## Contexto

Toda la red era plana: cualquier equipo comprometido, o un invitado del WiFi, podía alcanzar los
servidores, el hipervisor y las copias de seguridad. Hay que limitar el movimiento lateral sin
complicar la operación diaria.

## Decisión

Segmentaremos en **seis VLANs** (MGMT 10, SRV 20, CLIENTES 30, DMZ 40, BACKUP 50 e INVITADOS 60),
con política **default deny** en el firewall y publicación de servicios únicamente a través de un
reverse proxy en la DMZ.

## Alternativas consideradas

| Alternativa | Pros | Contras | Motivo de descarte |
|-------------|------|---------|--------------------|
| Red plana + firewall de host | Sencilla | Sin contención real del movimiento lateral | Riesgo alto |
| Subredes con varias NIC | Aislamiento básico | Cableado y coste; poca flexibilidad | Escalabilidad |
| Zero Trust completo | Máximo control | Complejidad y coste desproporcionados | Fase futura |
| SDN (OVN/NSX) | Automatización | Complejidad y requisitos | Sobredimensionado |

## Consecuencias

### Positivas
- Contención de incidentes y mínimo privilegio efectivo.
- La DMZ limita la exposición: solo `npm01` publica 80/443.
- Reglas auditables y fáciles de justificar en la defensa del proyecto.

### Negativas / riesgos
- Más configuración inicial y riesgo de errores de etiquetado en el switch.
- Obliga a documentar y mantener la matriz de flujos.

### Neutras
- Requiere un switch gestionable con 802.1Q y un firewall con subinterfaces.

## Seguimiento

- Revisión: al añadir servicios o VLANs.
- Métrica: 0 flujos no documentados en la auditoría trimestral.
