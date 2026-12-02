# Glosario

| Término | Definición |
|---|---|
| **ACL** | Lista de control de acceso. Permisos asociados a un objeto (fichero, recurso SMB, BD). |
| **AD** | Active Directory. Directorio de identidades y políticas de Microsoft; Samba implementa un subconjunto compatible. |
| **AD DC** | Controlador de dominio de Active Directory. |
| **AGDLP** | Patrón de grupos: Account → Global → Domain Local → Permission. |
| **Ansible** | Herramienta de automatización de configuración sin agente. |
| **API** | Interfaz de programación para gestionar un servicio. |
| **ARP** | Protocolo de resolución de direcciones IP a MAC. |
| **Backup completo** | Copia de todos los datos seleccionados; base para incrementales. |
| **Backup incremental** | Copia solo de lo cambiado desde la última copia. |
| **Ballooning** | Mecanismo de Proxmox para ajustar dinámicamente la RAM de una VM. |
| **BIND** | Servidor DNS de referencia; en este proyecto se usa el DNS interno de Samba. |
| **Bridge** | Dispositivo virtual que conecta interfaces de VMs a una red física. |
| **CA** | Autoridad de certificación. Emite y firma certificados. |
| **Ceph** | Almacenamiento distribuido usado por Proxmox para HA. |
| **CIDR** | Notación de red con prefijo (`10.10.20.0/24`). |
| **Cloud-init** | Sistema de configuración inicial de VMs (usuario, red, claves). |
| **Compose** | Herramienta de Docker para definir stacks en YAML. |
| **Cron** | Planificador de tareas periódicas. |
| **CSV** | Formato de datos separado por comas; usado para altas masivas. |
| **DDNS** | DNS dinámico: registro automático de nombres de clientes. |
| **DHCP** | Protocolo que asigna IP, máscara, gateway y DNS automáticamente. |
| **DHCP relay** | Reenvía peticiones DHCP entre VLANs y el servidor. |
| **DMZ** | Zona desmilitarizada; subred expuesta con controles estrictos. |
| **DNS** | Sistema de nombres de dominio. |
| **Docker** | Plataforma de contenedores. |
| **DR** | Disaster Recovery: recuperación ante desastre. |
| **Fail2ban** | Herramienta que bloquea IPs tras intentos fallidos. |
| **FQDN** | Nombre de dominio completamente cualificado (`srv-dc01.empresa.local`). |
| **GFS** | Esquema de retención Grandfather-Father-Son (diario/semanal/mensual). |
| **GPO** | Directiva de grupo de AD. |
| **HSTS** | Cabecera que obliga a usar HTTPS durante un tiempo. |
| **IaC** | Infraestructura como código. |
| **Idempotente** | Operación que se puede repetir sin cambiar el resultado. |
| **IdM** | Gestión de identidades. |
| **IPMI** | Gestión fuera de banda del hardware (iDRAC, iLO). |
| **Kerberos** | Protocolo de autenticación basado en tickets. |
| **KVM** | Hipervisor de Linux usado por Proxmox. |
| **LDAP** | Protocolo de acceso a directorios. |
| **Lease** | Concesión temporal de una IP por DHCP. |
| **LVM** | Gestión de volúmenes lógicos en Linux. |
| **MFA** | Autenticación multifactor. |
| **NAT** | Traducción de direcciones de red. |
| **NPM** | Nginx Proxy Manager; reverse proxy con UI. |
| **NTP** | Protocolo de sincronización de tiempo. |
| **OU** | Unidad organizativa de AD. |
| **PBS** | Proxmox Backup Server. |
| **PCI** | Bus de expansión; en VMs se usa virtio. |
| **PostgreSQL** | Sistema gestor de bases de datos relacional. |
| **Proxy inverso** | Servidor que recibe peticiones y las reenvía a backends. |
| **RADIUS** | Protocolo de autenticación para red (WiFi, VPN). |
| **RAID** | Redundancia de discos. |
| **RPO** | Pérdida máxima de datos aceptable. |
| **RTO** | Tiempo máximo de recuperación aceptable. |
| **Reverse DNS (PTR)** | Registro que resuelve IP → nombre. |
| **Restic** | Herramienta de backup cifrado y deduplicado. |
| **RID** | Identificador relativo de usuario/grupo en AD. |
| **Samba** | Implementación libre de SMB/CIFS y AD. |
| **SMB** | Protocolo de compartición de ficheros de Windows. |
| **SMTP** | Protocolo de envío de correo. |
| **SNI** | Indicación del nombre del servidor en TLS. |
| **SSD** | Unidad de estado sólido. |
| **SSH** | Acceso remoto seguro. |
| **SSSD** | Servicio de autenticación e identidad en Linux. |
| **Subnet** | Subred IP. |
| **Syslog** | Protocolo de registro centralizado. |
| **TLS** | Cifrado de transporte (sucesor de SSL). |
| **TSIG** | Firma de transacciones DNS con clave compartida. |
| **UPS/SAI** | Sistema de alimentación ininterrumpida. |
| **VLAN** | Red local virtual sobre una infraestructura física. |
| **VM** | Máquina virtual. |
| **VLAN aware bridge** | Bridge de Proxmox que transporta VLANs etiquetadas. |
| **Vzdump** | Herramienta de backup de VMs de Proxmox. |
| **WireGuard** | VPN moderna, ligera y rápida. |
| **XFS** | Sistema de ficheros de Linux con soporte de cuotas por proyecto. |
| **ZFS** | Sistema de ficheros y gestor de volúmenes con checksums y snapshots. |
