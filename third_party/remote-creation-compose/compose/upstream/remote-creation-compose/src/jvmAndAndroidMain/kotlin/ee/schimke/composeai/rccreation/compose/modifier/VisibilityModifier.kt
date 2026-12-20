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

import androidx.annotation.RestrictTo
import androidx.compose.runtime.Stable
import ee.schimke.composeai.rccreation.common.RemoteModifierOperation
import ee.schimke.composeai.rccreation.compose.state.InternalRemoteStateScope
import ee.schimke.composeai.rccreation.compose.state.RemoteInt
import ee.schimke.composeai.rccreation.compose.state.RemoteStateScope

internal data class VisibilityModifier(public val visible: RemoteInt) : RemoteModifier.Element {
    // KMP (rc-players): `RemoteWriter` takes a `RemoteModifierOperation`, where upstream builds
    // `remote-creation-core`'s `RecordingModifier.Element`.
    override fun RemoteStateScope.toRemoteModifierOperation(): RemoteModifierOperation =
        with(this as InternalRemoteStateScope) {
            RemoteModifierOperation.Visibility(visible.id)
        }
}

// KMP (rc-players): no `visibility(RemoteEnum<RemoteVisibility>)`; `RemoteVisibility` is not in
// the sources the fork is made from.

/**
 * Sets the visibility of the element.
 *
 * @param visible A [RemoteInt] indicating visibility (e.g. [RemoteVisibility.Visible],
 *   [RemoteVisibility.Invisible], or [RemoteVisibility.Gone]).
 * @return a [RemoteModifier] that sets visibility to [visible]
 */
@Stable
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
public fun RemoteModifier.visibility(visible: RemoteInt): RemoteModifier =
    then(VisibilityModifier(visible))
