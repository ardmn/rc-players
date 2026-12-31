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

// LOCAL PATCH (rc-players): lowering for 2D mesh channel expressions; see `RemoteMesh2D.kt`.

package ee.schimke.composeai.rccreation.compose.state

import androidx.annotation.RestrictTo
import ee.schimke.composeai.rccreation.common.AnimatedFloatExpression
import ee.schimke.composeai.rccreation.common.Utils
import ee.schimke.composeai.rccreation.compose.capture.RemoteComposeCreationState

/**
 * How a mesh channel is lowered.
 *
 * A mesh channel reads `u` / `v` (`VAR1` / `VAR2` / `VAR3`), which only exist while the player
 * expands the mesh. The ordinary lowering is free to replace any operand by a reference to a float
 * of its own — when the inline array would grow past its safe size, or when the operand was already
 * written — and a float written to the document is evaluated by the player with no `u` / `v` at
 * all. While this is the creation state's `meshExpressionLowering`, [combineToFloatArray] keeps
 * every operand that reads them inline, while an operand that does not (the clock, a size, a phase)
 * becomes a reference: it is evaluated once a frame rather than once a vertex, and keeps the
 * channel short. Arrays are never cached meanwhile, so a shared sub-expression lowered elsewhere
 * cannot leak a reference in.
 *
 * Restricted, not internal: the creation state that consults it is this module's, and the mesh
 * operation that sets it (`RemoteMesh2D.kt`) is `rc-creation-compose`'s.
 *
 * A particle system's equations are lowered the same way, with [keepsInline] saying what has to
 * stay in them: whatever reads the particle's index or variables, which only exist while the player
 * evaluates the equation for one particle, and whatever draws a random number, which a float of its
 * own would draw once for every particle (`RemoteParticles.kt`). [boundKeys] are those variables'
 * cache keys: a value that reads one but would become a reference all the same (an integer or a
 * text works it out) is refused, as every particle would be given the same one.
 */
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
public class MeshExpressionLowering(
    public val base: RemoteComposeCreationState,
    private val boundKeys: Set<RemoteStateCacheKey> = emptySet(),
    private val keepsInline: (FloatArray) -> Boolean,
) {
    /** A mesh channel's lowering: what reads `u` / `v` stays inline. */
    public constructor(
        base: RemoteComposeCreationState,
    ) : this(base, keepsInline = { array -> array.readsMeshVariables() })

    /** Runs [block] with this as the creation state's mesh lowering, or with none for null. */
    private inline fun <T> RemoteComposeCreationState.lowering(
        lowering: MeshExpressionLowering?,
        block: () -> T,
    ): T {
        val previous = meshExpressionLowering
        meshExpressionLowering = lowering
        try {
            return block()
        } finally {
            meshExpressionLowering = previous
        }
    }

    public fun lower(value: RemoteFloat): FloatArray {
        value.constantValueOrNull?.let {
            return floatArrayOf(it)
        }
        val array = base.lowering(this) { value.arrayForCreationState(base) }
        if (keepsInline(array) || (array.size == 1 && !array[0].isNaN())) return array
        require(boundKeys.isEmpty() || !value.cacheKey.readsAny(boundKeys, mutableSetOf())) {
            "This can't be worked out for each particle, which only float arithmetic, comparisons " +
                "and their and, or and not can: ${value.cacheKey.toDebugString()}"
        }
        if (array.size == 1) return array
        return floatArrayOf(base.lowering(null) { base.getFloatId(value) })
    }

    public fun combine(remoteFloats: Array<RemoteFloat>, extras: FloatArray): FloatArray {
        val parts = remoteFloats.map(::lower)
        val combined = FloatArray(parts.sumOf { it.size } + extras.size)
        var index = 0
        for (part in parts) {
            part.copyInto(combined, index)
            index += part.size
        }
        extras.copyInto(combined, index)
        return combined
    }
}

private val meshVariableIds =
    setOf(
        Utils.idFromNan(AnimatedFloatExpression.VAR1),
        Utils.idFromNan(AnimatedFloatExpression.VAR2),
        Utils.idFromNan(AnimatedFloatExpression.VAR3),
    )

/** Whether this RPN reads one of the mesh's domain variables. */
internal fun FloatArray.readsMeshVariables(): Boolean = any {
    it.isNaN() && Utils.idFromNan(it) in meshVariableIds
}

private fun RemoteStateCacheKey.readsAny(
    keys: Set<RemoteStateCacheKey>,
    visited: MutableSet<RemoteStateCacheKey>,
): Boolean {
    if (this in keys) return true
    return this is RemoteOperationCacheKey &&
        visited.add(this) &&
        args.any { it.readsAny(keys, visited) }
}

/**
 * This as `1f` or `0f` in float arithmetic alone. A condition made of others is an integer
 * expression otherwise, which is a value of its own in the document.
 */
internal fun RemoteBoolean.toFloatArithmetic(): RemoteFloat {
    floatComparison?.let {
        return select(1f.rf, 0f.rf)
    }
    val key = cacheKey as? RemoteOperationCacheKey
    val args = key?.args.orEmpty().map { (it as? BaseRemoteStateCacheKey)?.getState() }
    fun side(index: Int) = (args[index] as RemoteBoolean).toFloatArithmetic()
    return when (key?.op.takeIf { args.isNotEmpty() && args.all { it is RemoteBoolean } }) {
        BooleanOperationKey.And -> side(0) * side(1)
        BooleanOperationKey.Or -> max(side(0), side(1))
        BooleanOperationKey.Xor,
        BooleanOperationKey.NotEqual -> abs(side(0) - side(1))
        BooleanOperationKey.Equal -> 1f.rf - abs(side(0) - side(1))
        BooleanOperationKey.Not -> 1f.rf - side(0)
        else -> toRemoteInt().toRemoteFloat()
    }
}
