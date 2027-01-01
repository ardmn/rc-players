/*
 * Copyright 2026 Yuri Schimke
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

package ee.schimke.composeai.rccreation.androidx.state

import androidx.annotation.RestrictTo
import androidx.compose.remote.core.operations.utilities.AnimatedFloatExpression
import androidx.compose.remote.creation.compose.state.RemoteFloat
import androidx.compose.remote.creation.compose.state.RemoteOperation
import androidx.compose.remote.creation.compose.state.RemoteOperationCacheKey
import androidx.compose.remote.creation.compose.state.RemoteStateCacheKey
import androidx.compose.remote.creation.compose.state.RemoteValue
import androidx.compose.remote.creation.compose.state.RemoteValueKind
import androidx.compose.remote.creation.compose.state.arrayForCreationState
import androidx.compose.remote.creation.compose.state.cacheKey
import ee.schimke.composeai.rccreation.androidx.AndroidxInternals

/**
 * A number in `0..1` that looks random and depends only on [seed] and [offset]: the same for every
 * use with the same seed, where `rand()` draws again for each. `|noiseFrom(seed + offset)|`.
 */
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
public fun seededRandom(seed: RemoteFloat, offset: Float): RemoteFloat =
  AndroidxInternals.remoteFloat(
    RemoteOperationCacheKey.create(SeededRandomOperation.SeededRandom, seed, RemoteFloat(offset)),
  ) { state ->
    val inline = seed.arrayForCreationState(state)
    val words = if (inline.size > MaxInline) floatArrayOf(state.getFloatId(seed)) else inline
    words +
      floatArrayOf(
        offset,
        AnimatedFloatExpression.ADD,
        AnimatedFloatExpression.NOISE_FROM,
        AnimatedFloatExpression.ABS,
      )
  }

/** So that the whole is within the 30 words AndroidX's library keeps inline. */
private const val MaxInline = 26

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
