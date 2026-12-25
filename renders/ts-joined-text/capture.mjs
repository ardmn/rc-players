// Usage: node renders/ts-joined-text/capture.mjs, from a clone that has the commit in BEFORE.
import { createRequire } from 'node:module';
import { execFileSync } from 'node:child_process';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { readFileSync } from 'node:fs';

const BEFORE = '8622983';
const out = dirname(fileURLToPath(import.meta.url));
const repo = resolve(out, '../..');
const bundle = 'third_party/remote-compose-player/dist/bundle.js';
const { chromium } = createRequire(`${repo}/scripts/wasm-smoke/package.json`)(process.env.PLAYWRIGHT_MODULE ?? 'playwright');
const bundles = {
  before: execFileSync('git', ['show', `${BEFORE}:${bundle}`], { cwd: repo, encoding: 'utf8', maxBuffer: 1 << 24 }),
  after: readFileSync(`${repo}/${bundle}`, 'utf8'),
};
const theme = {
  'theme.primary': '#FF6750A4', 'theme.onPrimary': '#FFFFFFFF', 'theme.surface': '#FFF3EDF7', 'theme.onSurface': '#FF1D1B20', 'theme.onSurfaceVariant': '#FF49454F',
};
const cards = [
  { file: 'header.rc', height: 185, values: { name: 'KotlinConf 2026', dates: 'May 21–23, 2026', tagline: 'The Kotlin conference, by JetBrains.', location: 'Messe München, Munich', live: 1 } },
  { file: 'session-header.rc', height: 120, values: { title: "What's new in Kotlin 2.4", time: 'May 21 09:00 - 09:45', room: 'Auditorium' } },
].map((c) => ({ ...c, bytes: readFileSync(`${out}/${c.file}`).toString('base64'), values: { ...theme, ...c.values } }));

const browser = await chromium.launch({ executablePath: process.env.PLAYWRIGHT_CHROMIUM_EXECUTABLE, args: ['--disable-gpu'] });
try {
  for (const [name, code] of Object.entries(bundles)) {
    const page = await browser.newPage({ viewport: { width: 392, height: 345 }, deviceScaleFactor: 2 });
    await page.setContent('<!doctype html><style>body{margin:16px;background:white}div{margin-bottom:8px}</style>');
    await page.addScriptTag({ content: code });
    await page.evaluate(async (all) => {
      for (const card of all) {
        const p = RC.createPlayer(document.body.appendChild(document.createElement('div')));
        p.player.setDensity(2);
        p.resize(720, card.height * 2);
        await p.loadFromBase64(card.bytes);
        const host = RC.createHostApi(p.player);
        const declared = host.variables();
        for (const [k, v] of Object.entries(card.values)) host.set(`USER:${k}` in declared ? `USER:${k}` : k, v);
        p.resize(720, card.height * 2);
      }
    }, cards);
    await page.waitForTimeout(500);
    await page.screenshot({ path: `${out}/${name}.png` });
  }
} finally {
  await browser.close();
}
