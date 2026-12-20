/*
 * Copyright 2025 The Android Open Source Project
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

package ee.schimke.composeai.rccreation.compose.modifier

import androidx.annotation.IntRange
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.annotation.RememberInComposition
import androidx.compose.runtime.remember
import ee.schimke.composeai.rccreation.common.RemoteModifierOperation
import ee.schimke.composeai.rccreation.compose.capture.writer
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.state.InternalRemoteStateScope
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteStateScope
import ee.schimke.composeai.rccreation.compose.state.creationState

/**
 * State object for observing scroll position in Remote Compose layouts.
 *
 * Scrolling is gesture-driven on the remote player; [value] exposes the current scroll offset so
 * remote expressions can observe or drive animations from the scroll position. Pass an existing
 * [MutableRemoteFloat] to supply an initial offset, or use the single-argument constructor to start
 * at `0f`.
 *
 * Note: `RemoteScrollState` uses [RememberInComposition] because it holds mutable scroll position
 * state ([value]) that must be remembered across recompositions to avoid resetting scroll position.
 *
 * @property value The [MutableRemoteFloat] tracking the non-negative scroll offset in pixels,
 *   ranging from `0f` up to the maximum scrollable distance (`contentSize - viewportSize`).
 * @property notches The number of equally spaced intervals along the scroll range, producing
 *   `notches + 1` snap points (`0`, `step`, ..., `max`). If greater than `0`, the scroll position
 *   snaps to the nearest snap point when the scroll gesture ends. If `0`, scrolling is continuous.
 */
@Stable
public class RemoteScrollState
@RememberInComposition
constructor(
    public val value: MutableRemoteFloat,
    @param:IntRange(from = 0) @get:IntRange(from = 0) public val notches: Int = 0,
) {
    /**
     * Creates a [RemoteScrollState] with a newly reserved [MutableRemoteFloat] scroll offset.
     *
     * @param notches The number of equally spaced intervals along the scroll range, producing
     *   `notches + 1` snap points (`0`, `step`, ..., `max`). If greater than `0`, the scroll
     *   position snaps to the nearest snap point when the scroll gesture ends. If `0`, scrolling is
     *   continuous. Defaults to `0`.
     */
    @RememberInComposition
    public constructor(
        @IntRange(from = 0) notches: Int = 0,
    ) : this(MutableRemoteFloat.createReserved(), notches)

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is RemoteScrollState) return false
        if (value != other.value) return false
        if (notches != other.notches) return false
        return true
    }

    override fun hashCode(): Int {
        var result = value.hashCode()
        result = 31 * result + notches
        return result
    }

    override fun toString(): String {
        return "RemoteScrollState(value=$value, notches=$notches)"
    }
}

/**
 * Creates and remembers a [RemoteScrollState]. Changing [notches] creates a new
 * [RemoteScrollState], resetting the scroll offset.
 *
 * Example of remembering scroll state for a vertically scrollable column:
 *
 * @sample ee.schimke.composeai.rccreation.compose.samples.VerticalScrollSample
 * @param notches The number of equally spaced intervals along the scroll range, producing
 *   `notches + 1` snap points (`0`, `step`, ..., `max`). If greater than 0, the scroll position
 *   snaps to the nearest snap point when the scroll gesture ends. If 0, scrolling is continuous.
 *   Defaults to `0`.
 * @return remembered [RemoteScrollState]
 */
@RemoteComposable
@Composable
public fun rememberRemoteScrollState(@IntRange(from = 0) notches: Int = 0): RemoteScrollState {
    return remember(notches) { RemoteScrollState(notches = notches) }
}

internal data class ScrollModifier(val direction: Int, val state: RemoteScrollState) :
    RemoteModifier.Element {

    // Not used
    // KMP (rc-players): `RemoteWriter` takes a `RemoteModifierOperation`, where upstream builds
    // `remote-creation-core`'s `RecordingModifier.Element`.
    override fun RemoteStateScope.toRemoteModifierOperation(): RemoteModifierOperation =
        with(this as InternalRemoteStateScope) {
            RemoteModifierOperation.Scroll(
                direction,
                state.value.floatId,
                creationState.writer.reserveFloatVariable(),
                creationState.writer.reserveFloatVariable(),
                state.notches,
            )
        }
}

/**
 * Modify element to allow it to scroll vertically when its content is larger than its constraints.
 *
 * Example of enabling vertical scrolling on a
 * [ee.schimke.composeai.rccreation.compose.layout.RemoteColumn]:
 *
 * @sample ee.schimke.composeai.rccreation.compose.samples.VerticalScrollSample
 * @param state The [RemoteScrollState] that observes the scroll position. It can be created and
 *   remembered using [rememberRemoteScrollState].
 * @return The modified [RemoteModifier].
 * @see rememberRemoteScrollState
 */
@Stable
public fun RemoteModifier.verticalScroll(state: RemoteScrollState): RemoteModifier {
    // KMP (rc-players): the port's own constant; see `Vertical`, below.
    return this.then(ClipModifier()).then(ScrollModifier(Vertical, state))
}

/**
 * Modify element to allow it to scroll horizontally when its content is larger than its
 * constraints.
 *
 * Example of enabling horizontal scrolling on a
 * [ee.schimke.composeai.rccreation.compose.layout.RemoteRow]:
 *
 * @sample ee.schimke.composeai.rccreation.compose.samples.HorizontalScrollSample
 * @param state The [RemoteScrollState] that observes the scroll position. It can be created and
 *   remembered using [rememberRemoteScrollState].
 * @return The modified [RemoteModifier].
 * @see rememberRemoteScrollState
 */
@Stable
public fun RemoteModifier.horizontalScroll(state: RemoteScrollState): RemoteModifier {
    return this.then(ClipModifier()).then(ScrollModifier(Horizontal, state))
}

// KMP (rc-players): there is no `remote-creation-core` `ScrollModifier` to read `VERTICAL` and
// `HORIZONTAL` from, so the port has its own, with that class's values: the wire's direction,
// which `ScrollModifierOperation` reads as vertical when 0.
private const val Vertical = 0
private const val Horizontal = 1
