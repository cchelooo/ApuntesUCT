# Defectos y bloqueos — regresión final

### ENV-001 — Entorno local sin MinIO disponible

- Estado: CERRADO.
- Antecedente: la ejecución local anterior no pudo completar las
  pruebas de almacenamiento real por falta de disponibilidad de MinIO.
- Resolución: la regresión completa se ejecutó satisfactoriamente
  en GitHub Actions, incluyendo PostgreSQL y almacenamiento real
  con MinIO.
- Commit validado: `e14804c`.
- Evidencia: [Ejecución del workflow](https://github.com/cchelooo/ApuntesUCT/actions/runs/46733241493).
- Impacto pendiente: ninguno para la ejecución validada.


## TEST-001 — Contaminación de entorno del ejecutor

**Corregido en el ejecutor nuevo. No se cambió producción ni sus tests.**

Durante el primer intento, las claves/emisor de la fixture Catalog se propagaban
a las unitarias: 12 tests Material y 16 Gateway fallaron. Las suites originales
pasaban sin esas variables. Se restringió la identidad Catalog al proceso que la
necesita y se eliminan las variables JWT heredadas de desarrollo. La repetición
final valida Material 459/459 y Gateway 63/63. Los logs históricos de aquel intento
se perdieron con el reinicio; se conserva la evidencia final reproducida.

## Decisión

No se detectaron regresiones bloqueantes en las suites ejecutadas de la repetición
final si todas sus filas son PASS. Esto no equivale a autorización de release:
ENV-001 debe cerrarse con evidencia nueva. Registrar cualquier fallo posterior
con commit, comando, pasos, esperado/obtenido, impacto y log.
