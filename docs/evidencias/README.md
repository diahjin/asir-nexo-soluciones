# Evidencias

Carpeta para capturas, informes y pruebas. **No subir datos personales, contraseñas, tokens ni IPs públicas reales.**

## Convención de nombres

```text
NN-bloque-descripcion.png
NN-bloque-descripcion.md
```

Ejemplos:

```text
01-proxmox-vms-encendidas.png
02-ad-usuarios-y-ous.png
03-dhcp-ipconfig.png
04-nextcloud-cuota.png
05-docker-healthchecks.png
06-npm-certificado.png
07-kuma-monitores.png
08-firewall-prueba-negativa.png
09-restore-informe.md
```

## Plantilla de informe de prueba

```markdown
# Prueba: <nombre>

- Fecha: YYYY-MM-DD
- Responsable: <nombre>
- Alcance: <qué se prueba>
- Entorno: <hosts, versiones>
- Resultado esperado: <criterio>
- Resultado obtenido: <evidencia>
- Incidencias: <si las hay>
- Acciones: <corrección o ticket>
- Conclusión: OK / KO
```

## Pruebas que deben tener evidencia

| # | Prueba | Evidencia |
|---:|---|---|
| 1 | Proxmox operativo y backups | Captura + `pvesm list` |
| 2 | AD con OUs y grupos | `samba-tool` + captura |
| 3 | Login Windows y Linux | Captura de `whoami`/`id` |
| 4 | DHCP y DNS | `ipconfig /all`, `dig` |
| 5 | Nextcloud con AD y cuota | Captura de perfil y fichero |
| 6 | App + PostgreSQL | `compose ps` + navegador |
| 7 | HTTPS válido | Candado y `openssl s_client` |
| 8 | Monitorización y alerta | Captura de DOWN/UP |
| 9 | Firewall | `nc`/`nmap` bloqueado |
| 10 | Restauración | Informe firmado con RTO |

## Nota sobre privacidad

Si una captura contiene un nombre de usuario real, difuminarlo o usar una cuenta de prueba (`jperez`). Si contiene una IP pública, sustituirla por un rango de ejemplo.
