// LOCAL (rc-players): one parsed document that draws many cards.
//
//   const prepared = RC.prepareDocument(bytes);
//   const card = prepared.createCard(canvas, { onAction: (name, value) => { ... } });
//   await card.show({ values: { title: 'Keynote' }, width: 720, height: 400, density: 2 });
//   card.destroy();
//   prepared.destroy();
//
// A player parses, lays out and keeps a document of its own, which is most of what a grid of cards
// costs. Cards of one document differ only in their values and pictures, so here one live document
// takes each card's values in turn and draws it on that card's canvas. A card that is pressed, or that
// moves and is on screen, gets a player of its own on the same canvas, and keeps it.

import { CoreDocument } from '../core/CoreDocument';
import type { Operation } from '../core/Operation';
import { RemoteComposeBuffer } from '../core/RemoteComposeBuffer';
import { BitmapData } from '../core/operations/DataOperations';
import { PlaySound } from '../core/operations/SoundOperations';
import { Custom } from '../core/operations/layout/managers/Custom';
import { CanvasPaintContext } from './CanvasPaintContext';
import type { HostBitmap } from './CanvasPaintContext';
import { acceptsNamed, namedTypes, writeNamed } from './HostApi';
import type { HostType, HostValue } from './HostApi';
import { RcdPlayer } from './main';
import { watchOnScreen } from './onScreen';
import { measuredSize, settleLayout } from './settle';
import { resolveTheme } from './theme';
import type { ThemeChoice } from './theme';
import { WebRemoteContext } from './WebRemoteContext';

/** What one card shows. */
export interface CardFrame {
    /** Named values, as `HostApi.set` takes them. A name the document doesn't have is ignored. */
    values: Readonly<Record<string, HostValue>>;
    /** Pictures for the document's URL bitmaps, as `RcdPlayer.setBitmaps` takes them. */
    bitmaps?: Readonly<Record<string, HostBitmap>>;
    /** The canvas size, in physical pixels. */
    width: number;
    height: number;
    density: number;
    /** Takes the content's own height, when it has one, instead of [height]. */
    fitHeight?: boolean;
    /** The least height [fitHeight] takes, in physical pixels. */
    minHeight?: number;
    theme?: ThemeChoice;
}

export interface PreparedCardOptions {
    /** A host named action the card's document sent. */
    onAction?(name: string, value: unknown): void;
}

/** Live documents kept for one prepared document, each for its own set of value names. */
const MAX_STAGES = 4;

export function prepareDocument(data: ArrayBuffer): PreparedDocument {
    return new PreparedDocument(data);
}

export class PreparedDocument {
    /** Resolves when the document's own bitmaps are decoded; a card shown before then waits for it. */
    readonly ready: Promise<void>;
    private isReady = false;
    private readonly stages = new Map<string, Stage>();
    private readonly cards = new Set<PreparedCard>();
    private fontFrame: number | null = null;
    private destroyed = false;
    /** @internal The document's own bitmaps, decoded once for every card. */
    readonly decodedBitmaps = new Map<number, HTMLImageElement>();
    /** @internal Whether every card needs a player: the document has content one can't draw for many. */
    readonly needsPlayer: boolean;
    private readonly types: Record<string, HostType>;

    /** @internal */
    constructor(readonly data: ArrayBuffer) {
        // The density cards are most likely shown at; another one parses its own.
        const density = window.devicePixelRatio || 1;
        const first = new Stage(this, density);
        this.needsPlayer = needsPlayer(first.document.getOperations());
        this.types = namedTypes(first.context);
        this.unclaimed = { stage: first, density };
        this.ready = first.paint.bitmapsReady().then(() => { this.isReady = true; });
    }

    /** The parse the constructor needed, for the first set of names a card asks for. */
    private unclaimed: { stage: Stage; density: number } | null;

    /** The document's named variables and their types. */
    variables(): Record<string, HostType> { return { ...this.types }; }

    /** A card of this document on [canvas]. */
    createCard(canvas: HTMLCanvasElement, options: PreparedCardOptions = {}): PreparedCard {
        if (this.destroyed) throw new Error('The prepared document is destroyed');
        const card = new PreparedCard(this, canvas, options, () => this.cards.delete(card));
        this.cards.add(card);
        return card;
    }

    /** Destroys the document and its cards. */
    destroy(): void {
        if (this.destroyed) return;
        this.destroyed = true;
        if (this.fontFrame !== null) cancelAnimationFrame(this.fontFrame);
        for (const card of [...this.cards]) card.destroy();
        this.unclaimed?.stage.destroy();
        for (const stage of this.stages.values()) stage.destroy();
        this.stages.clear();
    }

    /** @internal */
    whenReady(): Promise<void> | null { return this.isReady ? null : this.ready; }

    /** @internal Which live document [frame] can be drawn from: its density, theme and the names it sets. */
    stageKey(frame: CardFrame): string {
        const set = Object.keys(frame.values).filter((name) => acceptsNamed(this.types[name], frame.values[name]));
        return JSON.stringify([frame.density, frame.theme ?? 'auto', ...set.sort()]);
    }

    /**
     * @internal The live document for cards with [frame]'s set of names. A name one card sets and
     * the next leaves out would keep the first card's value, so each set of names has its own.
     */
    stageFor(frame: CardFrame): Stage {
        const key = this.stageKey(frame);
        let stage = this.stages.get(key);
        if (stage) {
            this.stages.delete(key);
        } else {
            if (this.unclaimed?.density === frame.density) {
                stage = this.unclaimed.stage;
                this.unclaimed = null;
            } else {
                stage = new Stage(this, frame.density);
            }
            if (this.stages.size >= MAX_STAGES) {
                const [oldest, dropped] = this.stages.entries().next().value!;
                this.stages.delete(oldest);
                dropped.destroy();
            }
        }
        this.stages.set(key, stage);
        return stage;
    }

    /** @internal A font arrived: what was drawn in the fallback face is drawn again, once. */
    fontsChanged = (): void => {
        if (this.destroyed || this.fontFrame !== null) return;
        this.fontFrame = requestAnimationFrame(() => {
            this.fontFrame = null;
            for (const card of this.cards) card.redraw();
        });
    };
}

export class PreparedCard {
    private frame: CardFrame | null = null;
    private live: RcdPlayer | null = null;
    private loading: Promise<void> | null = null;
    private shownValues = new Map<string, string>();
    private measured: { width: number; height: number } | null = null;
    private drawn = false;
    private destroyed = false;
    /** Set while a card that moves waits to be seen. */
    private stopWatching: (() => void) | null = null;
    /** The press that asked for a player, until it can take it. */
    private press: PointerEvent[] | null = null;

    /** @internal */
    constructor(
        private readonly prepared: PreparedDocument,
        readonly canvas: HTMLCanvasElement,
        private readonly options: PreparedCardOptions,
        private readonly onDestroy: () => void,
    ) {
        canvas.addEventListener('pointerdown', this.onPointerDown);
    }

    /** The card's own player, once it is pressed or moves on screen; null while it is only drawn. */
    get player(): RcdPlayer | null { return this.live; }

    /** The content's own size in physical pixels, as `RcdPlayer.measureSize`. */
    measureSize(): { width: number; height: number } | null {
        return this.live && !this.loading ? this.live.measureSize() : this.measured;
    }

    /**
     * Draws [frame]: before returning, when the document is ready and the card has no player.
     * Resolves false when a newer call or [destroy] came first.
     */
    async show(frame: CardFrame): Promise<boolean> {
        if (this.destroyed) return false;
        // Another set of names, density or theme is another document state: start over from it.
        if (this.live && this.frame && this.prepared.stageKey(this.frame) !== this.prepared.stageKey(frame)) this.dropPlayer();
        this.frame = frame;
        if (!this.live) {
            const waiting = this.prepared.whenReady();
            if (waiting) await waiting;
            if (this.destroyed || this.frame !== frame) return false;
            if (!this.live) this.draw(frame);
        }
        if (this.loading) await this.loading;
        if (this.destroyed || this.frame !== frame) return false;
        this.updatePlayer(frame);
        return true;
    }

    /** Draws the last frame at another size. */
    resize(width: number, height: number, density: number): void {
        if (this.frame) void this.show({ ...this.frame, width, height, density, fitHeight: false });
    }

    destroy(): void {
        if (this.destroyed) return;
        this.destroyed = true;
        this.canvas.removeEventListener('pointerdown', this.onPointerDown);
        this.stopWatching?.();
        this.dropPlayer();
        this.onDestroy();
    }

    /** @internal Draws the last frame again, fitting its height again; a player does so itself. */
    redraw(): void {
        if (this.drawn && !this.live && this.frame) this.draw(this.frame);
    }

    private draw(frame: CardFrame): void {
        if (!this.prepared.needsPlayer) {
            const result = this.prepared.stageFor(frame).draw(this.canvas, frame);
            this.measured = result.measured;
            this.drawn = true;
            this.stopWatching?.();
            this.stopWatching = null;
            if (result.still) return;
            // The picture is up; a player that moves it can wait until the card is seen.
            this.stopWatching = watchOnScreen(this.canvas, (seen) => { if (seen) this.startPlayer(); });
            if (this.stopWatching) return;
        } else {
            sizeCanvas(this.canvas, frame.width, frame.height, frame.density);
        }
        this.startPlayer();
    }

    /** Gives the card a player of its own, showing the same frame. */
    private startPlayer(): void {
        if (this.live || !this.frame) return;
        this.stopWatching?.();
        this.stopWatching = null;
        this.canvas.removeEventListener('pointerdown', this.onPointerDown);
        const player = new RcdPlayer(this.canvas);
        this.live = player;
        this.shownValues.clear();
        const release = player.holdFrames();
        player.decodedBitmaps = this.prepared.decodedBitmaps;
        player.setDensity(this.frame.density);
        player.setTheme(this.frame.theme ?? 'auto');
        player.setBitmaps(this.frame.bitmaps ?? {});
        const loading = player.loadFromArrayBuffer(this.prepared.data).then((document) => {
            if (this.live !== player) return;
            document.addActionCallback({
                onAction: (name: string, value: unknown) => {
                    if (this.live === player) this.options.onAction?.(name, value);
                },
            });
            this.bindPlayer(player, this.frame!);
        }).finally(() => {
            release();
            if (this.live !== player) return;
            this.loading = null;
            // Only now, drawn once with its values, does the content have its height.
            if (this.frame) this.fitPlayer(player, this.frame);
            const press = this.press;
            this.endPress();
            if (press) player.replayPress(press);
        });
        this.loading = loading;
        // show() awaits it and reports; a press has nobody to report to, and keeps its picture.
        loading.catch((e) => console.warn('PreparedCard: the document could not be played', e));
    }

    /** Moves the player to [frame], drawing once. */
    private updatePlayer(frame: CardFrame): void {
        if (!this.live || this.loading) return;
        this.bindPlayer(this.live, frame);
        this.fitPlayer(this.live, frame);
    }

    private bindPlayer(player: RcdPlayer, frame: CardFrame): void {
        const context = player.getRemoteContext();
        if (!context) return;
        const release = player.holdFrames();
        try {
            let changed = false;
            for (const [name, value] of Object.entries(frame.values)) {
                const text = JSON.stringify(value);
                if (this.shownValues.get(name) === text) continue;
                if (writeNamed(context, name, value)) changed = true;
                this.shownValues.set(name, text);
            }
            player.setBitmaps(frame.bitmaps ?? {});
            if (!frame.fitHeight && (this.canvas.width !== frame.width || this.canvas.height !== frame.height)) {
                player.resize(frame.width, frame.height);
            } else if (this.canvas.width !== frame.width) {
                player.resize(frame.width, this.canvas.height);
            }
            if (changed) player.repaint();
        } finally {
            release();
        }
    }

    /** Takes the height the content has in the last layout. */
    private fitPlayer(player: RcdPlayer, frame: CardFrame): void {
        if (!frame.fitHeight) return;
        const height = fittedHeight(frame, player.measureSize());
        if (height !== this.canvas.height) player.resize(frame.width, height);
    }

    private dropPlayer(): void {
        this.endPress();
        if (!this.live) return;
        this.live.destroy();
        this.live = null;
        this.loading = null;
        if (!this.destroyed) this.canvas.addEventListener('pointerdown', this.onPointerDown);
    }

    private readonly onPointerDown = (event: PointerEvent): void => {
        if (!this.drawn || this.live) return;
        this.press = [event];
        window.addEventListener('pointermove', this.onPressEvent);
        window.addEventListener('pointerup', this.onPressEvent);
        window.addEventListener('pointercancel', this.onPressEvent);
        this.startPlayer();
    };

    private readonly onPressEvent = (event: PointerEvent): void => { this.press?.push(event); };

    private endPress(): void {
        if (!this.press) return;
        this.press = null;
        window.removeEventListener('pointermove', this.onPressEvent);
        window.removeEventListener('pointerup', this.onPressEvent);
        window.removeEventListener('pointercancel', this.onPressEvent);
    }
}

/** One live document that draws cards in turn. */
class Stage {
    readonly document = new CoreDocument();
    readonly paint: CanvasPaintContext;
    readonly context: WebRemoteContext;
    /** Where a card is painted until its layout settles, so its canvas is painted once. */
    private readonly scratch: HTMLCanvasElement;
    private readonly fontsChanged: () => void;

    constructor(prepared: PreparedDocument, density: number) {
        this.scratch = document.createElement('canvas');
        this.scratch.width = this.scratch.height = 1;
        this.paint = new CanvasPaintContext(null as any, this.scratch.getContext('2d')!);
        // Its own function: the font registry tells listeners apart by identity.
        this.fontsChanged = () => prepared.fontsChanged();
        this.paint.onFontLoaded = this.fontsChanged;
        this.paint.decodedBitmaps = prepared.decodedBitmaps;
        this.paint.setHostBitmaps({});
        this.document.initFromBuffer(RemoteComposeBuffer.fromArrayBuffer(prepared.data));
        this.context = new WebRemoteContext(this.paint);
        this.document.initializeContext(this.context);
        this.context.setPaintContext(this.paint);
        this.paint.setContext(this.context);
        // The difference between one card and the next is not a change to animate.
        this.context.setAnimationEnabled(false);
        this.context.mWidth = this.document.getWidth();
        this.context.mHeight = this.document.getHeight();
        this.context.setDensity(density);
        this.document.applyDataOperations(this.context);
    }

    /** Draws [frame] on [canvas]; `still` is false when the document wants another frame later. */
    draw(canvas: HTMLCanvasElement, frame: CardFrame): { measured: { width: number; height: number } | null; still: boolean } {
        const { context, document, paint } = this;
        const theme = resolveTheme(frame.theme ?? 'auto');
        paint.forgetBuffers();
        for (const [name, value] of Object.entries(frame.values)) writeNamed(context, name, value);
        paint.setHostBitmaps(frame.bitmaps ?? {});
        this.size(frame.width, frame.height);
        const target = this.scratch.getContext('2d')!;
        settleLayout(() => document, () => this.paintOn(target, theme));

        const measured = measuredSize(document);
        const height = frame.fitHeight ? fittedHeight(frame, measured) : frame.height;
        if (height !== frame.height) this.size(frame.width, height);
        sizeCanvas(canvas, frame.width, height, frame.density);
        const visible = canvas.getContext('2d')!;
        this.paintOn(visible, theme);
        if (document.needsMeasure()) settleLayout(() => document, () => this.paintOn(visible, theme));
        paint.setCanvas(target);
        return { measured, still: document.needsRepaint() < 0 };
    }

    destroy(): void {
        this.paint.destroy();
        this.paint.dispose();
    }

    private size(width: number, height: number): void {
        this.context.mWidth = width;
        this.context.mHeight = height;
        this.document.setWidth(width);
        this.document.setHeight(height);
        this.document.invalidateMeasure();
    }

    private paintOn(target: CanvasRenderingContext2D, theme: number): void {
        target.setTransform(1, 0, 0, 1, 0, 0);
        target.clearRect(0, 0, target.canvas.width, target.canvas.height);
        this.paint.setCanvas(target);
        this.paint.reset();
        this.paint.clearNeedsRepaint();
        this.context.setAnimationTime(0);
        this.context.currentTime = Date.now();
        this.document.paint(this.context, theme);
    }
}

const fittedHeight = (frame: CardFrame, measured: { height: number } | null): number =>
    measured ? Math.max(frame.minHeight ?? 1, Math.round(measured.height)) : frame.height;

function sizeCanvas(canvas: HTMLCanvasElement, width: number, height: number, density: number): void {
    if (canvas.width !== width) canvas.width = width;
    if (canvas.height !== height) canvas.height = height;
    canvas.style.width = `${width / density}px`;
    canvas.style.height = `${height / density}px`;
}

/** Content that belongs to one card's canvas or plays by itself: embeds and inputs, sounds, GIFs. */
function needsPlayer(operations: Operation[]): boolean {
    return operations.some((operation) => {
        if (operation instanceof Custom || operation instanceof PlaySound) return true;
        if (operation instanceof BitmapData && operation.isGif()) return true;
        const children = (operation as { getList?: () => Operation[] }).getList?.();
        return Array.isArray(children) && needsPlayer(children);
    });
}
