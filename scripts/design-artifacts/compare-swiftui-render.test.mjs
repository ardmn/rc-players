import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { test } from "node:test";
import { PNG } from "pngjs";

const command = fileURLToPath(new URL("./compare-swiftui-render.mjs", import.meta.url));
const fixture = "opaque-mark";

function image({ alpha = 255, extra = false } = {}) {
  const png = new PNG({ width: 8, height: 8 });
  for (let y = 2; y < 6; y++) {
    for (let x = 2; x < 6; x++) {
      png.data.set([255, 0, 0, alpha], 4 * (y * png.width + x));
    }
  }
  if (extra) png.data.set([0, 255, 0, 255], 0);
  return PNG.sync.write(png);
}

test("missing, translucent, and extra-paint results fail", (context) => {
  const root = mkdtempSync(join(tmpdir(), "rc-swiftui-comparator-"));
  context.after(() => rmSync(root, { recursive: true, force: true }));
  const reference = image();
  const lanes = {
    "apple-swiftui": reference,
    "matching": reference,
    "translucent": image({ alpha: 150 }),
    "extra-paint": image({ extra: true }),
  };
  for (const [lane, png] of Object.entries(lanes)) {
    const folder = join(root, lane);
    mkdirSync(folder);
    writeFileSync(join(folder, fixture + ".png"), png);
  }
  mkdirSync(join(root, "input"));
  writeFileSync(join(root, "input", fixture + ".rc"), Buffer.from([0]));

  const manifest = spawnSync(process.execPath, [command, "manifest", root], { encoding: "utf8" });
  assert.equal(manifest.status, 0, manifest.stderr);
  const check = (...targets) => spawnSync(
    process.execPath, [command, "check", root, ...targets], { encoding: "utf8" },
  );
  assert.equal(check("matching").status, 0);
  const result = check("matching", "translucent", "extra-paint", "missing");
  assert.equal(result.status, 1);
  assert.match(result.stdout, /pass matching/);
  for (const target of ["translucent", "extra-paint", "missing"]) {
    assert.match(result.stdout, new RegExp(`fail ${target}`));
  }
});

test("opaque shape factories allow contour RGB differences only", (context) => {
  const root = mkdtempSync(join(tmpdir(), "rc-swiftui-shape-comparator-"));
  context.after(() => rmSync(root, { recursive: true, force: true }));
  const id = "shape-factories";
  const reference = new PNG({ width: 92, height: 84 });
  const shapes = [[20, 8, 8, 8, 0], [67, 11, 15, 11, 2], [8, 50, 8, 8, 0], [39, 45, 11, 15, 2]];
  const offset = (x, y) => 4 * (y * reference.width + x);
  for (let y = 0; y < reference.height; y++) {
    for (let x = 0; x < reference.width; x++) {
      const pixel = offset(x, y);
      reference.data[pixel + 3] = 255;
      for (const [cx, cy, rx, ry, channel] of shapes) {
        if (Math.hypot((x + 0.5 - cx) / rx, (y + 0.5 - cy) / ry) <= 1) {
          reference.data[pixel + channel] = 255;
        }
      }
    }
  }
  const diffuseLoss = [];
  for (let y = 0; y < 16; y++) {
    for (let x = 12; x < 28; x++) {
      const pixel = offset(x, y);
      const dx = Math.abs(x + 0.5 - 20);
      const dy = Math.abs(y + 0.5 - 8);
      if (reference.data[pixel] && Math.hypot(dx + 1, dy + 1) > 8) {
        const intensity = Math.hypot(dx + 0.5, dy + 0.5) <= 8 ? 211 : 159;
        diffuseLoss.push([pixel, intensity]);
      }
    }
  }
  const lanes = {
    "apple-swiftui": [],
    "contour-rgb": [[offset(19, 0), 230]],
    "faint-exterior-spill": [[offset(51, 9) + 2, 6]],
    "contour-alpha": [[offset(19, 0) + 3, 254]],
    "interior-rgb": [[offset(20, 8), 230]],
    "wrong-hue": [[offset(19, 0) + 1, 1]],
    "outside-paint": [[offset(50, 50), 1]],
    "opaque-spill": [[offset(14, 0), 255], [offset(13, 1), 255], [offset(12, 2), 255]],
    "subthreshold-spill": [[offset(51, 9) + 2, 150]],
    "diffuse-loss": diffuseLoss,
    "shorter-bounds": Array.from({ length: 16 }, (_, index) => [offset(12 + index, 0), 0]),
    "thin-top-edge": Array.from({ length: 16 }, (_, index) => [offset(12 + index, 0), 0])
      .filter(([index]) => index !== offset(19, 0)),
  };
  for (const [lane, mutations] of Object.entries(lanes)) {
    const png = new PNG({ width: reference.width, height: reference.height });
    reference.data.copy(png.data);
    for (const [index, value] of mutations) png.data[index] = value;
    const folder = join(root, lane);
    mkdirSync(folder);
    writeFileSync(join(folder, id + ".png"), PNG.sync.write(png));
  }
  mkdirSync(join(root, "input"));
  writeFileSync(join(root, "input", id + ".rc"), Buffer.from([0]));

  const manifest = spawnSync(process.execPath, [command, "manifest", root], { encoding: "utf8" });
  assert.equal(manifest.status, 0, manifest.stderr);
  const targets = Object.keys(lanes).slice(1);
  const result = spawnSync(process.execPath, [command, "check", root, ...targets], { encoding: "utf8" });
  assert.equal(result.status, 1, result.stderr);
  for (const target of targets.slice(0, 2)) assert.match(result.stdout, new RegExp(`pass ${target}`));
  for (const target of targets.slice(2)) assert.match(result.stdout, new RegExp(`fail ${target}`));
  assert.match(result.stdout, /fail shorter-bounds.*Expected shape bounds/);
  assert.match(result.stdout, /fail thin-top-edge.*Shape contour intensity differs/);
  assert.match(result.stdout, /fail diffuse-loss.*Shape 1 coverage differs/);

  const cropped = new PNG({ width: 82, height: 60 });
  PNG.bitblt(reference, cropped, 0, 0, cropped.width, cropped.height, 0, 0);
  for (const lane of ["apple-swiftui", "contour-rgb"]) {
    writeFileSync(join(root, lane, id + ".png"), PNG.sync.write(cropped));
  }
  const crop = spawnSync(process.execPath, [command, "check", root, "contour-rgb"], { encoding: "utf8" });
  assert.equal(crop.status, 1, crop.stderr);
  assert.match(crop.stdout, /Shape fixture requires 92×84, rendered 82×60/);
});
