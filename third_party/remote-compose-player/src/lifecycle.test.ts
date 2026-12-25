import assert from 'node:assert/strict';
import { RcdPlayer } from './web/main';

// A controlled browser scheduler makes delayed repaint leaks deterministic.
const timers = new Map<number, () => void>();
const frames = new Map<number, FrameRequestCallback>();
let nextId = 1;
Object.assign(globalThis, {
    window: { devicePixelRatio: 1 },
    setTimeout: (callback: () => void) => { const id = nextId++; timers.set(id, callback); return id; },
    clearTimeout: (id: number) => timers.delete(id),
    requestAnimationFrame: (callback: FrameRequestCallback) => { const id = nextId++; frames.set(id, callback); return id; },
    cancelAnimationFrame: (id: number) => frames.delete(id),
});

function playerWithDelayedRepaint(): RcdPlayer {
    const context = { setTransform() {}, clearRect() {} };
    const player = new RcdPlayer({
        getContext: () => context, addEventListener() {}, removeEventListener() {},
        width: 100, height: 100,
    } as unknown as HTMLCanvasElement);
    // Exercise the real frame scheduler without depending on drawing or a DOM implementation.
    Object.assign(player, {
        document: { paint() {}, needsMeasure: () => false, needsRepaint: () => 100, repaintsOnlyForTime: () => false },
        remoteContext: { setAnimationTime() {} },
        paintContext: { reset() {}, clearNeedsRepaint() {}, destroy() {} },
    });
    player.setTheme('light');
    const [id, callback] = frames.entries().next().value!;
    frames.delete(id);
    callback(0);
    assert.equal(timers.size, 1, 'the document requests one delayed repaint');
    return player;
}

for (const action of ['stop', 'pause', 'destroy'] as const) {
    const player = playerWithDelayedRepaint();
    player[action]();
    assert.equal(timers.size, 0, `${action} must cancel the delayed repaint`);
    assert.equal(frames.size, 0, `${action} must leave no scheduled frame`);
}

const player = playerWithDelayedRepaint();
player.repaint();
assert.equal(timers.size, 1, 'an explicit repaint must replace the old delay');
player.setTheme('dark');
assert.equal(timers.size, 0, 'an interaction replaces the delayed repaint');
assert.equal(frames.size, 1, 'an interaction schedules one immediate frame');
player.stop();
assert.equal(timers.size + frames.size, 0);

const delayedPlayer = playerWithDelayedRepaint();
const [id, callback] = timers.entries().next().value!;
timers.delete(id);
callback();
assert.equal(frames.size, 1, 'the delay schedules exactly one animation frame');
delayedPlayer.stop();
assert.equal(timers.size + frames.size, 0);
console.log('delayed repaints cancel on stop, pause, destroy and explicit repaint');

// A held player draws once for any number of changes, however the holds nest.
{
    const held = playerWithDelayedRepaint();
    held.stop();
    let paints = 0;
    let unsettled = 0;
    Object.assign(held, {
        document: {
            paint() { paints++; if (unsettled > 0) unsettled--; },
            needsMeasure: () => unsettled > 0, needsRepaint: () => -1, getRootLayoutComponent: () => null,
        },
    });
    const outer = held.holdFrames();
    const inner = held.holdFrames();
    for (let i = 0; i < 20; i++) held.repaint();
    inner();
    inner();
    assert.equal(paints, 0, 'nothing draws while a hold is open, and a second release is ignored');
    outer();
    assert.ok(paints >= 1 && paints <= 2, `20 changes draw once, plus one check: ${paints}`);

    held.holdFrames()();
    assert.ok(paints <= 2, 'a hold nothing asked to draw in draws nothing');

    paints = 0;
    unsettled = 3;
    held.repaint();
    while (frames.size > 0) {
        const [next, run] = frames.entries().next().value!;
        frames.delete(next);
        run(0);
    }
    assert.equal(paints, 3, 'a paint that changed the layout is followed by another');

    paints = 0;
    Object.assign(held, { document: { paint() { paints++; }, needsMeasure: () => true, needsRepaint: () => -1 } });
    held.repaint();
    while (frames.size > 0) {
        const [next, run] = frames.entries().next().value!;
        frames.delete(next);
        run(0);
    }
    assert.ok(paints <= 6, 'a document that never settles stops asking');

    paints = 0;
    const release = held.holdFrames();
    held.repaint();
    held.destroy();
    release();
    assert.equal(paints, 0, 'a player destroyed while held draws nothing');
}
console.log('held frames draw once, and a changed layout is drawn again');
