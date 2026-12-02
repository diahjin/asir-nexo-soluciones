# 15 · Planificación del proyecto

## 1. Alcance

### Incluido

- Diseño de red y direccionamiento.
- Proxmox VE con plantillas y backups.
- Debian base endurecido.
- Samba AD DC con OUs, grupos, políticas y clientes.
- DNS y DHCP con reservas y relay.
- Nextcloud con AD, cuotas y HTTPS.
- Aplicación web + PostgreSQL en Docker.
- Nginx Proxy Manager con TLS.
- Uptime Kuma con alertas y status page.
- Backups PBS + restic y prueba de restauración.
- Firewall con VLANs, reglas y VPN.
- Documentación, runbook y plan de seguridad.

### Excluido

- Alta disponibilidad con Ceph (se documenta como evolución).
- Correo corporativo propio (se usa proveedor externo).
- Telefonía/IPBX.
- Desarrollo de una aplicación de negocio completa (solo una demo).
- Cumplimiento legal completo (RGPD se trata a nivel de recomendaciones).

## 2. Fases y cronograma

Se plantea un proyecto de **12 semanas** a tiempo parcial (≈ 15 h/semana), compatible con el horario del ciclo.

```mermaid
gantt
    title Plan de implantación (12 semanas)
    dateFormat  YYYY-MM-DD
    axisFormat  %d/%m

    section Análisis
    Requisitos y alcance           :a1, 2026-01-12, 7d
    Diseño de red y arquitectura    :a2, after a1, 7d
    ADR y plan de pruebas           :a3, after a2, 5d

    section Base
    Proxmox y plantillas            :b1, after a3, 7d
    Debian base y hardening         :b2, after b1, 5d

    section Identidad y red
    Samba AD + OUs + grupos         :c1, after b2, 7d
    DNS + DHCP + relay              :c2, after c1, 5d
    Clientes Windows/Linux          :c3, after c2, 4d

    section Servicios
    Nextcloud + AD + cuotas         :d1, after c3, 7d
    Docker web + PostgreSQL         :d2, after d1, 5d
    NPM + TLS                       :d3, after d2, 4d
    Uptime Kuma                     :d4, after d3, 3d

    section Seguridad y datos
    Firewall + VLANs + VPN          :e1, after d4, 7d
    PBS + restic                    :e2, after e1, 5d
    Prueba de restauración          :e3, after e2, 3d

    section Cierre
    Documentación y runbook         :f1, after e3, 7d
    Ensayo de demo                  :f2, after f1, 3d
    Entrega                         :f3, after f2, 2d
```

| Semana | Entregable | Hito |
|---:|---|---|
| 1 | Requisitos, alcance, riesgos | Kick-off |
| 2 | Arquitectura, direccionamiento, ADR | Diseño aprobado |
| 3 | Proxmox + plantilla cloud-init | Infraestructura lista |
| 4 | Debian base en todas las VMs | Base homogénea |
| 5 | AD con OUs, grupos y políticas | Login centralizado |
| 6 | DNS, DHCP y clientes unidos | Red funcional |
| 7 | Nextcloud con AD y cuotas | Colaboración |
| 8 | Docker web + BD | Aplicación interna |
| 9 | NPM + TLS + Kuma | Servicios publicados y monitorizados |
| 10 | Firewall, VLANs y VPN | Segmentación verificada |
| 11 | PBS, restic y restauración | DR probado |
| 12 | Documentación, demo y entrega | Cierre |

> El orden no es casual: identidad antes que servicios (todo depende de AD), backup antes de la demo (nunca demostrar sin red de seguridad) y firewall antes de publicar.

## 3. Equipo y responsabilidades (RACI)

| Actividad | Alumno | Tutor | Cliente ficticio |
|---|---|---|---|
| Requisitos | R | A | C |
| Arquitectura | R | A | I |
| Implantación | R | C | I |
| Pruebas | R | A | I |
| Documentación | R | C | I |
| Aceptación | C | A | R |

R = responsable, A = aprueba, C = consultado, I = informado.

## 4. Riesgos

| ID | Riesgo | Prob. | Impacto | Mitigación | Contingencia |
|---|---|---|---|---|---|
| R1 | Fallo del hardware del laboratorio | Media | Alto | RAID1, UPS, backups | Restaurar en otro equipo |
| R2 | Pérdida de configuración | Media | Medio | Git + backups | Rehacer desde docs |
| R3 | Bloqueo de puertos por la red del centro | Alta | Medio | Trabajar en local, VPN propia | Demo con capturas |
| R4 | Tiempo insuficiente | Alta | Alto | Priorizar MVP, iterar | Recortar mejoras (HA, IDS) |
| R5 | Incompatibilidad Samba/GPO | Media | Medio | Probar GPO básicas | Documentar limitación |
| R6 | Fuga de credenciales | Baja | Alto | `.gitignore`, gitleaks | Rotar todo |
| R7 | Certificado interno no confiado | Media | Bajo | Distribuir CA por GPO | Usar DNS-01 |
| R8 | Restauración más lenta de lo previsto | Media | Alto | Ensayar trimestralmente | Ajustar RTO documentado |

## 5. Presupuesto

### 5.1 Hardware (una sola vez)

| Elemento | Especificación | Precio orientativo |
|---|---|---:|
| Servidor | Mini PC / torre, 8–12 hilos, 64 GB RAM, 2× 1 TB NVMe | 900 € |
| Switch gestionable | 8 puertos, 802.1Q, VLANs | 120 € |
| UPS | 900 VA, apagado ordenado | 150 € |
| NAS backup | 2 bahías, 2× 4 TB | 350 € |
| Puntos de acceso WiFi | 2× AP con VLAN | 200 € |
| Cables, latiguillos, rack pequeño | — | 100 € |
| **Total** | | **≈ 1.820 €** |

### 5.2 Software

| Componente | Licencia | Coste |
|---|---|---:|
| Proxmox VE | AGPLv3 (suscripción opcional) | 0 € |
| Debian, Samba, Nextcloud, Docker, NPM, Kuma | Libre | 0 € |
| PBS | AGPLv3 | 0 € |
| OPNsense | BSD | 0 € |
| Certificados Let's Encrypt | Gratuito | 0 € |
| **Total** | | **0 €** |

### 5.3 Costes recurrentes

| Concepto | Mensual | Anual |
|---|---:|---:|
| Energía (≈ 60 W medio, 0,15 €/kWh) | 6,50 € | 78 € |
| Dominio + DNS | — | 15 € |
| Almacenamiento cloud (50 GB) | 3 € | 36 € |
| **Total** | **≈ 10 €** | **≈ 130 €** |

> Comparativa: una licencia de Windows Server Standard + CALs para 20 usuarios supera los 1.500 € iniciales. El ahorro justifica el esfuerzo de soporte de Samba, con la limitación de GPO avanzadas.

## 6. Estimación de esfuerzo

| Bloque | Horas |
|---|---:|
| Análisis y diseño | 25 |
| Proxmox y base | 20 |
| AD, DNS, DHCP | 35 |
| Nextcloud | 20 |
| Docker y app | 20 |
| NPM y TLS | 10 |
| Kuma | 8 |
| Firewall y VPN | 25 |
| Backups y DR | 20 |
| Documentación y demo | 35 |
| **Total** | **≈ 218 h** |

## 7. Criterios de aceptación del proyecto

1. Todos los servicios del alcance funcionan según su checklist.
2. La documentación permite a otra persona reconstruir el entorno.
3. Existe una restauración probada y cronometrada.
4. La segmentación está verificada con pruebas negativas.
5. No hay secretos en el repositorio.
6. La demo se completa en 20 minutos sin dependencias externas críticas.
7. El repositorio tiene historial de commits coherente y licencia.

## 8. Plan de comunicación

| Evento | Frecuencia | Canal | Contenido |
|---|---|---|---|
| Stand-up | Semanal | Reunión 15 min | Avance, bloqueos, siguiente hito |
| Revisión con tutor | Quincenal | Reunión 30 min | Demo parcial, riesgos |
| Informe de avance | Mensual | Documento | % completado, desviaciones |
| Entrega final | Única | Repositorio + memoria | Todo el alcance |

## 9. Lecciones aprendidas (a completar al cierre)

- Qué funcionó bien.
- Qué costó más de lo previsto.
- Qué se haría distinto.
- Qué se aprendió técnicamente.
- Qué se llevaría a un entorno real.
