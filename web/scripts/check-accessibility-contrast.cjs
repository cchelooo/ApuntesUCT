const assert = require('node:assert/strict');
(async () => {
  const { default: config } = await import('../tailwind.config.js');
  const { catalog, uct } = config.theme.extend.colors;
  const rgb = (hex) =>
    hex
      .replace('#', '')
      .match(/../g)
      .map((v) => parseInt(v, 16) / 255);
  const luminance = (color) =>
    color
      .map((v) => (v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4))
      .reduce((sum, v, i) => sum + v * [0.2126, 0.7152, 0.0722][i], 0);
  const cases = [
    ['primario/paperMuted', catalog.primary, catalog.paperMuted, 1, 4.5],
    ['texto secundario/bg', catalog.ink, catalog.bg, 0.7, 4.5],
    ['texto secundario/paper', catalog.ink, catalog.paper, 0.7, 4.5],
    ['blanco/botón azul', catalog.paper, uct.blue, 1, 4.5],
    ['foco/paper', uct.blueDark, catalog.paper, 1, 3],
    ['foco/bg', uct.blueDark, catalog.bg, 1, 3],
  ];
  for (const [name, foreground, background, alpha, threshold] of cases) {
    const bg = rgb(background);
    const fg = rgb(foreground).map((v, i) => alpha * v + (1 - alpha) * bg[i]);
    const a = luminance(fg),
      b = luminance(bg);
    const ratio = (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05);
    assert.ok(ratio >= threshold, `${name}: ${ratio} < ${threshold}`);
    console.log(`PASS ${name}: ${ratio.toFixed(2)}:1 (mínimo ${threshold}:1)`);
  }
})().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
