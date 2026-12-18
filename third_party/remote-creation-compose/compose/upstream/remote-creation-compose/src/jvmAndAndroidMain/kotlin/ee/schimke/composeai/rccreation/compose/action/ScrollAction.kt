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

package ee.schimke.composeai.rccreation.compose.action

import androidx.annotation.RestrictTo
import androidx.compose.runtime.Stable
import ee.schimke.composeai.rccreation.common.RemoteActionData
import ee.schimke.composeai.rccreation.compose.modifier.RemoteScrollState
import ee.schimke.composeai.rccreation.compose.state.InternalRemoteStateScope
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteStateScope

internal data class ScrollByAction(
    public val scrollState: RemoteScrollState,
    public val value: RemoteFloat,
) : RemoteAction {
    // KMP (rc-players): `RemoteWriter` takes `RemoteActionData`, where upstream builds
    // `remote-creation-core`'s `Action`.
    override fun RemoteStateScope.toRemoteActionData(): List<RemoteActionData> =
        with(this as InternalRemoteStateScope) {
            val positionState = scrollState.value
            val updatedValue = positionState + value
            return listOf(
                RemoteActionData.FloatExpressionChange(
                    positionState.id,
                    updatedValue.id,
                ),
            )
        }
}

internal data class ScrollToAction(
    public val scrollState: RemoteScrollState,
    public val value: RemoteFloat,
) : RemoteAction {
    // KMP (rc-players): `RemoteWriter` takes `RemoteActionData`, where upstream builds
    // `remote-creation-core`'s `Action`.
    override fun RemoteStateScope.toRemoteActionData(): List<RemoteActionData> =
        with(this as InternalRemoteStateScope) {
            val positionState = scrollState.value
            listOf(RemoteActionData.FloatExpressionChange(positionState.id, value.id))
        }
}

/**
 * Creates an [RemoteAction] that scrolls this [RemoteScrollState] by a delta [value].
 *
 * @param value The delta in pixels to scroll by.
 * @return An [RemoteAction] representing the scroll change.
 */
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
@Stable
public fun RemoteScrollState.scrollBy(value: RemoteFloat): RemoteAction =
    ScrollByAction(this, value)

/**
 * Creates an [RemoteAction] that scrolls this [RemoteScrollState] to a target [value].
 *
 * @param value The target position in pixels to scroll to.
 * @return An [RemoteAction] representing the scroll change.
 */
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
@Stable
public fun RemoteScrollState.scrollTo(value: RemoteFloat): RemoteAction =
    ScrollToAction(this, value)
