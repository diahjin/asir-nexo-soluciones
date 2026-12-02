# Preguntas de defensa

Respuestas breves, con criterio. Ampliar en la documentación referenciada.

## Arquitectura

**1. ¿Por qué virtualizar y no usar servidores físicos?**
Aprovechamiento de hardware, aislamiento, snapshots, backups centralizados y recuperación rápida. Con 7 servicios, un solo host con RAID1 es más barato y manejable que 7 equipos. El riesgo es el punto único, que se mitiga con RAID, UPS, PBS y un RTO documentado.

**2. ¿Qué pasa si cae el host Proxmox?**
Caen todos los servicios. El RTO depende de la reinstalación y restauración desde PBS: 4–8 h. Por eso el backup está en otra máquina y en otra VLAN. Con 3 nodos y Ceph el impacto sería mínimo, pero el coste se dispara.

**3. ¿Por qué un solo DC?**
Presupuesto y alcance formativo. Un segundo DC es la primera mejora: elimina el punto único de autenticación y permite mantenimiento sin parar el dominio.

**4. ¿Por qué VLANs y no solo subredes?**
Las VLAN separan dominios de broadcast y permiten aplicar políticas en el switch y el firewall. Las subredes solas no impiden que un cliente alcance un servidor si hay routing.

**5. ¿Cómo evitas bucles y tormentas de broadcast?**
Cada VLAN es un dominio de broadcast independiente; el switch usa STP y el firewall no reenvía broadcast entre VLANs. Los puertos de acceso no trunk.

## Identidad y red

**6. ¿Por qué Samba AD y no OpenLDAP?**
Samba implementa Kerberos, DNS integrado, GPO y uniones de Windows nativas. OpenLDAP solo aporta el directorio; habría que montar Kerberos y SMB por separado. La contrapartida es que algunas GPO avanzadas no están soportadas.

**7. ¿Cómo se autentica un Linux contra AD?**
Con `realmd`/`adcli` para unir y SSSD para NSS/PAM. Kerberos valida el ticket; SSSD cachea credenciales para login offline.

**8. ¿Por qué el DHCP no está en el DC?**
Para que un reinicio del DC no deje a los clientes sin IP. El relay del firewall envía las peticiones a `srv-net01`. Es un servicio más que mantener, pero reduce el acoplamiento.

**9. ¿Cómo resuelven los clientes `cloud.empresa.local`?**
El DNS de Samba tiene un registro A que apunta a `10.10.40.10` (NPM). El cliente nunca resuelve la IP del backend, así se puede mover el servicio sin tocar clientes.

**10. ¿Qué pasa con los nombres externos?**
Samba reenvía las consultas que no son de su zona a un forwarder (el firewall o un resolver público). El firewall solo permite UDP/TCP 53 desde el DC.

**11. ¿Cómo se registran los clientes en DNS?**
Windows lo hace con GSS-TSIG al unirse. Linux con `nsupdate -g` usando el keytab de la máquina. En el proyecto se usan reservas estáticas para infraestructura y DDNS se documenta como mejora.

**12. ¿Qué es el registro SRV y por qué importa?**
Es el registro DNS que indica a los clientes dónde está el KDC/LDAP. Sin él, Kerberos no encuentra el DC aunque el A esté bien.

## Servicios

**13. ¿Por qué Nextcloud en Docker y no el paquete nativo?**
Reproducibilidad y aislamiento de dependencias. La contrapartida es que el estado vive en volúmenes que hay que respaldar de forma coherente (BD + datos + configuración).

**14. ¿Cómo integras Nextcloud con AD?**
App `user_ldap` con una cuenta de bind de solo lectura, base DN `dc=empresa,dc=local`, filtro que excluye equipos y cuentas deshabilitadas, y mapeo de grupos para administración.

**15. ¿Cómo se aplican las cuotas?**
Dos niveles: cuota de Nextcloud (20 GB por usuario/grupo) y cuota del sistema de ficheros como límite duro. La papelera y las versiones consumen cuota; se limita su retención.

**16. ¿Por qué PostgreSQL y no MariaDB en la app?**
Elección del stack de ejemplo; ambos son válidos. PostgreSQL ofrece `pg_dump`/`pg_restore` muy sólidos y buen soporte de transacciones. Lo importante es fijar versión y probar la restauración.

**17. ¿Cómo evitas que un contenedor comprometido afecte al host?**
`read_only`, `cap_drop: ALL` con capacidades mínimas, `no-new-privileges`, límites de CPU/RAM, red interna y secretos por fichero. No es aislamiento absoluto: el kernel se comparte.

**18. ¿Qué pasa si la BD no arranca?**
El healthcheck falla, `app` no arranca por `depends_on: condition: service_healthy`, Kuma alerta y el runbook indica revisar logs, espacio y credenciales antes de restaurar.

**19. ¿Por qué NPM en DMZ y no en el host de aplicaciones?**
Para que el único punto expuesto esté separado de los datos y pueda tener reglas estrictas hacia los backends. Si NPM se compromete, no está en el mismo host que la BD.

**20. ¿Cómo se renueva el certificado?**
Con DNS-01 y wildcard, NPM renueva automáticamente a los 30 días. Si es CA interna, se regenera el wildcard y se sube a NPM; la raíz se distribuye por GPO.

**21. ¿Por qué HSTS con cuidado?**
Porque el navegador recuerda la directiva y no permite volver a HTTP. Si un subdominio no tiene TLS, `includeSubDomains` lo rompe. Se empieza con `max-age` bajo.

**22. ¿Qué monitorizas y por qué?**
Disponibilidad de servicios críticos (DC, DNS, SMB, Nextcloud, app, NPM, PBS, Proxmox), certificados y backups. Se monitoriza desde un host distinto para que la caída del monitorizado no oculte la alerta.

**23. ¿Cómo sabes que el backup sirve?**
Porque se restaura: prueba semanal automática de integridad y trimestral completa con RTO medido. Un backup sin restauración probada es una hipótesis.

## Seguridad

**24. ¿Cuál es el principio del firewall?**
Default deny entre VLANs, reglas explícitas por servicio y log de denegaciones. Solo MGMT y VPN acceden a la administración.

**25. ¿Cómo proteges Proxmox?**
Usuario PAM solo para break-glass, realm PVE para administración, 2FA, tokens con privilegios separados, SSH sin contraseña y puerto 8006 solo en MGMT.

**26. ¿Por qué no publicas nada a Internet?**
Porque el acceso remoto se resuelve con VPN. Cada puerto publicado es superficie de ataque y requiere parcheo, WAF y monitorización que el cliente no puede asumir.

**27. ¿Cómo gestionas los secretos?**
Fuera de Git: gestor de contraseñas, ficheros en `/run/secrets` con permisos 600, `.gitignore` y `gitleaks` en CI. Rotación anual y ante incidente.

**28. ¿Qué harías ante un ransomware?**
Aislar la VLAN, no apagar, preservar evidencia, identificar alcance, restaurar desde copia inmutable, rotar credenciales y revisar el origen. Comunicar según RGPD si hay datos personales.

**29. ¿Cómo evitas el movimiento lateral?**
Segmentación, permisos mínimos, cuentas de servicio separadas, SMB firmado y cifrado, y prohibición de reutilizar la cuenta de administrador para el día a día.

**30. ¿Qué es el mínimo privilegio en AD?**
Cada cuenta tiene solo los permisos de su función; los administradores tienen dos cuentas (diaria y administrativa); las cuentas de servicio no tienen login interactivo ni sudo.

## Operación

**31. ¿Qué haces cada mañana?**
Revisar Kuma, backups, capacidad y errores de logs. Es una rutina de 10 minutos documentada en el runbook.

**32. ¿Cómo gestionas un cambio?**
Solicitud, riesgo, ventana, backup, ejecución con verificación, registro y rollback probado. Incluso en laboratorio, para crear hábito.

**33. ¿Qué métricas de capacidad sigues?**
CPU y RAM del host, disco, latencia de ZFS, espacio de PBS y crecimiento de datos. Umbrales al 70–85 % según recurso.

**34. ¿Cómo documentas?**
Este repositorio: Markdown versionado, un documento por servicio, checklists de aceptación, ADR y runbook. Las credenciales no están en Git.

**35. ¿Qué pasa si te vas de vacaciones?**
Otra persona puede operar con el runbook, el catálogo de servicios y los contactos. Esa es la prueba real de que la documentación sirve.

## Decisiones y alternativas

**36. ¿Por qué no Kubernetes?**
Para 2–3 servicios y un solo host, Kubernetes añade complejidad operativa sin beneficio. Compose es suficiente y más fácil de explicar y recuperar.

**37. ¿Por qué no todo en una sola VM?**
Un fallo o una actualización afectaría a todo. Separar por función permite reiniciar, restaurar y escalar de forma independiente, y facilita el troubleshooting.

**38. ¿Qué mejorarías con más presupuesto?**
Segundo DC, segundo nodo Proxmox con HA, PBS offsite automático, MFA en VPN y un IDS. En ese orden por impacto/riesgo.

**39. ¿Qué limitación tiene Samba que debas conocer?**
No soporta todas las GPO de Windows (algunas de Defender/Windows Update) y las políticas granulares de contraseñas (PSO) requieren Windows Server. Se compensa con SSSD, políticas locales y documentación.

**40. ¿Qué has aprendido que no esperabas?**
Que el orden importa: identidad antes que servicios, backup antes de la demo y firewall antes de publicar. Y que documentar los errores típicos ahorra más tiempo que documentar solo el camino feliz.
