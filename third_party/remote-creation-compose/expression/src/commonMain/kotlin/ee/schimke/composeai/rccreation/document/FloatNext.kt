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

// KMP (rc-players): `kotlin.math`'s `Float.nextUp` and `Float.nextDown` are JVM-only (common Kotlin
// has them for `Double` alone); the intervals use these instead. Same results as `Math.nextUp` and
// `Math.nextDown`: NaN and the infinity in the direction of travel are returned as they are, and
// zero of either sign steps to the smallest subnormal.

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
