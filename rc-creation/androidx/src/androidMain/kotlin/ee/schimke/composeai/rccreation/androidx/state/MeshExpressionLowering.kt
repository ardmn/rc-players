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

import androidx.compose.remote.core.operations.Utils
import androidx.compose.remote.core.operations.utilities.AnimatedFloatExpression
import androidx.compose.remote.creation.compose.capture.RemoteComposeCreationState
import androidx.compose.remote.creation.compose.state.BaseRemoteStateCacheKey
import androidx.compose.remote.creation.compose.state.MutableRemoteFloat
import androidx.compose.remote.creation.compose.state.RemoteBoolean
import androidx.compose.remote.creation.compose.state.RemoteConstantCacheKey
import androidx.compose.remote.creation.compose.state.RemoteFloat
import androidx.compose.remote.creation.compose.state.RemoteOperationCacheKey
import androidx.compose.remote.creation.compose.state.RemoteStateCacheKey
import androidx.compose.remote.creation.compose.state.RemoteStateIdKey
import androidx.compose.remote.creation.compose.state.RemoteValue
import androidx.compose.remote.creation.compose.state.abs
import androidx.compose.remote.creation.compose.state.arrayForCreationState
import androidx.compose.remote.creation.compose.state.cacheKey
import androidx.compose.remote.creation.compose.state.max
import androidx.compose.remote.creation.compose.state.rf
import ee.schimke.composeai.rccreation.androidx.AndroidxInternals

/**
 * How a mesh channel, or an equation of a particle system, is lowered: `:rc-creation-compose`'s
 * `MeshExpressionLowering`, where the reasons are, for AndroidX's library.
 *
 * What reads the values the equation is given (what [keepsInline] accepts, or a key of [boundKeys])
 * stays in it, and everything else becomes a reference to a float of its own. rc-players' library
 * lowers an expression that way when it is told to. AndroidX's decides for itself, by length and by
 * what has been written, so here it is only ever given one operation at a time: each of its operands
 * that has to stay is replaced by a stand-in, and the operand's own words then replace the
 * stand-in's.
 */
internal class MeshExpressionLowering(
  private val base: RemoteComposeCreationState,
  private val boundKeys: Set<RemoteStateCacheKey> = emptySet(),
  private val keepsInline: (FloatArray) -> Boolean,
) {
  /** A mesh channel's lowering: what reads `u` / `v` stays inline. */
  constructor(
    base: RemoteComposeCreationState,
  ) : this(base, keepsInline = { array -> array.readsMeshVariables() })

  private val standIns = mutableListOf<MutableRemoteFloat>()
  private val bound = HashMap<RemoteStateCacheKey, Boolean>()

  fun lower(value: RemoteFloat): FloatArray {
    value.constantValueOrNull?.let {
      return floatArrayOf(it)
    }
    val key = value.cacheKey
    return when {
      !isBound(key) -> reference(value)
      key is RemoteOperationCacheKey -> lowerOperation(value, key)
      else -> value.arrayForCreationState(base)
    }
  }

  private fun reference(value: RemoteFloat): FloatArray {
    if (value.cacheKey !is RemoteOperationCacheKey) {
      // A variable, or an expression with an identity of its own.
      val array = value.arrayForCreationState(base)
      if (array.size == 1) return array
    }
    return floatArrayOf(base.getFloatId(value))
  }

  private fun lowerOperation(value: RemoteFloat, key: RemoteOperationCacheKey): FloatArray {
    if (key.op === AndroidxInternals.SELECT_FLOAT && isBound(key.args[0])) {
      // Its condition is an integer expression, which is a value of its own in the document.
      val condition = checkInline(key.args[0].value() as? RemoteBoolean, key)
      val (_, ifTrue, ifFalse) = key.args.map { it.value() }
      return lower(
        condition
          .toFloatArithmetic(key)
          .isGreaterThan(0f.rf)
          .select(
            checkInline(ifTrue as? RemoteFloat, key),
            checkInline(ifFalse as? RemoteFloat, key),
          ),
      )
    }
    val operands = LinkedHashMap<RemoteStateCacheKey, RemoteFloat>()
    for (arg in key.args) {
      if (arg is RemoteOperationCacheKey) {
        val operand = arg.value() as? RemoteFloat
        if (isBound(arg)) checkInline(operand, arg)
        // An expression that isn't a float (a condition, say) is written by the operation.
        if (operand != null) operands[arg] = operand
      } else if (isBound(arg)) {
        checkInline(arg.value() as? RemoteFloat, arg)
      }
    }
    if (operands.isEmpty()) return value.arrayForCreationState(base)

    while (standIns.size < operands.size) standIns += MutableRemoteFloat.createReserved()
    val standInFor = operands.keys.withIndex().associate { (i, arg) -> arg to standIns[i] }
    val operation =
      checkInline(
        key.reconstructOrNull(
          key.args.map { standInFor[it] ?: checkInline(it.value(), key) },
        ) as? RemoteFloat,
        key,
      )
    val wordsFor = standInFor.entries.associate { (arg, standIn) -> base.getId(standIn) to arg }
    // Taken before an operand is lowered, which uses the same stand-ins.
    val words = operation.arrayForCreationState(base)
    val lowered = HashMap<RemoteStateCacheKey, FloatArray>()
    return words
      .flatMap { word ->
        val operand = if (word.isNaN()) wordsFor[Utils.idFromNan(word)] else null
        if (operand == null) listOf(word)
        else lowered.getOrPut(operand) { lower(operands.getValue(operand)) }.asList()
      }
      .toFloatArray()
  }

  /** Whether [key] reads what only has a value in the equation. */
  private fun isBound(key: RemoteStateCacheKey): Boolean =
    bound.getOrPut(key) {
      when (key) {
        in boundKeys -> true
        is RemoteOperationCacheKey ->
          key.op === AndroidxInternals.RAND ||
            key.op === AndroidxInternals.RAND_IN_RANGE ||
            key.args.any(::isBound)
        is RemoteStateIdKey -> keepsInline(floatArrayOf(Utils.asNan(key.id)))
        else -> false
      }
    }

  private fun <T : Any> checkInline(value: T?, key: RemoteStateCacheKey): T =
    requireNotNull(value) {
      "This can't be worked out for each particle, which only float arithmetic, comparisons and " +
        "their and, or and not can: ${key.toDebugString()}"
    }

  /** The value [this] is the key of. The ones everything shares, such as 0 and 1, don't keep it. */
  private fun RemoteStateCacheKey.value(): RemoteValue<*>? =
    (this as? BaseRemoteStateCacheKey)?.getState()
      ?: when (this) {
        is RemoteConstantCacheKey -> (value as? Float)?.rf
        is RemoteStateIdKey -> RemoteFloat(Utils.asNan(id))
        else -> null
      }

  /** This as `1f` or `0f` in float arithmetic alone. */
  private fun RemoteBoolean.toFloatArithmetic(key: RemoteStateCacheKey): RemoteFloat {
    val own = cacheKey as? RemoteOperationCacheKey
    fun side(index: Int): RemoteFloat =
      checkInline(own?.args?.get(index)?.value() as? RemoteBoolean, key).toFloatArithmetic(key)
    // Of floats, which AndroidX's library has no key of its own for a choice by.
    fun differ(): RemoteBoolean {
      val (a, b) = own!!.args.map { checkInline(it.value() as? RemoteFloat, key) }
      return abs(a - b).isGreaterThan(0f.rf)
    }
    return when (own?.op) {
      AndroidxInternals.COMPARE_NE -> differ().select(1f.rf, 0f.rf)
      AndroidxInternals.COMPARE_EQ -> differ().select(0f.rf, 1f.rf)
      AndroidxInternals.AND -> side(0) * side(1)
      AndroidxInternals.OR -> max(side(0), side(1))
      AndroidxInternals.XOR,
      AndroidxInternals.NOT_EQUAL -> abs(side(0) - side(1))
      AndroidxInternals.EQUAL -> 1f.rf - abs(side(0) - side(1))
      AndroidxInternals.NOT -> 1f.rf - side(0)
      else -> {
        val chosen = select(1f.rf, 0f.rf)
        // A comparison of floats chooses between floats itself; anything else asks its condition.
        val chosenKey = chosen.cacheKey as? RemoteOperationCacheKey
        checkInline(
          chosen.takeIf {
            chosenKey?.op !== AndroidxInternals.SELECT_FLOAT || !isBound(chosenKey.args[0])
          },
          key,
        )
      }
    }
  }
}

private val meshVariableIds =
  setOf(
    Utils.idFromNan(AnimatedFloatExpression.VAR1),
    Utils.idFromNan(AnimatedFloatExpression.VAR2),
    Utils.idFromNan(AnimatedFloatExpression.VAR3),
  )

/** Whether these words read one of the mesh's domain variables. */
private fun FloatArray.readsMeshVariables(): Boolean = any {
  it.isNaN() && Utils.idFromNan(it) in meshVariableIds
}
