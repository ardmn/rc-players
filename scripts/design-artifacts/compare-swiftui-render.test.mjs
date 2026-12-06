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
