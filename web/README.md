# React + TypeScript + Vite

## Estilos y compatibilidad

La web utiliza Tailwind CSS 4.3 mediante `@tailwindcss/vite`. Los colores y
fuentes se mantienen en `tailwind.config.js`, cargado desde `src/index.css`.
La paleta clara proviene de `mobile/lib/core/theme/uct_palette.dart`.

Navegadores mínimos: Safari 16.4, Chrome 111 y Firefox 128. Véase la
[guía de migración de Tailwind](https://tailwindcss.com/docs/upgrade-guide).
Después de actualizar dependencias hay que reiniciar `npm run dev`.

## Pruebas

Ejecuta las pruebas en modo interactivo con `npm test` o una sola vez con `npm run test:run`.

## Formulario de material (#224)

La ruta `/materials/upload`, accesible desde **Subir material**, permite
completar título, descripción, universidad, carrera, asignatura, profesor,
año y tipo. Reutiliza los selectores académicos en cascada y los componentes
Input, Select y Button. Los datos académicos se consultan mediante el API
Gateway configurado en `VITE_API_URL`.

Para documentos, presentaciones, evaluaciones y resúmenes se selecciona un
archivo; para el tipo Enlace se muestra una URL. El selector informa los
formatos PDF, Word y PowerPoint y el límite de 15 MB del contrato backend.
Cambiar entre archivo y enlace limpia el adjunto anterior.

**Revisar material** muestra un resumen editable antes de confirmar. Al
seleccionar **Subir material**, el formulario envía los metadatos y el archivo
como `multipart/form-data` mediante `POST /api/v1/materials`; Material Service
valida y persiste la solicitud. Una creación exitosa queda en estado
`PENDING_REVIEW`, por lo que no aparece inmediatamente en las vistas públicas
que solo muestran materiales publicados. La subida utiliza el JWT real de la
sesión iniciada mediante el Gateway; no requiere contexto local de autor.
Antes de confirmar y limpiar el formulario se exige un identificador no vacío
y el estado exacto `PENDING_REVIEW`. Una respuesta inválida conserva los datos
y el archivo seleccionado.

La vista usa la paleta clara de mobile: azul para acciones, amarillo como
acento, fondos blancos/celestes y controles de 54 px. En celular los campos
se apilan; desde 640 px se agrupan en dos columnas y desde 1024 px los
consejos se ubican junto al formulario.

This template provides a minimal setup to get React working in Vite with HMR and some ESLint rules.

Currently, two official plugins are available:

- [@vitejs/plugin-react](https://github.com/vitejs/vite-plugin-react/blob/main/packages/plugin-react) uses [Oxc](https://oxc.rs)
- [@vitejs/plugin-react-swc](https://github.com/vitejs/vite-plugin-react/blob/main/packages/plugin-react-swc) uses [SWC](https://swc.rs/)

## React Compiler

The React Compiler is not enabled on this template because of its impact on dev & build performances. To add it, see [this documentation](https://react.dev/learn/react-compiler/installation).

## Expanding the ESLint configuration

If you are developing a production application, we recommend updating the configuration to enable type-aware lint rules:

```js
export default defineConfig([
  globalIgnores(['dist']),
  {
    files: ['**/*.{ts,tsx}'],
    extends: [
      // Other configs...

      // Remove tseslint.configs.recommended and replace with this
      tseslint.configs.recommendedTypeChecked,
      // Alternatively, use this for stricter rules
      tseslint.configs.strictTypeChecked,
      // Optionally, add this for stylistic rules
      tseslint.configs.stylisticTypeChecked,

      // Other configs...
    ],
    languageOptions: {
      parserOptions: {
        project: ['./tsconfig.node.json', './tsconfig.app.json'],
        tsconfigRootDir: import.meta.dirname,
      },
      // other options...
    },
  },
]);
```

You can also install [eslint-plugin-react-x](https://npmx.dev/package/eslint-plugin-react-x) and [eslint-plugin-react-dom](https://npmx.dev/package/eslint-plugin-react-dom) for React-specific lint rules:

```js
// eslint.config.js
import reactX from 'eslint-plugin-react-x';
import reactDom from 'eslint-plugin-react-dom';

export default defineConfig([
  globalIgnores(['dist']),
  {
    files: ['**/*.{ts,tsx}'],
    extends: [
      // Other configs...
      // Enable lint rules for React
      reactX.configs['recommended-typescript'],
      // Enable lint rules for React DOM
      reactDom.configs.recommended,
    ],
    languageOptions: {
      parserOptions: {
        project: ['./tsconfig.node.json', './tsconfig.app.json'],
        tsconfigRootDir: import.meta.dirname,
      },
      // other options...
    },
  },
]);
```

## Cliente de Material (#223)

`VITE_API_URL` debe apuntar al API Gateway (por ejemplo,
`http://localhost:3000/api/v1`). Es obligatoria para todas las llamadas
públicas de la web; si falta o está vacía, la solicitud falla explícitamente
en vez de usar un origen alternativo.

- `fetchMaterials(params, signal)` conserva el mapeo del listado para la UI,
  incluyendo `totalPages`, y permite cancelar solicitudes con TanStack Query.
  El contrato HTTP de listado está en `domain/material/materialApi.ts`; el
  modelo de presentación está en `domain/material/materialPage.ts`.
- `createMaterial(material, { accessToken?, signal? })` envía multipart con
  `professorId` y admite DOCUMENT, PRESENTATION, EXAM, SUMMARY y LINK. El navegador
  establece el Content-Type y su boundary. Si se proporciona un token, se envía
  como Bearer; el cliente no obtiene credenciales de almacenamiento global.
- La vista `/materials/upload` envía los metadatos y el archivo con el mismo
  contrato multipart y toma automáticamente el `accessToken` de `SessionProvider`.
  La identidad del autor se obtiene del JWT en el servidor, no del formulario.
- `useCreateMaterialMutation(accessToken?)` invalida las consultas de materiales
  al completar la creación. Las mutaciones de creación y versiones tienen
  `retry: false`; los errores 401 y 403 se presentan al usuario.
- `fetchMaterial` consulta el detalle real de `GET /materials/:id`. La ruta
  `/material/:materialId` presenta metadatos e historial de versiones; requiere
  un material publicado.
- `downloadMaterial` consulta `GET /materials/:id/download`. En la vista de
  detalle, el botón descarga el archivo como `Blob`; el servicio responde con
  el stream y las cabeceras de descarga. Solo hay archivo descargable si el
  material publicado tiene una versión disponible; los enlaces no tienen
  archivo.
- `fetchSearch` consulta `GET /search`; la vista `/search` ofrece búsqueda,
  orden y paginación a través del API Gateway.

La regresión manual de los siete flujos (incluidos requisitos de MinIO, datos
publicados y contexto local) está documentada en
[`docs/testing/regresion-stack-real.md`](../docs/testing/regresion-stack-real.md).

El contrato de creación corresponde a los DTO Swagger de Material Service.
Los campos marcados opcionales en Swagger permanecen opcionales en TypeScript,
aunque la implementación actual los incluya con valores null.

## Versiones de materiales (Sprint 2)

El detalle `/material/:materialId` muestra `versions` del endpoint de detalle,
ordenadas por número descendente, con nombre, fecha, tamaño y descarga individual.
`currentVersion` identifica la vigente. Si un servidor anterior no entrega
`versions`, se conserva la tarjeta y descarga actuales sin inventar historial.
Los enlaces mantienen su comportamiento y no ofrecen subida de archivos.

La Web envía las consultas y el `FormData` (solo campo `file`) al API Gateway
configurado en `VITE_API_URL`. El Gateway conserva ruta, query y cuerpo hasta
Material Service. Este valida archivo y autor, guarda el contenido en MinIO y
registra la versión incremental en PostgreSQL. Para descargar, consulta la
versión en PostgreSQL y transmite el objeto de MinIO a través del Gateway.
Tras subir, TanStack Query invalida las consultas de materiales y vuelve a
consultar el detalle activo; no se agregan versiones optimistas ni ficticias.
No se reintenta automáticamente el POST.

### Autorización y prueba manual

1. Inicia Gateway, Auth Service, Material Service, PostgreSQL y MinIO con la
   configuración de desarrollo existente.
2. Inicia sesión en `/login` con la cuenta del autor del material publicado.
3. Abre `/material/<id>`, comprueba el historial y descarga versiones anteriores.
4. Pulsa **Subir nueva versión**, elige un PDF, DOC, DOCX, PPT o PPTX válido
   (hasta 15 MiB) y confirma. Durante la petición los controles se bloquean y
   se envía `Authorization: Bearer <accessToken>` al Gateway. Tras el éxito debe
   aparecer el nuevo número como **Versión actual**, y las anteriores deben
   continuar descargándose.
5. Prueba un archivo vacío, uno mayor que 15 MiB y un formato no admitido.
   La extensión se comprueba en la Web; el servidor verifica el contenido real
   y puede devolver 415 incluso si la extensión es aceptada.
6. Prueba con un material de otro autor (botón oculto en la vista; si se
   invoca directamente el endpoint devuelve 403), sin sesión válida (401) y con
   almacenamiento no disponible (502 al subir). No debe mostrarse éxito ni
   reintentarse automáticamente.
7. Abre un material LINK o cierra sesión: no debe aparecer la subida de
   versiones.

La autorización de versiones depende del JWT de la sesión Web y la validación
del servidor; no se envían IDs de autor hardcodeados ni parámetros para eludir
controles. Un fallo de red después del POST puede ocultar una subida aceptada;
revisa el historial antes de volver a enviar.

Verificación local: `npm run lint`, `npx tsc -b --pretty false`,
`npm run test:run` y `npm run build` desde `web/`.

## Registro, ingreso y sesión Web (#447)

Las vistas conservan los componentes visuales existentes y delegan las llamadas
HTTP a `src/infrastructure/auth/authApi.ts`. Utilizan `VITE_API_URL` como base
del Gateway y los endpoints `POST /auth/register` y `POST /auth/login`.
No hay respuestas simuladas en ejecución normal; los fixtures se usan solo en
pruebas. Se requiere Auth Service disponible para completar ambas operaciones.

El registro sigue [S3-05 / #445](../docs/api/contrato-autorizacion-entre-servicios.md):
nombre de 3–100 caracteres, correo `@uct.cl` o `@alu.uct.cl` de hasta 254 y
contraseña de 8–128 caracteres, con al menos un carácter distinto de espacio.
Se normalizan nombre y correo, pero se conserva exactamente la contraseña.
Se retiró el selector estático de carrera porque no pertenece al contrato.
Crear una cuenta muestra confirmación y permite ingresar; no crea una sesión.

El login valida la respuesta (`accessToken`, `tokenType`, `expiresIn`, `user`)
antes de establecer la sesión. `SessionProvider` conserva estos datos solo en
memoria y elimina la sesión y la caché de consultas al salir o expirar.
Una recarga requiere ingresar nuevamente. Cerrar sesión es local: no revoca
el token en el servidor. No se implementan renovación ni persistencia de tokens.

Perfil, biblioteca y subida de material requieren sesión en la navegación.
Tras ingresar se vuelve al destino solicitado, o al perfil si se abrió el
login directamente. Catálogo, búsqueda y detalle continúan siendo públicos.
Estos controles de interfaz no sustituyen la autorización del servidor.
La subida de materiales y nuevas versiones envía el token de esta sesión como
`Authorization: Bearer <accessToken>`. La opción de subir versiones solo aparece
para el autor autenticado y para materiales que admiten archivos; el servidor
vuelve a comprobar identidad y permisos. Quality también recibe el token de
sesión para las operaciones de moderación descritas abajo.
Google está deshabilitado y la recuperación se identifica como próxima.

Prueba manual con el Gateway configurado:

1. Abrir `/profile` sin sesión: debe conducir al login.
2. En `/register`, probar campos vacíos, correo externo y contraseña corta.
3. Registrar una cuenta institucional: debe confirmar sin iniciar sesión.
4. Ingresar con credenciales incorrectas y luego correctas: comprobar error,
   carga, perfil e identidad devuelta por Auth Service.
5. Cerrar sesión y volver a una ruta privada: debe solicitar ingreso.
6. Recargar con sesión: debe solicitar ingreso nuevamente.

Pruebas automatizadas: `npm run test:run -- --maxWorkers=2`, `npm run build`
y `npm run lint`. Se cubren validación, normalización, errores HTTP/red,
respuesta incompleta, doble envío, navegación, cierre y expiración.

## Panel de moderación Quality (#462)

Las rutas `/moderation` y `/moderation/:materialId` solo se muestran a usuarios
`MODERATOR` o `ADMIN` con sesión. La Web envía el Bearer de Auth al Gateway y
consulta `GET /quality/moderation/materials` con estado `PENDING_REVIEW` y
paginación; el detalle y las descargas usan los endpoints privados de Quality,
no las rutas públicas de materiales o búsqueda.

`ModerationPanel` concentra los controles de aprobación y rechazo; la página
coordina sesión, consultas y estado de la operación. Así se mantiene una sola
interfaz de moderación y se reutilizan los componentes compartidos de Web, en
vez de duplicar un segundo panel independiente de S3-09 / #449.

Aprobar o rechazar envía una revisión esperada y una clave `Idempotency-Key`;
si se pierde la respuesta, repetir sin cambiar acción, revisión o motivo
reenvía el mismo payload y la misma clave. Cambiar cualquiera de esos datos
inicia una operación nueva. Rechazar requiere motivo. Un `202` no se muestra
como aprobación/rechazo final:
la Web consulta `/quality/moderation/operations/:operationId` hasta que Quality
confirma `APPLIED` o devuelve `FAILED`. El moderador puede pausar y reanudar el
sondeo sin cancelar la operación. Al finalizar, se invalidan la cola y el detalle.
Los errores `401`, `403`, `404` y `409`, los fallos de comunicación, la carga y
la cola vacía se presentan en el panel. El servidor sigue siendo responsable de
la autorización vigente, de impedir la autorrevisión y de aplicar la decisión.
Los materiales `LINK` muestran el enlace externo en el detalle privado y los
enlaces con protocolos distintos de HTTP/HTTPS no se activan. Si la moderación
vacía la última página, la cola vuelve a una página que aún exista.

La integración de backend se prueba en
[`backend/test/quality-moderation.integration.cjs`](../backend/test/quality-moderation.integration.cjs):
usa HTTP real a través de Gateway, Quality y Material con PostgreSQL y comprueba
permisos, descarga privada, aprobación, rechazo y que pendientes no aparezcan
en el catálogo/descarga públicos. La prueba
[`moderationApi.integration.test.ts`](./src/infrastructure/quality/moderationApi.integration.test.ts)
usa el cliente real de Web (`fetch` sin stub) contra un Gateway local y recorre
esos mismos flujos. Para ejecutarla, inicia un entorno desechable con Gateway,
Auth, Quality, Material y el worker de Quality; configura `VITE_API_URL`,
`MODERATION_E2E_ENABLED=true`, `MODERATION_E2E_MODERATOR_TOKEN`,
`MODERATION_E2E_STUDENT_TOKEN`, `MODERATION_E2E_APPROVE_MATERIAL_ID` y
`MODERATION_E2E_REJECT_MATERIAL_ID`. Los IDs deben identificar materiales
pendientes distintos, subidos por otra persona; el de aprobación debe tener
una versión descargable.
Desde `web/`, ejecuta
`npm run test:run -- src/infrastructure/quality/moderationApi.integration.test.ts`.
La prueba verifica que el Gateway sea local y cambia permanentemente el estado
de los dos fixtures: no uses datos de producción.

La evidencia backend previa está en
[`docs/testing/quality-moderation-validation.md`](../docs/testing/quality-moderation-validation.md).
La prueba backend usa almacenamiento de archivos en memoria y el test del
cliente no inicia un navegador; por tanto, no acreditan MinIO ni una prueba
visual del flujo completo.
