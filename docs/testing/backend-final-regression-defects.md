# Defectos y bloqueos — regresión final

## ENV-001 — Almacenamiento real no ejecutado

**Abierto. Bloquea autorizar el release con esta evidencia.**

El entorno de ejecución no dispone de Docker y no tiene MinIO escuchando. El
preflight HTTP falla; las cuatro suites de almacenamiento se registran BLOCKED.
No es evidencia de un defecto de producto: falta la validación real de esa parte.

Suites pendientes:

- material-service/test/create-material.integration.cjs
- material-service/test/material-admin.integration.cjs
- material-service/test/material-version-minio.integration.cjs
- material-service/test/storage.integration.cjs

La ejecución previa al reinicio intentó compilar MinIO desde el código fijado por
el Dockerfile; el arranque devolvió `Unable to get IP addresses of this host` y
`netlinkrib: operation not permitted`. Es una observación del intento anterior;
sus logs temporales no se conservaron tras el reinicio y no se presentan como
archivos de evidencia de la repetición final.

Acción para cerrar: ejecutar el Compose y `npm run test:regression` en un equipo
con Docker o en GitHub Actions. Adjuntar summary PASS y el log de las siete
integraciones Material con cero fallos/omisiones. El workflow/Compose entregados
se validaron sintácticamente; no se ejecutaron con Docker en este entorno.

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
