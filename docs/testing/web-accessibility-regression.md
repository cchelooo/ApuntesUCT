# Corrección de incidencias Web y accesibilidad

## Base y alcance

Se utiliza el ZIP ApuntesUCT(2).zip suministrado, SHA-256 e8dc687bbd6f84b750af6f832f7aac67ee088b4726373dce6cb97696cc6a8716. Su HEAD corresponde a 1bc4ebc84ff2c52f61104c8bb43e88185aa2a04d, rama feature/correccion_incidencias_web. No se verificó main remoto.

Se reutilizan búsqueda, detalle, reportes y moderación. No se añaden funcionalidades de negocio, endpoints, permisos ni dependencias npm. S3-22 y S3-33 no se pudieron identificar por esos códigos en la documentación del ZIP: confirmar su estado con el equipo y repetir las pruebas tras integrarlos.

## Flujo de trabajo

1. Reproducir los defectos sobre los componentes originales.
2. Corregir foco, formularios, diálogo y contenedores adaptables.
3. Añadir regresiones de teclado y cálculo de contraste.
4. Ejecutar tests, compilación, lint y formato.
5. Revisar navegador móvil/escritorio, teclado, zoom y lector de pantalla.
6. Validar con backend real y roles antes de cerrar el PR.

## Defectos y reproducción

| ID      | Reproducción anterior                                                  | Corrección                                                                         | Evidencia                                                         |
| ------- | ---------------------------------------------------------------------- | ---------------------------------------------------------------------------------- | ----------------------------------------------------------------- |
| A11Y-01 | Primer Tab obliga a recorrer cabecera completa                         | Enlace Saltar al contenido, main enfocable y navegación con nombre                 | AccessibilityRegression: Tab y Enter                              |
| A11Y-02 | Durante reporte lento el foco queda en botón deshabilitado             | Foco al diálogo y contención de Tab/Shift+Tab, campos deshabilitados durante envío | AccessibilityRegression: envío pendiente, error, Escape y retorno |
| A11Y-03 | Rechazar sin motivo deja foco en botón                                 | Foco al motivo, aria-invalid y ayuda asociada                                      | AccessibilityRegression: Enter, foco, descripción y cero envíos   |
| A11Y-04 | Buscar con año 1800 muestra error lejos del foco                       | Foco al año inválido                                                               | SearchPage.filters.test: foco y ausencia de consulta              |
| RESP-01 | Títulos y archivos largos pueden exceder la columna administrativa     | min-width:0, corte de palabras y botones/paginación flexibles                      | Matriz visual y script de navegador pendientes                    |
| RESP-02 | Cabecera móvil recorta etiquetas; diálogo alto puede salir de pantalla | Dos columnas sin truncado; altura máxima dinámica y scroll propio                  | Matriz visual pendiente                                           |
| A11Y-05 | Foco inconsistente y contraste débil de textos/enlaces revisados       | Outline común de 3px, primario textual oscuro y secundarios al 70%                 | Seis pares de contraste calculados; comprobación visual pendiente |

## Resultados automatizados

- Suite Web: 46 archivos, 445 pruebas aprobadas.
- Tres pruebas nuevas de accesibilidad y una existente reforzada. Contra componentes originales: 4 fallos, 5 pruebas existentes aprobadas en los dos archivos seleccionados; corregido: pasan.
- Build y lint aprobados.
- Formato global: pendiente preexistente. ZIP original: 165 archivos señalados; entrega: 155. No se reformatearon archivos ajenos al cambio.
- Contraste: primario/paperMuted 6.69:1; secundario/bg 6.06:1; secundario/blanco 6.28:1; blanco/botón azul 4.76:1; foco/blanco 7.71:1; foco/bg 7.16:1. El script lee la paleta actual, compone alfa y calcula luminancia sRGB. No certifica toda la aplicación.
- Chromium no pudo iniciar en este entorno; no se generaron capturas válidas. El script queda disponible para ejecutar localmente. No se ejecutó backend integrado ni lector de pantalla.

Desde web:

```powershell
npm ci
npm run test:run
npm run build
npm run lint
npm run format:check
node scripts/check-accessibility-contrast.cjs
```

No interpretar el fallo global de formato como resuelto. Si el PR exige formato de todo web, acordar con el equipo una corrección separada para no mezclar 155 archivos ajenos.

## Navegador con HTTP controlado

En una terminal desde web:

```powershell
npm run dev -- --host 127.0.0.1 --port 5178
```

En otra terminal desde web:

```powershell
$qaTools = Join-Path $env:TEMP 'apuntes-web-accessibility-tools'
npm install --prefix "$qaTools" --no-audit --no-fund playwright@1.56.1
node "$qaTools/node_modules/playwright/cli.js" install chromium
$env:QA_PLAYWRIGHT_MODULE = Join-Path $qaTools 'node_modules/playwright'
$env:QA_WEB_URL = 'http://127.0.0.1:5178'
node scripts/accessibility-regression.cjs
$LASTEXITCODE
```

No configurar QA_CHROMIUM_EXECUTABLE salvo que se quiera usar un Chromium propio. Resultado esperado: código 0, results.json PASS y nueve capturas en accessibility-results (búsqueda, detalle y moderación a 320, 390 y 1280 px). Revisar las capturas además de las aserciones. El script sustituye HTTP y no demuestra autorización real ni descargas reales. Si falla, conservar el log y corregir antes de marcarlo aprobado. Esta ejecución está pendiente, no certificada.

## Matriz manual con servicios reales

Usar datos y cuentas de prueba. Aprobaciones y rechazos modifican datos reales del entorno elegido.

| Recorrido                  | Comprobación                                                                                                                                              |
| -------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Búsqueda                   | Texto, filtros académicos, orden, paginación, vacío, error/reintento; año 1800 enfoca campo y no consulta; año válido funciona                            |
| Búsqueda → detalle → Atrás | Material correcto y URL de búsqueda conservada                                                                                                            |
| Detalle                    | Títulos largos, versiones, descarga, favoritos y valoración existentes; error claro ante fallos                                                           |
| Reporte                    | Abrir con teclado, Tab/Shift+Tab, Escape/cancelar, envío lento/error/éxito; foco dentro y retorno al disparador                                           |
| Moderación                 | MODERATOR/ADMIN: lista/detalle, aprobación/rechazo; STUDENT sin acciones autorizadas; motivo vacío enfocado; errores y reintentos sin duplicar decisiones |
| Pantallas                  | 320, 390 y 1280 px; orientación horizontal; zoom 200%; diálogo en 390×400; sin scroll horizontal ni controles recortados                                  |
| Teclado                    | Foco visible en todos los controles críticos; primer Tab permite saltar al contenido                                                                      |
| Lector de pantalla         | NVDA/Firefox o VoiceOver/Safari: nombres, errores y estados anunciados                                                                                    |

Registrar por caso: commit, fecha, navegador, resolución/zoom, rol, pasos, resultado y captura/log. Estado inicial de esta matriz: PENDIENTE. No declarar accesibilidad completa ni todos los criterios cerrados hasta ejecutar esta revisión.
