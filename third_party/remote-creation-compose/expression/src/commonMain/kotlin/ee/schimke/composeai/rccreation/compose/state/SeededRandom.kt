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

// LOCAL PATCH (rc-players): `NOISE_FROM` for the creation layer, which `RemoteFloatOperations.kt`
// has no function for; `RemoteParticlesState.kt` draws its random numbers with it.

package ee.schimke.composeai.rccreation.compose.state

import androidx.annotation.RestrictTo
import ee.schimke.composeai.rccreation.common.AnimatedFloatExpression

/**
 * A number in `0..1` that looks random and depends only on [seed] and [offset]: the same for every
 * use with the same seed, where [rand] draws again for each. `|noiseFrom(seed + offset)|`.
 */
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
public fun seededRandom(seed: RemoteFloat, offset: Float): RemoteFloat =
    RemoteFloat(
        constantValueOrNull = null,
        cacheKey =
            RemoteOperationCacheKey.create(
                SeededRandomOperation.SeededRandom,
                seed,
                RemoteFloat(offset),
            ),
        arrayProvider = { creationState ->
            combineToFloatArray(
                creationState,
                arrayOf(seed),
                offset,
                AnimatedFloatExpression.ADD,
                AnimatedFloatExpression.NOISE_FROM,
                AnimatedFloatExpression.ABS,
            )
        },
    )

private enum class SeededRandomOperation : RemoteOperation {
    SeededRandom;

    override fun toDebugString(args: List<RemoteStateCacheKey>): String =
        args.joinToString(prefix = "seededRandom(", postfix = ")") { it.toDebugString() }

    override fun reconstruct(args: List<RemoteValue<*>>): RemoteValue<*> =
        seededRandom(
            args[0] as RemoteFloat,
            checkNotNull((args[1] as RemoteFloat).constantValueOrNull),
        )

    override fun requiresConstantForOperandIndex(operandIndex: Int): Boolean = operandIndex == 1

    // A noise value is never folded: a constant seed still means the player's own noise.
    override fun canConstantFoldWithArgs(args: List<RemoteStateCacheKey>): Boolean = false

    override val resultKind: RemoteValueKind
        get() = RemoteValueKind.FLOAT
}
