// Replays every edit-stream scenario with `:rc-player-edit-stream-js`'s Wasm build, as a page does,
// and checks each document comes out byte for byte as the server derived it.
//
//   ./gradlew :rc-player-edit:jvmTest --tests '*RcEditStreamBrowserFixturesTest' \
//     :rc-player-edit-stream-js:wasmEditsDist
//   node --test scripts/rc-edit-stream/replay.test.mjs
//
// RC_EDITS_DIST and RC_EDIT_FIXTURES override the two build directories.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { pathToFileURL } from "node:url";

const root = resolve(import.meta.dirname, "../..");
const dist =
  process.env.RC_EDITS_DIST ?? join(root, "rc-player/edit-stream-js/build/wasmEditsDist");
const fixtures =
  process.env.RC_EDIT_FIXTURES ?? join(root, "rc-player/edit/build/edit-stream-fixtures");

const edits = await import(pathToFileURL(join(dist, "rcEdits.mjs")).href);

const frames = (dir) =>
  readdirSync(dir)
    .filter((f) => f.endsWith(".rc"))
    .map((f) => Number(f.slice(0, -3)))
    .sort((a, b) => a - b);

const scenarios = readdirSync(fixtures);

test("there are scenarios to replay", () => {
  assert.ok(scenarios.length >= 5, `${scenarios.length} scenarios in ${fixtures}`);
});

for (const scenario of scenarios) {
  test(`${scenario} replays to exactly each next document`, () => {
    const dir = join(fixtures, scenario);
    let editBytes = 0;
    let documentBytes = 0;
    let micros = 0;
    for (const frame of frames(dir)) {
      const list = new Uint8Array(readFileSync(join(dir, `${frame}.edits`)));
      const expected = new Uint8Array(readFileSync(join(dir, `${frame}.rc`)));
      const started = process.hrtime.bigint();
      const next = edits.rcEditsApply(scenario, list);
      micros += Number(process.hrtime.bigint() - started) / 1000;
      assert.notEqual(next, null, `${scenario}/${frame}: ${edits.rcEditsLastError()}`);
      assert.deepEqual(next, expected, `${scenario}/${frame}`);
      if (frame > 0) {
        editBytes += list.length;
        documentBytes += expected.length;
      }
    }
    edits.rcEditsClose(scenario);
    const n = frames(dir).length;
    console.log(
      `${scenario}: ${n} frames, ${editBytes} edit bytes for ${documentBytes} document bytes, ` +
        `${(micros / n).toFixed(1)} µs a frame`,
    );
  });
}

test("edits for the wrong document fail and need a whole one next", () => {
  const [first, second] = scenarios;
  const one = (s, f) => new Uint8Array(readFileSync(join(fixtures, s, `${f}.edits`)));
  assert.notEqual(edits.rcEditsApply("wrong", one(first, 0)), null);
  assert.equal(edits.rcEditsApply("wrong", one(second, 1)), null);
  assert.match(edits.rcEditsLastError(), /.+/);
  // The stream was dropped: further edits fail until a whole document arrives.
  assert.equal(edits.rcEditsApply("wrong", one(first, 1)), null);
  assert.notEqual(edits.rcEditsApply("wrong", one(first, 0)), null);
  assert.notEqual(edits.rcEditsApply("wrong", one(first, 1)), null);
  assert.equal(edits.rcEditsLastError(), null);
  edits.rcEditsClose("wrong");
});

test("edits before any document fail", () => {
  const list = new Uint8Array(readFileSync(join(fixtures, scenarios[0], "1.edits")));
  assert.equal(edits.rcEditsApply("fresh", list), null);
  assert.match(edits.rcEditsLastError(), /no document/);
});
