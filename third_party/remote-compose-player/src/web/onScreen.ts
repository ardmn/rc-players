// LOCAL (rc-players): tells whether a canvas can be seen, so what only moves with time can wait.

/** How far past the edge of the screen still counts, so an animation runs as it scrolls in. */
const MARGIN = '100px';

const listeners = new Map<Element, (seen: boolean) => void>();
let observer: IntersectionObserver | null = null;

/**
 * Calls [onChange] when [canvas] comes on or goes off the screen, and once soon after the call.
 * Returns the function that stops it, or null where the browser can't tell. One listener a canvas.
 */
export function watchOnScreen(canvas: Element, onChange: (seen: boolean) => void): (() => void) | null {
    if (typeof IntersectionObserver === 'undefined') return null;
    observer ??= new IntersectionObserver((entries) => {
        for (const entry of entries) listeners.get(entry.target)?.(entry.isIntersecting);
    }, { rootMargin: MARGIN });
    listeners.set(canvas, onChange);
    // Observed again, a canvas reports where it is now, to a new listener too.
    observer.unobserve(canvas);
    observer.observe(canvas);
    return () => {
        if (listeners.get(canvas) !== onChange) return;
        listeners.delete(canvas);
        observer!.unobserve(canvas);
    };
}
