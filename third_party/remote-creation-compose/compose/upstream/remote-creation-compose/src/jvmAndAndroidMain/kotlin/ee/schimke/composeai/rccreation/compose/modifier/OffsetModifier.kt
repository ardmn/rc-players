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
import ee.schimke.composeai.rccreation.compose.capture.RemoteDensityBehavior
import ee.schimke.composeai.rccreation.compose.layout.RemoteLayoutDirection
import ee.schimke.composeai.rccreation.compose.state.InternalRemoteStateScope
import ee.schimke.composeai.rccreation.compose.state.RemoteDp
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteStateScope
import ee.schimke.composeai.rccreation.compose.state.densityBehavior
import ee.schimke.composeai.rccreation.compose.state.rdp

internal data class OffsetModifier(
    public val x: RemoteFloat? = null,
    public val y: RemoteFloat? = null,
    private val xDp: RemoteDp? = null,
    private val yDp: RemoteDp? = null,
    internal val rtlAware: Boolean = true,
) : RemoteModifier.Element {

    public constructor(
        x: RemoteDp,
        y: RemoteDp,
        rtlAware: Boolean = true,
    ) : this(xDp = x, yDp = y, rtlAware = rtlAware)

    // KMP (rc-players): `RemoteWriter` takes a `RemoteModifierOperation`, where upstream builds
    // `remote-creation-core`'s `RecordingModifier.Element`.
    override fun RemoteStateScope.toRemoteModifierOperation(): RemoteModifierOperation =
        with(this as InternalRemoteStateScope) {
            val rawX =
                if (densityBehavior == RemoteDensityBehavior.Dp) {
                    xDp?.value ?: (x!! / density.density)
                } else {
                    xDp?.toPx(density) ?: x!!
                }
            val resolvedX =
                if (rtlAware && layoutDirection == RemoteLayoutDirection.Rtl) -rawX else rawX
            val resolvedY =
                if (densityBehavior == RemoteDensityBehavior.Dp) {
                    yDp?.value ?: (y!! / density.density)
                } else {
                    yDp?.toPx(density) ?: y!!
                }
            // KMP (rc-players): the fork writer's modifier data, for upstream's recording modifier.
            RemoteModifierOperation.Offset(resolvedX.floatId, resolvedY.floatId)
        }
}

/**
 * Offsets the content by ([x], [y]). The [x] offset is automatically mirrored in right-to-left
 * (RTL) layouts.
 *
 * This modifier only shifts the visual placement of the content without altering its measured size
 * or affecting sibling layout.
 *
 * @param x The horizontal offset in [RemoteDp]. Defaults to `0.rdp`.
 * @param y The vertical offset in [RemoteDp]. Defaults to `0.rdp`.
 * @return a [RemoteModifier] that offsets the content by ([x], [y])
 */
@Stable
public fun RemoteModifier.offset(x: RemoteDp = 0.rdp, y: RemoteDp = 0.rdp): RemoteModifier =
    then(OffsetModifier(x, y, rtlAware = true))

/**
 * Offsets the content by ([x], [y]). Unlike [offset], the [x] offset is not mirrored in
 * right-to-left (RTL) layouts: a positive [x] always shifts the content to the right.
 *
 * This modifier only shifts the visual placement of the content without altering its measured size
 * or affecting sibling layout.
 *
 * @param x The horizontal offset in [RemoteDp]. Defaults to `0.rdp`.
 * @param y The vertical offset in [RemoteDp]. Defaults to `0.rdp`.
 * @return a [RemoteModifier] that offsets the content by ([x], [y]) without RTL mirroring
 */
@Stable
public fun RemoteModifier.absoluteOffset(x: RemoteDp = 0.rdp, y: RemoteDp = 0.rdp): RemoteModifier =
    then(OffsetModifier(x, y, rtlAware = false))
