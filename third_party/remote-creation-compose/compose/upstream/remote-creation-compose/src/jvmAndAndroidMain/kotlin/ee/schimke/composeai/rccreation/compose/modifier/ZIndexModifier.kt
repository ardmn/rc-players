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

import androidx.compose.runtime.Stable
import ee.schimke.composeai.rccreation.common.RemoteModifierOperation
import ee.schimke.composeai.rccreation.compose.state.InternalRemoteStateScope
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteStateScope

internal data class ZIndexModifier(public val value: RemoteFloat) : RemoteModifier.Element {

    // KMP (rc-players): `RemoteWriter` takes a `RemoteModifierOperation`, where upstream builds
    // `remote-creation-core`'s `RecordingModifier.Element`.
    override fun RemoteStateScope.toRemoteModifierOperation(): RemoteModifierOperation =
        with(this as InternalRemoteStateScope) {
            RemoteModifierOperation.ZIndex(value.floatId)
        }
}

/**
 * Controls the drawing order of the element relative to its siblings with `zIndex`.
 *
 * @sample ee.schimke.composeai.rccreation.compose.samples.ModifierZIndexSample
 * @param zIndex The z-index value; higher values are drawn on top of lower values.
 * @return a [RemoteModifier] that sets the drawing order to `zIndex`
 */
@Stable
public fun RemoteModifier.zIndex(zIndex: RemoteFloat): RemoteModifier = then(ZIndexModifier(zIndex))
