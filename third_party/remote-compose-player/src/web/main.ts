import { WebInputComponents, Input } from './InputComponents';
import type { InputOptions } from './InputComponents';
// Web player entry point: loads .rcd files and renders them on a Canvas.

import { WireBuffer } from '../core/WireBuffer';
import { CoreDocument } from '../core/CoreDocument';
import { RemoteComposeBuffer } from '../core/RemoteComposeBuffer';
import { CanvasPaintContext } from './CanvasPaintContext';
import type { HostBitmap } from './CanvasPaintContext';
import { configureWebFonts, webFontsReady } from './WebFonts';
import { WebRemoteContext } from './WebRemoteContext';
import { ContextMode, RemoteContext } from '../core/RemoteContext';
import { Header } from '../core/operations/Header';
import { watchOnScreen } from './onScreen';
import { cancelPacedFrame, nextTurn, requestPacedFrame } from './framePace';
import { resolveTheme } from './theme';
import type { MeasurementSink } from '../core/OperationMeasurement';
import { WebCustomHost, type EmbedResolver } from './CustomHosts';
import { resolveDensity } from './density';
import { MAX_SETTLE_FRAMES, measuredSize, settleLayout } from './settle';

/**
 * How far a press may travel and still count as a tap, in document units.
 *
 * Android takes this from `ViewConfiguration.getScaledTouchSlop()` (8dp on most devices).
 * The browser exposes no equivalent, so 8 is used directly — CSS pixels and dp agree
 * closely enough, and the value only has to separate "finger wobble" from "drag".
 */
const TOUCH_SLOP = 8;

export class RcdPlayer {
    private canvas: HTMLCanvasElement;
    private ctx: CanvasRenderingContext2D;
    private document: CoreDocument | null = null;
    private paintContext: CanvasPaintContext | null = null;
    private remoteContext: WebRemoteContext | null = null;
    private animationFrameId: number | null = null;
    private readonly turn = nextTurn();
    private repaintTimeoutId: ReturnType<typeof setTimeout> | null = null;
    private startTime = 0;
    private onLoad: ((doc: CoreDocument) => void) | null = null;

    // Theme override: 'light' | 'dark' | 'auto' (default)
    private themeOverride: 'light' | 'dark' | 'auto' = 'auto';

    // Variable listener
    private variableListener: ((entries: Array<[number, number]>) => void) | null = null;

    // Measurement sink, remembered across document loads.
    private measurementSink: MeasurementSink | null = null;

    /**
     * Display density. Dimensions in a document are authored in dp and scaled by this —
     * a `widthIn(120)` is 120dp, which is 315 physical pixels on a 420dpi phone.
     *
     * Defaults to the browser's devicePixelRatio, the closest equivalent to Android's
     * DisplayMetrics.density. Headless there is no such thing, so it falls back to 1 —
     * which is what a document authored for a phone will NOT look right at, so the render
     * tools take an explicit --density.
     */
    private density: number =
        (typeof window !== 'undefined' && window.devicePixelRatio) || 1;

    // True once the host has called setDensity. Until then a document is laid out at its own
    // generation density rather than at the ambient one — see resolveDensity.
    private densityExplicit = false;

    // Touch/pointer tracking
    private pointerIsDown = false;
    private pointerHistory: { x: number; y: number; t: number }[] = [];

    // Tap detection. A press that ends without travelling more than TOUCH_SLOP is a
    // click, and clicks are a *separate dispatch channel* from touch — see the
    // pointerup handler.
    private pointerDownX = 0;
    private pointerDownY = 0;
    private pointerHasMoved = false;

    // Fit transform applied each frame in renderFrame to scale the document's
    // native size into the canvas. Pointer coords must be inverse-mapped.
    private mContentScale = 1;
    private mContentOffsetX = 0;
    private mContentOffsetY = 0;

    private isPaused = false;

    // Draws the custom components — embedded documents, videos — for every document this
    // player shows. It outlives the documents, so an embed marked `persist` carries across
    // them; a new document retires the rest.
    private customHost = new WebCustomHost();
    private inputEditing = false;

    // Bitmaps the page supplies as video (see setBitmapVideos), for the next document.
    private bitmapVideos: Record<string, string> | null = null;

    constructor(canvas: HTMLCanvasElement) {
        this.customHost.inputs = new WebInputComponents(canvas, { editable: false });
        this.canvas = canvas;
        const ctx = canvas.getContext('2d');
        if (!ctx) throw new Error('Could not get 2D context');
        this.ctx = ctx;
        this.setupPointerEvents();
    }

    private setupPointerEvents(): void {
        this.canvas.addEventListener('pointerdown', this.onPointerDown);
    }

    private onPointerDown = (e: PointerEvent): void => {
        if (!this.document || !this.remoteContext) return;
        this.pointerIsDown = true;
        try {
            this.canvas.setPointerCapture(e.pointerId);
        } catch (_) {}
        const { x, y } = this.canvasCoords(e);
        this.pointerDownX = x;
        this.pointerDownY = y;
        this.pointerHasMoved = false;
        this.pointerHistory = [{ x, y, t: performance.now() }];
        this.remoteContext.loadFloat(RemoteContext.ID_TOUCH_EVENT_TIME, this.remoteContext.getAnimationTime());
        this.document.touchDown(this.remoteContext, x, y);
        this.scheduleRepaint();

        window.addEventListener('pointermove', this.onPointerMove, { passive: false });
        window.addEventListener('pointerup', this.onPointerUp, { passive: false });
        window.addEventListener('pointercancel', this.onPointerCancel, { passive: false });
    };

    private onPointerMove = (e: PointerEvent): void => {
        if (!this.pointerIsDown || !this.document || !this.remoteContext) return;
        const { x, y } = this.canvasCoords(e);
        if (!this.pointerHasMoved) {
            const dx = x - this.pointerDownX;
            const dy = y - this.pointerDownY;
            const slop = TOUCH_SLOP / (this.mContentScale || 1);
            if (dx * dx + dy * dy > slop * slop) this.pointerHasMoved = true;
        }
        this.pointerHistory.push({ x, y, t: performance.now() });
        if (this.pointerHistory.length > 5) this.pointerHistory.shift();
        this.remoteContext.loadFloat(RemoteContext.ID_TOUCH_EVENT_TIME, this.remoteContext.getAnimationTime());
        this.document.touchDrag(this.remoteContext, x, y);
        this.scheduleRepaint();
    };

    private onPointerUp = (e: PointerEvent): void => {
        if (!this.pointerIsDown || !this.document || !this.remoteContext) return;
        this.pointerIsDown = false;
        try {
            this.canvas.releasePointerCapture(e.pointerId);
        } catch (_) {}
        window.removeEventListener('pointermove', this.onPointerMove);
        window.removeEventListener('pointerup', this.onPointerUp);
        window.removeEventListener('pointercancel', this.onPointerCancel);

        const { x, y } = this.canvasCoords(e);
        const { dx, dy } = this.computeVelocity(x, y);
        this.remoteContext.loadFloat(RemoteContext.ID_TOUCH_EVENT_TIME, this.remoteContext.getAnimationTime());
        // Taps and touches are two separate dispatch channels, and a document can use
        // either. `touchUp` drives touch listeners and touch modifiers; `onClick` is
        // what reaches ClickModifier — a button does nothing without it. Only the
        // touch channel was wired here, so no clickable document responded at all.
        //
        // Order and the slop test both follow RemoteComposeView.onTouchEvent: the
        // click fires first, and only when the press did not travel far enough to be
        // a drag (otherwise scrolling a list would also press whatever it started on).
        if (!this.pointerHasMoved) {
            this.document.onClick(this.remoteContext, x, y);
        }
        this.document.touchUp(this.remoteContext, x, y, dx, dy);
        this.pointerHistory = [];
        this.scheduleRepaint();
    };

    private onPointerCancel = (e: PointerEvent): void => {
        if (!this.pointerIsDown || !this.document || !this.remoteContext) return;
        this.pointerIsDown = false;
        try {
            this.canvas.releasePointerCapture(e.pointerId);
        } catch (_) {}
        window.removeEventListener('pointermove', this.onPointerMove);
        window.removeEventListener('pointerup', this.onPointerUp);
        window.removeEventListener('pointercancel', this.onPointerCancel);

        const { x, y } = this.canvasCoords(e);
        const { dx, dy } = this.computeVelocity(x, y);
        this.remoteContext.loadFloat(RemoteContext.ID_TOUCH_EVENT_TIME, this.remoteContext.getAnimationTime());
        this.document.touchCancel(this.remoteContext, x, y, dx, dy);
        this.pointerHasMoved = false;
        this.pointerHistory = [];
        this.scheduleRepaint();
    };

    /** @internal LOCAL (rc-players): takes over a press that began before this player could. */
    replayPress(events: PointerEvent[]): void {
        for (const event of events) {
            if (event.type === 'pointerdown') this.onPointerDown(event);
            else if (event.type === 'pointermove') this.onPointerMove(event);
            else if (event.type === 'pointerup') this.onPointerUp(event);
            else this.onPointerCancel(event);
        }
    }

    private canvasCoords(e: PointerEvent): { x: number; y: number } {
        const rect = this.canvas.getBoundingClientRect();
        const scaleX = this.canvas.width / rect.width;
        const scaleY = this.canvas.height / rect.height;
        const px = (e.clientX - rect.left) * scaleX;
        const py = (e.clientY - rect.top) * scaleY;
        // Inverse of the renderFrame fit transform: map canvas pixels
        // back into the document's native coordinate space.
        const s = this.mContentScale || 1;
        return {
            x: (px - this.mContentOffsetX) / s,
            y: (py - this.mContentOffsetY) / s
        };
    }

    private computeVelocity(curX: number, curY: number): { dx: number; dy: number } {
        if (this.pointerHistory.length < 2) return { dx: 0, dy: 0 };
        const first = this.pointerHistory[0];
        const now = performance.now();
        const dt = (now - first.t) / 1000; // seconds
        if (dt <= 0) return { dx: 0, dy: 0 };
        return {
            dx: (curX - first.x) / dt,
            dy: (curY - first.y) / dt
        };
    }

    private scheduleRepaint(): void {
        if (this.isPaused) return;
        // An interaction can request a frame before the document's delayed repaint is due.
        if (this.repaintTimeoutId !== null) {
            clearTimeout(this.repaintTimeoutId);
            this.repaintTimeoutId = null;
        }
        cancelPacedFrame(this.turn);
        if (this.animationFrameId === null) {
            this.animationFrameId = requestAnimationFrame(this.renderFrame);
        }
    }

    pause(): void {
        this.isPaused = true;
        this.stop();
    }

    play(): void {
        this.isPaused = false;
        this.scheduleRepaint();
    }

    getIsPaused(): boolean {
        return this.isPaused;
    }

    setOnLoad(cb: (doc: CoreDocument) => void): void {
        this.onLoad = cb;
    }

    setTheme(theme: 'light' | 'dark' | 'auto'): void {
        this.themeOverride = theme;
        this.scheduleRepaint();
    }

    setVariableListener(cb: (entries: Array<[number, number]>) => void): void {
        this.variableListener = cb;
    }

    removeVariableListener(): void {
        this.variableListener = null;
    }

    /**
     * Enable per-frame operation measurement; `sink` is called once per painted frame.
     * Pass `null` to disable. Safe to call before a document is loaded — the setting is
     * remembered and reapplied to each document, so a profiler can be armed up front and
     * see the very first frame.
     */
    setMeasurementSink(sink: MeasurementSink | null): void {
        this.measurementSink = sink;
        this.remoteContext?.setMeasurementSink(sink);
    }

    /** Set the display density; documents are authored in dp and scale by it. */
    setDensity(density: number): void {
        if (density > 0 && !Number.isNaN(density)) {
            this.density = density;
            this.densityExplicit = true;
            this.remoteContext?.setDensity(density);
            this.scheduleRepaint();
        }
    }

    getDensity(): number { return this.density; }

    private naturalWidth = 0;
    private naturalHeight = 0;

    /** The size the document declares in its header, or null if nothing is loaded. */
    getNaturalSize(): { width: number; height: number } | null {
        if (!this.document) return null;
        return { width: this.naturalWidth, height: this.naturalHeight };
    }

    /**
     * Last normal layout's root content measurement in physical canvas pixels. Call repaint
     * after resizing or changing named values first. This query runs no measurement or layout
     * and cannot change live expressions, animations or interaction state. Missing/invalid
     * measurements, scrolling content and viewport-dependent heights return null.
     */
    measureSize(): { width: number; height: number } | null {
        return measuredSize(this.document);
    }

    /** Operations executed in the last painted frame — available with measurement off. */
    getOpsPerFrame(): number {
        return this.document?.getOpsPerFrame() ?? 0;
    }

    async loadFromArrayBuffer(data: ArrayBuffer): Promise<CoreDocument> {
        this.stop();
        if (this.paintContext) this.paintContext.destroy();

        const buffer = RemoteComposeBuffer.fromArrayBuffer(data);
        const doc = new CoreDocument();
        doc.initFromBuffer(buffer);

        this.document = doc;

        // The header's declared size, captured before the override below replaces it with
        // the canvas size. It survives nowhere else: setWidth/setHeight overwrite the same
        // fields, so a host that wants to offer "show this at its natural size" has no way
        // to ask afterwards.
        this.naturalWidth = doc.getWidth();
        this.naturalHeight = doc.getHeight();

        // A host-supplied density wins; otherwise the document's own generation density, which
        // is what the baked render used. The ambient pixel ratio is the last resort.
        const density = resolveDensity(
            this.densityExplicit ? this.density : null,
            (doc.getProperty(Header.DOC_DENSITY_AT_GENERATION) as number) || 0,
            this.density,
        );
        if (!this.densityExplicit) this.density = density;
        // The viewport is in *physical pixels*, not dp — density is not divided out here.
        // Android hands RemoteComposeView its pixel width and sets the display density
        // alongside it; the dp→px conversion happens per-modifier in updateVariables, so
        // dividing here would apply it a second time. Verified against the device: a 980px
        // viewport at density 2.625 reproduces the phone's flow segmentation exactly, while
        // 980/2.625 = 373 puts one card per row.
        const docWidth = this.canvas.width;
        const docHeight = this.canvas.height;

        // Override document dimensions to match canvas
        doc.setWidth(docWidth);
        doc.setHeight(docHeight);

        // Create contexts — letting the old one go first, with the decoders and frames an
        // animated bitmap holds.
        if (this.paintContext) {
            if (typeof (this.paintContext as any).destroy === 'function') (this.paintContext as any).destroy();
            if (typeof (this.paintContext as any).dispose === 'function') (this.paintContext as any).dispose();
        }
        this.paintContext = new CanvasPaintContext(null as any, this.ctx);
        // A named family is fetched from the network mid-paint, so the first frame that uses one
        // paints in the fallback face. Repaint when it lands.
        this.paintContext.onFontLoaded = () => {
            this.document?.invalidateMeasure();
            this.scheduleRepaint();
        };
        this.paintContext.setBitmapVideos(this.bitmapVideos);
        this.paintContext.decodedBitmaps = this.decodedBitmaps;
        this.paintContext.setHostBitmaps(this.bitmaps);
        this.remoteContext = new WebRemoteContext(this.paintContext);

        // Wire up
        doc.initializeContext(this.remoteContext);
        this.remoteContext.setPaintContext(this.paintContext);
        this.paintContext.setContext(this.remoteContext);
        this.customHost.retire();
        this.remoteContext.setCustomHost(this.customHost);
        this.remoteContext.mWidth = docWidth;
        this.remoteContext.mHeight = docHeight;
        this.remoteContext.setDensity(density);
        // Reapply an armed sink so measurement covers this document from its first frame.
        if (this.measurementSink) this.remoteContext.setMeasurementSink(this.measurementSink);

        // Apply data operations first (load texts, bitmaps, paths, etc.)
        doc.applyDataOperations(this.remoteContext);

        // Texture paint requires decoded image sources. A fixed delay races image decoding and
        // leaves the first (and, for static documents, only) frame transparent on slower engines.
        await this.paintContext.bitmapsReady();

        if (this.onLoad) this.onLoad(doc);

        // Start rendering
        this.startTime = performance.now();
        this.renderFrame(this.startTime);

        return doc;
    }

    async loadFromUrl(url: string): Promise<CoreDocument> {
        const response = await fetch(url);
        if (!response.ok) throw new Error(`Document request failed: HTTP ${response.status}`);
        const data = await response.arrayBuffer();
        return this.loadFromArrayBuffer(data);
    }

    // LOCAL (rc-players): frames asked for while held, and how many have run only to settle layout.
    private holds = 0;
    private frameHeld = false;
    private settling = 0;
    private destroyed = false;

    /**
     * Holds drawing until the returned function is called, then draws once with the layout settled:
     * for a host about to load a document, size it and set its values, each of which would
     * otherwise draw. Holds nest. Release in a `finally`; releasing twice does nothing.
     */
    holdFrames(): () => void {
        this.holds++;
        let released = false;
        return () => {
            if (released) return;
            released = true;
            if (--this.holds > 0 || !this.frameHeld) return;
            this.frameHeld = false;
            if (!this.destroyed) this.settle();
        };
    }

    /** Draws until the layout stops changing. */
    private settle(): void {
        settleLayout(() => this.document, () => this.repaint());
    }

    // LOCAL (rc-players): whether the canvas is on screen; until the browser says, it counts as seen.
    private seen = true;
    private frameUnseen = false;
    private stopWatching: (() => void) | null | undefined;

    /** Whether the canvas is laid out in the page but scrolled out of sight. */
    private scrolledAway(): boolean {
        // Asked only by a document that moves with time. A canvas outside the page, or not laid
        // out, is one a host copies from: it is never out of sight.
        if (this.stopWatching === undefined) {
            this.stopWatching = watchOnScreen(this.canvas, (seen) => {
                this.seen = seen;
                if (!seen || !this.frameUnseen) return;
                this.frameUnseen = false;
                this.scheduleRepaint();
            });
        }
        return !this.seen && this.canvas.getClientRects().length > 0;
    }

    private renderFrame = (timestamp: number): void => {
        this.animationFrameId = null;
        if (this.holds > 0) { this.frameHeld = true; return; }
        if (!this.document || !this.remoteContext || !this.paintContext) return;

        const elapsed = (timestamp - this.startTime) / 1000;
        this.remoteContext.setAnimationTime(elapsed);
        this.remoteContext.currentTime = Date.now();

        this.ctx.setTransform(1, 0, 0, 1, 0, 0);
        this.ctx.clearRect(0, 0, this.canvas.width, this.canvas.height);

        // The engine already sizes the document to `context.mWidth` /
        // `context.mHeight` (which we keep in sync with the canvas in
        // `loadFromArrayBuffer` and `resize`).  For SIZING_SCALE
        // documents `paint()` applies its own translate+scale transform
        // internally; for everything else `paint()` does
        // `setWidth(context.mWidth)` so the content fills the context
        // space natively.  Either way, no outer ctx transform is needed
        // — applying one here would double-scale.
        this.mContentScale = 1;
        this.mContentOffsetX = 0;
        this.mContentOffsetY = 0;

        // Reset paint state
        this.paintContext.reset();
        this.paintContext.clearNeedsRepaint();

        // Paint the document — resolve theme
        const theme = resolveTheme(this.themeOverride);
        this.customHost.inputs?.beginFrame();
        this.document.paint(this.remoteContext, theme);
        this.customHost.inputs?.endFrame();

        // Notify variable listener after paint
        if (this.variableListener) {
            this.variableListener(this.remoteContext.mRemoteComposeState.getFloatEntries());
        }

        if (this.isPaused) return;

        // Schedule next frame if needed
        // LOCAL (rc-players): a paint that changed what the layout measures needs another frame,
        // or a still document keeps the sizes from before. Bounded, for one that never settles.
        const unsettled = this.document.needsMeasure() && ++this.settling < MAX_SETTLE_FRAMES;
        if (!this.document.needsMeasure()) this.settling = 0;
        const repaintDelay = unsettled ? 0 : this.document.needsRepaint();
        if (repaintDelay >= 0) {
            // LOCAL (rc-players): time going by is worth a frame only where someone can see it.
            const onlyForTime = !unsettled && this.document.repaintsOnlyForTime();
            if (onlyForTime && this.scrolledAway()) {
                this.frameUnseen = true;
                return;
            }
            if (onlyForTime && repaintDelay <= 1) {
                // LOCAL (rc-players): drawn less often while the page is late.
                requestPacedFrame(this.turn, this.renderFrame);
            } else if (repaintDelay <= 1) {
                this.animationFrameId = requestAnimationFrame(this.renderFrame);
            } else {
                this.repaintTimeoutId = setTimeout(() => {
                    this.repaintTimeoutId = null;
                    this.scheduleRepaint();
                }, repaintDelay);
            }
        }
    };

    stop(): void {
        this.cancelRepaint();
        if (this.pointerIsDown) {
            this.pointerIsDown = false;
            window.removeEventListener('pointermove', this.onPointerMove);
            window.removeEventListener('pointerup', this.onPointerUp);
            window.removeEventListener('pointercancel', this.onPointerCancel);
        }
    }

    private cancelRepaint(): void {
        // LOCAL (rc-players): nor does coming back on screen draw the frame that waits for it.
        this.frameUnseen = false;
        cancelPacedFrame(this.turn);
        if (this.repaintTimeoutId !== null) {
            clearTimeout(this.repaintTimeoutId);
            this.repaintTimeoutId = null;
        }
        if (this.animationFrameId !== null) {
            cancelAnimationFrame(this.animationFrameId);
            this.animationFrameId = null;
        }
    }

    /**
     * Stop, and release the WebGL context.
     *
     * `stop()` only cancels the animation frame; a document that used a shader still
     * holds a WebGL context afterwards. Callers showing many documents at once must
     * use this instead, or the browser's context limit silently blanks the earliest
     * ones.
     */
    destroy(): void {
        this.destroyed = true;
        this.stopWatching?.();
        this.customHost.inputs?.dispose();
        this.stop();
        this.canvas.removeEventListener('pointerdown', this.onPointerDown);
        if (this.paintContext) {
            this.paintContext.destroy();
        }
    }

    repaint(): void {
        this.cancelRepaint();
        if (this.document) {
            this.renderFrame(performance.now());
        }
    }

    /**
     * Resolves once every named font family this document has asked for is paintable.
     *
     * Only a single-shot renderer needs this — it has no later frame in which a face could appear,
     * so it must `await player.fontsReady()` between the first paint (which is what *discovers* the
     * families) and the frame it keeps. Interactive players get the same effect from the repaint the
     * player schedules when a face lands.
     */
    async fontsReady(): Promise<void> {
        await webFontsReady();
        // Every measurement taken before those faces landed was taken in the fallback, and the
        // caller's next call is the repaint whose frame it keeps. Painting into a stale box is not
        // a smaller error than painting in the wrong face: a `wdth 151` line measured at `wdth 100`
        // renders wider than the box and is clipped mid-word. `onFontLoaded` invalidates for the
        // faces that arrive through it, but a variant already marked done notifies no one, so this
        // is the guarantee the single-shot contract actually needs.
        this.document?.invalidateMeasure();
    }

    resize(newWidth: number, newHeight: number): void {
        this.canvas.width = newWidth;
        this.canvas.height = newHeight;
        const d = this.remoteContext?.getDensity() || this.density || 1;
        this.canvas.style.width = (newWidth / d) + 'px';
        this.canvas.style.height = (newHeight / d) + 'px';
        // Keep the engine's RemoteContext in sync with the new canvas
        // size so non-SIZING_SCALE documents re-flow into it on next
        // paint.  Without this the content would keep drawing at the
        // original load-time size. The layout space is canvas pixels 1:1
        // (matching loadFromArrayBuffer) — the generation density scales the
        // dp-typed modifiers, it is not a layout-space divisor, so dividing
        // here would shrink density>1 documents on every resize.
        if (this.remoteContext) {
            // Physical pixels, matching the load path — see the note there on why density
            // is not divided out.
            this.remoteContext.mWidth  = newWidth;
            this.remoteContext.mHeight = newHeight;
            // The DATA pass in CoreDocument.paint reloads
            // ID_WINDOW_WIDTH / ID_WINDOW_HEIGHT from these, so
            // expressions track the new size automatically.
        }
        if (this.document) {
            this.document.setWidth(newWidth);
            this.document.setHeight(newHeight);
            this.document.invalidateMeasure();
        }
        this.repaint();
    }

    /**
     * How embedded documents and videos are fetched: by path, relative to the page, unless
     * a page supplies its own — a deck opened off the disk cannot fetch, so its embeds
     * travel inside the page and this hands them over.
     */
    setEmbedResolver(resolver: EmbedResolver): void { this.customHost.setResolver(resolver); }

    /**
     * Bitmaps of the *next* document to load that should be drawn from a video instead of
     * their own bytes: image id → URL. An exporter transcodes an animated GIF once and hands
     * the page the result; the browser's video pipeline then does the decoding.
     */
    setBitmapVideos(videos: Record<string, string> | null): void { this.bitmapVideos = videos; }

    // LOCAL (rc-players): pictures for URL bitmaps, and those a prepared document already decoded.
    private bitmaps: Readonly<Record<string, HostBitmap>> | null = null;
    /** @internal */
    decodedBitmaps: Map<number, HTMLImageElement> | null = null;

    /**
     * Draws the document's URL bitmaps from [bitmaps], keyed by the URL the document names: the
     * player fetches none itself. Applies to the document showing and to later ones. A URL with no
     * picture draws nothing. The host keeps the pictures; the player never closes one.
     */
    setBitmaps(bitmaps: Readonly<Record<string, HostBitmap>> | null): void {
        this.bitmaps = bitmaps;
        if (!this.paintContext?.setHostBitmaps(bitmaps)) return;
        this.document?.invalidateMeasure();
        this.repaint();
    }

    /** Versioned capabilities are registered explicitly; read-only hosts keep useful fallbacks. */
    configureInputs(options: InputOptions): void {
        this.customHost.inputs?.dispose();
        this.inputEditing = options.editable;
        this.customHost.inputs = new WebInputComponents(this.canvas, options);
        this.repaint();
    }
    inputCapabilities(): { components: string[]; editing: boolean } {
        return { components: this.customHost.inputs ? [Input.TEXT, Input.CHOICE, Input.TOGGLE, Input.NUMBER, Input.RANGE] : [], editing: this.inputEditing };
    }
    // The camera take for the slide being shown (a recording of the speaker), and where its
    // narration has got to. With a take set, a camera box draws it instead of asking the
    // viewer for their own camera.
    setCameraTake(src: string | null, framed = false): void { this.customHost.setCameraTake(src, framed); }
    setCameraTakeTime(seconds: number, playing: boolean): void {
        this.customHost.setCameraTakeTime(seconds, playing);
    }
    getCustomHost(): WebCustomHost { return this.customHost; }

    getDocument(): CoreDocument | null { return this.document; }
    getRemoteContext(): WebRemoteContext | null { return this.remoteContext; }

    /**
     * Capture a screenshot of the current canvas as a PNG Blob.
     *
     * Usage:
     *   const blob = await player.screenshot();
     *   // Download:
     *   const a = document.createElement('a');
     *   a.href = URL.createObjectURL(blob);
     *   a.download = 'screenshot.png';
     *   a.click();
     *
     *   // Or get as data URL:
     *   const url = await player.screenshotDataURL();
     */
    async screenshot(type = 'image/png', quality?: number): Promise<Blob> {
        return this.withInputSnapshot(() => new Promise((resolve, reject) => {
            this.canvas.toBlob(
                (blob) => blob ? resolve(blob) : reject(new Error('toBlob failed')),
                type, quality
            );
        }));
    }

    /** Capture a screenshot as a data URL string (e.g. "data:image/png;base64,..."). */
    screenshotDataURL(type = 'image/png', quality?: number): string {
        return this.withInputSnapshot(() => this.canvas.toDataURL(type, quality));
    }

    private withInputSnapshot<T>(capture: () => T): T {
        const inputs = this.customHost.inputs;
        if (!inputs) return capture();
        try { return inputs.withCanvasExport(() => { this.repaint(); return capture(); }); }
        finally { this.repaint(); }
    }

    /** Save a screenshot as a file download. */
    async saveScreenshot(filename = 'screenshot.png'): Promise<void> {
        const blob = await this.screenshot();
        const url = URL.createObjectURL(blob);
        const a = document.createElement('a');
        a.href = url;
        a.download = filename;
        a.click();
        URL.revokeObjectURL(url);
    }
}

// Re-export public API
import { createPlayer, RcPlayerElement, base64ToArrayBuffer } from './RcPlayerElement';
export { createPlayer, RcPlayerElement, base64ToArrayBuffer };
export { WebCustomHost, parseEmbedConfig, fitInto } from './CustomHosts';
export { pinClock } from '../core/ClockPin';
export { createHostApi } from './HostApi';
export { prepareDocument, PreparedDocument, PreparedCard } from './PreparedDocument';
export type { CardFrame, PreparedCardOptions } from './PreparedDocument';
export type { HostBitmap } from './CanvasPaintContext';
export { decompressDocument, isCompressed } from '../core/Compression';
export type { HostApi, HostType, HostValue } from './HostApi';
export { createSnapshot } from '../core/RemoteClock';
export type { EmbedResolver } from './CustomHosts';
export type { RcPlayerOptions, RcPlayerHandle } from './RcPlayerElement';
// Named-family web fonts. `configureWebFonts` is the switch an embedder needs: a webview whose CSP
// forbids the font origins, or a hermetic CI lane, turns it off and renders the fallback stack.
export { configureWebFonts, webFontsReady, googleFontsUrl, googleFontsAxisUrl, ensureWebFont, registerEmbeddedFont, releaseEmbeddedFont, embeddedFontDescriptors, parseFamily, cssQuoted, resetWebFonts, GOOGLE_PREFIX } from './WebFonts';
export { namedFontStack, cssFontStackFor } from './CanvasPaintContext';
export type { WebFontConfig } from './WebFonts';
export type { MeasurementSink, FrameMeasurement, TypeCount, InstanceCount } from '../core/OperationMeasurement';

// Auto-initialize if running in browser
if (typeof window !== 'undefined') {
    (window as any).RcdPlayer = RcdPlayer;
    (window as any).RC = {
        RcdPlayer,
        createPlayer,
        RcPlayerElement,
        base64ToArrayBuffer
    };

    // Register <rc-player> custom element
    if (!customElements.get('rc-player')) {
        customElements.define('rc-player', RcPlayerElement);
    }
}

export { Input, WebInputComponents } from './InputComponents';
export type { InputOptions } from './InputComponents';

export { inputDocument } from './InputDocument';

export { InputChrome, inputValueIsValid } from './InputContract';
export type { InputKind, InputChromeStyle } from './InputContract';
export type { InputField } from './InputDocument';
