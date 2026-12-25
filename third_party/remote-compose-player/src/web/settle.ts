import type { CoreDocument } from '../core/CoreDocument';

/** Frames drawn in a row only because the last one changed the layout. */
export const MAX_SETTLE_FRAMES = 6;

/** The root content's size in the last layout, or null when it has no finite one of its own. */
export function measuredSize(document: CoreDocument | null): { width: number; height: number } | null {
    const measured = document?.getRootLayoutComponent()?.getMeasuredContentSize();
    if (!measured) return null;
    const { width, height } = measured;
    return Number.isFinite(width) && width > 0 && Number.isFinite(height) && height > 0
        ? { width, height } : null;
}

/**
 * Paints until the layout stops changing. A value can reach the layout only through a paint (a
 * joined text, a visibility), so one frame can show sizes from the values before.
 */
export function settleLayout(document: () => CoreDocument | null, paint: () => void): void {
    let last = '';
    for (let pass = 0; pass < MAX_SETTLE_FRAMES; pass++) {
        paint();
        const size = JSON.stringify(measuredSize(document()));
        if (!document()?.needsMeasure() && size === last) return;
        last = size;
    }
}
