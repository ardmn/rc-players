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
import ee.schimke.composeai.rccreation.compose.layout.RemoteSize
import ee.schimke.composeai.rccreation.compose.layout.remoteComponent
import ee.schimke.composeai.rccreation.compose.shapes.RemoteCircleShape
import ee.schimke.composeai.rccreation.compose.shapes.RemoteRectangleShape
import ee.schimke.composeai.rccreation.compose.shapes.RemoteRoundedCornerShape
import ee.schimke.composeai.rccreation.compose.shapes.RemoteShape
import ee.schimke.composeai.rccreation.compose.shapes.toDimension
import ee.schimke.composeai.rccreation.compose.state.InternalRemoteStateScope
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.RemoteDp
import ee.schimke.composeai.rccreation.compose.state.RemoteStateScope
import ee.schimke.composeai.rccreation.compose.state.densityBehavior

internal data class BorderModifier(
    public val width: RemoteDp,
    public val color: RemoteColor,
    public val shape: RemoteShape = RemoteRectangleShape,
) : RemoteModifier.Element {
    // KMP (rc-players): `RemoteWriter` takes a `RemoteModifierOperation`, where upstream builds
    // `remote-creation-core`'s `RecordingModifier.Element`.
    override fun RemoteStateScope.toRemoteModifierOperation(): RemoteModifierOperation =
        with(this as InternalRemoteStateScope) {
            var shapeType = 0
            var roundedCorner = 0f
            if (shape == RemoteCircleShape) {
                shapeType = 1
            } else if (shape == RemoteRectangleShape) {
                shapeType = 0
            } else if (shape is RemoteRoundedCornerShape) {
                val component = remoteComponent()
                shapeType = 2

                val remoteSize = RemoteSize(component.width, component.height)
                roundedCorner =
                    shape.topStart.toDimension(remoteSize, density, densityBehavior).floatId
            }

            val resolvedWidth =
                if (densityBehavior == RemoteDensityBehavior.Dp) {
                    width.value.floatId
                } else {
                    width.toPx().floatId
                }

            val constantColor = color.constantValueOrNull
            RemoteModifierOperation.Border(
                resolvedWidth,
                roundedCorner,
                constantColor ?: color.id,
                constantColor == null,
                shapeType,
            )
        }
}

/**
 * Draws a border inset inside the element's bounds without affecting layout size.
 *
 * Example of drawing a rounded border around a composable:
 *
 * @sample ee.schimke.composeai.rccreation.compose.samples.ModifierBorderSample
 * @param width The width of the border in [RemoteDp]. Must be non-negative; a width of `0.rdp`
 *   draws no border.
 * @param color The [RemoteColor] of the border.
 * @param shape The [RemoteShape] of the border. When [RemoteRoundedCornerShape] is used, only the
 *   [RemoteRoundedCornerShape.topStart] corner size is currently taken into consideration for all
 *   corners. Defaults to [RemoteRectangleShape].
 * @return a [RemoteModifier] that draws a border around the element
 * @throws IllegalArgumentException if [width] is a negative constant.
 */
@Stable
public fun RemoteModifier.border(
    width: RemoteDp,
    color: RemoteColor,
    shape: RemoteShape = RemoteRectangleShape,
): RemoteModifier {
    width.constantValueOrNull?.let {
        require(it >= 0f) { "Border width must be non-negative, was $it" }
    }
    return then(BorderModifier(width, color, shape))
}
