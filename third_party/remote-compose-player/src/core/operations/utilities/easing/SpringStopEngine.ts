// SpringStopEngine: physics-based spring animation using damped harmonic motion.

import { intBitsToFloat } from '../../Utils';

/** The most steps one frame is worked out in. */
const MAX_STEPS = 1000;

export class SpringStopEngine {
    private mDamping = 0.5;
    private mStiffness = 0;
    private mTargetPos = 0;
    private mLastTime = 0;
    private mPos = 0;
    private mV = 0;
    private mMass = 1;
    private mStopThreshold = 0;
    private mBoundaryMode = 0;

    constructor(parameters?: number[] | Float32Array) {
        if (parameters) {
            if (parameters[0] !== 0) {
                throw new Error('parameter[0] should be 0');
            }
            const dv = new DataView(new ArrayBuffer(4));
            dv.setFloat32(0, parameters[4], false);
            const boundaryMode = dv.getInt32(0, false);
            this.springParameters(1, parameters[1], parameters[2], parameters[3], boundaryMode);
        }
    }

    getTargetValue(): number { return this.mTargetPos; }
    setInitialValue(v: number): void { this.mPos = v; }
    setTargetValue(v: number): void { this.mTargetPos = v; }

    springStart(currentPos: number, target: number, currentVelocity: number): void {
        this.mTargetPos = target;
        this.mPos = currentPos;
        this.mLastTime = 0;
    }

    springParameters(mass: number, stiffness: number, damping: number,
                     stopThreshold: number, boundaryMode: number): void {
        this.mDamping = damping;
        this.mStiffness = stiffness;
        this.mMass = mass;
        this.mStopThreshold = stopThreshold;
        this.mBoundaryMode = boundaryMode;
        this.mLastTime = 0;
    }

    /**
     * LOCAL (rc-players): at rest on [value], with the clock at [time]. A spring's first value is
     * where it starts, not something it springs to from 0.
     */
    settleAt(value: number, time: number): void {
        this.mTargetPos = value;
        this.mPos = value;
        this.mV = 0;
        this.mLastTime = time;
    }

    /**
     * LOCAL (rc-players): move the target at [time]. A spring at rest asks for no frames, so its
     * clock stopped with its last one; left there, the next step would cover the whole idle gap.
     */
    retarget(value: number, time: number): void {
        if (!this.isFinite()) { this.settleAt(value, time); return; }
        if (this.isStopped()) this.get(time);
        this.mTargetPos = value;
    }

    /** LOCAL (rc-players): whether it needs another frame; one that is not finite never settles. */
    isRunning(): boolean {
        return !this.isStopped() && this.isFinite() && !Number.isNaN(this.mTargetPos);
    }

    private isFinite(): boolean { return Number.isFinite(this.mPos) && Number.isFinite(this.mV); }

    getVelocity(_time?: number): number { return this.mV; }

    get(time: number): number {
        this.compute(time - this.mLastTime);
        this.mLastTime = time;
        if (this.isStopped()) {
            this.mPos = this.mTargetPos;
        }
        return this.mPos;
    }

    isStopped(): boolean {
        const x = this.mPos - this.mTargetPos;
        const energy = this.mV * this.mV * this.mMass + this.mStiffness * x * x;
        const maxDef = Math.sqrt(energy / this.mStiffness);
        return maxDef <= this.mStopThreshold;
    }

    private compute(dt: number): void {
        if (dt <= 0) return;
        const k = this.mStiffness;
        const c = this.mDamping;
        // LOCAL (rc-players): more steps for a longer frame. Upstream divides 9 by the frame's
        // length, so a long frame got one step and a stiff spring flew off instead of settling. A
        // gap past the most steps (a page in the background) runs on for only that long.
        // Heavy damping needs short steps too, however soft the spring.
        const perSecond = Math.max(36 * Math.sqrt(k / this.mMass), c / this.mMass);
        dt = Math.min(dt, (MAX_STEPS - 1) / perSecond);
        const overSample = Math.trunc(1 + perSecond * dt);
        dt /= overSample;

        for (let i = 0; i < overSample; i++) {
            const x = this.mPos - this.mTargetPos;
            const a = (-k * x - c * this.mV) / this.mMass;
            const avgV = this.mV + a * dt / 2;
            const avgX = this.mPos + dt * avgV / 2 - this.mTargetPos;
            const a2 = (-avgX * k - avgV * c) / this.mMass;
            const dv = a2 * dt;
            const avgV2 = this.mV + dv / 2;
            this.mV += dv;
            this.mPos += avgV2 * dt;
            if (this.mBoundaryMode > 0) {
                if (this.mPos < 0 && (this.mBoundaryMode & 1) === 1) {
                    this.mPos = -this.mPos;
                    this.mV = -this.mV;
                }
                if (this.mPos > 1 && (this.mBoundaryMode & 2) === 2) {
                    this.mPos = 2 - this.mPos;
                    this.mV = -this.mV;
                }
            }
        }
    }
}
