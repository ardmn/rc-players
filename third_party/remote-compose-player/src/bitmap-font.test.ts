import assert from 'node:assert/strict';
import { WireBuffer } from './core/WireBuffer';
import { BitmapFontData } from './core/operations/BitmapFontData';
import { BitmapTextMeasure } from './core/operations/BitmapTextMeasure';
import { asNan, floatToRawIntBits } from './core/operations/Utils';

// Flexpress reads a character by measuring it in a hidden bitmap font, so a document of its text
// needs these two operations though it never draws a bitmap. The font's kerning table was also read
// as if it came with version 2 (it comes with 1), which lost the rest of the document.

/** Big-endian fields: a number is an int, `s(n)` a short and a string its length and UTF-8. */
const s = (short: number) => ({ short });
function wire(...fields: (number | string | { short: number })[]): WireBuffer {
    const bytes: number[] = [];
    const int = (v: number) => bytes.push((v >>> 24) & 255, (v >>> 16) & 255, (v >>> 8) & 255, v & 255);
    for (const f of fields) {
        if (typeof f === 'number') int(f);
        else if (typeof f === 'string') { const utf8 = new TextEncoder().encode(f); int(utf8.length); bytes.push(...utf8); }
        else bytes.push((f.short >>> 8) & 255, f.short & 255);
    }
    return WireBuffer.fromArrayBuffer(new Uint8Array(bytes).buffer);
}
const glyph = (chars: string, bitmap: number, ...sides: number[]) => [chars, bitmap, ...sides.map(s)];

const FONT = 42, TEXT = 43, OUT = 44, SPACING = 45;
const glyphs = [
    ...glyph('f', 1, 1, 2, 1, 0, 10, 20), // 12 wide
    ...glyph('i', 2, 0, 5, -1, 0, 5, 15), // 4 wide
    ...glyph('fi', 3, 0, 1, 0, 0, 13, 21), // a ligature, after its letters
    ...glyph(' ', -1, 3, 0, 3, 0, 99, 0), // a space has only its margins
];

function font(version: number, ...kerning: (string | { short: number })[]): BitmapFontData {
    const buffer = wire(FONT, (version << 16) | 4, ...glyphs, ...kerning, 0x7eadbeef);
    const ops: any[] = [];
    BitmapFontData.read(buffer, ops);
    assert.equal(buffer.readInt(), 0x7eadbeef, `a version ${version} font is read to its end`);
    return ops[0];
}
const plain = font(0);
const kerned = font(1, s(2), 'if', s(-3), ' i', s(2));

function measure(data: BitmapFontData, text: string | null, type: number, spacingBits = 0): number | undefined {
    const spaced = spacingBits !== 0;
    const buffer = spaced
        ? wire(OUT | 0x80000000, spacingBits, TEXT, FONT, type)
        : wire(OUT, TEXT, FONT, type);
    const ops: any[] = [];
    BitmapTextMeasure.read(buffer, ops);
    assert.equal(buffer.available(), false, 'the measure is read to its end');
    const loaded = new Map<number, number>();
    const objects = new Map<number, unknown>();
    const context: any = {
        putObject: (id: number, value: unknown) => objects.set(id, value),
        getObject: (id: number) => objects.get(id),
        getText: () => text,
        getFloat: (id: number) => (id === SPACING ? 7 : NaN),
        loadFloat: (id: number, value: number) => loaded.set(id, value),
    };
    data.apply(context);
    ops[0].updateVariables(context);
    ops[0].paint({ getContext: () => context } as any);
    return loaded.get(OUT);
}

const WIDTH = 0, HEIGHT = 1, LEFT = 2, RIGHT = 3, TOP = 4, BOTTOM = 5;
assert.equal(measure(plain, 'if', WIDTH), 16);
assert.equal(measure(plain, 'fi', WIDTH), 13, 'the longest glyph wins');
assert.equal(measure(plain, 'i i', WIDTH), 14, 'a space is as wide as its margins');
assert.equal(measure(plain, 'i?i', WIDTH), 8, 'a character the font lacks takes no room');
assert.equal(measure(plain, '', WIDTH), 0);
assert.equal(measure(plain, null, WIDTH), 0);
assert.equal(measure(kerned, 'if', WIDTH), 13);
assert.equal(measure(kerned, 'i?f', WIDTH), 16, 'a missing character breaks the pair');
assert.equal(measure(kerned, ' i', WIDTH), 12);
assert.equal(measure(plain, 'if', TOP), 2);
assert.equal(measure(plain, 'if', BOTTOM), 22);
assert.equal(measure(plain, 'if', HEIGHT), 20);
assert.equal(measure(plain, 'if', LEFT), 0);
assert.equal(measure(plain, 'if', RIGHT), 16);
assert.equal(measure(plain, 'iii', WIDTH, floatToRawIntBits(2)), 16, 'spacing goes between glyphs');
assert.equal(measure(plain, 'iii', WIDTH, floatToRawIntBits(asNan(SPACING))), 26, 'spacing can be a variable');
assert.equal(measure(plain, 'if', 9), undefined, 'an unknown bound changes nothing');
console.log('text is measured in a bitmap font, with its ligatures, kerning and spacing');
