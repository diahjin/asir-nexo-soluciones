# ADR-0004 · Reverse proxy en la DMZ

- **Estado:** aceptada
- **Fecha:** 2026-01-28
- **Decisores:** Alumno, tutor

## Contexto

Hay que publicar varios servicios internos (Nextcloud, aplicación y panel de monitorización) por
HTTPS. Exponer cada backend obliga a abrir puertos en el firewall y a gestionar certificados en cada
servicio, lo que multiplica la superficie de ataque y el trabajo operativo.

## Decisión

Desplegaremos **Nginx Proxy Manager en la VLAN 40 (DMZ)** como único punto de entrada TLS. Los
backends de la VLAN 20 solo aceptan tráfico desde `10.10.40.10` y no son accesibles desde clientes.

## Alternativas consideradas

| Alternativa | Pros | Contras | Motivo de descarte |
|-------------|------|---------|--------------------|
| Exponer cada servicio con TLS | Menos saltos | Muchos puertos y certificados; superficie mayor | Seguridad y operación |
| Proxy en la VLAN de servidores | Menos VLANs | El proxy quedaría alcanzable desde clientes | Segmentación |
| Traefik en lugar de NPM | Configuración por etiquetas, moderno | Curva de aprendizaje y gestión de certificados menos visual | Simplicidad |
| Balanceador hardware | Rendimiento | Coste y complejidad | Presupuesto |

## Consecuencias

### Positivas
- Un único punto donde se aplican TLS, HSTS, cabeceras y rate limiting.
- Los certificados se gestionan una vez, no por servicio.
- Permite mover un backend sin cambiar la URL pública ni el certificado.
- La administración del proxy se restringe a MGMT/VPN.

### Negativas / riesgos
- Es un componente crítico: su caída afecta a todos los servicios publicados.
- El tráfico se descifra en la DMZ; es el punto de confianza y debe endurecerse.
- Añade un salto de red y requiere reglas DMZ→backend explícitas.

### Neutras
- Se monitoriza con Uptime Kuma y se reconstruye desde su `compose` en minutos.

## Seguimiento

- Revisión: si se añaden servicios públicos o se adopta Traefik.
- Métrica: 100 % de servicios internos accesibles solo por `npm01` (verificado con `nmap`).
