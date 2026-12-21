import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { afterEach, test } from "node:test";
import { fileURLToPath } from "node:url";

const script = fileURLToPath(new URL("./render-report.mjs", import.meta.url));
const roots = [];

afterEach(() => {
  for (const root of roots.splice(0)) fs.rmSync(root, { recursive: true, force: true });
});

function workspace() {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "rc-conformance-report-"));
  roots.push(root);
  return root;
}

/** One lane's results file, in the shape `:rc-conformance` writes. */
function writeResults(root, name, results, summary = {}) {
  const file = path.join(root, `${name}.json`);
  fs.writeFileSync(
    file,
    JSON.stringify({
      player: { name, version: "test" },
      corpus: { path: "/corpus", gold_count: results.length },
      summary: { passed: 0, failed: 0, errored: 0, skipped: 0, suspicious: 0, ...summary },
      results,
    }),
  );
  return `${name}=${file}`;
}

function gold(name, overrides = {}) {
  return {
    name,
    category: "layout",
    profile: "core",
    status: "PASS",
    suspicious: false,
    checks_total: 1,
    checks_failed: 0,
    diffs: [],
    observed: { initial: { tree: "a large blob that must not be archived" } },
    ...overrides,
  };
}

function frame(aaPixels, overrides = {}) {
  return { at: "initial", goldImageBase64: "image", rasterTolerance: 1, aaPixels, ...overrides };
}

function render(root, out, lanes, extra = []) {
  const result = spawnSync(
    process.execPath,
    [script, "--out", out, "--run-id", "2026-01-01", "--commit", "abc1234", ...extra, ...lanes],
    { encoding: "utf8" },
  );
  assert.equal(result.status, 0, result.stderr);
  return result;
}

test("separates the frames only the subject lane fails from the ones every lane fails", () => {
  const root = workspace();
  const out = path.join(root, "report");

  // `shared` disagrees on both lanes; `mine` only on the subject. That distinction is the whole
  // reason a reference lane exists, so it is the thing worth asserting.
  const subject = writeResults(root, "cmp", [
    gold("shared", { status: "FAIL", rasterComparisons: [frame(2)], diffs: [{ probe: "raster", at: "initial" }] }),
    gold("mine", { status: "FAIL", rasterComparisons: [frame(2)], diffs: [{ probe: "raster", at: "initial" }] }),
    gold("clean"),
  ]);
  const reference = writeResults(root, "typescript", [
    gold("shared", { status: "FAIL", rasterComparisons: [frame(2)], diffs: [{ probe: "raster", at: "initial" }] }),
    gold("mine", { rasterComparisons: [frame(1)] }),
    gold("clean"),
  ]);

  render(root, out, [subject, reference]);
  const run = fs.readFileSync(path.join(out, "runs", "2026-01-01", "README.md"), "utf8");

  assert.match(run, /\| `typescript` \| 1 \| 1 \|/);
  // Named, not just counted: a count of one is only actionable if the reader can see which one.
  assert.match(run, /- `mine` at `initial`/);
  assert.doesNotMatch(run, /- `shared` at `initial`/);
});

test("renders a lane whose job produced nothing as not measured rather than as a zero", () => {
  const root = workspace();
  const out = path.join(root, "report");
  const subject = writeResults(root, "cmp", [gold("only")]);

  render(root, out, [subject, `native-appkit=${path.join(root, "absent.json")}`]);
  const run = fs.readFileSync(path.join(out, "runs", "2026-01-01", "README.md"), "utf8");

  assert.match(run, /\| `native-appkit` \| — \| — \| — \| — \| \*not measured\* \|/);
  assert.equal(fs.existsSync(path.join(out, "runs", "2026-01-01", "native-appkit.summary.json")), false);
});

test("archives per-gold outcomes without the observation blobs", () => {
  const root = workspace();
  const out = path.join(root, "report");
  const subject = writeResults(root, "cmp", [
    gold("one", { status: "FAIL", diffs: [{ probe: "raster", at: "resize_1" }, { probe: "tree", at: "initial" }] }),
  ]);

  render(root, out, [subject]);
  const archived = JSON.parse(
    fs.readFileSync(path.join(out, "runs", "2026-01-01", "cmp.summary.json"), "utf8"),
  );

  assert.deepEqual(archived.results[0].diffs_by_probe, { raster: 1, tree: 1 });
  assert.deepEqual(archived.results[0].raster_failures, ["resize_1"]);
  // The blob is what makes a full results file 3 MB a lane; keeping it would put gigabytes on the
  // report branch inside a year.
  assert.equal("observed" in archived.results[0], false);
});

test("keeps one history row per lane per run, and replaces a re-run rather than duplicating it", () => {
  const root = workspace();
  const out = path.join(root, "report");
  const lanes = [writeResults(root, "cmp", [gold("a"), gold("b", { status: "FAIL" })])];

  render(root, out, lanes);
  render(root, out, lanes);
  const history = fs.readFileSync(path.join(out, "history.csv"), "utf8").trim().split("\n");

  assert.equal(history.length, 2, history.join("\n"));
  assert.match(history[1], /^2026-01-01,cmp,2,1,0,0,abc1234$/);
});

test("excludes suspicious golds from the rate instead of counting them as failures", () => {
  const root = workspace();
  const out = path.join(root, "report");
  const subject = writeResults(root, "cmp", [
    gold("good"),
    gold("disputed", { status: "SUSPICIOUS", suspicious: true }),
  ]);

  render(root, out, [subject]);
  const run = fs.readFileSync(path.join(out, "runs", "2026-01-01", "README.md"), "utf8");

  assert.match(run, /\| `cmp` \| 1 \/ 1 \| 100\.0% \|/);
  assert.match(run, /- `disputed`/);
});

test("a lane excluded from --reference cannot mask the subject's unique failures", () => {
  const root = workspace();

  // `mine` is a frame only the subject fails: the credible reference passes it. A lane that fails
  // everything would mark it shared, which is the whole reason the reference set is narrowable.
  const subject = writeResults(root, "cmp", [
    gold("mine", { status: "FAIL", rasterComparisons: [frame(2)], diffs: [{ probe: "raster", at: "initial" }] }),
  ]);
  const reference = writeResults(root, "typescript", [gold("mine", { rasterComparisons: [frame(1)] })]);
  const weak = writeResults(root, "native-appkit", [
    gold("mine", { status: "FAIL", rasterComparisons: [frame(2)], diffs: [{ probe: "raster", at: "initial" }] }),
  ]);

  const diluted = path.join(root, "diluted");
  render(root, diluted, [subject, reference, weak]);
  assert.match(
    fs.readFileSync(path.join(diluted, "README.md"), "utf8"),
    /passed by all selected references \| \*\*0\*\*/,
  );

  const narrowed = path.join(root, "narrowed");
  render(root, narrowed, [subject, reference, weak], ["--reference", "typescript"]);
  const index = fs.readFileSync(path.join(narrowed, "README.md"), "utf8");
  const run = fs.readFileSync(path.join(narrowed, "runs", "2026-01-01", "README.md"), "utf8");

  // The landing page and the run it links to must agree about the number both lead with.
  assert.match(index, /passed by all selected references \| \*\*1\*\*/);
  assert.match(run, /- `mine` at `initial`/);
  assert.match(run, /Scored above but not compared here: `native-appkit`/);
});

test("names the golds the reference reproduces and the subject does not", () => {
  const root = workspace();
  const out = path.join(root, "report");

  // The one row that is a work list. `ours` fails here and passes on the reference, so the
  // expectation cannot be blamed -- that is the finding. `disputed` is suspicious on both sides and
  // must not appear in any column.
  const subject = writeResults(root, "cmp", [
    gold("settled"),
    gold("ours", { status: "FAIL", diffs: [{ probe: "tree", at: "initial" }, { probe: "tree", at: "resize_0" }] }),
    gold("ahead"),
    gold("neither", { status: "FAIL", diffs: [{ probe: "raster", at: "initial" }] }),
    gold("disputed", { status: "SUSPICIOUS", suspicious: true }),
  ]);
  const reference = writeResults(root, "typescript", [
    gold("settled"),
    gold("ours"),
    gold("ahead", { status: "FAIL", diffs: [{ probe: "raster", at: "initial" }] }),
    gold("neither", { status: "FAIL", diffs: [{ probe: "raster", at: "initial" }] }),
    gold("disputed", { status: "SUSPICIOUS", suspicious: true }),
  ]);

  render(root, out, [subject, reference]);
  const run = fs.readFileSync(path.join(out, "runs", "2026-01-01", "README.md"), "utf8");

  assert.match(run, /\| both pass \| 1 \|/);
  assert.match(run, /\| only `typescript` passes \| \*\*1\*\* \|/);
  assert.match(run, /\| only `cmp` passes \| 1 \|/);
  assert.match(run, /\| both fail \| 1 \|/);
  // Named with its probes: "which gold" without "which probe" is not yet a bug report.
  assert.match(run, /- `ours` — tree ×2/);
  assert.doesNotMatch(run, /`disputed` — /);
});

test("separates a work list entry the runner cannot observe from one the player gets wrong", () => {
  const root = workspace();
  const out = path.join(root, "report");

  // Two golds the reference passes and the subject fails, for opposite reasons. `wrong` disagrees
  // about a value; `blind` fails only because this runner has no seam for the probe. Reporting them
  // together would put a lane gap on a list of player bugs.
  const subject = writeResults(root, "cmp", [
    gold("wrong", { status: "FAIL", diffs: [{ probe: "tree", at: "initial", property: "y" }] }),
    gold("blind", {
      status: "FAIL",
      diffs: [{ probe: "trace:branches", at: "initial", property: "PROBE_NOT_IMPLEMENTED" }],
    }),
  ]);
  const reference = writeResults(root, "typescript", [gold("wrong"), gold("blind")]);

  render(root, out, [subject, reference]);
  const run = fs.readFileSync(path.join(out, "runs", "2026-01-01", "README.md"), "utf8");

  assert.match(run, /\*\*Results to investigate \(1\)\*\*\n\n- `wrong` — tree ×1/);
  assert.match(run, /\*\*Missing or failed probes and steps \(1\)\*\*/);
  assert.match(run, /- `blind` — trace:branches ×1/);
});

// The Pages index, rendered by its sibling script. Only its one conditional link is tested here:
// the player comparison page is built by a separate job that may fail, and the index must neither
// lose the reports nor link a page that is not there.
const siteIndexScript = fileURLToPath(new URL("./render-site-index.mjs", import.meta.url));

function renderSiteIndex(out, lanes) {
  const result = spawnSync(process.execPath, [siteIndexScript, "--out", out, ...lanes], {
    encoding: "utf8",
  });
  assert.equal(result.status, 0, result.stderr);
  return fs.readFileSync(path.join(out, "index.html"), "utf8");
}

test("the site index links the player comparison only when it was staged", () => {
  const root = workspace();
  const lane = writeResults(root, "cmp", [gold("settled")]);

  const without = path.join(root, "without");
  fs.mkdirSync(without);
  assert.doesNotMatch(renderSiteIndex(without, [lane]), /href="compare\/"/);

  const staged = path.join(root, "staged");
  fs.mkdirSync(path.join(staged, "compare"), { recursive: true });
  fs.writeFileSync(path.join(staged, "compare", "index.html"), "<!doctype html>");
  assert.match(renderSiteIndex(staged, [lane]), /<a href="compare\/">Player comparison<\/a>/);
});

test("accounts for missing, skipped and disputed reference golds even with no overlap", () => {
  const root = workspace();
  const out = path.join(root, "report");
  const subject = writeResults(root, "cmp", [
    gold("new", { status: "FAIL", checks_total: 7, checks_failed: 4 }),
    gold("skipped", { status: "ERROR", checks_failed: 1 }),
    gold("disputed"),
    gold("unscored", { status: "SKIP" }),
  ]);
  const reference = writeResults(root, "typescript", [
    gold("disputed", { status: "SUSPICIOUS", suspicious: true }),
    gold("skipped", { status: "SKIP" }),
  ]);
  render(root, out, [subject, reference]);
  const run = fs.readFileSync(path.join(out, "runs", "2026-01-01", "README.md"), "utf8");
  assert.match(run, /\| `cmp` \| 1 \/ 3 \|/);
  assert.match(run, /no scored reference \| 3 \| 2 failed or errored, with 5 failed binding checks/);
  assert.match(run, /- `new` — FAIL/);
  assert.match(run, /- `skipped` — ERROR/);
  assert.doesNotMatch(run, /- `disputed` — /);
});

test("a missing or changed reference frame cannot prove a unique failure", () => {
  const root = workspace();
  const out = path.join(root, "report");
  const names = ["absent", "differentStep", "differentImage", "differentBudget", "noMetric"];
  const subject = writeResults(root, "cmp", names.map((name) => gold(name, {
    rasterComparisons: [frame(2)],
    diffs: [{ probe: "raster", at: "initial" }],
  })));
  const reference = writeResults(root, "typescript", [
    gold("differentStep", { rasterComparisons: [frame(0, { at: "later" })] }),
    gold("differentImage", { rasterComparisons: [frame(0, { goldImageBase64: "other" })] }),
    gold("differentBudget", { rasterComparisons: [frame(0, { rasterTolerance: 2 })] }),
    gold("noMetric", { rasterComparisons: [frame(null)] }),
  ]);
  render(root, out, [subject, reference]);
  const run = fs.readFileSync(path.join(out, "runs", "2026-01-01", "README.md"), "utf8");
  assert.match(run, /\| `typescript` \| 0 \| 0 \| 5 \|/);
  assert.match(fs.readFileSync(path.join(out, "README.md"), "utf8"), /passed by all selected references \| \*\*0\*\*/);
});

test("a missing subject cannot promote the reference to the subject", () => {
  const root = workspace();
  const out = path.join(root, "report");
  const reference = writeResults(root, "typescript", [gold("only")]);
  render(root, out, [`cmp=${path.join(root, "absent.json")}`, reference]);
  const run = fs.readFileSync(path.join(out, "runs", "2026-01-01", "README.md"), "utf8");
  assert.match(run, /\| `cmp` .*not measured/);
  assert.doesNotMatch(run, /`typescript` by subsystem/);
  assert.doesNotMatch(fs.readFileSync(path.join(out, "README.md"), "utf8"), /Core golds passed/);
});
