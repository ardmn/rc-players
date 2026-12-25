import assert from 'node:assert/strict';
import { SpringStopEngine } from './core/operations/utilities/easing/SpringStopEngine';
import { FloatExpression } from './core/operations/FloatExpression';
import { PaddingModifier } from './core/operations/layout/modifiers/ModifierOperations';
import { floatToRawIntBits } from './core/operations/Utils';

const TARGET = 50;
const RESULT = 60;
// A variable reference is its id in a NaN.
const variable = (id: number) => 0xff800000 | id;

function player() {
    const floats = new Map<number, number>([[TARGET, 0]]);
    const state = { time: 0, repaint: false, animated: true, measures: 0 };
    const context = {
        getAnimationTime: () => state.time,
        isAnimationEnabled: () => state.animated,
        getFloat: (id: number) => floats.get(id) ?? 0,
        loadFloat: (id: number, value: number) => { floats.set(id, value); },
        needsRepaint: () => { state.repaint = true; },
        getCollectionsAccess: () => null,
        getDensityBehavior: () => 0,
        getDocument: () => ({ invalidateMeasure: () => { state.measures++; } }),
    } as any;
    // A Material switch's thumb: stiffness 900, damping 60, at rest within 0.001.
    const spring = new FloatExpression(RESULT, new Int32Array([variable(TARGET)]),
        new Float32Array([0, 900, 60, 0.001, 0]));
    const frame = (time: number) => {
        state.time = time;
        state.repaint = false;
        spring.apply(context);
        return floats.get(RESULT)!;
    };
    const target = (value: number, time: number) => {
        state.time = time;
        floats.set(TARGET, value);
        spring.updateVariables(context);
    };
    return { state, context, floats, frame, target };
}

{
    const { frame, target, state } = player();
    target(1, 0);
    assert.equal(frame(0), 1, 'a spring starts at rest on its first value');
    assert.equal(state.repaint, true, 'and what reads it is drawn');
    frame(0.016);
    assert.equal(state.repaint, false, 'then asks for no more frames');
}
{
    const { frame, target, state } = player();
    target(0, 0);
    frame(0);
    frame(0.016);
    // At rest for a minute, then switched on.
    target(1, 60);
    let last = frame(60);
    assert.equal(last, 0, 'it starts from where it was, whatever the wait');
    let time = 60;
    do {
        time += 0.016;
        const value = frame(time);
        assert(value >= last && value <= 1.001, `it moves steadily to its target, not to ${value}`);
        last = value;
    } while (state.repaint && time < 62);
    assert.equal(last, 1, 'and stops on it');
}
{
    const { frame, target } = player();
    target(0, 0);
    frame(0);
    target(1, 1);
    frame(1.016);
    // The page was in the background for five minutes with the thumb half way.
    assert.equal(frame(300), 1, 'a long frame settles the spring');
}
{
    const { frame, target, state } = player();
    target(0, 0);
    frame(0);
    state.animated = false;
    target(1, 1);
    assert.equal(frame(1), 1);
    state.animated = true;
    assert.equal(frame(1.016), 1, 'animation turned back on does not replay what was skipped');
}
{
    const { context, floats, state } = player();
    const zero = floatToRawIntBits(0);
    const padding = new PaddingModifier(variable(RESULT), zero, zero, zero);
    floats.set(RESULT, 12);
    padding.updateVariables(context);
    assert.equal(state.measures, 1, 'a changed padding is measured again');
    padding.updateVariables(context);
    assert.equal(state.measures, 1, 'the same padding is not');
}
for (const damping of [1000, 100_000]) {
    const spring = new SpringStopEngine([0, 100, damping, 0.001, 0]);
    spring.settleAt(0, 0);
    spring.retarget(1, 0);
    let last = 0;
    for (let frame = 1; frame <= 60; frame++) {
        const value = spring.get(frame / 60);
        assert(value >= last && value < 1, `damping ${damping} creeps to its target, not to ${value}`);
        last = value;
    }
}
console.log('springs settle, and a moved padding is measured again');
