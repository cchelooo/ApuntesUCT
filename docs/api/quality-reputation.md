# Reputación pública de usuarios

Extensión del contrato S3-04, sobre las calificaciones implementadas y el estado autoritativo de Material. No cambia las operaciones existentes. OpenAPI: [quality-reputation.openapi.json](quality-reputation.openapi.json).

## Fórmula v1

Identificador estable: `ratings-verification-v1`. Escala 0..100, dos decimales.

- P: materiales del `uploaderId` solicitado cuyo estado vigente en Material sea PUBLISHED.
- R: calificaciones vigentes de esos materiales en Quality. Se excluye `userId = authorId`, incluso en datos históricos.
- N: cantidad de calificaciones en R. S: suma entera de sus estrellas.
- D: cantidad de materiales de P con al menos una calificación elegible.
- V: cantidad de esos D materiales con `verified=true` en Material.
- Si N=0: `score=0`, `averageRating=null`, D=V=0.
- Si N>0: `score = round2(80 * ((S/N - 1)/4) + 20 * V/D)`.
- `averageRating = round2(S/N)`. El promedio intermedio NO se redondea para calcular score.

La calidad percibida pesa 80%; la verificación vigente, 20%. Cinco estrellas sin verificación da 80; cinco verificadas da 100; una estrella sin verificación da 0; una estrella verificada da 20. La verificación es una señal distinta del voto, por eso no elimina ni sustituye notas bajas. No hay bono por volumen: publicar más materiales no suma puntos por sí solo. El promedio sí pondera cada valoración por igual; el componente de verificación pondera cada material calificado por igual. Un material verificado sin calificaciones se cuenta entre publicados, pero no aporta puntos hasta recibir una valoración.

Ejemplo: A tiene notas 5 y 5, sin verificación. B tiene nota 1 y está verificado. N=3, S=11, D=2, V=1: averageRating=3.67, score=63.33. No usar el promedio redondeado 3.67 dentro de la fórmula.

La fórmula es una decisión explícita de esta tarea, no una fórmula previamente impuesta por S3-04. Cambiar pesos, cohortes o normalización requiere una nueva formulaVersion.

## Fuentes y estado vigente

Quality NO lee auth_db ni material_db. Sólo agrupa `Rating` en su propia base. Material ofrece `GET /api/v1/materials/authors/:authorId/quality-indicators`: una consulta a su propia base, filtrada por autor y PUBLISHED, devuelve únicamente id, verified y revision. Usa el índice existente de uploaderId; no se agregan migraciones.

`Review.purpose=VERIFICATION` es evidencia histórica: ACCEPT por sí solo no cambia el indicador público. Una verificación revocada o varias revisiones aceptadas NO suman bonos. `Material.verified` es el indicador vigente definido por los contratos de moderación.

RETIRED, REJECTED, PENDING_REVIEW y materiales eliminados no contribuyen. Si se publica nuevamente un material, sus calificaciones vigentes vuelven a contribuir conforme al contrato de calificaciones por material. Una versión nueva que devuelve el material a revisión deja de contribuir hasta su publicación. No se interpreta una Review antigua como verificación de la versión nueva.

## Endpoint

`GET /api/v1/quality/users/:authorId/reputation` (Gateway o Quality), público, sin Bearer. Sólo acepta UUID; query/cuerpo rechazados con 400. Identificador normalizado a minúsculas. `Cache-Control: no-store` tanto en éxito como en error.

Respuesta 200: authorId, formulaVersion, score, publishedMaterialCount, ratedMaterialCount, verifiedRatedMaterialCount, ratingCount, averageRating y calculatedAt UTC.

No devuelve nombres, correos, notas individuales ni identidades de quienes calificaron. Un UUID sin materiales/calificaciones produce cero; no se consulta Auth ni se confirma si ese UUID corresponde a una cuenta existente. El endpoint no permite modificar reputación.

## Actualización, consistencia y fallos

Se recalcula en cada GET, sin tabla de reputación, cron, cache ni invalidación diferida. Una sentencia groupBy lee las calificaciones elegibles. Se compara la proyección pública de Material antes y después: si cambian IDs, revision o verified, se reintenta una vez; si cambia de nuevo, 503. Nunca se responde con el resultado de una verificación fallida.

Esto acota las carreras, pero no crea una transacción distribuida: una modificación posterior a la última lectura se reflejará en el GET siguiente. `calculatedAt` indica cuándo concluyó el cálculo, no un snapshot global entre bases. Una actualización de notas concurrente puede quedar antes o después del snapshot de la consulta SQL; nunca mezcla un count y sum obtenidos en consultas separadas.

Timeout de REST: 1500 ms por petición, incluyendo cuerpo. Caída o timeout después de cabeceras => 503 DEPENDENCY_UNAVAILABLE. JSON completo inválido, UUID/autor incoherente, duplicados o tipos incorrectos => 502 DEPENDENCY_INVALID_RESPONSE. No seguir redirecciones ni aceptar orígenes con credenciales/ruta/query; HTTPS obligatorio en producción.

Límite operativo: 10000 materiales publicados por autor. Material solicita 10001 filas para detectar exceso; devuelve 503 en lugar de calcular sobre una muestra parcial. Como máximo se realizan cuatro llamadas REST y dos agregaciones por consulta (si hubo reintento). La proyección es una única sentencia y no pagina con offsets susceptibles a omisiones durante cambios. Para superar el límite se requiere diseñar snapshots paginados; no aumentar silenciosamente la muestra.
