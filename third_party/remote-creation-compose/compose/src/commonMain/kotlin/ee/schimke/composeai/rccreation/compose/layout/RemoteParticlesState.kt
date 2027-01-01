/*
 * Copyright 2026 The Android Open Source Project
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

// LOCAL PATCH (rc-players): the API of Compose Foundation's particles (`androidx.compose.foundation
// .particles`, Foundation 1.14.0-alpha03) over Remote Compose's particle operations.

package ee.schimke.composeai.rccreation.compose.layout

import ee.schimke.composeai.rccreation.common.AnimatedFloatExpression
import ee.schimke.composeai.rccreation.common.Utils
import ee.schimke.composeai.rccreation.compose.action.RemoteAction
import ee.schimke.composeai.rccreation.compose.action.combinedAction
import ee.schimke.composeai.rccreation.compose.action.valueChangeAction
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.drawWithContent
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteBlendMode
import ee.schimke.composeai.rccreation.compose.state.RemoteBoolean
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemotePaint
import ee.schimke.composeai.rccreation.compose.state.RemoteTimeVariables
import ee.schimke.composeai.rccreation.compose.state.clamp
import ee.schimke.composeai.rccreation.compose.state.floor
import ee.schimke.composeai.rccreation.compose.state.max
import ee.schimke.composeai.rccreation.compose.state.min
import ee.schimke.composeai.rccreation.compose.state.rand
import ee.schimke.composeai.rccreation.compose.state.rf
import ee.schimke.composeai.rccreation.compose.state.seededRandom
import kotlin.reflect.KProperty

/** Keeps a spawn or update block from reading the scope of one around it. */
@DslMarker public annotation class RemoteParticleScopeMarker

/**
 * The particles of an effect: Compose Foundation's `ParticlesState`, written into a document.
 *
 * It is used as there: make a state (with a factory for what each particle keeps besides its
 * [RemoteParticle]), pass it to [RemoteModifier.particles], spawn particles in bursts with [spawn]
 * or continuously with a [RemoteParticleEmitter], and move them in `onUpdate`.
 *
 * ```
 * class Spark : RemoteParticleData() {
 *     var velocityX by remoteFloat()
 *     var velocityY by remoteFloat()
 *     var age by remoteFloat()
 * }
 *
 * val sparks = remember { RemoteParticlesState(maxParticles = 180) { Spark() } }
 * val burst = remember {
 *     sparks.spawn(60, lifetimeSeconds = 1.5f) { particle, spark ->
 *         val angle = random(0f, 6.28f)
 *         particle.centerX = containerSize.width / 2f
 *         spark.velocityX = cos(angle) * 300f.rf
 *         …
 *     }
 * }
 * RemoteBox(
 *     RemoteModifier.clickable(burst).particles(sparks, atlas) { particle, spark ->
 *         spark.velocityY += 600f.rf * deltaTime
 *         particle.centerY += spark.velocityY * deltaTime
 *         …
 *     },
 * )
 * ```
 *
 * What differs is what a document asks for:
 * - The blocks run while the document is made, not while it plays: each says once, in remote
 *   values, what the player works out for every particle on every frame. A block may run more than
 *   once, so it must do nothing but set its particle and data. Kotlin's `if` can't ask about a
 *   particle: use a [RemoteBoolean]'s `select` and [RemoteParticleUpdateScope.deactivateIf].
 *   `kotlin.random` would give every particle one number: use [RemoteParticleSpawnScope.random].
 * - [spawn] returns the action that spawns, to give to a `clickable`, and says how long its
 *   particles live at most, so that the player can stop when they are gone.
 * - Each number a particle keeps is one equation of at most 46 words for `onUpdate` and another for
 *   spawning; a longer one is refused with a message that says so.
 *
 * A document with particles from here needs `ParticlesCompare`, so it is for players of the
 * AndroidX or widgets operation sets.
 *
 * @param T what each particle keeps besides its [RemoteParticle], such as a velocity or an age
 * @param maxParticles the most particles an emitter keeps alive at a time, and the most each
 *   [spawn] does; `1..8000`
 * @param customDataFactory makes the data the blocks read and set; a new one on every call
 */
public class RemoteParticlesState<T : RemoteParticleData>(
    public val maxParticles: Int,
    internal val customDataFactory: () -> T,
) {
    init {
        require(maxParticles in 1..MaxStateParticles) {
            "maxParticles ($maxParticles) must be in 1..$MaxStateParticles"
        }
    }

    internal val bursts = mutableListOf<ParticleBurst<T>>()

    /**
     * An action that spawns [particleCount] particles, each initialized by [onSpawn].
     *
     * Running it again while particles of an earlier run are still alive adds to them, as many
     * times over as [maxParticles] has room for (at most [MaxOverlappingBursts]); after that a run
     * does nothing until one of them has had its [lifetimeSeconds].
     *
     * Call it before the document draws the particles, once for each kind of burst (in a
     * `remember`, or where the state is made): every call writes a burst into the document.
     *
     * @param particleCount how many particles to spawn, `1..`[maxParticles]
     * @param lifetimeSeconds when the last of them has to be gone. What is still alive then
     *   disappears, and the player stops drawing frames for it
     */
    public fun spawn(
        particleCount: Int,
        lifetimeSeconds: Float,
        onSpawn: RemoteParticleSpawnScope.(particle: RemoteParticle, customData: T) -> Unit,
    ): RemoteAction {
        require(particleCount in 1..maxParticles) {
            "particleCount ($particleCount) must be in 1..maxParticles ($maxParticles)"
        }
        require(lifetimeSeconds > 0f && lifetimeSeconds.isFinite()) {
            "lifetimeSeconds must be a finite value > 0f, but was $lifetimeSeconds"
        }
        val overlapping = (maxParticles / particleCount).coerceAtMost(MaxOverlappingBursts)
        // Long over, so that no window is open until the action runs.
        val starts = List(overlapping) { MutableRemoteFloat(NeverStarted) }
        bursts += starts.map { ParticleBurst(particleCount, lifetimeSeconds, it, onSpawn) }
        // The action doesn't write the time: a player that has had nothing to draw since the last
        // burst still has the time of its last frame. The next frame starts the window
        // (`ParticleBurst.window`). One that is still open is left alone: an impulse that never
        // closed would not spawn again.
        fun isOver(start: RemoteFloat) =
            RemoteTimeVariables.animationTime.isGreaterThan(start + lifetimeSeconds.rf)
        // The first that is over starts. The last asks first, before an earlier one has started.
        val actions =
            starts.indices.reversed().map { index ->
                val turn =
                    starts.take(index).fold(isOver(starts[index])) { free, earlier ->
                        free and !isOver(earlier)
                    }
                valueChangeAction(starts[index], turn.select(StartsNow.rf, starts[index]))
            }
        return combinedAction(*actions.toTypedArray())
    }

    public companion object {
        /** How many runs of one [spawn] can be alive at a time, however many would fit. */
        public const val MaxOverlappingBursts: Int = 4
    }
}

/** A [RemoteParticlesState] whose particles keep nothing besides their [RemoteParticle]. */
public fun RemoteParticlesState(maxParticles: Int): RemoteParticlesState<RemoteParticleData> =
    RemoteParticlesState(maxParticles) { RemoteParticleData() }

/**
 * What a particle keeps from one frame to the next besides its [RemoteParticle]: extend it with a
 * `var` for each number.
 *
 * ```
 * class Flake : RemoteParticleData() {
 *     var speed by remoteFloat()
 * }
 * ```
 */
public open class RemoteParticleData {
    internal val values = mutableListOf<RemoteFloat>()

    /** A number each particle has its own of, [initialValue] unless a spawn block sets it. */
    protected fun remoteFloat(initialValue: Float = 0f): RemoteParticleProperty {
        values += initialValue.rf
        return RemoteParticleProperty(values, values.lastIndex)
    }
}

/** The delegate [RemoteParticleData.remoteFloat] makes. */
public class RemoteParticleProperty
internal constructor(private val values: MutableList<RemoteFloat>, private val index: Int) {
    public operator fun getValue(thisRef: Any?, property: KProperty<*>): RemoteFloat = values[index]

    public operator fun setValue(thisRef: Any?, property: KProperty<*>, value: RemoteFloat) {
        values[index] = value
    }
}

/**
 * How a particle is drawn: Foundation's `Particle`, in remote values. Positions and sizes are in
 * pixels of the component the particles are drawn on.
 *
 * A property says what the block has set it to so far, so `particle.centerX += speed * deltaTime`
 * reads as it does in Compose. Keep every value finite: a player may refuse the document otherwise.
 */
public class RemoteParticle internal constructor() {
    /** Where the particle's center is, from the component's left edge. */
    public var centerX: RemoteFloat = 0f.rf

    /** Where the particle's center is, from the component's top edge. */
    public var centerY: RemoteFloat = 0f.rf

    /** The width the sprite is stretched to; a negative one flips it. `0f` until it is set. */
    public var width: RemoteFloat = 0f.rf

    /** The height the sprite is stretched to; a negative one flips it. `0f` until it is set. */
    public var height: RemoteFloat = 0f.rf

    /** Clockwise, around the particle's center. */
    public var rotationDegrees: RemoteFloat = 0f.rf

    /** Multiplies the alpha of [color]; clamped to `0f..1f`. */
    public var alpha: RemoteFloat = 1f.rf

    /**
     * Which sprite of the atlas, a whole number; one it doesn't have draws nothing. Particles with
     * a later sprite are drawn over those with an earlier one.
     */
    public var spriteIndex: RemoteFloat = 0f.rf

    /**
     * The sprite's [RemoteSpriteDrawScope.tint].
     *
     * Unlike the numbers it is not kept: it is worked out as the particle is drawn, from what the
     * spawn block set, or from what `onUpdate` sets, which reads the spawn block's color here. So
     * it may be any remote color, such as an HSV of a [RemoteParticleSpawnScope.random] hue or a
     * `lerp` by the particle's age, but a change can't build on the last frame's.
     *
     * `onUpdate` is run again for the color, with the numbers it has already updated and a
     * [RemoteParticleUpdateScope.deltaTime] of 0. So set the color from numbers the particle keeps,
     * such as its age or [alpha], and not from `deltaTime` or from a number that flips on every
     * frame.
     */
    public var color: RemoteColor = RemoteColor.White

    internal var numbers: List<RemoteFloat>
        get() = listOf(centerX, centerY, width, height, rotationDegrees, alpha, spriteIndex)
        set(value) {
            centerX = value[0]
            centerY = value[1]
            width = value[2]
            height = value[3]
            rotationDegrees = value[4]
            alpha = value[5]
            spriteIndex = value[6]
        }
}

/** What a spawn block can read: Foundation's `ParticleSpawnScope`. */
@RemoteParticleScopeMarker
public class RemoteParticleSpawnScope
internal constructor(
    /** The size of the component the particles are drawn on, in pixels. */
    public val containerSize: RemoteSize,
    /** Which of the [spawnCount] particles this is, from 0. */
    public val spawnIndex: RemoteFloat,
    /** How many particles a burst spawns, or the most an emitter keeps alive. */
    public val spawnCount: Int,
    private val seed: RemoteFloat,
) {
    private var drawn = 0

    /**
     * A random number in `0f..1f`, another for each particle. It is one number wherever it is used:
     * a velocity's `cos(angle)` and `sin(angle)` agree about the angle.
     */
    public fun random(): RemoteFloat = seededRandom(seed, ++drawn * RandomStride)

    /** A random number between [from] and [until]. */
    public fun random(from: Float, until: Float): RemoteFloat =
        random() * (until - from).rf + from.rf

    /** A random number between [from] and [until]. */
    public fun random(from: RemoteFloat, until: RemoteFloat): RemoteFloat =
        random() * (until - from) + from
}

/** What `onUpdate` can read and do: Foundation's `ParticleUpdateScope`. */
@RemoteParticleScopeMarker
public class RemoteParticleUpdateScope
internal constructor(
    /** The size of the component the particles are drawn on, in pixels. */
    public val containerSize: RemoteSize,
    /**
     * The seconds since the last frame, at most 0.1 (Foundation's `deltaTimeNanos`, in the unit the
     * arithmetic wants).
     */
    public val deltaTime: RemoteFloat,
) {
    internal val deactivations = mutableListOf<RemoteBoolean>()

    /**
     * Removes the particle if [condition] holds: it is not drawn on this frame or any later one.
     * What `if (condition) deactivate()` is in Foundation.
     */
    public fun deactivateIf(condition: RemoteBoolean) {
        deactivations += condition
    }
}

/**
 * Spawns particles continuously: Foundation's `ParticleEmitter`.
 *
 * Particles come evenly spread over time, whatever the frame rate, as long as
 * [RemoteParticlesState.maxParticles] is at least [particlesPerSecond] times the longest a particle
 * lives. A document has a place for each particle, which takes its turn to spawn; a particle still
 * alive when its place's turn comes makes the emitter skip that turn. Below 10 frames a second the
 * whole simulation slows down, spawning included, as Foundation's does
 * ([RemoteParticleUpdateScope.deltaTime]).
 *
 * @param T the state's per-particle data
 * @param particlesPerSecond how many particles to spawn each second
 * @param intensity how much of that rate to spawn now, `0f..1f`, which the document can change
 *   while it plays; at `0f` nothing is spawned and the particles there are finish
 * @param onSpawn initializes each new particle
 */
public class RemoteParticleEmitter<T : RemoteParticleData>(
    public val particlesPerSecond: Float,
    public val intensity: RemoteFloat = 1f.rf,
    public val onSpawn: RemoteParticleSpawnScope.(particle: RemoteParticle, customData: T) -> Unit,
) {
    init {
        require(particlesPerSecond >= 0f && particlesPerSecond.isFinite()) {
            "particlesPerSecond must be a finite value >= 0f, but was $particlesPerSecond"
        }
    }
}

/**
 * Animates the particles of [state] and draws them on top of the content: Foundation's
 * `Modifier.particles`.
 *
 * Each frame the player runs [onUpdate] for every live particle, spawns what [emitter] has due, and
 * draws each particle as the sprite [RemoteParticle.spriteIndex] of [textureAtlas]. With no
 * emitter, it draws no frames while no burst is alive. An emitter asks for every frame for as long
 * as the document is shown, also at an intensity of `0f`.
 *
 * @see RemoteParticlesState for an example, and for what differs from Foundation
 * @see drawParticles to draw them behind the content or between other drawing
 */
public fun <T : RemoteParticleData> RemoteModifier.particles(
    state: RemoteParticlesState<T>,
    textureAtlas: RemoteTextureAtlas,
    blendMode: RemoteBlendMode = RemoteBlendMode.SrcOver,
    emitter: RemoteParticleEmitter<T>? = null,
    onUpdate: RemoteParticleUpdateScope.(particle: RemoteParticle, customData: T) -> Unit,
): RemoteModifier = drawWithContent {
    drawContent()
    drawParticles(state, textureAtlas, blendMode, emitter, onUpdate)
}

/**
 * Animates the particles of [state] and draws them here: Foundation's `Modifier.simulateParticles`
 * and `DrawScope.drawParticles` in one, since a document moves its particles where it draws them.
 * Call it once for a state.
 *
 * @see RemoteModifier.particles
 */
public fun <T : RemoteParticleData> RemoteDrawScope.drawParticles(
    state: RemoteParticlesState<T>,
    textureAtlas: RemoteTextureAtlas,
    blendMode: RemoteBlendMode = RemoteBlendMode.SrcOver,
    emitter: RemoteParticleEmitter<T>? = null,
    onUpdate: RemoteParticleUpdateScope.(particle: RemoteParticle, customData: T) -> Unit,
) {
    if (emitter != null && emitter.particlesPerSecond > 0f) {
        val program = ParticleProgram(state, state.maxParticles, size, 0, emitter.onSpawn, onUpdate)
        // One window that never ends: the system in it is made once and then carried on.
        impulse(duration = Forever.rf, start = 0f.rf) {
            simulate(program, textureAtlas, blendMode, emitter, this)
        }
    }
    state.bursts.forEachIndexed { index, burst ->
        val program =
            ParticleProgram(state, burst.particleCount, size, index + 1, burst.onSpawn, onUpdate)
        impulse(duration = burst.lifetimeSeconds.rf, start = burst.window) {
            // An action takes the id of an expression, which the time itself doesn't have.
            remoteCanvas.runAction(
                valueChangeAction(burst.start, max(RemoteTimeVariables.animationTime, 0f)),
            )
            simulate(program, textureAtlas, blendMode, emitter = null, this)
        }
    }
}

internal class ParticleBurst<T : RemoteParticleData>(
    val particleCount: Int,
    val lifetimeSeconds: Float,
    val start: MutableRemoteFloat,
    val onSpawn: RemoteParticleSpawnScope.(RemoteParticle, T) -> Unit,
) {
    /** When the burst's window opened: now, on the frame after its action. */
    val window: RemoteFloat =
        start.isEqualTo(StartsNow.rf).select(RemoteTimeVariables.animationTime, start)
}

/** A particle and its data as a block left them: the particle's numbers, then the data's. */
private class ParticleValues(val numbers: List<RemoteFloat>, val color: RemoteColor)

/**
 * A state's blocks as the equations of one particle system.
 *
 * Its variables are the particle's index, whether it is alive ([NotSpawned], 0 for gone, 1), the
 * seed of its random numbers, and every number of the particle and its data that differs between
 * particles or changes; the rest are written where they are read.
 */
private class ParticleProgram<T : RemoteParticleData>(
    private val state: RemoteParticlesState<T>,
    val count: Int,
    private val size: RemoteSize,
    source: Int,
    private val onSpawn: RemoteParticleSpawnScope.(RemoteParticle, T) -> Unit,
    private val onUpdate: RemoteParticleUpdateScope.(RemoteParticle, T) -> Unit,
) {
    val index = MutableRemoteFloat.createReserved()
    val alive = MutableRemoteFloat.createReserved()
    private val seed = MutableRemoteFloat.createReserved()

    /** The seed of a particle spawned on this frame. */
    private val newSeed =
        index + (RemoteTimeVariables.animationTime * 61.7f.rf + (source * 0.37f).rf) % 997f.rf

    /** What a new particle has. */
    private val spawned = runSpawn(newSeed).numbers

    /** What the spawn block's color is for a particle that has been spawned. */
    private val spawnedColor = runSpawn(seed).color

    /** Each number as a block reads it: a variable of the system, or the constant it always is. */
    private val current: List<RemoteFloat>
    private val kept: List<Int>
    val handles: List<MutableRemoteFloat>

    /** [handles] after a frame. */
    val updated: List<RemoteFloat>

    /** [handles] of a particle spawned on this frame. */
    val initial: List<RemoteFloat>

    /** The particle to draw. */
    val particle: RemoteParticle

    init {
        // A number every particle is spawned with and no update changes needs no variable. An
        // update may only turn out to change one once it reads another as a variable.
        val variables = spawned.map { MutableRemoteFloat.createReserved() }
        val constant =
            spawned.indices.filterTo(mutableSetOf()) { spawned[it].constantValueOrNull != null }
        fun read() = spawned.indices.map { if (it in constant) spawned[it] else variables[it] }
        do {
            val before = read()
            val after = runUpdate(before, FrameTime).first.numbers
            val changed = constant.filter { after[it] !== before[it] && after[it] != before[it] }
            constant -= changed.toSet()
        } while (changed.isNotEmpty())
        current = read()
        kept = spawned.indices.filter { it !in constant }

        val (values, scope) = runUpdate(current, FrameTime)
        val stillAlive =
            scope.deactivations.fold(alive as RemoteFloat) { value, gone ->
                gone.select(0f.rf, value)
            }
        handles = listOf(index, alive, seed) + kept.map { variables[it] }
        updated = listOf(index, stillAlive, seed) + kept.map { values.numbers[it] }
        initial = listOf(index, 1f.rf, newSeed) + kept.map { spawned[it] }
        particle =
            RemoteParticle().also {
                it.numbers = current.take(it.numbers.size)
                // The color is of the particle as it is after the update, so no more time passes.
                it.color = runUpdate(current, 0f.rf).first.color
            }
    }

    private fun runSpawn(seed: RemoteFloat): ParticleValues {
        val particle = RemoteParticle()
        val data = state.customDataFactory()
        RemoteParticleSpawnScope(size, index, count, seed).onSpawn(particle, data)
        return ParticleValues(particle.numbers + data.values, particle.color)
    }

    private fun runUpdate(
        numbers: List<RemoteFloat>,
        deltaTime: RemoteFloat,
    ): Pair<ParticleValues, RemoteParticleUpdateScope> {
        val particle = RemoteParticle()
        val data = state.customDataFactory()
        val own = particle.numbers.size
        check(numbers.size == own + data.values.size) {
            "customDataFactory must make the same kind of data on every call"
        }
        particle.numbers = numbers.take(own)
        particle.color = spawnedColor
        for (i in data.values.indices) data.values[i] = numbers[own + i]
        val scope = RemoteParticleUpdateScope(size, deltaTime)
        scope.onUpdate(particle, data)
        return ParticleValues(particle.numbers + data.values, particle.color) to scope
    }
}

/**
 * The particle system of [program] in an impulse: made in its first frame, then updated, spawned
 * and drawn in that order on every other.
 *
 * Only the index and the alive state are seeded by `ParticlesCreate`. AndroidX's player reads what
 * its equations refer to once, when the impulse starts, and finds a particle's index only near the
 * start of an equation, so what a particle is spawned with is set by a comparison instead, which
 * also costs the particles that aren't being spawned nothing but its condition.
 */
private fun RemoteDrawScope.simulate(
    program: ParticleProgram<*>,
    atlas: RemoteTextureAtlas,
    blendMode: RemoteBlendMode,
    emitter: RemoteParticleEmitter<*>?,
    impulse: RemoteImpulseScope,
) {
    val alive = program.alive
    val seeded =
        List(program.handles.size) { i ->
            when (i) {
                0 -> RemoteFloat(AnimatedFloatExpression.VAR1)
                1 -> if (emitter == null) NotSpawned.rf else 0f.rf
                else -> 0f.rf
            }
        }
    val system = RemoteParticleSystem(program.count, program.handles, seeded)
    remoteCanvas.defineParticles(system)
    // AndroidX's player draws another frame for a loop, whatever is alive.
    val tick = MutableRemoteFloat.createReserved()
    val ticker = RemoteParticleSystem(1, listOf(tick), listOf(0f.rf))
    remoteCanvas.defineParticles(ticker)
    impulse.process {
        particlesLoop(ticker, listOf(tick)) {}
        // Not a loop: rc-players' players stop updating a particle after 3,600 frames of one.
        particlesComparison(system, condition = alive, then = program.updated)
        val due = if (emitter == null) -alive else program.isDue(emitter)
        particlesComparison(system, condition = due, then = program.initial)
        val spriteIndex = program.particle.spriteIndex
        val always = spriteIndex.constantValueOrNull
        atlas.sprites.forEachIndexed { i, sprite ->
            if (always != null && always.toInt() != i) return@forEachIndexed
            // Chosen by the comparison: AndroidX's players don't update what a conditional inside a
            // particle's body reads, so nothing drawn in one follows the particle.
            val drawn =
                if (always != null) alive
                else alive * floor(spriteIndex).isEqualTo(i.toFloat().rf).select(1f.rf, 0f.rf)
            particlesComparison(system, condition = drawn, then = system.variables) {
                drawParticle(program.particle, sprite, blendMode)
            }
        }
    }
}

private fun <T : RemoteParticleData> ParticleProgram<T>.isDue(
    emitter: RemoteParticleEmitter<*>,
): RemoteFloat {
    // Spawn number n is place n % count's, at (n + 1) / particlesPerSecond.
    val rate = emitter.particlesPerSecond.rf
    val now = RemoteTimeVariables.animationTime * rate - 1f.rf
    val before = now - FrameTime * rate
    fun turns(number: RemoteFloat) = floor((number - index) / count.toFloat().rf)
    val due = (turns(now) - turns(before)) * (1f.rf - alive)
    if (emitter.intensity.constantValueOrNull == 1f) return due
    return due * rand().isLessThan(emitter.intensity).select(1f.rf, 0f.rf)
}

private fun RemoteDrawScope.drawParticle(
    particle: RemoteParticle,
    sprite: RemoteTextureAtlas.Sprite,
    blendMode: RemoteBlendMode,
) {
    val alpha = particle.alpha.let { if (it.constantValueOrNull == null) clamp(it, 0f, 1f) else it }
    val tint = RemotePaint {
        color =
            if (alpha.constantValueOrNull == 1f) particle.color
            else particle.color.copy(alpha = particle.color.alpha * alpha)
        this.blendMode = blendMode
    }
    val scaleX = particle.width / sprite.size.width
    val scaleY = particle.height / sprite.size.height
    withTransform({
        translate(particle.centerX, particle.centerY)
        if (particle.rotationDegrees.constantValueOrNull != 0f) {
            rotate(particle.rotationDegrees, RemoteOffset.Zero)
        }
        if (scaleX.constantValueOrNull != 1f || scaleY.constantValueOrNull != 1f) {
            scale(scaleX, scaleY, RemoteOffset.Zero)
        }
        translate(sprite.size.width / -2f, sprite.size.height / -2f)
    }) {
        sprite.onDraw(spriteDrawScope(remoteCanvas, sprite.size, tint))
    }
}

/** The document's frame time, as `deltaTimeNanos` is capped in Foundation. */
private val FrameTime: RemoteFloat =
    min(RemoteFloat.createForId(Utils.asNan(AnimationDeltaTimeId)), 0.1f)

/** `RemoteContext.ID_ANIMATION_DELTA_TIME`. */
private const val AnimationDeltaTimeId = 31

/** Between the random numbers of one particle; not whole, so no other particle's index meets it. */
private const val RandomStride = 61.803f

private const val NotSpawned = -1f
private const val NeverStarted = -1e6f

/** What a burst's action sets its start to, until the next frame. */
private const val StartsNow = 1e9f
private const val Forever = 1e9f

/** `Limits.MAX_PARTICLE_COUNT`. */
private const val MaxStateParticles = 8_000
