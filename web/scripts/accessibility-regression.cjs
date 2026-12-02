// Chromium con respuestas controladas; no certifica integración real del backend.
const assert = require('node:assert/strict');
const { mkdirSync, writeFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { chromium } = require(process.env.QA_PLAYWRIGHT_MODULE || 'playwright');
const base = process.env.QA_WEB_URL || 'http://127.0.0.1:5178';
const output = resolve(process.env.QA_OUTPUT_DIR || 'accessibility-results');
const id = '11111111-1111-4111-8111-111111111111';
const version = {
  id: '44444444-4444-4444-8444-444444444444',
  versionNumber: 1,
  originalFilename: 'archivo' + 'x'.repeat(150) + '.pdf',
  mimeType: 'application/pdf',
  fileSize: '1024',
  createdAt: '2026-01-03T10:00:00Z',
};
const title = 'Apuntes' + 'X'.repeat(160);
const material = {
  id,
  uploaderId: '22222222-2222-4222-8222-222222222222',
  title,
  description: 'Y'.repeat(160),
  subjectId: id,
  materialTypeId: id,
  materialType: 'DOCUMENT',
  academicYear: 2026,
  externalLink: null,
  status: 'PUBLISHED',
  verified: false,
  revision: 1,
  currentVersionId: version.id,
  currentVersion: version,
  versions: [version],
  createdAt: version.createdAt,
  updatedAt: version.createdAt,
};
(async () => {
  mkdirSync(output, { recursive: true });
  // Evitar que un PASS de otra ejecución sobreviva a un fallo actual.
  writeFileSync(
    resolve(output, 'results.json'),
    JSON.stringify({ status: 'RUNNING' })
  );
  const browser = await chromium.launch({
    executablePath: process.env.QA_CHROMIUM_EXECUTABLE || undefined,
  });
  const results = [];
  try {
    for (const width of [320, 390, 1280]) {
      const page = await browser.newPage({ viewport: { width, height: 800 } });
      await page.route('**/api/v1/**', async (route) => {
        const path = new URL(route.request().url()).pathname;
        let body = [];
        if (path.endsWith('/auth/login'))
          body = {
            accessToken: 'test-token',
            tokenType: 'Bearer',
            expiresIn: 3600,
            user: {
              id: 'admin',
              name: 'Moderadora',
              email: 'admin@uct.cl',
              role: 'ADMIN',
              active: true,
            },
          };
        else if (path.includes('/quality/moderation/materials')) {
          const pending = { ...material, status: 'PENDING_REVIEW' };
          body = path.endsWith(id)
            ? pending
            : { items: [pending], page: 1, pageSize: 20, total: 1 };
        } else if (path.endsWith('/search'))
          body = { results: [material], page: 1, pageSize: 20, total: 1 };
        else if (path.endsWith('/materials/' + id)) body = material;
        else if (path.includes('/ratings'))
          body = { materialId: id, average: null, count: 0 };
        await route.fulfill({ json: body });
      });
      const check = async (name) => {
        await page.screenshot({
          path: resolve(output, `${width}-${name}.png`),
          fullPage: true,
        });
        const size = await page.evaluate(() => ({
          viewport: innerWidth,
          content: document.documentElement.scrollWidth,
        }));
        assert.ok(
          size.content <= size.viewport + 1,
          `${name}: desbordamiento ${JSON.stringify(size)}`
        );
        results.push({ width, page: name, status: 'PASS' });
      };
      await page.goto(base + '/search?q=apuntes');
      await page.getByText(title, { exact: true }).first().waitFor();
      await page.keyboard.press('Tab');
      assert.equal(
        await page.locator(':focus').textContent(),
        'Saltar al contenido'
      );
      await page.keyboard.press('Enter');
      assert.equal(
        await page.locator(':focus').getAttribute('id'),
        'main-content'
      );
      await page.getByLabel('Año', { exact: true }).fill('1800');
      await page.getByRole('button', { name: 'Buscar', exact: true }).click();
      assert.equal(await page.locator(':focus').getAttribute('name'), 'year');
      assert.equal(
        await page
          .locator(':focus')
          .evaluate((el) => getComputedStyle(el).outlineStyle),
        'solid'
      );
      await check('search');
      await page.getByText(title, { exact: true }).first().click();
      await page.waitForURL('**/material/' + id);
      await page.getByRole('heading', { name: title, exact: true }).waitFor();
      await check('detail');
      await page.goto(base + '/login');
      await page.getByLabel(/correo/i).fill('admin@uct.cl');
      await page.getByLabel(/^contraseña$/i).fill('Password123!');
      await page.getByRole('button', { name: /iniciar sesión/i }).click();
      await page.getByRole('link', { name: 'Moderación', exact: true }).click();
      await page.getByRole('heading', { name: title, exact: true }).waitFor();
      await page.getByRole('button', { name: 'Rechazar', exact: true }).focus();
      await page.keyboard.press('Enter');
      assert.equal(
        await page.locator(':focus').getAttribute('aria-invalid'),
        'true'
      );
      await check('moderation');
      await page.close();
    }
    writeFileSync(
      resolve(output, 'results.json'),
      JSON.stringify(
        { status: 'PASS', scope: 'HTTP controlado', results },
        null,
        2
      )
    );
    console.log(`PASS ${results.length} combinaciones de página y ancho`);
  } finally {
    await browser.close();
  }
})().catch((error) => {
  mkdirSync(output, { recursive: true });
  writeFileSync(
    resolve(output, 'results.json'),
    JSON.stringify({ status: 'FAIL', error: String(error) }, null, 2)
  );
  console.error(error);
  process.exitCode = 1;
});
