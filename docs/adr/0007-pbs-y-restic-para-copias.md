# ADR-0007 · Backup en capas: PBS + restic (3-2-1-1-0)

- **Estado:** aceptada
- **Fecha:** 2026-02-10
- **Decisores:** Alumno, tutor

## Contexto

La pérdida de datos es el riesgo más grave del proyecto. Se necesita una estrategia que cubra tanto
las máquinas virtuales completas como los datos y la configuración, con verificación y restauración
demostrable, sin coste de licencias.

## Decisión

Combinaremos dos capas complementarias:

1. **Proxmox Backup Server (PBS)** en la VLAN 50 para copias incrementales y deduplicadas de las VMs.
2. **restic** para datos, bases de datos y configuración, con repositorio en NAS y una copia offline.

Se aplica la regla **3-2-1-1-0**: 3 copias, 2 medios, 1 fuera, 1 inmutable/offline y 0 errores en la
verificación.

## Alternativas consideradas

| Alternativa | Pros | Contras | Motivo de descarte |
|-------------|------|---------|--------------------|
| Solo PBS | Deduplicación, restauración de VM excelente | No cubre datos granulares ni hosts físicos | Cobertura incompleta |
| Solo restic | Cifrado, portable, restauración por fichero | Restaurar una VM completa es más lento | RTO de VM |
| BorgBackup | Maduro y eficiente | Menos portable; ecosistema más pequeño | Simplicidad |
| Veeam Community | Potente, con interfaz | Limitaciones de licencia y orientación Windows | Coste/complejidad |

## Consecuencias

### Positivas
- Doble capa: imagen completa (PBS) y datos cifrados (restic).
- Verificación automatizada y restauración selectiva por fichero.
- PBS permite arrancar una VM restaurada en minutos.

### Negativas / riesgos
- Dos sistemas que mantener y dos políticas de retención que documentar.
- La contraseña de restic es irrecuperable si se pierde: se custodia fuera del servidor.
- El NAS debe estar separado de la red de servidores.

### Neutras
- La copia offline se rota manualmente cada semana.

## Seguimiento

- Revisión: trimestral, con restauración real cronometrada.
- Métrica: RPO ≤ 24 h y RTO ≤ 4 h verificados en el plan de pruebas.
