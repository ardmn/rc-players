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

// LOCAL PATCH (rc-players): authoring for particle systems and impulses, after AndroidX's `RcScope`
// DSL (remote-creation-core `dsl/RcScope.kt`: `createParticles`, `particlesLoop`,
// `particlesComparison`, `impulse`, `impulseProcess`, `particleIndex`), in this port's remote
// types. AndroidX's `remote-creation-compose` has no way to write them.

package ee.schimke.composeai.rccreation.compose.layout

import androidx.annotation.RestrictTo
import ee.schimke.composeai.rccreation.common.AnimatedFloatExpression
import ee.schimke.composeai.rccreation.common.Utils
import ee.schimke.composeai.rccreation.compose.action.RemoteAction
import ee.schimke.composeai.rccreation.compose.action.resolveAction
import ee.schimke.composeai.rccreation.compose.capture.CanvasOp
import ee.schimke.composeai.rccreation.compose.capture.RemoteComposeCaptureState
import ee.schimke.composeai.rccreation.compose.capture.writer
import ee.schimke.composeai.rccreation.compose.state.MeshExpressionLowering
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteStateCacheKey
import ee.schimke.composeai.rccreation.compose.state.cacheKey
import ee.schimke.composeai.rccreation.compose.state.rand

/**
 * A particle system: [count] particles, each with its own value of every one of [variables].
 *
 * The variables are read by the equations of [RemoteDrawScope.particlesLoop] and
 * [RemoteDrawScope.particlesComparison], and by what their bodies draw, where each is the value of
 * the particle being drawn. Anywhere else they mean nothing.
 */
public class RemoteParticleSystem
internal constructor(
    /** The number of particles. */
    public val count: Int,
    internal val variableHandles: List<MutableRemoteFloat>,
    internal val initialValues: List<RemoteFloat>,
) {
    internal val handle: MutableRemoteFloat = MutableRemoteFloat.createReserved()

    /** Each particle's variables, in the order their initial values were given. */
    public val variables: List<RemoteFloat>
        get() = variableHandles

    /** The variable at [index] of [variables]. */
    public operator fun get(index: Int): RemoteFloat = variableHandles[index]

    /** `variables[0]`, for `val (x, y) = system`. */
    public operator fun component1(): RemoteFloat = variableHandles[0]

    /** `variables[1]`. */
    public operator fun component2(): RemoteFloat = variableHandles[1]

    /** `variables[2]`. */
    public operator fun component3(): RemoteFloat = variableHandles[2]

    /** `variables[3]`. */
    public operator fun component4(): RemoteFloat = variableHandles[3]

    /** `variables[4]`. */
    public operator fun component5(): RemoteFloat = variableHandles[4]
}

/** What a particle's initial values can read, besides anything else the document has. */
public class RemoteParticleInitScope internal constructor() {
    /**
     * The particle's index, `0 until count` (AndroidX's `particleIndex()`, the `VAR1` the player
     * replaces for each particle).
     */
    public val index: RemoteFloat = RemoteFloat(AnimatedFloatExpression.VAR1)

    /**
     * A random number in `0..1`, drawn again for each particle and each use. A system seeded once
     * (in an [RemoteDrawScope.impulse]) keeps what it drew; one the player paints every frame draws
     * again every frame, so give it values from [index] instead.
     */
    public fun random(): RemoteFloat = rand()
}

/** The contents of an [RemoteDrawScope.impulse]. */
public class RemoteImpulseScope internal constructor() {
    internal var process: (() -> Unit)? = null

    /**
     * What the player runs on every frame of the impulse's window after its first: typically a
     * [RemoteDrawScope.particlesLoop] over a system the impulse defined. At most once, and it comes
     * after everything else the impulse holds, whatever order it is called in.
     */
    public fun process(body: () -> Unit) {
        check(process == null) { "An impulse has one process" }
        process = body
    }
}

/**
 * Defines a particle system of [count] particles whose variables start at [initialValues], one
 * [RemoteFloat] per variable, which may read the particle's [RemoteParticleInitScope.index] and
 * draw [RemoteParticleInitScope.random] numbers.
 *
 * A player seeds the particles every time it paints the definition. A simulation that carries its
 * state from one frame to the next defines its particles in an [impulse] and steps them in its
 * process; a system that is a function of the time alone (each frame's positions worked out from
 * the animation time in the loop's body) can be defined anywhere, with values from its index.
 *
 * Particle systems are in every level 7 operation set (`ParticlesCreate`, opcode 161).
 */
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
public fun RemoteCanvas.createParticles(
    count: Int,
    initialValues: RemoteParticleInitScope.() -> List<RemoteFloat>,
): RemoteParticleSystem {
    require(count in 0..MaxParticles) { "$count particles; ParticlesCreate allows $MaxParticles" }
    val values = RemoteParticleInitScope().initialValues()
    require(values.isNotEmpty()) { "A particle needs at least one variable" }
    val system =
        RemoteParticleSystem(
            count,
            List(values.size) { MutableRemoteFloat.createReserved() },
            values,
        )
    defineParticles(system)
    return system
}

/** Writes the `ParticlesCreate` of [system]. */
internal fun RemoteCanvas.defineParticles(system: RemoteParticleSystem) {
    val state = creationState
    buffer.recordRenderingOp(
        CanvasOp.Draw { _ ->
            val lowering = particleLowering(state, emptySet(), readsIndex = true)
            val arrays =
                system.initialValues.map { particleEquation(it, lowering, "An initial value") }
            state.writer.addParticles(
                state.getId(system.handle),
                IntArray(system.variableHandles.size) { state.getId(system.variableHandles[it]) },
                arrays.toTypedArray(),
                system.count,
            )
        },
    )
}

/**
 * Steps every particle of [system] once a frame and runs [body] for each, with [system]'s variables
 * the particle's: AndroidX's `particlesLoop`.
 *
 * Each frame the player sets each variable to its expression in [update] (one per variable, the
 * system's own variables by default, which leaves them as they are) and then, if [restart] is above
 * zero, seeds the particle again from its initial values. Give each update the values it needs from
 * before the step: rc-players' players evaluate every update with the values the particle had
 * before the frame, AndroidX's player each one after the updates before it.
 *
 * A system defined outside an [impulse] is seeded again each frame the player paints its
 * definition, so it moves only by what [body] works out from the time.
 */
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
public fun RemoteCanvas.particlesLoop(
    system: RemoteParticleSystem,
    update: List<RemoteFloat> = system.variables,
    restart: RemoteFloat? = null,
    body: () -> Unit,
) {
    require(update.size == system.variableHandles.size) {
        "${update.size} updates for ${system.variableHandles.size} particle variables"
    }
    val childSpan = buffer.recordInChildSpan(body)
    childSpan.boundKeys = system.boundKeys()
    val state = creationState
    buffer.recordRenderingOp(
        CanvasOp.Draw { _ ->
            val variables = system.variableIds(state)
            val lowering =
                particleLowering(state, variables, readsIndex = false, system.boundKeys())
            val restartArray = restart?.let { particleEquation(it, lowering, "A restart") }
            val updateArrays = update.map { particleEquation(it, lowering, "An update") }
            state.writer.particlesLoop(
                Utils.asNan(state.getId(system.handle)),
                restartArray,
                updateArrays.toTypedArray(),
            ) {
                childSpan.record(state.writer, state)
            }
        },
    )
}

/**
 * For each particle of [system] with an index in `[min, max)` (by default all of them) whose
 * [condition] is above zero, sets its variables to [then] (one per variable) and runs [body] with
 * them bound: AndroidX's one-particle `particlesComparison`, for walls, floors and the like.
 *
 * `ParticlesCompare` (opcode 194) is in the AndroidX and widgets operation sets of level 7, not in
 * the base one; a document captured for neither names the AndroidX profile.
 */
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
public fun RemoteCanvas.particlesComparison(
    system: RemoteParticleSystem,
    condition: RemoteFloat,
    then: List<RemoteFloat>,
    min: RemoteFloat? = null,
    max: RemoteFloat? = null,
    body: () -> Unit = {},
) {
    require(then.size == system.variableHandles.size) {
        "${then.size} results for ${system.variableHandles.size} particle variables"
    }
    val childSpan = buffer.recordInChildSpan(body)
    childSpan.boundKeys = system.boundKeys()
    val state = creationState
    buffer.recordRenderingOp(
        CanvasOp.Draw { _ ->
            val variables = system.variableIds(state)
            val lowering =
                particleLowering(state, variables, readsIndex = false, system.boundKeys())
            val conditionArray = particleEquation(condition, lowering, "A condition", MaxCompare)
            val thenArrays = then.map { particleEquation(it, lowering, "A result", MaxCompare) }
            state.writer.particlesComparison(
                Utils.asNan(state.getId(system.handle)),
                0,
                min?.let { state.getMaybeVariableFloat(it).floatValue } ?: -1f,
                max?.let { state.getMaybeVariableFloat(it).floatValue } ?: -1f,
                conditionArray,
                thenArrays.toTypedArray(),
            ) {
                childSpan.record(state.writer, state)
            }
        },
    )
}

/**
 * An impulse: what [content] draws and defines runs once, the first frame the animation time is in
 * `[start, start + duration]` (seconds), and its [RemoteImpulseScope.process] every frame after
 * that until the window ends. A press that sets [start] to the animation time starts it again.
 * AndroidX's `impulse` and `impulseProcess`.
 *
 * ```
 * impulse(duration = 1.6f.rf, start = pressedAt) {
 *     val confetti = createParticles(60) { listOf(random() * 140f - 70f, random() * 300f + 400f) }
 *     process { particlesLoop(confetti) { … } }
 * }
 * ```
 *
 * Impulses are in every level 7 operation set (`ImpulseOperation`, opcode 164, and
 * `ImpulseProcess`, 165).
 */
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
public fun RemoteCanvas.impulse(
    duration: RemoteFloat,
    start: RemoteFloat,
    content: RemoteImpulseScope.() -> Unit,
) {
    val scope = RemoteImpulseScope()
    val initialSpan = buffer.recordInChildSpan { scope.content() }
    val processSpan = scope.process?.let { buffer.recordInChildSpan(it) }
    val state = creationState
    // Run once, and the process only within the window: a conditional, as far as what follows it
    // can tell.
    val op =
        buffer.recordRenderingOp(
            CanvasOp.Draw(switchesCanvas = true) { _ ->
                val writer = state.writer
                writer.impulse(
                    state.getMaybeVariableFloat(duration).floatValue,
                    state.getMaybeVariableFloat(start).floatValue,
                ) {
                    initialSpan.record(writer, state)
                    if (processSpan != null) {
                        writer.impulseProcess { processSpan.record(writer, state) }
                    }
                }
            },
        )
    buffer.addRoots(op, duration, start)
}

/** Runs [action] each time the player paints this, which it does not do for a host action. */
internal fun RemoteCanvas.runAction(action: RemoteAction) {
    val state = creationState
    buffer.recordRenderingOp(
        CanvasOp.Draw { _ -> state.writer.runAction(state.resolveAction(action)) },
    )
}

/** [RemoteCanvas.createParticles] in a draw scope. */
public fun RemoteDrawScope.createParticles(
    count: Int,
    initialValues: RemoteParticleInitScope.() -> List<RemoteFloat>,
): RemoteParticleSystem = remoteCanvas.createParticles(count, initialValues)

/** [RemoteCanvas.particlesLoop] in a draw scope: [body] draws each particle. */
public fun RemoteDrawScope.particlesLoop(
    system: RemoteParticleSystem,
    update: List<RemoteFloat> = system.variables,
    restart: RemoteFloat? = null,
    body: RemoteDrawScope.() -> Unit,
) {
    remoteCanvas.particlesLoop(system, update, restart) { this.body() }
}

/** [RemoteCanvas.particlesComparison] in a draw scope. */
public fun RemoteDrawScope.particlesComparison(
    system: RemoteParticleSystem,
    condition: RemoteFloat,
    then: List<RemoteFloat>,
    min: RemoteFloat? = null,
    max: RemoteFloat? = null,
    body: RemoteDrawScope.() -> Unit = {},
) {
    remoteCanvas.particlesComparison(system, condition, then, min, max) { this.body() }
}

/** [RemoteCanvas.impulse] in a draw scope. */
public fun RemoteDrawScope.impulse(
    duration: RemoteFloat,
    start: RemoteFloat,
    content: RemoteImpulseScope.() -> Unit,
) {
    remoteCanvas.impulse(duration, start, content)
}

/**
 * The variables' cache keys: what a body binds to each particle, so the capture keeps expressions
 * that read them in the body (`CanvasOperationBuffer.Span.boundKeys`).
 */
private fun RemoteParticleSystem.boundKeys(): Set<RemoteStateCacheKey> =
    variableHandles.mapTo(HashSet()) { it.cacheKey }

private fun RemoteParticleSystem.variableIds(state: RemoteComposeCaptureState): Set<Int> =
    variableHandles.mapTo(mutableSetOf()) { state.getId(it) }

/**
 * A particle equation keeps inline what the player can only evaluate for one particle: what reads
 * its index ([readsIndex], in an initial value) or its [variables], and what draws a random number.
 * Everything else becomes a reference to a float of its own, evaluated once a frame.
 */
private fun particleLowering(
    state: RemoteComposeCaptureState,
    variables: Set<Int>,
    readsIndex: Boolean,
    boundKeys: Set<RemoteStateCacheKey> = emptySet(),
): MeshExpressionLowering {
    val index = Utils.idFromNan(AnimatedFloatExpression.VAR1)
    val random =
        setOf(
            AnimatedFloatExpression.RAND.toRawBits(),
            AnimatedFloatExpression.RAND_IN_RANGE.toRawBits(),
        )
    return MeshExpressionLowering(state, boundKeys) { array ->
        array.any { word ->
            word.isNaN() &&
                (word.toRawBits() in random ||
                    Utils.idFromNan(word).let { id ->
                        id in variables || (readsIndex && id == index)
                    })
        }
    }
}

private fun particleEquation(
    value: RemoteFloat,
    lowering: MeshExpressionLowering,
    what: String,
    maximum: Int = MaxEquation,
): FloatArray {
    // While it lowers, the lowering is the creation state's: every operand that reads the particle
    // stays inline, and arrays are not cached (`combineToFloatArray`, `getOrPutFloatArray`).
    val array = lowering.lower(value)
    require(array.size <= maximum) {
        "$what compiles to ${array.size} expression words; particle operations allow $maximum. " +
            "Everything that does not read the particle is already a reference, so the part that " +
            "does has to be simpler."
    }
    return array
}

/** `ParticlesCreate.MAX_EQU_LENGTH`, and what rc-players' players read of each equation. */
private const val MaxEquation = 32

/** `ParticlesCompare.MAX_EQU_LENGTH`. */
private const val MaxCompare = 46

/** `Limits.MAX_PARTICLE_COUNT`. */
private const val MaxParticles = 8_000
