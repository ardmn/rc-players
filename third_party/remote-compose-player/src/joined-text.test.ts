import assert from 'node:assert/strict';
import { WebRemoteContext } from './web/WebRemoteContext';
import { RemoteComposeState } from './core/RemoteComposeState';

// A text computed from others (TextMerge) is loaded, not set by the host. What draws it has to
// hear that it changed, or it stays clipped to the width of its first value.
const texts = new Map<number, string>();
const paint = { loadText: (id: number, text: string) => texts.set(id, text), getText: (id: number) => texts.get(id) ?? null };
const context = new WebRemoteContext(paint as any);
context.mRemoteComposeState = new RemoteComposeState();
context.mRemoteComposeState.setContext(context);
let told = 0;
context.listensTo(50, { markDirty: () => told++ } as any);

context.loadText(50, '10:00');
told = 0;
context.loadText(50, '10:00');
assert.equal(told, 0, 'the same text, loaded again on every frame, changes nothing');
context.loadText(50, '10:00 - 10:15');
assert.equal(told, 1, 'a changed text tells what draws it');
console.log('a changed joined text is measured again');
