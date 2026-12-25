import assert from 'node:assert/strict';
import { layerMatrix, projectLayer } from './web/LayerProjection';
import type { LayerTurn } from './web/LayerProjection';

// A layer turned about x or y: Canvas2D has no perspective, and used to draw it flat (a garage door
// tilted 86 degrees open was drawn shut). The numbers are RenderNode's, as rc-player-edit has them.
const flat: LayerTurn = {
    scaleX: 1, scaleY: 1, rotationX: 0, rotationY: 0, rotationZ: 0,
    translationX: 0, translationY: 0, pivotX: 50, pivotY: 0, cameraDistance: 8,
};
const seen = (turn: LayerTurn, x: number, y: number) => {
    const m = layerMatrix(turn);
    const w = m[6] * x + m[7] * y + m[8];
    return [(m[0] * x + m[1] * y + m[2]) / w, (m[3] * x + m[4] * y + m[5]) / w];
};
const near = (actual: number[], expected: number[], message: string) =>
    actual.forEach((v, i) => assert.ok(Math.abs(v - expected[i]) < 1e-6, `${message}: ${actual} for ${expected}`));

near(seen({ ...flat, translationX: 3, translationY: 4, scaleX: 2 }, 60, 10), [73, 14], 'scaled and moved');
near(seen({ ...flat, rotationZ: 90 }, 60, 0), [50, 10], 'turned in its own plane');
// 60 degrees about its top edge: half as tall, and nearer the camera (576 px away) at the bottom.
const w = 1 - (100 * Math.sin(Math.PI / 3)) / 576;
near(seen({ ...flat, rotationX: 60 }, 100, 100), [50 + 50 / w, 50 / w], 'tilted open');
near(seen({ ...flat, rotationX: 60 }, 100, 0), [100, 0], 'its hinge stays');

// Every draw a canvas would get, in the layer's own pixels.
type Draw = { source: number[]; target: number[] };
function draws(turn: LayerTurn, width = 100, height = 100) {
    const list: Draw[] = [];
    const image = projectLayer('layer', width, height, turn, ((cw: number, ch: number) => ({
        canvas: { width: cw, height: ch },
        drawImage: (_: unknown, ...n: number[]) => list.push({ source: n.slice(0, 4), target: n.slice(4) }),
    })) as any);
    return { image, list };
}

const tilted = draws({ ...flat, rotationX: 60 });
const covered = tilted.list.reduce((sum, d) => sum + d.target[3], 0);
assert.ok(Math.abs(covered - 50 / w) < 1e-6, `the rows add up to the tilted height, not ${covered}`);
assert.ok(Math.abs(tilted.list.reduce((sum, d) => sum + d.source[3], 0) - 100) < 1e-6, 'all of the layer is drawn');
assert.ok(tilted.list.at(-1)!.target[2] > tilted.list[0].target[2], 'wider where it is nearer');
assert.ok(tilted.image!.left < 0, 'it reaches past its own edge');

const swung = draws({ ...flat, pivotX: 0, pivotY: 50, rotationY: -60 });
assert.ok(Math.abs(swung.list.reduce((sum, d) => sum + d.source[2], 0) - 100) < 1e-6, 'columns, about y');
assert.ok(swung.list.at(-1)!.target[3] > swung.list[0].target[3], 'taller where it is nearer');

assert.equal(draws({ ...flat, rotationX: 90 }).image, null, 'edge on, there is nothing to see');
assert.equal(draws({ ...flat, rotationX: Number.NaN }).image, null, 'no number, no picture');
// Taller than the camera is far: only what is in front of the camera, and a bounded image.
const close = draws({ ...flat, rotationX: 60 }, 100, 5000);
assert.ok(close.image!.canvas.height <= 15000 && close.list.every((d) => d.target.every(Number.isFinite)));

// Moved far from where it was laid out, a layer is the same picture in another place.
const still = draws({ ...flat, rotationX: 10 });
const moved = draws({ ...flat, rotationX: 10, translationX: 250, translationY: -300.5 });
assert.deepEqual(moved.list, still.list, 'all of a moved layer is drawn');
near([moved.image!.left, moved.image!.top], [still.image!.left + 250, still.image!.top - 300.5], 'and moved');

// Turned in its own plane too, a wide layer stands tall: none of it is cut off.
let pixels = [0, 0];
const upended: LayerTurn = { ...flat, pivotX: 100, pivotY: 10, rotationZ: 90, rotationX: 10 };
const tall = projectLayer(
    { getContext: () => ({ getImageData: () => ({ data: new Uint8ClampedArray(200 * 20 * 4) }) }) }, 200, 20, upended,
    ((cw: number, ch: number) => ({
        canvas: { width: cw, height: ch },
        createImageData: (iw: number, ih: number) => ({ data: new Uint8ClampedArray(iw * ih * 4) }),
        putImageData: () => { pixels = [cw, ch]; },
    })) as any,
)!;
const ends = [seen(upended, 0, 10)[1], seen(upended, 200, 10)[1]];
assert.ok(tall.top <= Math.min(...ends) && tall.top + pixels[1] >= Math.max(...ends), `${tall.top} + ${pixels} for ${ends}`);
