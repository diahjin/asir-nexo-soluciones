# Secretos del stack web

Crear en el servidor, nunca en Git:

```bash
mkdir -p secrets
openssl rand -base64 32 > secrets/db_password.txt
chmod 600 secrets/db_password.txt
```

El contenedor `db` la usa para `POSTGRES_PASSWORD` y `app` la lee de
`/run/secrets/db_password`. Si se rota, hay que cambiarla también en PostgreSQL:

```sql
ALTER USER agenda WITH PASSWORD 'nueva';
```

y recrear el contenedor `app` para que lea el nuevo fichero.
