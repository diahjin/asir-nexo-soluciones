# Guía de contribución

Gracias por querer mejorar este laboratorio. El objetivo es que **cualquier persona pueda
reproducir la infraestructura desde cero** siguiendo el repositorio.

## Flujo de trabajo

1. Crea una rama descriptiva: `feat/nextcloud-sso`, `fix/dhcp-reservas`, `docs/runbook-restore`.
2. Haz cambios pequeños y atómicos.
3. Ejecuta las comprobaciones locales:

   ```bash
   make lint          # shellcheck + docker compose config + markdownlint
   make healthcheck   # estado de los servicios (laboratorio levantado)
   make restore-test  # verificación del backup
   ```

4. Abre un Pull Request con la plantilla y explica **qué**, **por qué** y **cómo se ha probado**.

## Convención de commits

Usamos [Conventional Commits](https://www.conventionalcommits.org/es/):

```text
<tipo>(<ámbito>): <descripción en imperativo>

feat(backup): añadir verificación semanal con restic check
fix(dhcp): corregir rango de reservas de la VLAN 30
docs(adr): registrar decisión sobre WireGuard
```

Tipos permitidos: `feat`, `fix`, `docs`, `chore`, `refactor`, `test`, `ci`, `security`.

## Reglas técnicas

- **Scripts:** Bash con `set -Eeuo pipefail`, `shellcheck` limpio, soporte `--dry-run` en los
  scripts de backup/restauración y mensajes con prefijo de nivel.
- **Idempotencia:** volver a ejecutar un script no debe romper nada ni duplicar configuración.
- **Secretos:** prohibido commitear credenciales, claves o certificados. Usa los ficheros
  `*.example` y la carpeta `secrets/` (ignorada por Git salvo su `README.md`).
- **Documentación:** todo cambio de arquitectura requiere un ADR nuevo en `docs/adr/` o actualizar
  el estado del existente.
- **Idioma:** documentación y comentarios en español; nombres de variables y código en inglés.

## Checklist de un Pull Request

- [ ] CI en verde.
- [ ] Documentación actualizada (y ADR si aplica).
- [ ] Sin secretos ni datos personales.
- [ ] Probado en el laboratorio; se indica qué casos del plan de pruebas se han ejecutado.
- [ ] `CHANGELOG.md` actualizado si el cambio es visible para el usuario.
