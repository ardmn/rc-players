import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { afterEach, test } from "node:test";
import { fileURLToPath } from "node:url";
import { EXEMPT_KINDS, classifyResult, loadPushback, scoreLane } from "./pushback.mjs";

const here = path.dirname(fileURLToPath(import.meta.url));
const dataFile = path.join(here, "../../docs/design/conformance-pushback.json");
const roots = [];

afterEach(() => {
  for (const root of roots.splice(0)) fs.rmSync(root, { recursive: true, force: true });
});

function workspace() {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "rc-pushback-"));
  roots.push(root);
  return root;
}

const PUSHBACK = {
  players: ["p"],
  kinds: {
    pushback: { label: "Pushback", toggle: "Ignore pushback", intro: "" },
    accepted: { label: "Accepted", toggle: "Ignore accepted", intro: "" },
    gap: { label: "Gaps", intro: "" },
  },
  entries: [
    { id: "whole", kind: "pushback", title: "t", exempt: [{ players: ["*"], golds: ["bad_*"] }] },
    {
      id: "names",
      kind: "pushback",
      title: "t",
      exempt: [{ players: ["*"], golds: ["*"], probes: ["ops:present"], targets: ["TsOnly*"] }],
    },
    {
      id: "pixels",
      kind: "accepted",
      title: "t",
      exempt: [{ players: ["p"], golds: ["lean_box"], probes: ["tree"], at: ["initial"] }],
    },
    { id: "other", kind: "accepted", title: "t", exempt: [{ players: ["q"], golds: ["mine"] }] },
  ],
};

const diff = (at, probe, target) => ({ at, probe, target, property: "x", expected: 1, actual: 2 });
const result = (name, status, diffs, extra = {}) => ({
  name,
  category: "layout",
  profile: "core",
  status,
  diffs,
  ...extra,
});
const golds = new Map([["lean_box", { advisory: new Set(["initial\u0000raster"]) }]]);
const classify = (r, kinds, player = "p") =>
  classifyResult(r, { pushback: PUSHBACK, golds, player, kinds });

test("the data file is well formed", () => {
  const data = loadPushback(dataFile);
  const ids = new Set();
  for (const kind of EXEMPT_KINDS)
    assert.ok(data.kinds[kind]?.toggle, `${kind} needs a toggle label`);
  for (const entry of data.entries) {
    assert.ok(!ids.has(entry.id), `duplicate id ${entry.id}`);
    ids.add(entry.id);
    assert.ok(data.kinds[entry.kind], `${entry.id}: unknown kind ${entry.kind}`);
    assert.ok(entry.title, `${entry.id}: no title`);
    if (entry.exempt) {
      assert.ok(EXEMPT_KINDS.includes(entry.kind), `${entry.id}: a ${entry.kind} cannot exempt`);
      for (const m of entry.exempt) {
        assert.ok(Array.isArray(m.players) && m.players.length, `${entry.id}: players`);
        assert.ok(Array.isArray(m.golds) && m.golds.length, `${entry.id}: golds`);
        for (const p of m.players)
          assert.ok(p === "*" || data.players.includes(p), `${entry.id}: ${p}`);
      }
    }
  }
});

test("a gold-wide entry sets a gold aside whatever it fails, errors included", () => {
  const r = result("bad_doc", "ERROR", []);
  assert.deepEqual(classify(r, ["pushback"]), { exempt: true, reasons: ["whole"], open: [] });
  assert.equal(classify(r, ["accepted"]).exempt, false);
});

test("one failure nothing explains keeps the gold failing", () => {
  const r = result("lean_box", "FAIL", [diff("initial", "tree"), diff("step_1", "tree")]);
  const c = classify(r, ["accepted"]);
  assert.equal(c.exempt, false);
  assert.deepEqual(c.reasons, ["pixels"]);
  assert.deepEqual(c.open, ["step_1 tree"]);
});

test("advisory checks are not counted against a gold", () => {
  const r = result("lean_box", "FAIL", [diff("initial", "tree"), diff("initial", "raster")]);
  assert.equal(classify(r, ["accepted"]).exempt, true);
});

test("entries apply only to the players they name", () => {
  const r = result("mine", "FAIL", [diff("initial", "tree")]);
  assert.equal(classify(r, ["accepted"], "p").exempt, false);
  assert.equal(classify(r, ["accepted"], "q").exempt, true);
});

test("a check-level entry matches its targets by prefix, and needs a diff to match", () => {
  const ts = result("g", "FAIL", [diff("initial", "ops:present", "TsOnlyModifier")]);
  const ours = result("g", "FAIL", [diff("initial", "ops:present", "BoxLayout")]);
  assert.equal(classify(ts, ["pushback"]).exempt, true);
  assert.equal(classify(ours, ["pushback"]).exempt, false);
  // An error with no gold-wide entry is ours, even if a check-level entry would match the gold.
  assert.equal(classify(result("g", "ERROR", []), ["pushback"]).exempt, false);
});

test("scoreLane counts every mode, and the core profile leaves suspicious golds out", () => {
  const lane = scoreLane(
    {
      results: [
        result("ok", "PASS", []),
        result("bad_doc", "FAIL", [diff("initial", "tree")]),
        result("lean_box", "FAIL", [diff("initial", "tree")]),
        result("ours", "FAIL", [diff("initial", "tree")]),
        result("odd", "PASS", [], { suspicious: true }),
        result("ext", "FAIL", [diff("initial", "tree")], { profile: "extended" }),
      ],
    },
    { pushback: PUSHBACK, golds, player: "p" },
  );
  const core = Object.fromEntries(
    Object.entries(lane.scores).map(([k, s]) => [k, `${s.corePassed}/${s.coreTotal}`]),
  );
  assert.deepEqual(core, {
    raw: "1/4",
    pushback: "2/4",
    accepted: "2/4",
    "pushback,accepted": "3/4",
  });
  assert.equal(lane.scores["pushback,accepted"].allPassed, 4);
  assert.equal(lane.scores["pushback,accepted"].allTotal, 6);
  assert.deepEqual(lane.scores.accepted.byCategory.layout, { passed: 3, total: 6 });
});

test("the site gets the toggles, the pushback page, and annotated audit pages", () => {
  const root = workspace();
  const site = path.join(root, "site");
  const spec = path.join(root, "spec");
  fs.mkdirSync(path.join(spec, "gold", "layout"), { recursive: true });
  fs.writeFileSync(
    path.join(spec, "gold", "layout", "lean_box.gold.json"),
    JSON.stringify({
      name: "lean_box",
      checks: [{ at: "initial", probe: "raster", advisory: true }],
    }),
  );
  const pushbackFile = path.join(root, "pushback.json");
  fs.writeFileSync(pushbackFile, JSON.stringify(PUSHBACK));
  const resultsFile = path.join(root, "p.json");
  fs.writeFileSync(
    resultsFile,
    JSON.stringify({
      player: { name: "p", version: "1" },
      summary: {},
      results: [result("ok", "PASS", []), result("lean_box", "FAIL", [diff("initial", "tree")])],
    }),
  );
  fs.mkdirSync(path.join(site, "p"), { recursive: true });
  const page =
    '<html><head><title>x</title></head><body><div class="recap-kpi-val">50.0%</div></body></html>';
  fs.writeFileSync(path.join(site, "p", "conformance-audit.html"), page);

  const index = spawnSync(
    process.execPath,
    [
      path.join(here, "render-site-index.mjs"),
      "--out",
      site,
      "--pushback",
      pushbackFile,
      "--golds",
      spec,
      `p=${resultsFile}`,
    ],
    { encoding: "utf8" },
  );
  assert.equal(index.status, 0, index.stderr);
  const html = fs.readFileSync(path.join(site, "index.html"), "utf8");
  assert.match(html, /data-rc-exempt="pushback"/);
  assert.match(html, /data-modes='[^']*&quot;pushback,accepted&quot;:\[2,2,1\]/);
  assert.match(html, /<b>1<\/b><span class="of"> \/ 2<\/span>/, "the raw score is what prints");
  const pushbackPage = fs.readFileSync(path.join(site, "pushback", "index.html"), "utf8");
  assert.match(pushbackPage, /id="pixels"/);
  assert.match(pushbackPage, /test-inspector\.html\?test=lean_box/);

  const annotate = () =>
    spawnSync(
      process.execPath,
      [
        path.join(here, "annotate-audit-pages.mjs"),
        "--site",
        site,
        "--pushback",
        pushbackFile,
        "p",
      ],
      { encoding: "utf8" },
    );
  assert.equal(annotate().status, 0);
  assert.equal(annotate().status, 0, "a second run leaves the page alone");
  const audit = fs.readFileSync(path.join(site, "p", "conformance-audit.html"), "utf8");
  assert.equal(audit.match(/rc-players pushback annotations/g).length, 1);
  assert.match(audit, /<head>\s*<script>window\.rcExemptFromUrl/);
  assert.ok(audit.indexOf("rc-players pushback annotations") < audit.indexOf("</body>"));
});
