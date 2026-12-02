# Secretos de Nextcloud

Este directorio **no se sube a Git** (ver `.gitignore`). Crear los ficheros en el servidor:

```bash
openssl rand -base64 32 > secrets/db_root.txt
openssl rand -base64 32 > secrets/db_pass.txt
openssl rand -base64 24 > secrets/nc_admin.txt
chmod 600 secrets/*.txt
```

Guardar una copia en el gestor de contraseñas. Si se pierde `db_root.txt`, se puede
restablecer la contraseña de root de MariaDB desde dentro del contenedor, pero
`db_pass.txt` debe coincidir con la de la BD o Nextcloud no arrancará.

En producción, usar un gestor de secretos (Vault, SOPS, Docker Swarm secrets) en
lugar de ficheros locales.
