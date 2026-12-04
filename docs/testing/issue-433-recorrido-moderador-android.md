# Recorrido del moderador en Android (#433)

## Resultado del 4 de diciembre de 2026

La prueba pasó en `emulator-5554` (`sdk_gphone16k_arm64`, Android 17 / API 37) con Flutter 3.47.2 y Node.js 22.21.1. Se usó el código de `0722ae1f6f386e6a03954570929ca78650b7ee56` con un Gateway local y contenedores desechables de PostgreSQL y MinIO.

| Escenario | Resultado observado |
| --- | --- |
| Inicio de sesión | El formulario inició sesión con el rol `MODERATOR` y la pantalla de inicio mostró el acceso a moderación. |
| Cola y archivo pendiente | La cola devolvió ambos materiales de prueba y el repositorio de Mobile descargó el PDF privado por su versión. |
| Aprobar y rechazar | El Gateway aceptó ambas decisiones con HTTP `202`. Quality confirmó los estados `PUBLISHED` y `REJECTED`. El diálogo de rechazo exigió un motivo. |
| Verificar y retirar | El Gateway aceptó ambas decisiones con HTTP `202`. Quality confirmó la marca de verificación y el estado `RETIRED`. El diálogo de retiro exigió un motivo. |
| Resolver un reporte | La app mostró el reporte abierto y lo resolvió con HTTP `200`. La consulta posterior confirmó el estado y la nota. |
| Contraste con estudiante | La app mostró «Acceso restringido» y el Gateway devolvió HTTP `403` tanto para consultar la cola como para enviar una decisión. |

## Reproducir la prueba

Desde la raíz del repositorio, con Docker iniciado, Node.js 22, Flutter, `jq` y un emulador Android disponible, prepara el entorno en la primera terminal.

```bash
(cd backend && npm ci && npm run build)
(cd mobile && flutter pub get)
docker build -t apuntesuct/kubero-minio:local -f deploy/kubero/minio.Dockerfile .
qa_output="$(mktemp -d /tmp/apuntesuct-433.XXXXXX)"
QA_OUTPUT_DIR="$qa_output" node mobile/tool/start_moderation_qa.cjs
```

Tras el mensaje «Datos de prueba en fixture.json», copia el directorio de evidencia a una segunda terminal. Verifica el identificador del emulador con `flutter devices` y sustituye `emulator-5554` si corresponde. Ejecuta este bloque con Bash desde la raíz del repositorio.

```bash
qa_output=/tmp/apuntesuct-433.REEMPLAZAR
fixture="$qa_output/fixture.json"
android_defines=(
  --dart-define=RUN_ANDROID_MODERATION_E2E=true
  --dart-define=AUTH_DEMO_MODE=false
  "--dart-define=API_GATEWAY_URL=$(jq -er '.summary.androidGateway' "$fixture")"
)
while read -r variable field; do
  value="$(jq -er ".summary.$field" "$fixture")" || exit 1
  android_defines+=("--dart-define=$variable=$value")
done <<'FIELDS'
QA_MOD_USERNAME modUsername
QA_MOD_PASSWORD modPassword
QA_STUDENT_USERNAME studentUsername
QA_STUDENT_PASSWORD studentPassword
QA_APPROVE_MAT_ID approveMatId
QA_REJECT_MAT_ID rejectMatId
QA_VERIFY_MAT_ID verifyMatId
QA_RETIRE_MAT_ID retireMatId
QA_REPORT_ID reportId
FIELDS
cd mobile || exit 1
MOBILE_EVIDENCE_DIR="$qa_output/android" flutter drive --no-pub -d emulator-5554 \
  --driver=test_driver/gateway_smoke.dart \
  --target=integration_test/moderator_android_e2e_test.dart \
  "${android_defines[@]}"
```

El driver escribe los resultados y códigos HTTP en `android/report.json`. Detén el proceso en la primera terminal con **Ctrl+C** para eliminar los contenedores y `fixture.json`. El archivo `report.json` de la raíz del directorio de evidencia registra la limpieza. Inicia un entorno nuevo para repetir la prueba, porque cada ejecución modifica los materiales y el reporte que utiliza.
