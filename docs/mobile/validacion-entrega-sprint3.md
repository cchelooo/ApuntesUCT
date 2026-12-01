# Validación de entrega Android del Sprint 3

El 30-11-2026 se validó el candidato `820cd3f20698449a849f159316a23a08d27b4b76`
con Flutter 3.47.2 y Dart 3.13.2. El candidato parte de `main` en `766ef77`
e incorpora las correcciones de Guardados y de las solicitudes sin cuerpo de
Mobile. Esta evidencia corresponde a las tareas #424 y #425.

## Análisis y pruebas (#424)

| Comprobación | Resultado |
| --- | --- |
| `flutter analyze --no-pub` | Sin diagnósticos |
| `flutter test --no-pub --coverage` | 725 aprobadas, 5 omitidas de forma predeterminada |
| Suite HTTP de solo lectura contra Kubero | 2 aprobadas con Catálogo y Material reales |
| Compilación Android con Gateway HTTPS y autenticación real | Correcta |

Las cinco omisiones corresponden a dos casos HTTP de Catálogo y Material que
requieren activar `RUN_GATEWAY_SMOKE` y a tres casos de subida que requieren
`RUN_MATERIAL_UPLOAD_SMOKE` y datos desechables. Los dos primeros se activaron
por separado en Kubero y validaron la asignatura QA y el PDF publicado. La
batería de subida quedó fuera de esta ejecución para evitar generar registros
desde el smoke automatizado en producción.

Estos comandos se ejecutan desde `mobile/`.

```bash
flutter pub get
flutter analyze --no-pub
flutter test --no-pub --coverage

flutter test --no-pub \
  --dart-define=RUN_GATEWAY_SMOKE=true \
  --dart-define=API_GATEWAY_URL=https://apuntesuct-api.inf.uct.cl/api/v1 \
  --dart-define=EXPECTED_SUBJECT_ID="$qa_subject_id" \
  --dart-define=EXPECTED_MATERIAL_ID="$qa_material_id" \
  test/integration/gateway_live_test.dart
```

Definir `qa_subject_id` y `qa_material_id` con los UUID de la asignatura y
el material sintéticos que se quieran verificar.

## APK Android (#425)

- Archivo `ApuntesUCT-1.0.0+2-820cd3f-qa-debug.apk`.
- Paquete `cl.uct.apuntesuct_mobile`, `versionName` `1.0.0`, `versionCode` `2`.
- SHA-256 `c85c8fe3a5d69e843608ab2eb3c2065a5b50ad69021d183af68e105c99d8ca1c`.
- Firma Android Debug v2 verificada con `apksigner`. Es un APK para la entrega
  académica y QA del equipo. La distribución en tienda requiere firma propia.
- Gateway configurado `https://apuntesuct-api.inf.uct.cl/api/v1` con
  `AUTH_DEMO_MODE=false`. Se verificó que el código Dart empaquetado contiene
  la URL pública y excluye las credenciales de las cuentas QA comprobadas y
  los nombres internos de los servicios Kubero.

El APK se genera desde `mobile/` sobre el commit indicado.

```bash
flutter build apk --debug --no-pub --build-name=1.0.0 --build-number=2 \
  --dart-define=API_GATEWAY_URL=https://apuntesuct-api.inf.uct.cl/api/v1 \
  --dart-define=AUTH_DEMO_MODE=false

adb devices
adb -s "$device_id" install -r build/app/outputs/flutter-apk/app-debug.apk
adb -s "$device_id" shell am start -W -n cl.uct.apuntesuct_mobile/.MainActivity
```

El APK ya compilado y su `.sha256` se entregan juntos. Los siguientes comandos
verifican e instalan el APK desde el directorio donde se recibieron.

```bash
shasum -a 256 -c ApuntesUCT-1.0.0+2-820cd3f-qa-debug.apk.sha256
adb -s "$device_id" install -r ApuntesUCT-1.0.0+2-820cd3f-qa-debug.apk
```

El archivo con ese SHA se instaló en el emulador `Medium_Phone` (API 37) y
arrancó en frío. Con una cuenta QA de rol `STUDENT` se comprobó inicio de
sesión, listado de materiales, apertura del PDF real, alta de un favorito,
aparición en **Inicio → Guardados** y eliminación. Se verificó el estado del
favorito en la API antes y después de cada cambio.

La prueba se limita a Android en emulador. La moderación desde Android queda
en el [PR #548](https://github.com/cchelooo/ApuntesUCT/pull/548). El envío
del correo de recuperación sigue pendiente de configuración en Auth.
