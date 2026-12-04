# ApuntesUCT Mobile

Aplicación móvil de ApuntesUCT desarrollada con Flutter y Dart.

## Requisitos

- [Flutter SDK](https://docs.flutter.dev/install) en el canal `stable` y disponible en el `PATH`.
- Flutter 3.47.2 con Dart 3.13.2, versiones con las que se creó y verificó el proyecto.
- Un dispositivo físico conectado o un emulador configurado.
- Para Android: Android Studio, Android SDK y `adb` de Android SDK Platform-Tools en el `PATH` para instalar el APK desde terminal.
- Para iOS: macOS con Xcode y CocoaPods.

Comprueba el entorno antes de ejecutar la aplicación:

```bash
flutter --version
flutter doctor
```

Resuelve los errores que `flutter doctor` indique para la plataforma que utilizarás.

## Instalar dependencias

Desde la raíz del repositorio:

```bash
cd mobile
flutter pub get
```

`flutter pub get` instala las versiones compatibles registradas en `pubspec.yaml` y `pubspec.lock`. No es necesario ejecutar `flutter pub upgrade` para iniciar el proyecto.

## Ejecutar la aplicación

Lista los dispositivos disponibles:

```bash
flutter devices
```

Si solo hay uno disponible, ejecuta:

```bash
flutter run
```

Si hay varios, usa el identificador que mostró `flutter devices`. Por ejemplo:

```bash
flutter run -d emulator-5554
```

Para iniciar un emulador, consulta su identificador con `flutter emulators`.
El ejemplo usa un emulador configurado con el nombre `Medium_Phone`.

```bash
flutter emulators
flutter emulators --launch Medium_Phone
```

## Configuración de red y conexión con API Gateway

La aplicación móvil usa el **API Gateway** como única entrada HTTP. Auth,
Catalog, Material, Search y Quality comparten `apiclientProvider` y sus
interceptores. El Gateway local escucha en el puerto `3000`. El entorno
integrado usa HTTPS. Configura la URL base con el sufijo `/api/v1`.

`materialListingRepositoryProvider` consume `GET /materials?page=...&pageSize=...` y `materialListProvider(page)` expone carga, datos y error. El listado interpreta el estado `PUBLISHED` del Backend. Tanto este repositorio como el de Catalog se pueden reemplazar por un fake mediante overrides de Riverpod.

`materialRepositoryProvider` utiliza `DioMaterialRepository` y el mismo cliente
central para listado y subida. La subida envía `multipart/form-data` a
`/materials` con los campos publicados en OpenAPI: `title`, `description`,
`year`, `type`, `subjectId`, `careerId`, `professorId`, `externalLink` y `file`,
según archivo o enlace. `universityId` lo deriva Backend y no se envía.

El POST publicado persiste el material en `PENDING_REVIEW` y devuelve
`isSimulatedResponse: false`. Mobile conserva ese indicador para distinguir una
respuesta simulada en entornos antiguos. No utiliza `fileUrl` para descargar.
Los errores conservan códigos y mensajes, incluidas listas de validación NestJS.
Cada intento reconstruye el multipart; no se reintenta un POST automáticamente.

Detalle y descarga usan `GET /materials/:id` y `GET /materials/:id/download`
(con `versionId` opcional). El detalle adapta `currentVersion`, cuyo tamaño es
una cadena decimal; la descarga conserva bytes, MIME y nombre UTF-8.
`POST /materials/:id/versions` envía solo `file` y conserva la numeración recibida.
Las operaciones concretas admiten cancelación y las transferencias, progreso.
Todo pasa por el cliente central y Gateway, sin recurrir a puertos de servicios.
Las pruebas de contrato no necesitan Docker ni crean datos reales.

La pantalla `/materials` usa `DioMaterialsDiscoveryRepository`. El listado
general consulta Material. Con texto, filtros o un orden elegido se consulta
Search mediante Gateway. Las tarjetas abren `/materials/:id` y obtienen el
detalle por HTTP. Los mocks requieren un override explícito de pruebas. Un
fallo HTTP se muestra como error.
La subida permanece pendiente de revisión: no es descargable mediante el
endpoint público hasta que el material esté publicado.

### Contrato de Search

`searchRepositoryProvider` comparte `apiclientProvider` con Catalog y Material.
`DioSearchRepository` consume `GET /search` con `q` si hay texto activo,
recortando espacios exteriores. Acepta los filtros `universityId`, `careerId`,
`subjectId`, `professorId`, `year` y `type`, además de `sortBy` y `order`.
No usa el puerto de Search ni consulta Material como sustituto.

El contrato público devuelve `query`, `page`, `pageSize`, `total`, `results` y
`context`. Los parámetros y DTO están definidos en
`backend/search-service/src/application/dtos/search-query.dto.ts` y
`search-response.dto.ts`. Carrera requiere Universidad, Asignatura requiere
ambos padres y Profesor requiere la jerarquía completa. Año (1900–2099) y Tipo
(`DOCUMENT`, `PRESENTATION`, `EXAM`, `SUMMARY`, `LINK`) son independientes.
Los valores de orden son `createdAt`, `title` o `year`, con `asc` o `desc`.

Mobile envía `page` y `pageSize` explícitos y comprueba que la respuesta
corresponda a esa página. Una respuesta válida con cero resultados es una
búsqueda vacía. Un DTO inválido produce un error y los fallos HTTP conservan
código, cuerpo y mensaje. El reconocimiento de `SearchContractPendingException`
solo protege frente al stub histórico, no describe el servicio actual.

`materialSearchControllerProvider` ofrece carga, datos/error y control de
respuestas obsoletas. Una consulta nueva limpia resultados y paginación;
las respuestas antiguas no alteran el estado actual. El controlador está
preparado para descartar respuestas atrasadas y conservar la página anterior
cuando falla la carga de la siguiente.

Las URLs base se resuelven mediante la clase `ApiConfig` (`lib/core/config/api_config.dart`) y pueden ser parametrizadas en tiempo de compilación con `--dart-define`.

### Variables de configuración disponibles

| Variable | Valor por defecto | Descripción |
|---|---|---|
| `API_GATEWAY_URL` | Android: `http://10.0.2.2:3000/api/v1`<br>iOS Simulator/Desktop/Web: `http://localhost:3000/api/v1` | Única URL base HTTP de Mobile. |
| `AUTH_DEMO_MODE` | `false` | Con `true`, activa la autenticación simulada para demostraciones. Para probar el inicio de sesión de Auth, usa `false`. |

### Ejemplos de ejecución según entorno

> **Nota sobre emuladores Android:** La dirección `127.0.0.1` o `localhost` dentro de un emulador apunta al propio emulador. Para acceder al localhost de tu máquina host se utiliza el alias especial `10.0.2.2`.

#### 1. Gateway HTTPS integrado

Desde `mobile/`, selecciona el dispositivo con `flutter devices`. En el
ejemplo, cambia `emulator-5554` por el identificador de tu dispositivo.

```bash
device_id=emulator-5554
flutter run -d "$device_id" \
  --dart-define=API_GATEWAY_URL=https://apuntesuct-api.inf.uct.cl/api/v1 \
  --dart-define=AUTH_DEMO_MODE=false
```

Puedes comprobar el acceso al Gateway y a Auth desde una terminal antes de
ejecutar la app. Ambos endpoints de salud deben responder HTTP `200`.

```bash
curl --fail --show-error https://apuntesuct-api.inf.uct.cl/health
curl --fail --show-error https://apuntesuct-api.inf.uct.cl/api/v1/auth/health
```

#### 2. Emulador Android con Gateway local

```bash
flutter run \
  --dart-define=API_GATEWAY_URL=http://10.0.2.2:3000/api/v1
```

#### 3. Simulador iOS / Escritorio / Web con Gateway local

```bash
flutter run \
  --dart-define=API_GATEWAY_URL=http://localhost:3000/api/v1
```

#### 4. Dispositivo físico con Gateway local en la misma red

Usa la dirección IP local de tu computador y el identificador del teléfono.
El dispositivo debe poder acceder al puerto `3000` del host.

```bash
device_id='identificador-de-flutter-devices'
flutter run -d "$device_id" \
  --dart-define=API_GATEWAY_URL=http://192.168.1.50:3000/api/v1
```

#### 5. Autenticación de demostración

Para simular únicamente la autenticación de Mobile:

```bash
flutter run --dart-define=AUTH_DEMO_MODE=true
```

El modo de demostración solo sustituye Auth. Catalog, Material, Search y
Quality siguen consultando el Gateway configurado. Con el flag desactivado,
Mobile inicia sesión mediante `POST /api/v1/auth/login` y usa el token de esa
respuesta para las solicitudes autenticadas. Consulta la
[guía de sesión Mobile](docs/auth-session.md) para ver el alcance de las pruebas.

## APK Android de pruebas con Gateway HTTPS

Desde `mobile/`, registra el commit exacto de la compilación y genera el APK
con la URL pública y autenticación HTTP:

```bash
git rev-parse HEAD
flutter build apk --debug \
  --dart-define=API_GATEWAY_URL=https://apuntesuct-api.inf.uct.cl/api/v1 \
  --dart-define=AUTH_DEMO_MODE=false

adb devices
device_id=emulator-5554  # Cambiar por el identificador de adb devices
adb -s "$device_id" install -r build/app/outputs/flutter-apk/app-debug.apk
adb -s "$device_id" shell am start -W -n cl.uct.apuntesuct_mobile/.MainActivity
shasum -a 256 build/app/outputs/flutter-apk/app-debug.apk
```

El APK del 28-11-2026 es `1.0.0+1` (Android `versionCode=1`), generado
desde `2855439e35c786cb63d4744b5dc9c90683cf0df2`. Su SHA-256 es
`57f54b39a856d7cbbf6060e507039954c6a87ea6f35da957e9453ec75e0d4d80`.
La firma debug, la URL incorporada y el arranque en el emulador Android
`Medium_Phone` se verificaron.

### Cuentas de prueba por rol

Solicita a INT2 las cuentas del entorno integrado y los IDs de materiales de
prueba antes de la sesión. Usa el canal privado acordado con el equipo para
recibir las credenciales. El registro institucional sirve para probar el flujo
de estudiante. La cuenta moderadora debe estar provisionada con el rol
`MODERATOR` en ese entorno.

| Rol | Recorrido Android | Datos de prueba |
|---|---|---|
| `STUDENT` | Inicia sesión, busca, abre el detalle, previsualiza y descarga un PDF publicado. Cuando Quality esté disponible, agrega y quita un favorito y verifica el resultado al recargar. | Material publicado de otra cuenta. |
| `MODERATOR` | Abre la cola privada y el detalle del material pendiente. Comprueba la descarga autorizada y el rechazo del acceso a esa ruta con la cuenta estudiante. | Material en `PENDING_REVIEW` y una versión con archivo. |

Registra fecha, versión, commit, dispositivo, rol, ID del material y resultado.
Si falla una solicitud, registra método, ruta, código HTTP y `requestId` cuando
esté disponible. Omite credenciales y tokens de los registros y capturas.
La coordinación de cuentas y recorridos se sigue en
[#480](https://github.com/cchelooo/ApuntesUCT/issues/480).

### Limitaciones verificadas

- **Gateway integrado.** El 29-11-2026, `GET /health` y
  `GET /api/v1/auth/health` respondieron `200`. El listado de favoritos y
  el resumen público de calificaciones devolvieron `404 Cannot GET`.
  Las pruebas automatizadas de Quality se ejecutan con transporte HTTP
  controlado. El recorrido Android contra el Gateway compartido queda
  pendiente de la actualización del despliegue
  ([#473](https://github.com/cchelooo/ApuntesUCT/issues/473)).
- **Moderación.** La aplicación incorpora la cola y el detalle privado.
  La aplicación de decisiones desde la interfaz está en
  [#411](https://github.com/cchelooo/ApuntesUCT/issues/411).
- **Visor PDF.** Al probar dos PDFs con figuras vectoriales, el visor cambió
  sus colores, tamaños y posiciones. Un cuadrado rojo y una línea azul se
  dibujaron junto al borde superior izquierdo en tonos oscuros. El segundo
  archivo tenía el cuadrado desplazado, pero la vista mantuvo la misma
  posición. Si el material ofrece descarga, usa **Descargar Material** y
  **Abrir archivo** para consultarlo en un visor del dispositivo.
  El seguimiento de previsualización está en
  [#429](https://github.com/cchelooo/ApuntesUCT/issues/429).

## Validación integrada en Android e iOS

La ejecución y las capturas verificadas están en el
[informe de Mobile del 04-11-2026](../docs/reports/validacion-mobile-2026-11-04.md).
Las comprobaciones siguientes usan servicios locales reales, PostgreSQL y MinIO;
no dependen del despliegue Kubero. Los ejemplos de terminal son para macOS/Linux.

### Preparar un entorno desechable

Con Docker activo, desde la raíz del repositorio:

```bash
cd backend
npm ci
npm run build
cd ..

# Solo si esta imagen todavía no existe localmente:
docker build -f deploy/kubero/minio.Dockerfile -t apuntesuct/kubero-minio:local .

QA_OUTPUT_DIR=/tmp/apuntesuct-mobile-stack node mobile/tool/start_gateway_smoke.cjs
```

El script inicia Gateway, Auth, Catalog, Material y Search con puertos libres,
y crea dos contenedores propios `qa278-*`: PostgreSQL y MinIO. No usa los
contenedores ni `.env` de desarrollo. Mantener esta terminal abierta hasta
terminar; **Ctrl+C** detiene los procesos y elimina solo esos contenedores y
sus volúmenes. Los logs, `fixture.json` y `report.json` quedan en la carpeta
indicada. `QA_MINIO_IMAGE` permite seleccionar otra imagen MinIO compatible.

Crea referencias académicas sintéticas, sube un PDF mediante Gateway (`201`,
`PENDING_REVIEW`), comprueba sus bytes y lo publica directamente en esa base
**desechable**. Esta preparación no valida moderación. Las credenciales fijas
`qa-*` del script son exclusivas de estos recursos temporales.

La salida incluye `gateway`, `androidGateway`, `materialId`, `title` y
`subjectName`. Los healthchecks deben responder `200`; el script falla antes
de imprimir el fixture si no puede preparar el entorno. El puerto del Gateway
se asigna dinámicamente: usar la URL impresa, no asumir `3000` en esta variante.
Para usar el entorno habitual en `3000`, seguir los README de
[Backend](../backend/README.md) y [Material](../backend/material-service/README.md),
con los datos publicados descritos en la [guía del stack real](../docs/testing/regresion-stack-real.md).

### Comprobar y generar los builds

En una segunda terminal, desde `mobile/`:

```bash
flutter pub get
dart format --output=none --set-exit-if-changed lib test integration_test test_driver
flutter analyze
flutter test
flutter build apk --debug
flutter build ios --simulator --debug
```

El APK queda en `build/app/outputs/flutter-apk/app-debug.apk`; la aplicación iOS,
en `build/ios/iphonesimulator/Runner.app`. El build de simulador requiere macOS,
Xcode y un runtime instalado; no requiere firma de distribución. No equivale a
una compilación de App Store ni a una prueba en iPhone físico.

### Ejecutar y capturar el recorrido real

Iniciar los dispositivos y consultar sus identificadores:

```bash
flutter emulators --launch Medium_Phone
open -a Simulator  # macOS; elegir un simulador con runtime instalado
flutter devices
```

Desde `mobile/`, leer los datos creados por el script:

```bash
export STACK_FIXTURE=/tmp/apuntesuct-mobile-stack/fixture.json
MATERIAL_ID=$(node -p 'require(process.env.STACK_FIXTURE).fixture.materialId')
MATERIAL_TITLE=$(node -p 'require(process.env.STACK_FIXTURE).fixture.title')
SUBJECT_NAME=$(node -p 'require(process.env.STACK_FIXTURE).fixture.subjectName')
GATEWAY_URL=$(node -p 'require(process.env.STACK_FIXTURE).urls.androidGateway')

MOBILE_EVIDENCE_DIR=build/evidence-android flutter drive \
  --driver=test_driver/gateway_smoke.dart \
  --target=integration_test/gateway_native_smoke_test.dart \
  -d emulator-5554 \
  --dart-define=RUN_NATIVE_GATEWAY_SMOKE=true \
  --dart-define=API_GATEWAY_URL="$GATEWAY_URL" \
  --dart-define=EXPECTED_MATERIAL_ID="$MATERIAL_ID" \
  --dart-define=EXPECTED_MATERIAL_TITLE="$MATERIAL_TITLE" \
  --dart-define=EXPECTED_SUBJECT_NAME="$SUBJECT_NAME"
```

Para iOS Simulator, repetir el mismo `flutter drive` cambiando `-d` por su UUID,
`MOBILE_EVIDENCE_DIR=build/evidence-ios` y la URL obtenida con:

```bash
GATEWAY_URL=$(node -p 'require(process.env.STACK_FIXTURE).urls.gateway')
```

La prueba arranca la aplicación, envía el login HTTP, abre el catálogo, entra
al listado desde Inicio, busca por título, pulsa la tarjeta y descarga el PDF.
Comprueba los códigos `200`, el ID del material y los bytes guardados por el
plugin nativo. Produce seis PNG y `report.json` sin tokens ni contraseñas.
No crea publicaciones ni sustituye repositorios, transporte HTTP o plugins.
El flag `RUN_NATIVE_GATEWAY_SMOKE` evita contactar servidores por accidente;
las pruebas normales `flutter test` no ejecutan esta suite nativa.

Para ejecutar la aplicación normalmente contra el mismo entorno:

```bash
device_id=emulator-5554
flutter run -d "$device_id" --dart-define=API_GATEWAY_URL="$GATEWAY_URL"
```

Usar `androidGateway` en Android Emulator y `gateway` en iOS Simulator. En un
dispositivo físico se necesita la IP LAN del host o una URL HTTPS accesible;
`localhost` apunta al propio teléfono. No se verificó un dispositivo físico en
esta corrida.

Las rutas `/search` y `/library` son pantallas pendientes. La búsqueda
integrada está en `/materials`. Inicio y Perfil conservan datos de ejemplo.
Registro y recuperación llaman a Auth por el Gateway. Cerrar sesión elimina
la sesión local.
La prueba nativa descrita arriba verifica descarga y guardado. La comprobación
separada `material_download_native_test.dart` usa transporte controlado y
verifica los plugins de guardado y apertura.

## Comandos básicos de desarrollo

### Análisis estático y formato

Antes de enviar cambios o abrir un Pull Request, comprueba el formato y el linter:

```bash
# Aplicar formato automático a código y pruebas
dart format lib test integration_test test_driver

# Validar formato sin modificar archivos (falla si hay desalineación)
dart format --output=none --set-exit-if-changed lib test integration_test test_driver

# Ejecutar el analizador estático oficial
flutter analyze
```

La línea base inicial del análisis estático y su entorno reproducible están registrados en
[`docs/mobile/validacion-flutter-analyze.md`](../docs/mobile/validacion-flutter-analyze.md).

### Pruebas automatizadas

Las pruebas están organizadas en `test/` siguiendo la estructura de `lib/`.
Los recorridos que abarcan varias pantallas se ubican en `test/navigation/` y
los recursos compartidos para pruebas en `test/helpers/`.

`test/helpers/test_harness.dart` ofrece tres formas de montar escenarios con un
tamaño móvil reproducible de 390 × 844:

- `pumpAppUnderTest` para probar la aplicación completa con su configuración.
- `pumpWidgetUnderTest` para un widget dentro de Material y Riverpod.
- `pumpRouterUnderTest` para rutas aisladas con `GoRouter`.

Las pruebas de interfaz pueden reemplazar repositorios o providers mediante
`ProviderScope.overrides`. Las pruebas de integración HTTP conservan los
repositorios y providers reales y sustituyen únicamente el transporte del
`ApiClient` central. Ambos tipos se ejecutan sin Backend ni Internet.

Desde `mobile/` se puede ejecutar toda la batería o archivos específicos:

```bash
# Ejecutar todas las pruebas unitarias y de widgets
flutter test

# Ejecutar pruebas individuales
flutter test test/widget_test.dart
flutter test test/navigation/app_navigation_test.dart
flutter test test/features/auth/presentation/login_dio_test.dart

# Generar reporte de cobertura
flutter test --coverage
```

### Pruebas del contrato público de Search

Desde `mobile/`:

```bash
flutter test \
  test/features/materials/data/search_request_contract_test.dart \
  test/features/materials/data/search_response_contract_test.dart
```

La primera suite comprueba método, URI completa, parámetros exactos, texto
Unicode, jerarquías válidas, enums, orden, paginación y cancelación previa.
La segunda verifica el mapeo de resultados, campos anulables, cero resultados,
errores visibles en el provider y recuperación tras un `502`. También altera
campos del DTO para detectar cambios incompatibles sin convertirlos en listas
vacías.

El fixture `test/fixtures/materials/gateway_search_page.json` es una muestra
independiente de los DTO públicos de Search, no una salida generada por el
parser de Mobile. Se sustituye únicamente el transporte HTTP y se conservan
Dio, los interceptores y los providers reales. Estas pruebas no requieren red
ni demuestran una ejecución contra un backend desplegado o un dispositivo.

### Integración HTTP de repositorios, providers e interfaz

Desde `mobile/`:

```bash
flutter test \
  test/integration/gateway_read_providers_test.dart \
  test/integration/gateway_search_providers_test.dart \
  test/integration/gateway_material_operations_test.dart \
  test/integration/gateway_discovery_ui_test.dart
```

Las suites usan Dio, sus interceptores y los repositorios/providers de producción:

| Suite | Recorrido |
| --- | --- |
| `gateway_read_providers_test.dart` | Selectores reales de Catalog, listado paginado, vacíos, detalle, estados de Riverpod y reintentos |
| `gateway_search_providers_test.dart` | Texto, filtros individuales y jerárquicos combinados, orden, paginación, DTO inválidos, errores y respuestas atrasadas |
| `gateway_material_operations_test.dart` | Multipart y bytes enviados, errores de subida, creación de versión, actualización del historial y descarga histórica |
| `gateway_discovery_ui_test.dart` | Discovery → tarjeta → ruta de detalle, mensajes de error, reintento y distinción entre 404, 502, timeout y cero resultados |

Se verifican las URI completas del Gateway y los errores `401`, `404`, `413`,
`415`, `500`, `502` y timeout. Los fallos del Gateway se propagan sin consultar
materiales de ejemplo. En pruebas de interfaz que sí necesitan fixtures, el
repositorio mock debe seleccionarse explícitamente mediante un override.

Search envía `page` y `pageSize` explícitos: Discovery solicita 5 resultados;
el repositorio usa 10 si no recibe ese argumento y el servidor, 20 por defecto.
Su respuesta debe incluir `query`, `page`, `pageSize`, `total`,
`results` y `context`, respetar sus tipos y corresponder a la página solicitada.
Los filtros y el orden se ejercitan a través de `MaterialSearchController`.

`test/helpers/gateway_test_transport.dart` entrega JSON controlado compatible con
los DTO públicos y registra solicitudes y cuerpos multipart. No se reemplazan
los repositorios por modelos ya construidos ni se contacta Kubero. Solo la
frontera de guardado/apertura de archivos se sustituye por memoria para evitar
plugins en la suite HTTP. Estas pruebas no validan un servidor desplegado ni
la ejecución nativa en Android/iOS.

### Previsualización, descarga y apertura de materiales

**Previsualizar PDF** consulta `GET /materials/:id/preview` a través del
Gateway. Cuando se abre una versión del historial, se envía su `versionId`.
El visor muestra errores de sesión, permisos y disponibilidad del archivo.
La descarga sigue disponible como acción independiente cuando el contrato
del material la permite.

El detalle HTTP adapta `currentVersion`, `originalFilename` y `fileSize`
(cadena decimal de bytes) del DTO de INT2. La descarga incluye `versionId`
cuando existe una versión actual y respeta el nombre UTF-8 de `Content-Disposition`.

En Android/iOS el archivo se guarda en un subdirectorio único de la caché privada
de la aplicación. Después aparece **Abrir archivo**, que solicita al sistema un
visor para el MIME recibido. Los fallos de guardado permiten reintentar la descarga;
los de apertura conservan el archivo y permiten volver a abrirlo. Si falta un visor,
se informa en pantalla. Los materiales `LINK` no muestran la acción de descarga.
La caché es temporal: el sistema puede eliminarla y requerir otra descarga.

Para comprobar los plugins reales en un emulador o simulador:

```bash
device_id=emulator-5554
flutter test integration_test/material_download_native_test.dart -d "$device_id"
```

Esta prueba usa transporte HTTP controlado con un PDF válido y un nombre con
acentos; el guardado y la apertura sí pasan por los plugins nativos. Acepta y
verifica el mensaje específico de ausencia de visor cuando corresponde.

### Comprobación HTTP con Backend real (opcional)

El archivo `test/integration/gateway_live_test.dart` se omite en la ejecución
normal. Para activarlo, levantar Gateway, Catalog y Material con sus bases
migradas siguiendo los README de [Backend](../backend/README.md) y
[Material Service](../backend/material-service/README.md). Desde `mobile/`:

```bash
flutter test --dart-define=RUN_GATEWAY_SMOKE=true \
  --dart-define=API_GATEWAY_URL=http://localhost:3000/api/v1 \
  test/integration/gateway_live_test.dart
```

Con datos de prueba existentes se pueden añadir
`--dart-define=EXPECTED_SUBJECT_ID=<id>` y
`--dart-define=EXPECTED_MATERIAL_ID=<id-publicado>` para comprobar registros
concretos. Sin esos valores también se admite una base vacía. La prueba solo lee
datos; no crea ni elimina registros.

Para comprobar los errores 502, detener **solo los procesos de Catalog y Material**,
mantener Gateway levantado y ejecutar:

```bash
flutter test --dart-define=RUN_GATEWAY_SMOKE=true \
  --dart-define=GATEWAY_SERVICES_UNAVAILABLE=true \
  --dart-define=API_GATEWAY_URL=http://localhost:3000/api/v1 \
  test/integration/gateway_live_test.dart
```

El contrato de subida tiene una comprobación HTTP optativa en
`test/integration/material_upload_live_test.dart`. **Crea registros reales**;
usarla solo con PostgreSQL/MinIO desechables, Catalog con referencias existentes
y contexto de autor configurado en Material. Los identificadores deben
corresponder a una carrera y asignatura relacionadas. Un PDF válido es necesario
para activar el caso de archivo. Sin estos parámetros las pruebas se omiten.

```bash
flutter test --dart-define=RUN_MATERIAL_UPLOAD_SMOKE=true \
  --dart-define=API_GATEWAY_URL=http://localhost:3000/api/v1 \
  --dart-define=MATERIAL_TEST_SUBJECT_ID='uuid-de-asignatura' \
  --dart-define=MATERIAL_TEST_CAREER_ID='uuid-de-carrera' \
  --dart-define=MATERIAL_TEST_PDF_PATH='/ruta/al/documento.pdf' \
  test/integration/material_upload_live_test.dart
```

Comprueba creación FILE/LINK con `isSimulatedResponse: false` y rechazo `415`.
No es una prueba de autenticación real ni sustituye la prueba del almacenamiento.

### Limpieza y mantenimiento del proyecto

Si experimentas problemas con paquetes o artefactos de compilación obsoletos:

```bash
flutter clean
flutter pub get
```

Si Android informa que faltan licencias del SDK:

```bash
flutter doctor --android-licenses
flutter doctor
```

## Documentación relacionada

- [Soporte de integración con Backend](../docs/mobile/integracion-api-mobile.md) — endpoints disponibles, modelos, contratos y notas técnicas.
- [Estructura del proyecto Mobile](../docs/mobile/estructura-proyecto-mobile.md) — convención de carpetas por capas y features.
- [Tema visual y diseño](../docs/mobile/tema-visual.md) — paleta de colores institucional, tipografía y componentes base.
- [Puertos y ejecución local del Backend](../backend/README.md) — instrucciones para levantar Gateway, Auth y Catalog.
