#!/usr/bin/env node
import { existsSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { PNG } from "pngjs";

const referenceLane = "apple-swiftui";
const pngSuffix = ".png";

function capture(root, lane, id) {
  return PNG.sync.read(readFileSync(join(root, lane, id + pngSuffix)));
}

function createManifest(root) {
  const entries = readdirSync(join(root, referenceLane))
    .filter((name) => name.endsWith(pngSuffix))
    .sort()
    .map((name) => {
      const id = name.slice(0, -pngSuffix.length);
      assertIdentifier(id);
      const { width, height } = capture(root, referenceLane, id);
      readFileSync(join(root, "input", id + ".rc"));
      return { id, width, height, density: 1 };
    });
  if (entries.length === 0) throw new Error("No SwiftUI reference captures");
  writeFileSync(join(root, "input", "manifest.json"), JSON.stringify(entries, null, 2) + "\n");
}

function assertIdentifier(name) {
  if (!/^[a-z][a-z0-9-]*$/.test(name)) throw new Error(`Invalid render identifier: ${name}`);
}

// The fixtures use red and blue marks to distinguish drawing and graphics state.
function markAt(png, offset, minimumAlpha = 150) {
  const red = png.data[offset];
  const green = png.data[offset + 1];
  const blue = png.data[offset + 2];
  const alpha = png.data[offset + 3];
  if (alpha < minimumAlpha || green > 100) return 0;
  if (red > 150 && blue < 100) return 1;
  if (blue > 150 && red < 100) return 2;
  return 0;
}

function isAntialiasedEdge(apple, remote, offset, mark) {
  const fractional = (alpha) => alpha > 0 && alpha < 255;
  if (!fractional(apple.data[offset + 3]) && !fractional(remote.data[offset + 3])) return false;
  if (markAt(apple, offset, 1) !== markAt(remote, offset, 1)) return false;
  const x = offset / 4 % apple.width;
  const y = Math.floor(offset / 4 / apple.width);
  for (let nextY = Math.max(0, y - 1); nextY <= Math.min(apple.height - 1, y + 1); nextY++) {
    for (let nextX = Math.max(0, x - 1); nextX <= Math.min(apple.width - 1, x + 1); nextX++) {
      if (nextX === x && nextY === y) continue;
      const next = 4 * (nextY * apple.width + nextX);
      if (markAt(apple, next) === mark && markAt(remote, next) === mark) return true;
    }
  }
  return false;
}

function isSolidInterior(png, offset, mark) {
  const x = offset / 4 % png.width;
  const y = Math.floor(offset / 4 / png.width);
  if (x === 0 || y === 0 || x === png.width - 1 || y === png.height - 1) return false;
  for (const next of [offset - 4, offset + 4, offset - 4 * png.width, offset + 4 * png.width]) {
    if (png.data[next + 3] !== 255 || markAt(png, next) !== mark) return false;
  }
  return true;
}

function hasUnmarkedPaint(png, offset, mark) {
  if (mark || png.data[offset + 3] === 0) return false;
  // A transparent capture and a white browser backdrop display identically for these fixtures.
  return png.data[offset] !== 255 || png.data[offset + 1] !== 255 || png.data[offset + 2] !== 255;
}

function measureShapeFactories(png) {
  if (png.width !== 92 || png.height !== 84) {
    throw new Error(`Shape fixture requires 92×84, rendered ${png.width}×${png.height}`);
  }
  const shapes = [
    { channel: 0, x: 12, y: 0, width: 16, height: 16 },
    { channel: 2, x: 52, y: 0, width: 30, height: 22 },
    { channel: 0, x: 0, y: 42, width: 16, height: 16 },
    { channel: 2, x: 28, y: 30, width: 22, height: 30 },
  ];
  const maxExteriorIntensity = 8;
  const minCoveredIntensity = 211;
  const bounds = shapes.map(() => [Infinity, Infinity, -Infinity, -Infinity]);
  const coverage = shapes.map(() => 0);
  for (let y = 0; y < png.height; y++) {
    for (let x = 0; x < png.width; x++) {
      const offset = 4 * (y * png.width + x);
      const inside = (shape, margin) => {
        const rx = shape.width / 2;
        const ry = shape.height / 2;
        // Nearest or farthest point of the square footprint; 0.5 means one physical pixel.
        const dx = Math.max(0, Math.abs(x + 0.5 - shape.x - rx) - margin);
        const dy = Math.max(0, Math.abs(y + 0.5 - shape.y - ry) - margin);
        return Math.hypot(dx / rx, dy / ry) <= 1;
      };
      const index = shapes.findIndex((shape) => inside(shape, 1));
      const shape = shapes[index];
      const [red, green, blue, alpha] = png.data.subarray(offset, offset + 4);
      const intensity = !shape ? 0 : shape.channel === 0 ? red : blue;
      if (alpha !== 255 || green !== 0 || red + blue !== intensity ||
          (shape && ((inside(shape, -1) && intensity !== 255) ||
                     (inside(shape, -0.5) && intensity < minCoveredIntensity) ||
                     (!inside(shape, 0.5) && intensity > maxExteriorIntensity)))) {
        throw new Error(`Unexpected shape color or opacity at (${x}, ${y})`);
      }
      if (shape) coverage[index] += intensity;
      if (intensity > 150) {
        const box = bounds[index];
        box[0] = Math.min(box[0], x);
        box[1] = Math.min(box[1], y);
        box[2] = Math.max(box[2], x);
        box[3] = Math.max(box[3], y);
      }
    }
  }
  for (const [index, { x, y, width, height }] of shapes.entries()) {
    const expected = [x, y, x + width - 1, y + height - 1];
    if (bounds[index].some((value, edge) => value !== expected[edge])) {
      throw new Error(`Expected shape bounds ${expected}, rendered ${bounds[index]}`);
    }
  }
  return coverage;
}

function checkShapeFactories(apple, remote) {
  const expectedCoverage = measureShapeFactories(apple);
  const actualCoverage = measureShapeFactories(remote);
  // Measured across all 13 backends: exterior spill ≤6, fully covered edge intensity ≥211,
  // paired contour difference ≤96 and per-shape intensity sum difference ≤5.24%.
  const maxContourDifference = 96;
  const maxCoverageDifference = 0.06;
  for (let offset = 0; offset < apple.data.length; offset += 4) {
    const expected = apple.data[offset] + apple.data[offset + 2];
    const actual = remote.data[offset] + remote.data[offset + 2];
    if (Math.abs(expected - actual) > maxContourDifference) {
      const x = (offset / 4) % apple.width;
      const y = Math.floor(offset / 4 / apple.width);
      throw new Error(`Shape contour intensity differs at (${x}, ${y}): ${expected} vs ${actual}`);
    }
  }
  for (const [index, expected] of expectedCoverage.entries()) {
    const difference = Math.abs(expected - actualCoverage[index]) / expected;
    if (difference > maxCoverageDifference) {
      throw new Error(`Shape ${index + 1} coverage differs by ${(difference * 100).toFixed(1)}%`);
    }
  }
}

function compareMasks(apple, remote, id) {
  if (id === "shape-factories") {
    checkShapeFactories(apple, remote);
    return 0;
  }
  if (apple.width !== remote.width || apple.height !== remote.height) {
    throw new Error(`Expected ${apple.width}×${apple.height}, rendered ${remote.width}×${remote.height}`);
  }
  let differentPixels = 0;
  let differentColors = 0;
  let alphaDifferencePixels = 0;
  let referenceMarks = 0;
  for (let offset = 0; offset < apple.data.length; offset += 4) {
    const reference = markAt(apple, offset);
    const actual = markAt(remote, offset);
    const referenceHue = markAt(apple, offset, 1);
    const actualHue = markAt(remote, offset, 1);
    if (reference !== 0) referenceMarks++;
    if (apple.data[offset + 3] !== remote.data[offset + 3] &&
        (referenceHue || actualHue)) alphaDifferencePixels++;
    if (hasUnmarkedPaint(apple, offset, referenceHue) !== hasUnmarkedPaint(remote, offset, actualHue)) {
      differentPixels++;
      continue;
    }
    if (!reference && !actual) continue;
    if (reference !== actual) {
      if (!isAntialiasedEdge(apple, remote, offset, reference || actual)) differentPixels++;
    } else if (apple.data[offset + 3] === 255 && remote.data[offset + 3] === 255) {
      if (apple.data[offset] !== remote.data[offset] ||
          apple.data[offset + 1] !== remote.data[offset + 1] ||
          apple.data[offset + 2] !== remote.data[offset + 2]) differentColors++;
    } else if (apple.data[offset + 3] === 255 && isSolidInterior(apple, offset, reference)) {
      differentPixels++;
    }
  }
  if (referenceMarks === 0) throw new Error("SwiftUI reference is missing red and blue marks");
  if (differentPixels > 0) throw new Error(`${differentPixels} marked pixels differ`);
  if (differentColors > 0) throw new Error(`${differentColors} opaque mark pixels have different colors`);
  return alphaDifferencePixels;
}

function check(root, lanes) {
  const manifest = JSON.parse(readFileSync(join(root, "input", "manifest.json"), "utf8"));
  if (manifest.length === 0) throw new Error("No SwiftUI fixtures selected");
  const results = [];
  for (const lane of lanes) {
    assertIdentifier(lane);
    if (lane === referenceLane) throw new Error("Select a playback backend to compare against SwiftUI");
    const directory = join(root, lane);
    const rendered = new Set(existsSync(directory) ? readdirSync(directory) : []);
    for (const { id } of manifest) {
      assertIdentifier(id);
      try {
        for (const suffix of [".error", ".unsupported"]) {
          if (rendered.has(id + suffix)) {
            throw new Error(readFileSync(join(root, lane, id + suffix), "utf8").trim());
          }
        }
        const alphaDifferencePixels = compareMasks(
          capture(root, referenceLane, id), capture(root, lane, id), id,
        );
        results.push({ lane, id, status: "pass", alphaDifferencePixels });
      } catch (error) {
        results.push({ lane, id, status: "fail", reason: error.message });
      }
    }
  }
  writeFileSync(join(root, "swiftui-parity-results.json"), JSON.stringify(results, null, 2) + "\n");
  for (const { lane, id, status, reason, alphaDifferencePixels } of results) {
    const detail = reason || (alphaDifferencePixels ? `${alphaDifferencePixels} alpha samples differ` : "");
    console.log(`${status} ${lane}/${id}${detail ? ` (${detail})` : ""}`);
  }
  if (results.some(({ status }) => status === "fail")) process.exitCode = 1;
}

const [command, root, ...lanes] = process.argv.slice(2);
try {
  if (command === "manifest" && root && lanes.length === 0) createManifest(root);
  else if (command === "check" && root && lanes.length > 0) check(root, lanes);
  else throw new Error("Usage: compare-swiftui-render.mjs manifest ROOT | check ROOT BACKEND...");
} catch (error) {
  console.error(error.message);
  process.exitCode = 1;
}
