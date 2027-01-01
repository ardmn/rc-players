import assert from 'node:assert/strict';
import { WebRemoteContext } from './web/WebRemoteContext';

// A value shared by several canvases is declared by name in each, with an id of its own. As in
// AndroidX's player, setting the name sets them all; only the last one used to change.

const STRING = 0, FLOAT = 1, COLOR = 2, INT = 4;
const texts = new Map<number, string>();
const context = new WebRemoteContext({ loadText: (id: number, text: string) => texts.set(id, text) } as any);
const declare = (name: string, type: number, ...ids: number[]) =>
    ids.forEach((id) => context.loadVariableName(name, id, type));

declare('USER:weight', FLOAT, 50, 51, 52, 50, 51, 52); // declared again on each pass
declare('USER:count', INT, 60, 61);
declare('USER:accent', COLOR, 70, 71);
declare('USER:label', STRING, 80, 81);

context.setNamedFloatOverride('USER:weight', 700);
context.setNamedIntegerOverride('USER:count', 3);
context.setNamedColorOverride('USER:accent', 0xff112233 | 0);
context.setNamedStringOverride('USER:label', 'hi');
context.setNamedFloatOverride('USER:absent', 1); // no such variable: nothing to set

assert.deepEqual([50, 51, 52].map((id) => context.getFloat(id)), [700, 700, 700]);
assert.deepEqual([60, 61].map((id) => context.getInteger(id)), [3, 3]);
assert.deepEqual([70, 71].map((id) => context.getColor(id)), [0xff112233 | 0, 0xff112233 | 0]);
assert.deepEqual([...texts], [[80, 'hi'], [81, 'hi']]);
assert.equal(context.getVariableNameMap().get(50), 'USER:weight');

console.log('named variables: every one of a name is set');
