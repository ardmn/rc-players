// LOCAL (rc-players): BitmapTextMeasure: measures a text in a bitmap font and stores one of its
// bounds as a float. Matches Java BitmapTextMeasure.java (opcode 183).

import type { Operation } from '../Operation';
import type { PaintContext } from '../PaintContext';
import { PaintOperation } from '../PaintOperation';
import type { RemoteContext } from '../RemoteContext';
import type { VariableSupport } from '../VariableSupport';
import type { WireBuffer } from '../WireBuffer';
import type { BitmapFontData } from './BitmapFontData';
import { LoomWireBuffer } from './loom/LoomWireBuffer';
import { idFromBits, intBitsToFloat, isNaNBits } from './Utils';

const MEASURE_WIDTH = 0;
const MEASURE_HEIGHT = 1;
const MEASURE_LEFT = 2;
const MEASURE_RIGHT = 3;
const MEASURE_TOP = 4;
const MEASURE_BOTTOM = 5;

/** Set on the id when a glyph spacing follows it. */
const HAS_SPACING = 0x80000000;

export class BitmapTextMeasure extends PaintOperation implements VariableSupport {
    static readonly OP_CODE = 183;
    private mOutGlyphSpacing: number;

    constructor(
        private readonly mId: number,
        private readonly mTextId: number,
        private readonly mBitmapFontId: number,
        private readonly mType: number,
        /** Raw bits, which may name a variable. */
        private readonly mGlyphSpacingBits: number,
    ) {
        super();
        this.mOutGlyphSpacing = isNaNBits(mGlyphSpacingBits) ? 0 : intBitsToFloat(mGlyphSpacingBits);
    }

    write(_buffer: WireBuffer): void { /* not needed */ }

    registerListening(context: RemoteContext): void {
        context.listensTo(this.mTextId, this);
        if (isNaNBits(this.mGlyphSpacingBits)) context.listensTo(idFromBits(this.mGlyphSpacingBits), this);
    }

    updateVariables(context: RemoteContext): void {
        if (isNaNBits(this.mGlyphSpacingBits)) {
            this.mOutGlyphSpacing = context.getFloat(idFromBits(this.mGlyphSpacingBits));
        }
    }

    paint(context: PaintContext): void {
        const remote = context.getContext();
        const font = remote.getObject(this.mBitmapFontId) as BitmapFontData | undefined;
        if (!font) return;
        const text = remote.getText(this.mTextId) ?? '';

        let x = 0;
        let right = 0;
        // The reference's own starting values, which are what a text with no glyphs reports.
        let top = 1000;
        let bottom = -3.4028234663852886e38;
        let previous = '';
        for (let i = 0; i < text.length;) {
            const glyph = font.lookupGlyph(text, i);
            if (!glyph) {
                i++;
                previous = '';
                continue;
            }
            i += glyph.chars.length;
            x += glyph.marginLeft + glyph.marginRight;
            if (glyph.bitmapId !== -1) x += glyph.bitmapWidth;
            x += font.mKerningTable.get(previous + glyph.chars) ?? 0;
            right = x;
            bottom = Math.max(bottom, glyph.bitmapHeight + glyph.marginTop + glyph.marginBottom);
            top = Math.min(top, glyph.marginTop);
            previous = glyph.chars;
            x += this.mOutGlyphSpacing;
        }

        const id = this.mId;
        switch (this.mType & 0xff) {
            case MEASURE_WIDTH: remote.loadFloat(id, right); break;
            case MEASURE_HEIGHT: remote.loadFloat(id, bottom - top); break;
            case MEASURE_LEFT: remote.loadFloat(id, 0); break;
            case MEASURE_RIGHT: remote.loadFloat(id, right); break;
            case MEASURE_TOP: remote.loadFloat(id, top); break;
            case MEASURE_BOTTOM: remote.loadFloat(id, bottom); break;
        }
    }

    deepToString(indent: string): string {
        return `${indent}BitmapTextMeasure(${this.mId}, text ${this.mTextId}, font ${this.mBitmapFontId}, ${this.mType})`;
    }

    static read(buffer: WireBuffer, operations: Operation[]): void {
        let id: number;
        let spacing = 0;
        if ((buffer.peekInt() & HAS_SPACING) === 0) {
            id = buffer.readId();
        } else {
            id = buffer.readInt() & ~HAS_SPACING;
            if (buffer instanceof LoomWireBuffer) id = buffer.getRemapContext().resolveId(id);
            spacing = buffer.readNanIdBits();
        }
        const textId = buffer.readId();
        const fontId = buffer.readId();
        const type = buffer.readInt();
        operations.push(new BitmapTextMeasure(id, textId, fontId, type, spacing));
    }
}
