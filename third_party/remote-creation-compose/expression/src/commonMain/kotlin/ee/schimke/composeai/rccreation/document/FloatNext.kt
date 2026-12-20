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

package ee.schimke.composeai.rccreation.document

import kotlin.math.abs
import kotlin.math.nextDown as stdNextDown
import kotlin.math.nextUp as stdNextUp
import kotlin.math.ulp as stdUlp

// KMP (rc-players): `kotlin.math`'s `Float.nextUp`, `Float.nextDown`, and `Float.ulp` are JVM-only
// (common Kotlin has them for `Double` alone, while Kotlin/Native has both), and
// `java.lang.Float.MIN_NORMAL` is JVM-only. Providing both `Float` and `Double` overloads here lets
// upstream files drop `kotlin.math.{nextUp,nextDown,ulp}` without ambiguity on Native or JVM.

/** Smallest positive normal IEEE-754 single-precision float (`java.lang.Float.MIN_NORMAL`). */
internal const val FLOAT_MIN_NORMAL: Float = 1.17549435E-38f

/** The adjacent float towards positive infinity. */
internal fun Float.nextUp(): Float =
    when {
        isNaN() || this == Float.POSITIVE_INFINITY -> this
        this == 0f -> Float.MIN_VALUE
        else -> Float.fromBits(toRawBits() + if (this > 0f) 1 else -1)
    }

/** The adjacent float towards negative infinity. */
internal fun Float.nextDown(): Float =
    when {
        isNaN() || this == Float.NEGATIVE_INFINITY -> this
        this == 0f -> -Float.MIN_VALUE
        else -> Float.fromBits(toRawBits() + if (this > 0f) -1 else 1)
    }

/** The size of an ulp of this float (matching `java.lang.Math.ulp(float)`). */
internal val Float.ulp: Float
    get() =
        when {
            isNaN() -> Float.NaN
            isInfinite() -> Float.POSITIVE_INFINITY
            else -> {
                val a = abs(this)
                if (a == Float.MAX_VALUE) Float.fromBits(231 shl 23) else a.nextUp() - a
            }
        }

internal fun Double.nextUp(): Double = stdNextUp()

internal fun Double.nextDown(): Double = stdNextDown()

internal val Double.ulp: Double
    get() = stdUlp
