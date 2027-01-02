import assert from 'node:assert/strict';
import { CanvasPaintContext } from './web/CanvasPaintContext';
import { MeasurePass } from './core/operations/layout/measure/MeasurePass';
import { LayoutComponent } from './core/operations/layout/LayoutComponent';
import { CoreText } from './core/operations/layout/managers/CoreText';
import { RowLayout } from './core/operations/layout/managers/RowLayout';
import { AlignByModifier, HeightModifier, WidthModifier } from './core/operations/layout/modifiers/ModifierOperations';
import { RemoteContext } from './core/RemoteContext';

// A canvas whose letters are all 10 wide, in a font that reaches 11 above its baseline and 4 below.
function canvas(spaces: boolean) {
    const drawn: Array<{ text: string; x: number; y: number; spacing?: string }> = [];
    const ctx: any = { fillText(text: string, x: number, y: number) { drawn.push({ text, x, y, ...(spaces ? { spacing: ctx.letterSpacing } : {}) }); } };
    if (spaces) ctx.letterSpacing = '0px';
    const paint = Object.create(CanvasPaintContext.prototype);
    Object.assign(paint, { ctx, textSize: 20, textCache: new Map([[1, 'Top CPU'], [2, 'one two']]), setFont() {}, applyFillStyle() {}, fillOrStroke(fill: () => void) { fill(); } });
    paint.measureTextCached = (text: string) => ({ width: text.length * 10, fontBoundingBoxAscent: 11, fontBoundingBoxDescent: 4 });
    const layout = (id: number, width: number, spacing: number) => paint.layoutComplexText(id, 0, -1, 1, 3, 2, width, 999, spacing, 0, 1, 0, 0, 0, false, false, 0);
    return { paint, drawn, layout, ctx };
}

{
    const { layout, paint, drawn } = canvas(true);
    const two = layout(2, 40, 0);
    assert.deepEqual(two.lines.map((l: string) => l.trim()), ['one', 'two']);
    assert.equal(two.height, 30, 'a line is as high as its font, not as the text size');
    paint.drawComplexText(two);
    assert.deepEqual(drawn.map(({ y }) => y), [11, 26], 'and is drawn from its baseline');
}
for (const spaces of [true, false]) {
    const { layout, paint, drawn, ctx } = canvas(spaces);
    const spaced = layout(1, 999, 0.1);
    assert.equal(spaced.width, 7 * 12, 'a tenth of an em after every letter');
    paint.drawComplexText(spaced);
    if (spaces) {
        assert.deepEqual(drawn, [{ text: 'Top CPU', x: 0, y: 11, spacing: '2px' }]);
        assert.equal(ctx.letterSpacing, '0px', 'what is drawn next is not spaced');
    } else {
        assert.deepEqual(drawn.map(({ text, x }) => text + x), ['T0', 'o12', 'p24', ' 36', 'C48', 'P60', 'U72'], 'a canvas without letterSpacing (Chromium 98 and before)');
    }
}
{
    const { layout, paint, drawn } = canvas(true);
    CanvasPaintContext.mockTextMetrics = true;
    const mock = layout(1, 999, 0);
    CanvasPaintContext.mockTextMetrics = false;
    paint.drawComplexText(mock);
    assert.ok(drawn.length === 1 && Number.isFinite(drawn[0].x) && Number.isFinite(drawn[0].y), 'a mocked text is drawn somewhere');
}
console.log('text is as high as its font, and spaced');

// A large value and its small unit, in a row that aligns them by their baseline.
function text(id: number, height: number, baseline: number, line: number | null) {
    const child: any = new LayoutComponent(id);
    child.baseline = () => baseline;
    if (line !== null) child.getList().push(new AlignByModifier(0x7f800000 | line | 0x400000, 0));
    child.inflate();
    return { child, height };
}
function place(...children: Array<ReturnType<typeof text>>) {
    const row: any = new RowLayout(1, -1, RowLayout.START, RowLayout.TOP, 0), pass = new MeasurePass();
    row.mChildrenComponents = children.map(({ child }) => child);
    children.forEach(({ child, height }) => { pass.get(child).setW(10); pass.get(child).setH(height); child.measure = () => {}; });
    const size: any = { w: 0, h: 0, clear() { this.w = this.h = 0; }, getWidth() { return this.w; }, getHeight() { return this.h; }, setWidth(v: number) { this.w = v; }, setHeight(v: number) { this.h = v; } };
    const paint: any = { getContext: () => ({ getDensity: () => 1, getFloat: () => 0 }) };
    row.computeWrapSize(paint, 0, 100, 0, 100, true, true, pass, size);
    pass.get(row).setW(100); pass.get(row).setH(size.h);
    row.internalLayoutMeasure(paint, pass);
    const wrapped = size.h;
    size.clear();
    row.internalLayoutMeasureForComponents(paint, pass, row.mChildrenComponents, 100, wrapped, 0, 0, size);
    assert.equal(size.h, wrapped, 'a FlowLayout starts its next row below this one');
    return { height: wrapped, y: children.map(({ child }) => pass.get(child).getY()) };
}
const FIRST = RemoteContext.ID_FIRST_BASELINE;
assert.deepEqual(place(text(2, 40, 31, FIRST), text(3, 15, 11, FIRST)), { height: 40, y: [0, 20] }, 'the unit stands on the value\'s baseline');
assert.deepEqual(place(text(2, 40, 31, FIRST), text(3, 30, 11, FIRST)), { height: 50, y: [0, 20] }, 'the row has room for what reaches below');
assert.deepEqual(place(text(2, 40, 31, FIRST), text(3, 15, 11, null)), { height: 40, y: [0, 0] }, 'one that is not aligned stays at the top');
console.log('a row aligns its texts by their baselines');

// A column of two texts has the baselines of both: its first is the upper one's, its last the lower one's.
{
    const column: any = new LayoutComponent(4), pass = new MeasurePass();
    column.mChildrenComponents = [text(5, 12, 10, null).child, text(6, 12, 10, null).child];
    column.mChildrenComponents.forEach((child: any, i: number) => pass.get(child).setY(i * 30));
    assert.equal(column.baseline(false, pass), 10);
    assert.equal(column.baseline(true, pass), 40, 'the last line is the lower text\'s');
}
console.log('a column has the first and the last baseline of its texts');

// Letter spacing that changes while the text stays: what was laid out with the old one is not kept.
{
    let spacing = 0;
    const SIZE = new Uint32Array(new Float32Array([20]).buffer)[0], WEIGHT = new Uint32Array(new Float32Array([400]).buffer)[0];
    const label: any = new CoreText(1, -1, 1, -1, -1, SIZE, SIZE, SIZE, 0, WEIGHT, -1, 1, 1, 1, 0x7f800000 | 0x400000 | 50, 0, 1, 0, 0, 0, false, false, null, null, false, 0);
    const context: any = { getFloat: () => spacing, getText: () => 'Top CPU', getDensity: () => 1, getDocument: () => null };
    label.updateVariables(context);
    label.mCachedString = 'Top CPU'; label.mMeasureFontSize = label.mFontSizeValue;
    label.clearNeedsMeasure(); label.updateVariables(context);
    assert.equal(label.mNeedsMeasure, false, 'nothing changed');
    spacing = 0.1; label.updateVariables(context);
    assert.equal(label.mNeedsMeasure, true);
}
console.log('a text is measured again when its letter spacing changes');

// fillMaxHeight(fraction) with a fraction the document works out.
for (const Modifier of [WidthModifier, HeightModifier]) {
    let value = 0.25, invalidated = 0;
    const heard: number[] = [];
    const context: any = { getFloat: () => value, listensTo: (id: number) => heard.push(id), getDocument: () => ({ invalidateMeasure: () => invalidated++ }) };
    const fill = new Modifier(Modifier.FILL, 0x7f800000 | 0x400000 | 50);
    fill.registerListening(context); fill.updateVariables(context);
    assert.deepEqual([fill.getValue(), heard, invalidated], [0.25, [50], 1]);
    value = 0.5; fill.updateVariables(context); fill.updateVariables(context);
    assert.deepEqual([fill.getValue(), invalidated], [0.5, 2], 'and it is measured again only when that changes');
}
console.log('a fraction of the room may be a variable, in both directions');
