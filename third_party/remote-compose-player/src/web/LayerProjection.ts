// A graphics layer turned about x or y. Canvas2D only has affine transforms, so a layer seen in
// perspective is resampled here into an image the canvas can then draw.

export interface LayerTurn {
    readonly scaleX: number;
    readonly scaleY: number;
    /** Degrees, about the pivot. */
    readonly rotationX: number;
    readonly rotationY: number;
    readonly rotationZ: number;
    readonly translationX: number;
    readonly translationY: number;
    /** The pivot, in the layer's pixels. */
    readonly pivotX: number;
    readonly pivotY: number;
    /** As the format writes it; one unit is `CAMERA_PIXELS`. */
    readonly cameraDistance: number;
}

/** The layer's image after its turn, and where its corner is in the layer's own pixels. */
export interface ProjectedLayer {
    readonly canvas: any;
    readonly left: number;
    readonly top: number;
}

/** A camera distance of 1 in pixels, and the least one, as Android's `RenderNode` has them. */
const CAMERA_PIXELS = 72;
const MIN_CAMERA_DISTANCE = 0.01;
/** How near the camera, as a part of its distance, a point may be and still be drawn. */
const NEAREST = 0.05;
/** The most pixels a layer is drawn from its pivot, each way. */
const MAX_REACH = 4096;

/**
 * Row-major homography from the layer's pixels to where they are seen: scaled about the pivot,
 * turned about z, y, then x, seen by a camera on the pivot, and moved. The same as `RenderNode`,
 * and as `RcGraphicsLayerImages` in rc-player-edit.
 */
export function layerMatrix(turn: LayerTurn): number[] {
    const radians = (degrees: number) => (degrees * Math.PI) / 180;
    const [x, y, z] = [radians(turn.rotationX), radians(turn.rotationY), radians(turn.rotationZ)];
    const camera = Math.max(Math.abs(turn.cameraDistance), MIN_CAMERA_DISTANCE) * CAMERA_PIXELS;
    const turned = (across: number, down: number) => [
        across * Math.cos(y),
        down * Math.cos(x) + across * Math.sin(y) * Math.sin(x),
        (across * Math.sin(y) * Math.cos(x) - down * Math.sin(x)) / camera,
    ];
    const a = turned(Math.cos(z) * turn.scaleX, Math.sin(z) * turn.scaleX);
    const b = turned(-Math.sin(z) * turn.scaleY, Math.cos(z) * turn.scaleY);
    const { pivotX, pivotY } = turn;
    const toX = pivotX + turn.translationX;
    const toY = pivotY + turn.translationY;
    const w = 1 - a[2] * pivotX - b[2] * pivotY;
    return [
        a[0] + toX * a[2], b[0] + toX * b[2], -a[0] * pivotX - b[0] * pivotY + toX * w,
        a[1] + toY * a[2], b[1] + toY * b[2], -a[1] * pivotX - b[1] * pivotY + toY * w,
        a[2], b[2], w,
    ];
}

/**
 * How far from its pivot a layer is drawn: twice as far as it reaches when turned flat, whichever way
 * that is, so only what the camera enlarges more than that is cut off.
 */
function reach(width: number, height: number, turn: LayerTurn): number {
    const across = Math.max(Math.abs(turn.pivotX), Math.abs(width - turn.pivotX)) * Math.abs(turn.scaleX);
    const down = Math.max(Math.abs(turn.pivotY), Math.abs(height - turn.pivotY)) * Math.abs(turn.scaleY);
    return Math.min(2 * Math.hypot(across, down), MAX_REACH);
}

/** The layer's outline as seen, cut off where it would reach the camera. */
function outline(m: number[], width: number, height: number): Array<[number, number]> {
    const corners: Array<[number, number]> = [[0, 0], [width, 0], [width, height], [0, height]];
    const depth = ([x, y]: [number, number]) => m[6] * x + m[7] * y + m[8];
    const seen: Array<[number, number]> = [];
    corners.forEach((from, i) => {
        const to = corners[(i + 1) % corners.length];
        const [near, far] = [depth(from), depth(to)];
        if (near >= NEAREST) seen.push(from);
        if ((near >= NEAREST) !== (far >= NEAREST)) {
            const t = (NEAREST - near) / (far - near);
            seen.push([from[0] + (to[0] - from[0]) * t, from[1] + (to[1] - from[1]) * t]);
        }
    });
    return seen.map((p) => [
        (m[0] * p[0] + m[1] * p[1] + m[2]) / depth(p),
        (m[3] * p[0] + m[4] * p[1] + m[5]) / depth(p),
    ]);
}

/**
 * [source] ([width] × [height]) as [turn] shows it, or null when none of it is seen: turned edge on,
 * or behind the camera. Near the camera it can be seen huge: no more is drawn than [reach] each way.
 */
export function projectLayer(
    source: any,
    width: number,
    height: number,
    turn: LayerTurn,
    createCanvas: (w: number, h: number) => CanvasRenderingContext2D,
): ProjectedLayer | null {
    const { translationX, translationY } = turn;
    if (!Number.isFinite(translationX) || !Number.isFinite(translationY)) return null;
    // Moved only once it is drawn: a layer moved far is still seen whole.
    const m = layerMatrix({ ...turn, translationX: 0, translationY: 0 });
    if (!m.every(Number.isFinite)) return null;
    const points = outline(m, width, height);
    if (points.length < 3) return null;
    const xs = points.map((p) => p[0]);
    const ys = points.map((p) => p[1]);
    const limit = reach(width, height, turn);
    const left = Math.floor(Math.max(Math.min(...xs), turn.pivotX - limit));
    const top = Math.floor(Math.max(Math.min(...ys), turn.pivotY - limit));
    const right = Math.ceil(Math.min(Math.max(...xs), turn.pivotX + limit));
    const bottom = Math.ceil(Math.min(Math.max(...ys), turn.pivotY + limit));
    // Seen edge on, it is a line.
    const area = points.reduce((sum, p, i) => {
        const q = points[(i + 1) % points.length];
        return sum + p[0] * q[1] - q[0] * p[1];
    }, 0) / 2;
    if (right <= left || bottom <= top || Math.abs(area) < 0.5) return null;

    const ctx = createCanvas(right - left, bottom - top);
    const upright = turn.scaleX > 0 && turn.scaleY > 0 && turn.rotationZ === 0;
    if (upright && turn.rotationY === 0 && Math.cos((turn.rotationX * Math.PI) / 180) > 0) {
        drawRows(ctx, source, width, height, m, left, top, bottom - top);
    } else if (upright && turn.rotationX === 0 && Math.cos((turn.rotationY * Math.PI) / 180) > 0) {
        drawColumns(ctx, source, width, height, m, left, top, right - left);
    } else {
        resample(ctx, source, width, height, m, left, top, right - left, bottom - top);
    }
    return { canvas: ctx.canvas, left: left + translationX, top: top + translationY };
}

/** The part of a row (or column) of pixels at [at] that the layer covers, and what it shows there. */
function strip(at: number, length: number, scale: number, move: number, tilt: number, depth: number) {
    // Seen at s, a point of the layer is at p: s = (scale p + move) / (tilt p + depth).
    const layerAt = (s: number) => (move - s * depth) / (s * tilt - scale);
    const seenAt = (p: number) => (scale * p + move) / (tilt * p + depth);
    // The layer runs from 0 to its length, or to where it comes too near the camera.
    const nearest = tilt === 0 ? length : (NEAREST - depth) / tilt;
    const first = tilt > 0 ? Math.max(0, nearest) : 0;
    const last = tilt < 0 ? Math.min(length, nearest) : length;
    if (last <= first) return null;
    const from = Math.max(at, seenAt(first));
    const to = Math.min(at + 1, seenAt(last));
    if (to <= from) return null;
    const start = Math.min(Math.max(layerAt(from), 0), length);
    const end = Math.min(Math.max(layerAt(to), 0), length);
    if (end <= start) return null;
    return { from, size: to - from, start, taken: end - start, middle: (start + end) / 2 };
}

/** Turned about x alone, every row is at one depth: a row of pixels is a scaled row of the layer. */
function drawRows(
    ctx: CanvasRenderingContext2D, source: any, width: number, height: number, m: number[],
    left: number, top: number, rows: number,
): void {
    for (let row = 0; row < rows; row++) {
        const s = strip(top + row, height, m[4], m[5], m[7], m[8]);
        if (!s) continue;
        const depth = m[7] * s.middle + m[8];
        const x = (m[1] * s.middle + m[2]) / depth;
        ctx.drawImage(source, 0, s.start, width, s.taken, x - left, s.from - top, (m[0] * width) / depth, s.size);
    }
}

/** Turned about y alone, every column is at one depth. */
function drawColumns(
    ctx: CanvasRenderingContext2D, source: any, width: number, height: number, m: number[],
    left: number, top: number, columns: number,
): void {
    for (let column = 0; column < columns; column++) {
        const s = strip(left + column, width, m[0], m[2], m[6], m[8]);
        if (!s) continue;
        const depth = m[6] * s.middle + m[8];
        const y = (m[3] * s.middle + m[5]) / depth;
        ctx.drawImage(source, s.start, 0, s.taken, height, s.from - left, y - top, s.size, (m[4] * height) / depth);
    }
}

/** Any other turn, pixel by pixel. */
function resample(
    ctx: CanvasRenderingContext2D, source: any, width: number, height: number, m: number[],
    left: number, top: number, columns: number, rows: number,
): void {
    // From where a pixel is seen back to the layer: the matrix's adjugate, as only ratios count.
    const [a, b, c, d, e, f, g, h, i] = m;
    const n = [e * i - f * h, c * h - b * i, b * f - c * e, f * g - d * i, a * i - c * g, c * d - a * f,
        d * h - e * g, b * g - a * h, a * e - b * d];
    const pixels = source.getContext('2d').getImageData(0, 0, width, height).data;
    const image = ctx.createImageData(columns, rows);
    const out = image.data;
    for (let row = 0; row < rows; row++) {
        for (let column = 0; column < columns; column++) {
            const sx = left + column + 0.5;
            const sy = top + row + 0.5;
            const q = n[6] * sx + n[7] * sy + n[8];
            const px = (n[0] * sx + n[1] * sy + n[2]) / q;
            const py = (n[3] * sx + n[4] * sy + n[5]) / q;
            if (!(px > -0.5 && py > -0.5 && px < width + 0.5 && py < height + 0.5)) continue;
            if (g * px + h * py + i < NEAREST) continue;
            const x0 = Math.floor(px - 0.5);
            const y0 = Math.floor(py - 0.5);
            const fx = px - 0.5 - x0;
            const fy = py - 0.5 - y0;
            let red = 0, green = 0, blue = 0, alpha = 0;
            for (let k = 0; k < 4; k++) {
                const x = x0 + (k & 1);
                const y = y0 + (k >> 1);
                if (x < 0 || y < 0 || x >= width || y >= height) continue;
                const at = (y * width + x) * 4;
                const weight = ((k & 1) ? fx : 1 - fx) * ((k >> 1) ? fy : 1 - fy) * pixels[at + 3];
                red += pixels[at] * weight;
                green += pixels[at + 1] * weight;
                blue += pixels[at + 2] * weight;
                alpha += weight;
            }
            if (alpha <= 0) continue;
            const to = (row * columns + column) * 4;
            out[to] = red / alpha;
            out[to + 1] = green / alpha;
            out[to + 2] = blue / alpha;
            out[to + 3] = alpha;
        }
    }
    ctx.putImageData(image, 0, 0);
}
