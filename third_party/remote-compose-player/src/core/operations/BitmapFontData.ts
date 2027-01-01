// LOCAL (rc-players): BitmapFontData: a font whose glyphs are bitmaps, with its pair kerning.
// Matches Java BitmapFontData.java (opcode 167).

import { Operation } from '../Operation';
import type { RemoteContext } from '../RemoteContext';
import type { WireBuffer } from '../WireBuffer';

export interface BitmapGlyph {
    /** The character or characters this glyph draws. */
    chars: string;
    /** The bitmap's id, or -1 for a space, which has only its margins. */
    bitmapId: number;
    marginLeft: number;
    marginTop: number;
    marginRight: number;
    marginBottom: number;
    bitmapWidth: number;
    bitmapHeight: number;
}

/** The buffer reads shorts unsigned; margins and kerning are signed. */
const signed = (short: number): number => (short << 16) >> 16;

export class BitmapFontData extends Operation {
    static readonly OP_CODE = 167;
    /** Reference `VERSION_2`, the first with a kerning table. Its value is 1. */
    private static readonly VERSION_2 = 1;
    private readonly mFontGlyphs: BitmapGlyph[];

    constructor(
        private readonly mId: number,
        glyphs: BitmapGlyph[],
        /** The adjustment for each pair, by the two glyphs' characters joined. */
        readonly mKerningTable: ReadonlyMap<string, number>,
    ) {
        super();
        // Longest first, so that a ligature is found before its first letter.
        this.mFontGlyphs = [...glyphs].sort((a, b) => b.chars.length - a.chars.length);
    }

    write(_buffer: WireBuffer): void { /* not needed */ }

    apply(context: RemoteContext): void {
        context.putObject(this.mId, this);
    }

    /** The longest glyph that matches [text] at [offset], if any. */
    lookupGlyph(text: string, offset: number): BitmapGlyph | undefined {
        return this.mFontGlyphs.find((glyph) => text.startsWith(glyph.chars, offset));
    }

    deepToString(indent: string): string {
        return `${indent}BitmapFontData(${this.mId}, ${this.mFontGlyphs.length} glyphs, ${this.mKerningTable.size} pairs)`;
    }

    static read(buffer: WireBuffer, operations: Operation[]): void {
        const id = buffer.declareId();
        // The version is in the high half.
        const versionAndCount = buffer.readInt();
        const version = versionAndCount >>> 16;
        const glyphs: BitmapGlyph[] = [];
        for (let i = versionAndCount & 0xffff; i > 0; i--) {
            const glyph = {
                chars: buffer.readUTF8(),
                bitmapId: buffer.readId(),
                marginLeft: signed(buffer.readShort()),
                marginTop: signed(buffer.readShort()),
                marginRight: signed(buffer.readShort()),
                marginBottom: signed(buffer.readShort()),
                bitmapWidth: signed(buffer.readShort()),
                bitmapHeight: signed(buffer.readShort()),
            };
            if (glyph.chars === '') throw new Error('A bitmap font glyph has no characters');
            glyphs.push(glyph);
        }
        const kerning = new Map<string, number>();
        if (version >= BitmapFontData.VERSION_2) {
            for (let i = buffer.readShort(); i > 0; i--) {
                const pair = buffer.readUTF8();
                kerning.set(pair, signed(buffer.readShort()));
            }
        }
        operations.push(new BitmapFontData(id, glyphs, kerning));
    }
}
