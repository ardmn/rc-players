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
package ee.schimke.composeai.rcplayer.runtime

// Fixtures for the click router tests: AndroidX 6640f95471fa tests drive a 100x100 box at the
// origin with the `ViewConfiguration` values below (`MultiClickModifierOperationTest.kt`).

/** `ViewConfiguration` values the AndroidX View player reads, in px and ms at density 1. */
internal const val DOUBLE_TAP_SLOP_PX = 100f
internal const val LONG_PRESS_TIMEOUT_MILLIS = 500L
internal const val DOUBLE_TAP_TIMEOUT_MILLIS = 300L

/** Player uptime is far above the double-tap timeout, unlike AndroidX's initial last-up of 0. */
internal const val PLAYER_UPTIME_MILLIS = 9_000L

/** Down-to-up time of a tap in AndroidX's `dispatchSingleTap` helper. */
internal const val TAP_HOLD_MILLIS = 10L

/** A hold well past the long-press timeout, as AndroidX's `dispatchLongPress` default (600 ms). */
internal const val LONG_HOLD_MILLIS = 600L

/** The pause between two taps of a double tap in AndroidX's `dispatchDoubleTap`. */
internal const val QUICK_GAP_MILLIS = 50L

/** Where AndroidX's tests tap inside a 100x100 box at the origin. */
internal const val INSIDE_X = 25f
internal const val INSIDE_Y = 35f

/** Inside the 100x100 box and far past the touch slop from [INSIDE_X], [INSIDE_Y]. */
internal const val FAR_INSIDE_X = 90f
internal const val FAR_INSIDE_Y = 90f

internal val androidxDefaultConfig =
  RcTapConfig(
    doubleTapSlop = DOUBLE_TAP_SLOP_PX,
    longPressTimeoutMillis = LONG_PRESS_TIMEOUT_MILLIS,
    doubleTapTimeoutMillis = DOUBLE_TAP_TIMEOUT_MILLIS,
  )
