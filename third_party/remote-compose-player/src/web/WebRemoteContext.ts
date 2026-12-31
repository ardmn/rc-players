// WebRemoteContext: concrete RemoteContext for web/Canvas playback.

import { RemoteContext } from '../core/RemoteContext';
import type { RemoteClock } from '../core/RemoteClock';
import { SYSTEM_CLOCK } from '../core/RemoteClock';
import type { VariableSupport } from '../core/VariableSupport';
import type { CanvasPaintContext } from './CanvasPaintContext';
import { getDefaultSystemColor } from '../core/DefaultSystemColors';

export class WebRemoteContext extends RemoteContext {
    private canvasPaintContext: CanvasPaintContext;

    // Named variable tracking
    // LOCAL (rc-players): `ids` is every variable declared with the name, since a value shared by
    // several canvases is declared in each; `id` is the latest.
    private namedVariables = new Map<string, { id: number; type: number; ids: Set<number> }>();
    private namedColorOverrides = new Map<string, number>();
    private namedStringOverrides = new Map<string, string>();
    private namedBooleanOverrides = new Map<string, boolean>();
    private namedIntegerOverrides = new Map<string, number>();
    private namedFloatOverrides = new Map<string, number>();

    constructor(paintContext: CanvasPaintContext, clock: RemoteClock = SYSTEM_CLOCK) {
        super(clock);
        this.canvasPaintContext = paintContext;
        this.mPaintContext = paintContext;
    }

    // --- Path data ---

    loadPathData(instanceId: number, winding: number, path: Int32Array): void {
        this.mRemoteComposeState.putPathData(instanceId, path);
        this.mRemoteComposeState.putPathWinding(instanceId, winding);
        this.canvasPaintContext.loadPathData(instanceId, winding, path);
    }

    getPathData(instanceId: number): Int32Array | null {
        return this.mRemoteComposeState.getPathData(instanceId);
    }

    // --- Variables ---

    loadVariableName(varName: string, varId: number, varType: number): void {
        const known = this.namedVariables.get(varName);
        const ids = known?.type === varType ? known.ids.add(varId) : new Set([varId]);
        this.namedVariables.set(varName, { id: varId, type: varType, ids });

        // Apply default Material Design system color if this is a color variable
        // with a known system name and no explicit override has been set.
        if (varType === 2) { // COLOR_TYPE
            const lookupName = varName.startsWith('color.') ? varName.substring(6) : varName;
            const defaultColor = getDefaultSystemColor(lookupName);
            if (defaultColor !== undefined && !this.namedColorOverrides.has(varName)) {
                this.mRemoteComposeState.overrideColor(varId, defaultColor);
            }
        }
    }

    /** The document's named variables: name -> {id, type} (NamedVariable's STRING_TYPE .. FLOAT_ARRAY_TYPE). */
    getNamedVariables(): Map<string, { id: number; type: number }> {
        return this.namedVariables;
    }

    private idsOf(name: string): Iterable<number> {
        return this.namedVariables.get(name)?.ids ?? [];
    }

    getVariableNameMap(): Map<number, string> {
        const map = new Map<number, string>();
        this.namedVariables.forEach(({ ids }, name) => ids.forEach((id) => map.set(id, name)));
        return map;
    }

    // --- Color ---

    loadColor(id: number, color: number): void {
        this.mRemoteComposeState.updateColor(id, color);
    }

    setNamedColorOverride(colorName: string, color: number): void {
        this.namedColorOverrides.set(colorName, color);
        for (const id of this.idsOf(colorName)) this.mRemoteComposeState.overrideColor(id, color);
    }

    getColor(id: number): number { return this.mRemoteComposeState.getColor(id); }

    // --- String ---

    setNamedStringOverride(stringName: string, value: string): void {
        this.namedStringOverrides.set(stringName, value);
        for (const id of this.idsOf(stringName)) {
            this.mRemoteComposeState.overrideData(id, value);
            // Text is drawn from the paint context's cache, not the state's data map: without
            // this the override was stored and never shown.
            this.canvasPaintContext.loadText(id, value);
        }
    }

    clearNamedStringOverride(stringName: string): void {
        this.namedStringOverrides.delete(stringName);
        for (const id of this.idsOf(stringName)) this.mRemoteComposeState.clearDataOverride(id);
    }

    // --- Boolean ---

    setNamedBooleanOverride(booleanName: string, value: boolean): void {
        this.namedBooleanOverrides.set(booleanName, value);
    }

    clearNamedBooleanOverride(booleanName: string): void {
        this.namedBooleanOverrides.delete(booleanName);
    }

    // --- Integer ---

    setNamedIntegerOverride(integerName: string, value: number): void {
        this.namedIntegerOverrides.set(integerName, value);
        for (const id of this.idsOf(integerName)) this.mRemoteComposeState.overrideInteger(id, value);
    }

    clearNamedIntegerOverride(integerName: string): void {
        this.namedIntegerOverrides.delete(integerName);
        for (const id of this.idsOf(integerName)) this.mRemoteComposeState.clearIntegerOverride(id);
    }

    // --- Float ---

    setNamedFloatOverride(floatName: string, value: number): void {
        this.namedFloatOverrides.set(floatName, value);
        for (const id of this.idsOf(floatName)) this.mRemoteComposeState.overrideFloat(id, value);
    }

    clearNamedFloatOverride(floatName: string): void {
        this.namedFloatOverrides.delete(floatName);
        for (const id of this.idsOf(floatName)) this.mRemoteComposeState.clearFloatOverride(id);
    }

    // --- Long ---

    setNamedLong(_name: string, _value: number): void { /* stub */ }

    // --- Data ---

    setNamedDataOverride(dataName: string, value: any): void {
        for (const id of this.idsOf(dataName)) this.mRemoteComposeState.overrideData(id, value);
    }

    clearNamedDataOverride(dataName: string): void {
        for (const id of this.idsOf(dataName)) this.mRemoteComposeState.clearDataOverride(id);
    }

    /** A float array the document exports by name (DataListFloat), replaced by the host. */
    setNamedFloatArrayOverride(name: string, values: ArrayLike<number>): void {
        for (const id of this.idsOf(name)) this.mRemoteComposeState.overrideFloatArray(id, values);
    }

    clearNamedFloatArrayOverride(name: string): void {
        for (const id of this.idsOf(name)) this.mRemoteComposeState.clearFloatArrayOverride(id);
    }

    // --- Collections & DataMaps ---

    addCollection(id: number, collection: any): void {
        this.mRemoteComposeState.addCollection(id, collection);
    }

    putDataMap(id: number, map: any): void { this.mRemoteComposeState.putDataMap(id, map); }
    getDataMap(id: number): any { return this.mRemoteComposeState.getDataMap(id); }

    // --- Actions ---

    runAction(id: number, metadata: string): void {
        this.mDocument?.runAction(id, metadata);
    }

    runNamedAction(id: number, value: any): void {
        const name = this.mRemoteComposeState.getFromId(id) as string;
        this.mDocument?.runNamedAction(name, value);
    }

    // --- Objects ---

    putObject(id: number, value: any): void { this.mRemoteComposeState.updateObject(id, value); }
    getObject(id: number): any { return this.mRemoteComposeState.getObject(id); }

    // --- Haptic ---

    hapticEffect(_type: number): void { /* no-op on web */ }

    // --- Bitmap ---

    loadBitmap(imageId: number, encoding: number, type: number,
               width: number, height: number, bitmap: Uint8Array): void {
        this.canvasPaintContext.loadBitmap(imageId, encoding, type, width, height, bitmap);
    }

    // --- Font ---

    override loadFont(fontId: number, fontData: Uint8Array): void {
        super.loadFont(fontId, fontData);
        this.canvasPaintContext.loadFont(fontId, fontData);
    }

    // --- Text ---

    loadText(id: number, text: string): void {
        // A host-set string wins over the document's own DATA_TEXT, which the data pass
        // reloads every frame — as RemoteComposeState.updateData does for other data.
        if (this.mRemoteComposeState.isDataOverridden(id)) return;
        // LOCAL (rc-players): tell what draws this text, as the reference's updateData does. A text
        // joined from others kept the size of its first value, and was clipped to it.
        const changed = this.canvasPaintContext.getText(id) !== text;
        this.mRemoteComposeState.cacheDataWithId(id, text);
        this.canvasPaintContext.loadText(id, text);
        if (changed) this.mRemoteComposeState.markVariableDirty(id);
    }

    getText(id: number): string | null {
        return this.canvasPaintContext.getText(id);
    }

    // --- Float ---

    loadFloat(id: number, value: number): void { this.mRemoteComposeState.updateFloat(id, value); }
    overrideFloat(id: number, value: number): void { this.mRemoteComposeState.overrideFloat(id, value); }
    getFloat(id: number): number { return this.mRemoteComposeState.getFloat(id); }

    // --- Integer ---

    loadInteger(id: number, value: number): void { this.mRemoteComposeState.updateInteger(id, value); }
    overrideInteger(id: number, value: number): void { this.mRemoteComposeState.overrideInteger(id, value); }
    getInteger(id: number): number { return this.mRemoteComposeState.getInteger(id); }
    getLong(id: number): number { return this.mRemoteComposeState.getInteger(id); }

    // --- Text override ---

    overrideText(id: number, valueId: number): void {
        const text = this.mRemoteComposeState.getFromId(valueId) as string;
        if (text) this.loadText(id, text);
    }

    // --- Animated float ---

    loadAnimatedFloat(_id: number, _animatedFloat: any): void { /* stub */ }

    // --- Shader ---

    loadShader(id: number, value: any): void {
        this.mRemoteComposeState.updateObject(id, value);
    }

    getShader(id: number): any {
        return this.mRemoteComposeState.getObject(id);
    }

    // --- Sound (Web Audio) ---

    private audioContext: AudioContext | null = null;
    private soundBytes = new Map<number, Uint8Array>();
    private soundBuffers = new Map<number, AudioBuffer>();
    private soundDecoding = new Set<number>();

    private getAudioContext(): AudioContext | null {
        try {
            if (!this.audioContext) {
                const Ctor =
                    (typeof window !== 'undefined' &&
                        ((window as any).AudioContext || (window as any).webkitAudioContext)) ||
                    (typeof AudioContext !== 'undefined' ? AudioContext : undefined);
                if (!Ctor) return null;
                this.audioContext = new Ctor();
            }
            return this.audioContext;
        } catch (e) {
            console.warn('RemoteCompose: failed to create AudioContext', e);
            return null;
        }
    }

    loadSound(id: number, data: Uint8Array): void {
        try {
            // Store the raw bytes; decode lazily on play. Keep a copy so the
            // backing buffer is stable for an eventual decodeAudioData call.
            // LOCAL (rc-players): the document re-applies its sound data every frame. Unchanged
            // bytes keep the decoded buffer and any decode in flight, or a looping document would
            // drop each decode before it lands and never play.
            const prior = this.soundBytes.get(id);
            if (prior && prior.length === data.length && prior.every((v, i) => v === data[i])) return;
            this.soundBytes.set(id, data.slice());
            this.soundBuffers.delete(id);
        } catch (e) {
            console.warn(`RemoteCompose: loadSound(${id}) failed`, e);
        }
    }

    playSound(id: number): void {
        try {
            const ctx = this.getAudioContext();
            if (!ctx) return;

            // Browsers require a user gesture; resume() may reject until then.
            ctx.resume?.().catch(() => { /* not yet allowed */ });

            const cached = this.soundBuffers.get(id);
            if (cached) {
                this.startBuffer(ctx, cached, id);
                return;
            }

            const bytes = this.soundBytes.get(id);
            if (!bytes || this.soundDecoding.has(id)) return;
            this.soundDecoding.add(id);

            // decodeAudioData needs an ArrayBuffer copy of the bytes.
            const arrayBuf = bytes.slice().buffer;
            const decoded = ctx.decodeAudioData(arrayBuf as ArrayBuffer);
            if (decoded && typeof (decoded as Promise<AudioBuffer>).then === 'function') {
                (decoded as Promise<AudioBuffer>)
                    .then((buffer) => {
                        this.soundDecoding.delete(id);
                        if (this.soundBytes.get(id) !== bytes) return;   // replaced meanwhile
                        this.soundBuffers.set(id, buffer);
                        this.startBuffer(ctx, buffer, id);
                    })
                    .catch((e) => { this.soundDecoding.delete(id); console.warn(`RemoteCompose: decode sound(${id}) failed`, e); });
            } else {
                this.soundDecoding.delete(id);
            }
        } catch (e) {
            this.soundDecoding.delete(id);
            console.warn(`RemoteCompose: playSound(${id}) failed`, e);
        }
    }

    // One voice per sound, as Android's SoundSupport: playing a sound that is still playing
    // restarts it rather than layering a copy (a playSound in a canvas runs every frame its
    // condition holds).
    private soundSources = new Map<number, AudioBufferSourceNode>();

    private startBuffer(ctx: AudioContext, buffer: AudioBuffer, id: number): void {
        try {
            const previous = this.soundSources.get(id);
            if (previous) { try { previous.stop(); } catch { /* already ended */ } }
            const source = ctx.createBufferSource();
            this.soundSources.set(id, source);
            source.onended = () => { if (this.soundSources.get(id) === source) this.soundSources.delete(id); };
            source.buffer = buffer;
            const gain = ctx.createGain();
            gain.gain.value = 1;
            source.connect(gain).connect(ctx.destination);
            source.start(0);
        } catch (e) {
            console.warn('RemoteCompose: startBuffer failed', e);
        }
    }

    // --- Listeners ---

    listensTo(id: number, variableSupport: VariableSupport): void {
        this.mRemoteComposeState.listenToVar(id, variableSupport);
    }

    // --- Click areas ---

    addClickArea(id: number, contentDescriptionId: number, left: number, top: number,
                 right: number, bottom: number, metadataId: number): void {
        const cd = (this.mRemoteComposeState.getFromId(contentDescriptionId) as string) ?? '';
        const meta = (this.mRemoteComposeState.getFromId(metadataId) as string) ?? '';
        this.mDocument?.addClickArea(id, cd, left, top, right, bottom, meta);
    }

    // --- Update ops ---

    updateOps(): number {
        return this.mRemoteComposeState.getOpsToUpdate(this, Date.now());
    }
}
