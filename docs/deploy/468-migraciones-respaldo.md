# #468 — Migraciones, persistencia y recuperación

## Alcance y responsables

Auth, Catalog, Material y Quality usan PostgreSQL 17 independiente; los archivos
privados viven en MinIO. Search no tiene una base activa en el Compose Kubero.
El responsable de despliegue ejecuta el respaldo y la migración; el responsable
Backend del servicio revisa SQL, compatibilidad y precondiciones; el responsable
de infraestructura custodia copias y restaura volúmenes; QA verifica integridad y
funciones antes de reabrir escrituras. Registrar los nombres de esas personas,
fecha, incidente/release, SHA de imágenes, estado de migraciones y resultado en
el ticket de cada despliegue. Estos roles no implican una asignación ya acordada.

## Prueba reproducible sin datos de producción

Desde la raíz, con Docker Compose v2 y Node 22:

```bash
# Construir las imágenes del checkout actual. Requiere las variables de la guía Kubero.
docker compose --env-file deploy/kubero/.env -f deploy/kubero/compose.yaml build auth catalog material quality minio
node deploy/kubero/recovery/verify.mjs
```

El script genera su propio Compose y credenciales aleatorias. No carga `.env`,
no acepta URLs ni nombres de proyectos externos, no publica puertos y no monta
volúmenes existentes. Usa un proyecto `apuntes-recovery-<aleatorio>` y dos juegos
de volúmenes. Monta las migraciones del checkout en solo lectura y utiliza los
CLI de las imágenes. Las imágenes deben corresponder al checkout a validar.
No ejecutar contra un daemon de producción: utiliza Docker local o el runner CI.

Comprueba automáticamente:

1. `npm run prisma:deploy` (los cuatro servicios usan `prisma migrate deploy`),
   `prisma migrate status` y coincidencia del historial con todos los directorios
   de migración del repositorio.
2. Inserción de datos ficticios en Auth, Catalog, Material y Quality, incluyendo
   una versión de Material con referencia a un objeto real de MinIO.
3. Segundo deploy sin cambios en datos ni historial.
4. Recreación de los cuatro PostgreSQL y MinIO con sus volúmenes: compara todas
   las filas de todas las tablas públicas, incluido `_prisma_migrations`, y los
   bytes del objeto mediante SHA-256.
5. `pg_dump -Fc` de las cuatro bases y copia en frío del volumen MinIO.
6. `pg_restore` en bases vacías y extracción del archivo MinIO en otro volumen;
   verifica nuevamente datos, historial, objeto y estado de las migraciones.

Los archivos temporales tienen acceso restringido, quedan bajo `.recovery-*`
(ignorado por Git y compatible con Docker Snap) y se eliminan al terminar.
`finally` elimina únicamente el proyecto aleatorio, incluidos sus volúmenes.
Si el proceso recibe SIGKILL o se corta la energía, identificar el proyecto por
su nombre impreso y comprobar sus etiquetas antes de retirarlo manualmente.
El script no es una herramienta de respaldo de producción: mantiene los archivos
de prueba en memoria y no está diseñado para grandes volúmenes.

El workflow `kubero-images.yml` ejecuta el ejercicio antes de publicar imágenes.
Esta prueba demuestra instalación limpia, repetición, persistencia y recuperación;
no demuestra que cualquier estado histórico de producción pueda migrarse. Antes
de actualizar una instalación existente, repetir el despliegue sobre una copia
restaurada de su estado real, dentro de un entorno privado sin tráfico ni workers.

## Procedimiento mínimo de respaldo (Compose Kubero)

Ejecutar en Bash desde la raíz. Seleccionar explícitamente el archivo de entorno
y confirmar el proyecto objetivo. El respaldo tiene datos personales: usar un
directorio privado fuera del repositorio, cifrar la copia externa con el mecanismo
de infraestructura y restringir el acceso. No subir dumps ni claves a CI/Git.

```bash
set -euo pipefail
umask 077
backup_dir=$(mktemp -d "$HOME/apuntes-backup.XXXXXX")
dc=(docker compose --env-file deploy/kubero/.env -f deploy/kubero/compose.yaml)
"${dc[@]}" ps
```

1. Responsable de despliegue: anunciar mantenimiento y bloquear nuevas escrituras.
   Detener aplicaciones y workers, incluidos clientes S3 externos. Para Compose:

   ```bash
   "${dc[@]}" stop web gateway search auth catalog material quality
   ```

   Verificar que no quedan escritores externos. Los dumps individuales son
   consistentes, pero no hay una transacción global entre las cuatro DB y S3.
   Mantener las escrituras suspendidas durante toda la copia.

2. Respaldar las cuatro bases y comprobar que cada archivo es legible:

   ```bash
   for service in auth catalog material quality; do
     "${dc[@]}" exec -T "db-$service" sh -ec \
       'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc --no-owner --no-acl' \
       > "$backup_dir/$service.dump"
     "${dc[@]}" exec -T "db-$service" pg_restore --list \
       < "$backup_dir/$service.dump" > "$backup_dir/$service.list"
   done
   ```

3. Detener MinIO y copiar **todo** `/data`, incluida su metadata interna. Esta
   copia en frío corresponde al MinIO de un solo volumen de este despliegue;
   restaurar inicialmente con la misma imagen exacta y topología. No copiar
   archivos internos mientras el servidor escribe.

   ```bash
   "${dc[@]}" stop minio
   minio_id=$("${dc[@]}" ps -aq minio)
   test -n "$minio_id"
   docker run --rm --network none --user 0 --volumes-from "$minio_id:ro" \
     postgres:17-alpine tar -C /data -cf - . > "$backup_dir/minio.tar"
   tar -tf "$backup_dir/minio.tar" > "$backup_dir/minio.list"
   (cd "$backup_dir" && sha256sum auth.dump catalog.dump material.dump quality.dump minio.tar > SHA256SUMS)
   ```

4. Registrar UTC, SHA/digest de imágenes, versión PostgreSQL/MinIO, bucket,
   migraciones aplicadas, tamaño y ubicación de copias. Custodiar por separado
   configuración, claves JWT y credenciales en el almacén de secretos. `pg_dump`
   no incluye roles globales; el procedimiento restaura con el usuario provisionado
   y sin propietarios/ACL. Reaplicar privilegios específicos si existen.
5. Copiar el conjunto completo y su manifiesto al almacenamiento externo cifrado,
   verificar hashes allí y conservar el último conjunto cuya restauración pasó.
   Acordar retención y frecuencia con infraestructura; mínimo antes de cada
   release con migraciones. Registrar RPO real como antigüedad del último conjunto
   coherente y RTO medido en el simulacro, sin prometer valores no probados.
6. Si el respaldo termina bien, arrancar MinIO y las aplicaciones con las mismas
   imágenes. Si falla, mantener mantenimiento hasta diagnosticar; un conjunto
   parcial nunca se considera un respaldo válido.

## Restauración controlada

Infraestructura crea otro proyecto/namespace sin ingress, workers ni acceso a
las DB originales, con cuatro bases **vacías**, usuarios provisionados y un
volumen MinIO **nuevo**. No arrancar aplicaciones ni ejecutar migraciones antes
de restaurar: crearían tablas que colisionan con el dump.

Para un Compose equivalente al de Kubero, configurar `restore_dc` con un archivo
propio y un proyecto distinto, por ejemplo `apuntes-restore-<fecha>`. Revisar que
no existan `external: true`, nombres de volumen globales ni URLs de producción.
El archivo debe usar secretos propios del entorno controlado.

```bash
restore_dc=(docker compose --env-file /ruta/restore.env -p apuntes-restore-FECHA -f /ruta/restore-compose.yaml)
(cd "$backup_dir" && sha256sum -c SHA256SUMS)
"${restore_dc[@]}" up -d --wait db-auth db-catalog db-material db-quality
for service in auth catalog material quality; do
  "${restore_dc[@]}" exec -T "db-$service" sh -ec \
    'pg_restore -U "$POSTGRES_USER" -d "$POSTGRES_DB" --exit-on-error --single-transaction --no-owner --no-acl' \
    < "$backup_dir/$service.dump"
done
# Crear el contenedor con su volumen sin arrancar el servidor MinIO.
"${restore_dc[@]}" create minio
restore_minio_id=$("${restore_dc[@]}" ps -aq minio)
test -n "$restore_minio_id"
docker run --rm -i --network none --user 0 --volumes-from "$restore_minio_id" \
  postgres:17-alpine tar -C /data -xf - < "$backup_dir/minio.tar"
"${restore_dc[@]}" up -d minio
```

La extracción preserva UID/GID: verificar escritura para UID 1000 del MinIO de
este repositorio. Reprovisionar credenciales del servidor y validar acceso al bucket
privado. Backend revisa `_prisma_migrations` y ejecuta `npm exec -- prisma migrate
status` en cada imagen apuntada a la copia. Para simular un release nuevo, ejecutar
`npm run prisma:deploy` allí y comprobar estado posterior. QA compara conteos y
registros representativos, relaciones y checksums de archivos referidos por
`material_versions`, y prueba login, catálogo, descarga y favoritos/moderación.
No reactivar outbox ni enviar notificaciones reales desde la copia.

Registrar resultado, duración, hashes y evidencia sin datos personales. Ante un
incidente real, cambiar las conexiones hacia la copia recuperada solo después de
validación y coordinación del responsable del incidente; conservar los volúmenes
originales para diagnóstico. Toda escritura posterior al respaldo requiere
reconciliación: no sobrescribir silenciosamente una base más reciente.

En Kubero/Kubernetes aplicar el mismo orden mediante jobs con clientes PostgreSQL
17 y un pod de copia con el PVC MinIO montado: escalar escritores y MinIO a cero,
montar el PVC origen en solo lectura y restaurar en PVC nuevos. No reutilizar a
ciegas los comandos Compose ni borrar PVC. Confirmar persistencia y permisos de
los addons con infraestructura.

## Migraciones y respuesta ante fallos

Producción usa exclusivamente `prisma migrate deploy`; están prohibidos
`prisma migrate dev`, `prisma db push`, reset y borrado de volúmenes para corregir
un despliegue. El entrypoint usa `set -eu`: una migración fallida impide iniciar
la aplicación. Para un job de release separado, usar `MIGRATE_ON_START=false`
solo después de que el job termine correctamente. Serializar releases y revisar
compatibilidad del esquema con las réplicas que siguen vivas.

| Riesgo observado | Precondición / acción |
| --- | --- |
| Auth convierte IDs TEXT a UUID | Verificar que IDs y referencias sean UUID válidos en la copia. El cast inválido aborta la transacción. |
| Auth normaliza correos y transforma roles | Revisar colisiones de `lower(btrim(email))` antes del deploy; la migración transforma PROFESSOR a STUDENT. Backend debe validar ese resultado. |
| Catalog agrega `subjects.career_id NOT NULL` sin valor por defecto | Si esa migración sigue pendiente y hay asignaturas, detener release: se necesita un backfill con correspondencias válidas, probado y revisado. |
| Catalog agrega índices únicos | Detectar duplicados de `(university_id, code)` y `(career_id, code)`; no eliminar registros automáticamente. |
| Cambios de enums/CHECK y restricciones de Material/Quality | Probar con una copia poblada y verificar valores existentes antes de desplegar; escrituras de versiones anteriores pueden quedar incompatibles. |
| DDL parcial, locks o falta de espacio | Conservar logs y revisar estado real; no asumir que toda migración está envuelta en transacción. Monitorizar espacio y locks antes de reintentar. |
| Imagen anterior con esquema nuevo | Revertir imagen no revierte SQL. Preferir corrección hacia adelante compatible; recuperar el conjunto completo si no es viable. |

Ante un fallo:

1. Despliegue detiene el rollout y mantiene mantenimiento; registra SHA, migración,
   error y hora. No reiniciar en bucle ni editar migraciones ya aplicadas.
2. Backend inspecciona `prisma migrate status`, `_prisma_migrations.logs` y el
   esquema real. Conserva evidencia y determina qué sentencias llegaron a aplicarse.
3. Backend ensaya reparación en una copia. `prisma migrate resolve --rolled-back
   NOMBRE` solo marca historial: requiere revertir primero los efectos parciales
   o diseñar un reintento seguro. `--applied NOMBRE` solo después de completar y
   verificar **todas** sus sentencias. Nunca marcar éxito para ocultar errores.
4. Infraestructura restaura el conjunto coherente DB+MinIO en destinos nuevos si
   la reparación no es segura. El responsable del incidente decide corte y
   reconciliación de escrituras posteriores con Backend.
5. QA valida datos y funciones; despliegue reabre tráfico y registra el resultado.

Referencias: [pg_dump PostgreSQL 17](https://www.postgresql.org/docs/17/app-pgdump.html),
[pg_restore PostgreSQL 17](https://www.postgresql.org/docs/17/app-pgrestore.html),
[recuperación de migraciones Prisma 6](https://www.prisma.io/docs/orm/v6/prisma-migrate/workflows/patching-and-hotfixing).

## Evidencia local — 29 de noviembre de 2026

Ejecución de `node deploy/kubero/recovery/verify.mjs` en el proyecto desechable
`apuntes-recovery-be87d98d`: terminó con código 0 y las cuatro etapas PASS
(migración inicial, repetición sin cambios, recreación y restauración).
Se usaron las imágenes Kubero locales disponibles, PostgreSQL 17 y las migraciones
del checkout montadas en solo lectura. No se reconstruyeron las imágenes para esta
ejecución; CI las construye antes del ejercicio. No se accedió a producción.
La prueba de entrypoint comprueba por separado que cada servicio devuelve el error
del deploy y no inicia Node cuando la migración falla.
