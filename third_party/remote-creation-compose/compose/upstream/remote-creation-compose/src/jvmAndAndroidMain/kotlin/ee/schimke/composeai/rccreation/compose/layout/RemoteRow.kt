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

package ee.schimke.composeai.rccreation.compose.layout

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.Stable
import ee.schimke.composeai.rccreation.common.DimensionModifierOperation.Type
import ee.schimke.composeai.rccreation.compose.capture.RemoteComposeCreationState
import ee.schimke.composeai.rccreation.compose.capture.WriterOp
import ee.schimke.composeai.rccreation.compose.modifier.AlignByBaselineModifier
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.WidthModifier
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat

/** Receiver scope used by [RemoteRow] for its content. */
@RemoteLayoutScopeMarker
@Immutable
public sealed interface RemoteRowScope {
    /**
     * Sets the horizontal weight of this element relative to its siblings in the [RemoteRow].
     *
     * Example of distributing width proportionally across children using `weight`:
     *
     * @sample ee.schimke.composeai.rccreation.compose.samples.RemoteRowWeightSample
     * @param weight proportional width to allocate to this element. Must be non-negative (`>= 0f`).
     * @return a [RemoteModifier] that allocates width proportional to `weight`
     */
    @Stable
    public fun RemoteModifier.weight(weight: RemoteFloat): RemoteModifier =
        then(WidthModifier(Type.WEIGHT, weight))

    /**
     * Aligns this layout with sibling layouts in a [RemoteRow] by their shared first baseline.
     *
     * @sample ee.schimke.composeai.rccreation.compose.samples.RemoteRowAlignByBaselineSample
     * @return a [RemoteModifier] that aligns the layout by its first baseline
     */
    @Stable
    public fun RemoteModifier.alignByBaseline(): RemoteModifier = then(AlignByBaselineModifier)
}

internal object RemoteRowScopeInstance : RemoteRowScope

internal class RemoteRowNode : RemoteLayoutNode() {
    var horizontalArrangement: RemoteArrangement.Horizontal = RemoteArrangement.Start
    var verticalAlignment: RemoteAlignment.Vertical = RemoteAlignment.Top

    override fun render(creationState: RemoteComposeCreationState, remoteCanvas: RemoteCanvas) {
        val scope = overriddenScope(remoteCanvas)
        // KMP (rc-players): written through a `WriterOp`, where upstream calls `document` here.
        val remoteModifier = resolveModifier(scope, creationState)
        (horizontalArrangement as? RemoteSpaced)?.let {
            remoteModifier.spacedBy = it.getSpacing(scope).floatValue
        }
        remoteCanvas.writeLayout(
            WriterOp.StartRow(
                remoteModifier,
                horizontalArrangement.toRemote(layoutDirection),
                verticalAlignment.toRemote(),
            ),
        )
        renderChildren(
            creationState,
            remoteCanvas,
            reversed = shouldReverse(horizontalArrangement, layoutDirection),
        )
        // KMP (rc-players): written through a `WriterOp`, where upstream calls `document` here.
        remoteCanvas.writeLayout(WriterOp.EndRow)
    }
}

/**
 * A layout composable that positions its children in a horizontal sequence.
 *
 * `RemoteRow` allows you to arrange children horizontally and control their [horizontalArrangement]
 * (spacing) and [verticalAlignment].
 *
 * Example of arranging children horizontally with spacing:
 *
 * @sample ee.schimke.composeai.rccreation.compose.samples.RemoteRowSample
 *
 * Example of distributing horizontal space using [RemoteRowScope.weight]:
 *
 * @sample ee.schimke.composeai.rccreation.compose.samples.RemoteRowWeightSample
 * @param modifier modifier to be applied to this row. Defaults to [RemoteModifier].
 * @param horizontalArrangement The [RemoteArrangement.Horizontal] of the children. Defaults to
 *   [RemoteArrangement.Start].
 * @param verticalAlignment The [RemoteAlignment.Vertical] of the children. Defaults to
 *   [RemoteAlignment.Top].
 * @param content content of the row, which has access to [RemoteRowScope]
 */
@RemoteComposable
@Composable
public fun RemoteRow(
    modifier: RemoteModifier = RemoteModifier,
    horizontalArrangement: RemoteArrangement.Horizontal = RemoteArrangement.Start,
    verticalAlignment: RemoteAlignment.Vertical = RemoteAlignment.Top,
    content: @RemoteComposable @Composable RemoteRowScope.() -> Unit,
) {
    RemoteLayoutNode(
        factory = ::RemoteRowNode,
        update = {
            set(modifier) { nodeModifier -> this.modifier = nodeModifier }
            set(horizontalArrangement) { nodeHorizontalArrangement ->
                this.horizontalArrangement = nodeHorizontalArrangement
            }
            set(verticalAlignment) { nodeVerticalAlignment ->
                this.verticalAlignment = nodeVerticalAlignment
            }
        },
        content = { RemoteRowScopeInstance.content() },
    )
}
