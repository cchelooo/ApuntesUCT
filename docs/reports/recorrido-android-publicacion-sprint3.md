# Recorrido Android de sesión, subida y versiones

Issue #427. Prueba del 4 de diciembre de 2026 en el emulador Android `Medium_Phone` (Android 17, API 37,
arm64), con Flutter 3.47.2 y Dart 3.13.2 sobre el commit base `6615aff`.

El emulador se conectó por HTTP al Gateway de un stack QA desechable del
repositorio. Auth, Catálogo y Material ejecutaron sus implementaciones
reales con PostgreSQL y MinIO. Se usaron una cuenta y PDF sintéticos. El
test proporciona los bytes del PDF a través del punto de selección de las
pantallas para probar los formularios, el envío multipart y su respuesta.
La apertura del selector de archivos del sistema queda fuera de esta prueba.

## Resultados

| Paso | Resultado |
| --- | --- |
| Acceso con sesión real | `POST /api/v1/auth/login` responde `200` y Mobile reconoce el rol estudiante. |
| Subir un PDF con la clasificación de Catálogo | `POST /api/v1/materials` responde `201`. Mobile recibe un ID nuevo y el estado `PENDING_REVIEW`. |
| Agregar una versión a un PDF publicado del mismo estudiante | `POST /api/v1/materials/:id/versions` responde `201` con el ID del material seleccionado, el número 2 y el nombre del archivo. |
| Consultar el detalle público tras la nueva versión | `GET /api/v1/materials/:id` responde `404` durante la nueva revisión. Las versiones 1 y 2 permanecen en el almacenamiento de QA. |
| Cerrar sesión | Desde Perfil se limpia la sesión y se vuelve a `/login`. |

La corrida de Android terminó correctamente. El PDF nuevo `qa427.pdf`
quedó en `36199688-e9c9-405c-87d4-3be08ce3bfba`. El PDF publicado que
recibió `qa427-v2.pdf` fue `d47adc86-f458-4905-91cd-369f636f7126`. Antes
de retirar el stack, PostgreSQL confirmó que el primero tenía historial
`[1]` y el segundo conservaba `[1, 2]`, ambos pendientes de revisión.

El material de la subida nueva queda pendiente. Para probar la hoja de
versiones se usa un segundo material publicado al preparar el stack
desechable. La comprobación de las dos versiones se hizo antes de eliminar
el stack QA.

La confirmación de Mobile dice que la versión ya está disponible en el
historial. En la prueba, Material puso el documento nuevamente en
`PENDING_REVIEW` y el detalle público dejó de mostrarlo. El servicio de
recuperación necesita un canal de entrega que el stack QA no configura.
Quedan pendientes la entrega por correo, la reaprobación del material y la
ejecución de este recorrido contra Kubero.

## Reproducir

Con Docker y Node 22, preparar y arrancar el stack en una terminal desde
la raíz del repositorio. El script necesita la imagen local de MinIO
descrita en el README de Mobile.

```sh
cd backend
npm ci
npm run build
cd ..

QA_OUTPUT_DIR=/tmp/apuntesuct-427-stack node mobile/tool/start_gateway_smoke.cjs
```

Con un emulador Android abierto, en otra terminal ejecutar desde `mobile/`.
El stack debe haberse iniciado recién, con el PDF publicado en su versión
inicial.

```sh
fixture_dir=/tmp/apuntesuct-427-stack
gateway=$(jq -er '.urls.androidGateway' "$fixture_dir/fixture.json")
material_id=$(jq -er '.fixture.materialId' "$fixture_dir/fixture.json")
pdf_base64=$(base64 < "$fixture_dir/fixture.pdf" | tr -d '\n')

flutter pub get
MOBILE_EVIDENCE_DIR="$fixture_dir/android" flutter drive \
  --driver=test_driver/gateway_smoke.dart \
  --target=integration_test/android_publication_test.dart \
  -d emulator-5554 \
  --dart-define=RUN_ANDROID_PUBLICATION_QA=true \
  --dart-define=AUTH_DEMO_MODE=false \
  --dart-define="API_GATEWAY_URL=$gateway" \
  --dart-define="EXPECTED_MATERIAL_ID=$material_id" \
  --dart-define="QA_PDF_BASE64=$pdf_base64"
```

La corrida guarda los estados HTTP observados y los IDs de los dos
materiales sintéticos en `android/report.json`. Detener el stack con
`Ctrl+C` al terminar para eliminar sus contenedores y volúmenes.
