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
import ee.schimke.composeai.rccreation.compose.modifier.HeightModifier
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat

/** Receiver scope used by [RemoteColumn] for its content. */
@RemoteLayoutScopeMarker
@Immutable
public sealed interface RemoteColumnScope {
    /**
     * Sets the vertical weight of this element relative to its siblings in the [RemoteColumn].
     *
     * Example of distributing height proportionally across children using `weight`:
     *
     * @sample ee.schimke.composeai.rccreation.compose.samples.RemoteColumnWeightSample
     * @param weight proportional height to allocate to this element. Must be non-negative (`>=
     *   0f`).
     * @return a [RemoteModifier] that allocates height proportional to `weight`
     */
    @Stable
    public fun RemoteModifier.weight(weight: RemoteFloat): RemoteModifier =
        then(HeightModifier(Type.WEIGHT, weight))
}

internal object RemoteColumnScopeInstance : RemoteColumnScope

internal class RemoteColumnNode : RemoteLayoutNode() {
    var verticalArrangement: RemoteArrangement.Vertical = RemoteArrangement.Top
    var horizontalAlignment: RemoteAlignment.Horizontal = RemoteAlignment.Start

    override fun render(creationState: RemoteComposeCreationState, remoteCanvas: RemoteCanvas) {
        val scope = overriddenScope(remoteCanvas)
        // KMP (rc-players): written through a `WriterOp`, where upstream calls `document` here.
        val remoteModifier = resolveModifier(scope, creationState)
        (verticalArrangement as? RemoteSpaced)?.let {
            remoteModifier.spacedBy = it.getSpacing(scope).floatValue
        }
        remoteCanvas.writeLayout(
            WriterOp.StartColumn(
                remoteModifier,
                horizontalAlignment.toRemote(layoutDirection),
                verticalArrangement.toRemote(),
            ),
        )
        renderChildren(creationState, remoteCanvas)
        // KMP (rc-players): written through a `WriterOp`, where upstream calls `document` here.
        remoteCanvas.writeLayout(WriterOp.EndColumn)
    }
}

/**
 * A layout composable that positions its children in a vertical sequence.
 *
 * `RemoteColumn` allows you to arrange children vertically and control their [verticalArrangement]
 * (spacing) and [horizontalAlignment].
 *
 * Example of arranging children vertically with spacing:
 *
 * @sample ee.schimke.composeai.rccreation.compose.samples.RemoteColumnSample
 *
 * Example of distributing vertical space using [RemoteColumnScope.weight]:
 *
 * @sample ee.schimke.composeai.rccreation.compose.samples.RemoteColumnWeightSample
 * @param modifier modifier to be applied to this column. Defaults to [RemoteModifier].
 * @param verticalArrangement The [RemoteArrangement.Vertical] of the children. Defaults to
 *   [RemoteArrangement.Top].
 * @param horizontalAlignment The [RemoteAlignment.Horizontal] of the children. Defaults to
 *   [RemoteAlignment.Start].
 * @param content content of the column, which has access to [RemoteColumnScope]
 */
@RemoteComposable
@Composable
public fun RemoteColumn(
    modifier: RemoteModifier = RemoteModifier,
    verticalArrangement: RemoteArrangement.Vertical = RemoteArrangement.Top,
    horizontalAlignment: RemoteAlignment.Horizontal = RemoteAlignment.Start,
    content: @RemoteComposable @Composable RemoteColumnScope.() -> Unit,
) {
    RemoteLayoutNode(
        factory = ::RemoteColumnNode,
        update = {
            set(modifier) { nodeModifier -> this.modifier = nodeModifier }
            set(verticalArrangement) { nodeVerticalArrangement ->
                this.verticalArrangement = nodeVerticalArrangement
            }
            set(horizontalAlignment) { nodeHorizontalAlignment ->
                this.horizontalAlignment = nodeHorizontalAlignment
            }
        },
        content = { RemoteColumnScopeInstance.content() },
    )
}
