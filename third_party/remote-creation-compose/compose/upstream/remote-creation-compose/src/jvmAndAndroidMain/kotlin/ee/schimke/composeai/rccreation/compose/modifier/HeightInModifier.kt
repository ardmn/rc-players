/*
 * Copyright (C) 2024 The Android Open Source Project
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
import ee.schimke.composeai.rccreation.compose.capture.RemoteDensityBehavior
import ee.schimke.composeai.rccreation.compose.state.InternalRemoteStateScope
import ee.schimke.composeai.rccreation.compose.state.RemoteDp
import ee.schimke.composeai.rccreation.compose.state.RemoteStateScope
import ee.schimke.composeai.rccreation.compose.state.densityBehavior

internal data class HeightInModifier(val min: RemoteDp? = null, val max: RemoteDp? = null) :
    RemoteModifier.Element {
    init {
        val minConst = min?.constantValueOrNull
        val maxConst = max?.constantValueOrNull
        require(minConst == null || minConst >= 0f) { "min height must be non-negative" }
        if (maxConst != null) {
            val effectiveMin = minConst ?: 0f
            require(maxConst >= effectiveMin) {
                "min height ($effectiveMin) must be <= max height ($maxConst)"
            }
        }
    }

    // KMP (rc-players): `RemoteWriter` takes a `RemoteModifierOperation`, where upstream builds
    // `remote-creation-core`'s `RecordingModifier.Element`.
    override fun RemoteStateScope.toRemoteModifierOperation(): RemoteModifierOperation =
        with(this as InternalRemoteStateScope) {
            val isPixels = densityBehavior == RemoteDensityBehavior.Pixels
            val minValue = min?.let { if (isPixels) it.toPx().floatId else it.value.floatId } ?: 0f
            val maxValue =
                max?.let { if (isPixels) it.toPx().floatId else it.value.floatId }
                    ?: Float.MAX_VALUE
            return RemoteModifierOperation.HeightIn(minValue, maxValue)
        }
}

/**
 * Constrains the height of the content to be between [min] and [max].
 *
 * @param min The minimum height, or `null` for no lower bound.
 * @param max The maximum height, or `null` for no upper bound.
 * @return a [RemoteModifier] that constrains the height between [min] and [max]
 * @throws IllegalArgumentException if [min] or [max] is a negative constant, or if both are
 *   constant and [min] is greater than [max].
 */
@Stable
public fun RemoteModifier.heightIn(min: RemoteDp? = null, max: RemoteDp? = null): RemoteModifier {
    return then(HeightInModifier(min = min, max = max))
}
