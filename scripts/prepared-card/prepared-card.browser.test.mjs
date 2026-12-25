import { after, before, beforeEach, test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const { chromium } = await import(process.env.PLAYWRIGHT_MODULE);

const bundle = readFileSync(new URL('../../third_party/remote-compose-player/dist/bundle.js', import.meta.url), 'utf8');
const speaker = readFileSync(new URL('speaker.rc', import.meta.url)).toString('base64');
const session = readFileSync(new URL('session.rc', import.meta.url)).toString('base64');

let browser, page;
before(async () => { browser = await chromium.launch({ headless: true }); });
after(() => browser.close());

beforeEach(async () => {
  await page?.close();
  page = await browser.newPage({ deviceScaleFactor: 2, viewport: { width: 1200, height: 600 } });
  page.on('pageerror', (error) => console.error(error.message));
  await page.route(/^https?:/, (route) => route.abort());
  // An https page: browsers have ImageDecoder, which plays GIFs, only there.
  await page.route('https://cards.test/', (route) => route.fulfill({ contentType: 'text/html', body: '<!doctype html><style>body{margin:0}canvas{position:absolute;top:0}</style>' }));
  await page.goto('https://cards.test/');
  await page.addScriptTag({ content: bundle });
  await page.evaluate(async (data) => {
    window.bytes = RC.base64ToArrayBuffer(data);
    window.actions = [];
    window.newCanvas = (x) => {
      const canvas = document.createElement('canvas');
      canvas.style.left = `${x}px`;
      document.body.append(canvas);
      return canvas;
    };
    const picture = async (color) => {
      const canvas = document.createElement('canvas');
      canvas.width = canvas.height = 96;
      const g = canvas.getContext('2d');
      g.fillStyle = color; g.fillRect(0, 0, 96, 96);
      g.fillStyle = 'white'; g.fillRect(8, 20, 30, 50);
      const image = new Image();
      image.src = canvas.toDataURL();
      await image.decode();
      return image;
    };
    window.has = (canvas, [r, g, b]) => {
      const { data } = canvas.getContext('2d').getImageData(0, 0, canvas.width, canvas.height);
      for (let i = 0; i < data.length; i += 4) if (data[i] === r && data[i + 1] === g && data[i + 2] === b) return true;
      return false;
    };
    window.photos = [await picture('crimson'), await picture('teal')];
    window.prepared = RC.prepareDocument(bytes);
    // A name as the document declares it, and the document's one photo.
    window.named = (values) => Object.fromEntries(Object.entries(values).map(([k, v]) => [`USER:${k}` in prepared.variables() ? `USER:${k}` : k, v]));
    window.photoUrl = 'livery:value/photo';
    window.frame = (values, photo, more = {}) => ({
      values: named(values), bitmaps: photo ? { [photoUrl]: photo } : {},
      width: 720, height: 400, density: 2, fitHeight: true, theme: 'light', ...more,
    });
    window.sharedCard = async (x, f) => {
      const card = prepared.createCard(newCanvas(x), { onAction: (name, value) => actions.push([x, name, value]) });
      await card.show(f);
      return card;
    };
    // The same frame with a player of its own.
    window.ownPlayer = async (x, f) => {
      const canvas = newCanvas(x);
      canvas.width = f.width; canvas.height = f.height;
      const player = new RC.RcdPlayer(canvas);
      const release = player.holdFrames();
      player.setDensity(f.density); player.setTheme(f.theme); player.setBitmaps(f.bitmaps);
      await player.loadFromArrayBuffer(bytes);
      const host = RC.createHostApi(player);
      for (const [name, value] of Object.entries(f.values)) host.set(name, value);
      release();
      player.resize(f.width, Math.round(player.measureSize().height));
      host.dispose();
      return canvas;
    };
  }, speaker);
});

test('cards of one document draw what a player each draws', async () => {
  const result = await page.evaluate(async () => {
    const frames = [
      frame({ name: 'Jane Doe', tagline: 'Android', sessions: '2 sessions' }, photos[0]),
      frame({ name: 'A speaker name that runs to sixty characters, just to check!', tagline: 'A job title and a company name that wraps over two lines and keeps on going on.', sessions: 'Keynote' }, photos[1]),
      frame({ name: 'Sam', tagline: 'No photo', sessions: '1' }, null),
      frame({ name: 'Ana' }, photos[0]),
      frame({ name: 'Jane Doe', tagline: 'Android', sessions: '2 sessions' }, photos[0]),
    ];
    const cards = await Promise.all(frames.map((f) => sharedCard(0, f)));
    const shared = cards.map((c) => c.canvas.toDataURL());
    const own = [];
    for (const f of frames) own.push((await ownPlayer(0, f)).toDataURL());
    return { same: shared.map((s, i) => s === own[i]), distinct: new Set(shared).size, players: cards.filter((c) => c.player).length };
  });
  assert.deepEqual(result, { same: [true, true, true, true, true], distinct: 4, players: 0 });
});

test('a card shown again changes only itself', async () => {
  const result = await page.evaluate(async () => {
    const a = await sharedCard(0, frame({ name: 'Ana' }, photos[0]));
    const b = await sharedCard(400, frame({ name: 'Bea' }, photos[1]));
    const before = [a.canvas.toDataURL(), b.canvas.toDataURL()];
    await b.show(frame({ name: 'Bo' }, photos[1]));
    const bo = b.canvas.toDataURL();
    await b.show(frame({ name: 'Bea' }, photos[1]));
    return [a.canvas.toDataURL() === before[0], bo !== before[1], b.canvas.toDataURL() === before[1],
      has(a.canvas, [220, 20, 60]), has(b.canvas, [0, 128, 128])]; // crimson and teal photos
  });
  assert.deepEqual(result, [true, true, true, true, true]);
});

test('a value the document refuses leaves its default, not the last card\'s value', async () => {
  const [refused, unset] = await page.evaluate(async () => {
    const card = async (values) => (await sharedCard(0, { ...frame({}), values })).canvas.toDataURL();
    const ink = 'USER:theme.onSurface';
    await card({ 'USER:name': 'Ana', [ink]: '#ff0000' });
    const refused = await card({ 'USER:name': 'Ana', [ink]: 'not a color' });
    const alone = RC.prepareDocument(bytes).createCard(newCanvas(0));
    await alone.show({ ...frame({}), values: { 'USER:name': 'Ana' } });
    return [refused, alone.canvas.toDataURL()];
  });
  assert.equal(refused, unset);
});

test('a pressed card gets its own player, sends its action once and keeps up with new values', async () => {
  await page.evaluate(async () => {
    window.a = await sharedCard(0, frame({ name: 'Ana', tagline: 'Tag', sessions: '1' }, photos[0]));
    window.b = await sharedCard(400, frame({ name: 'Bea', tagline: 'Tag', sessions: '1' }, photos[1]));
  });
  await page.mouse.click(560, 20);
  assert.deepEqual(await page.evaluate(() => [actions.length, actions[0]?.[0], !!a.player, !!b.player]), [1, 400, false, true]);
  await page.mouse.click(560, 20);
  assert.equal(await page.evaluate(() => actions.length), 2, 'the second press goes to the player already there');

  assert.equal(await page.evaluate(async () => {
    const next = frame({ name: 'Bo', tagline: 'Tag', sessions: '1' }, photos[0]);
    const player = b.player;
    await b.show(next);
    const own = await ownPlayer(800, next);
    return b.player === player && b.canvas.height === own.height;
  }), true, 'new values go to the same player');

  assert.equal(await page.evaluate(async () => {
    await b.show(frame({ name: 'Bo' }, photos[0]));
    return b.player === null && b.canvas.toDataURL() === (await ownPlayer(800, frame({ name: 'Bo' }, photos[0]))).toDataURL();
  }), true, 'a value left out starts the document over, so its default is drawn');
});

test('destroyed cards and documents take no more frames or presses', async () => {
  const shown = await page.evaluate(async () => {
    window.a = await sharedCard(0, frame({ name: 'Ana' }, photos[0]));
    const early = a.show(frame({ name: 'Bo' }, photos[0]));
    a.destroy();
    const late = await a.show(frame({ name: 'Cy' }, photos[0]));
    prepared.destroy();
    let refused = false;
    try { prepared.createCard(newCanvas(0)); } catch { refused = true; }
    return [await early, late, refused];
  });
  assert.deepEqual(shown, [true, false, true], 'drawn before it was destroyed, refused after');
  await page.mouse.click(100, 20);
  assert.deepEqual(await page.evaluate(() => [actions.length, a.player]), [0, null]);
});

test('only a card with an animation on show moves, and only while it is on screen', async () => {
  await page.evaluate(async (data) => {
    document.body.style.height = '4000px';
    prepared.destroy();
    window.bytes = RC.base64ToArrayBuffer(data);
    window.prepared = RC.prepareDocument(bytes);
    const card = (x, live) => sharedCard(x, frame({ title: 'Compose', time: '10:30', room: 'Hall 1', live, bookmarked: 0 }, null));
    window.live = await card(0, 1);
    window.still = await card(400, 0);
    window.below = await card(800, 1);
    window.heights = [live, still, below].map((c) => c.canvas.height);
    below.canvas.style.top = '2000px';
    window.framesOf = (c) => {
      const doc = c.player.getDocument(), paint = doc.paint;
      let n = 0;
      doc.paint = function (...args) { n++; return paint.apply(this, args); };
      return () => n;
    };
  }, session);
  const pause = () => page.waitForTimeout(300);
  await pause();
  assert.deepEqual(await page.evaluate(() => [!!live.player, !!still.player, !!below.player]), [true, false, false]);
  assert.deepEqual(await page.evaluate(() => [live, still, below].map((c) => c.canvas.height)), await page.evaluate(() => heights), 'a player keeps the height');

  const pictures = new Set();
  for (let i = 0; i < 6; i++) { pictures.add(await page.evaluate(() => live.canvas.toDataURL())); await page.waitForTimeout(90); }
  assert.ok(pictures.size > 2, `the LIVE badge pulses: ${pictures.size} pictures`);

  await page.evaluate(() => scrollTo(0, 1900));
  await pause();
  assert.equal(await page.evaluate(() => !!below.player), true, 'a card that scrolls in starts to move');
  await page.evaluate(() => { window.away = framesOf(live); window.here = framesOf(below); });
  await pause();
  assert.deepEqual(await page.evaluate(() => [away(), here() > 3]), [0, true], 'out of sight, it draws nothing');

  await page.evaluate(() => scrollTo(0, 0));
  await pause();
  assert.ok(await page.evaluate(() => away()) > 3, 'back on screen, it moves again');
});

test('a card draws the same on a right-to-left page', async () => {
  const [ltr, rtl] = await page.evaluate(async (data) => {
    bytes = RC.base64ToArrayBuffer(data);
    const draw = async (dir) => {
      document.documentElement.dir = dir;
      const f = { values: {}, bitmaps: {}, width: 720, height: 400, density: 2, theme: 'light' };
      return (await ownPlayer(0, f)).toDataURL();
    };
    return [await draw('ltr'), await draw('rtl')];
  }, session);
  assert.equal(rtl, ltr);
});

test('a card that fits its height fits it again when a font arrives', async () => {
  const [before, after] = await page.evaluate(async (data) => {
    prepared = RC.prepareDocument(RC.base64ToArrayBuffer(data));
    const card = await sharedCard(0, frame({ title: 'Adaptive apps with Compose' }));
    const height = card.canvas.height;
    // The arriving face is wider: lines wrap that did not.
    const width = Object.getOwnPropertyDescriptor(TextMetrics.prototype, 'width').get;
    Object.defineProperty(TextMetrics.prototype, 'width', { get() { return width.call(this) * 3; } });
    document.fonts.add(new FontFace('wider', 'local("wider")'));
    document.fonts.dispatchEvent(new Event('loadingdone'));
    prepared.fontsChanged();
    await new Promise((resolve) => setTimeout(resolve, 200));
    return [height, card.canvas.height];
  }, session);
  assert.ok(after > before, `${before} then ${after}`);
});

// Two 8 by 8 frames, red and blue, 100 ms each.
const gif = 'R0lGODlhCAAIAIEAAP8AAAAAAAAAAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQACgAAACwAAAAACAAIAAAIDwABCBxIsKDBgwgTKkwYEAAh+QQBCgABACwAAAAACAAIAIEAAP8AAAAAAAAAAAAIDwABCBxIsKDBgwgTKkwYEAA7';

test('a card of a document with a GIF plays it', async () => {
  const pictures = await page.evaluate(async (gifData) => {
    // The document with its photo, [101, id, width, height, length, url], replaced by the GIF.
    const source = new Uint8Array(bytes), picture = new Uint8Array(RC.base64ToArrayBuffer(gifData));
    const url = new TextDecoder('latin1').decode(source).indexOf(photoUrl);
    const data = new Uint8Array(source.length - photoUrl.length + picture.length);
    data.set(source.subarray(0, url));
    data.set(picture, url);
    data.set(source.subarray(url + photoUrl.length), url + picture.length);
    const view = new DataView(data.buffer);
    view.setInt32(url - 12, 8); view.setInt32(url - 8, 8); view.setInt32(url - 4, picture.length);
    prepared = RC.prepareDocument(data.buffer);
    const card = await sharedCard(0, frame({ name: 'Ada' }));
    const seen = new Set();
    for (let i = 0; i < 20; i++) {
      seen.add(card.canvas.toDataURL());
      await new Promise((resolve) => setTimeout(resolve, 40));
    }
    return seen.size;
  }, gif);
  assert.ok(pictures > 1, 'the GIF stood still');
});

test('a player stopped while off screen stays stopped when it comes back', async () => {
  const frames = await page.evaluate(async (data) => {
    document.body.style.height = '4000px';
    prepared = RC.prepareDocument(RC.base64ToArrayBuffer(data));
    const wait = () => new Promise((resolve) => setTimeout(resolve, 300));
    const card = await sharedCard(0, frame({ title: 'Compose', time: '10:30', live: 1 }));
    await wait();
    scrollTo(0, 1900);
    await wait();
    const doc = card.player.getDocument(), paint = doc.paint;
    let n = 0;
    doc.paint = function (...args) { n++; return paint.apply(this, args); };
    card.player.stop();
    scrollTo(0, 0);
    await wait();
    const stopped = n;
    card.player.play();
    await wait();
    return [stopped, n > 3];
  }, session);
  assert.deepEqual(frames, [0, true]);
});
