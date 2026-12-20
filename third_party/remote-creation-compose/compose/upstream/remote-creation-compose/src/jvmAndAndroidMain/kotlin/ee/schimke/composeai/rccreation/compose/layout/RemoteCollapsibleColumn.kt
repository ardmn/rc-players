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
import ee.schimke.composeai.rccreation.common.CollapsiblePriority
import ee.schimke.composeai.rccreation.compose.capture.RemoteComposeCreationState
import ee.schimke.composeai.rccreation.compose.capture.WriterOp
import ee.schimke.composeai.rccreation.compose.modifier.CollapsiblePriorityModifier
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat

/** Scope for the children of [RemoteCollapsibleColumn]. */
@RemoteLayoutScopeMarker
@Immutable
public sealed interface RemoteCollapsibleColumnScope : RemoteColumnScope {
    /**
     * Sets the collapsible priority of the child.
     *
     * Priority determines the order in which children are hidden when space is limited. Higher
     * priority items remain visible longer. Items with the same priority are hidden sequentially in
     * reverse layout order (last child with same priority is hidden first).
     *
     * Example of assigning collapsible priorities to children in a [RemoteCollapsibleColumn]:
     *
     * @sample ee.schimke.composeai.rccreation.compose.samples.RemoteCollapsibleColumnSample
     * @param priority priority of the child; higher values are prioritized to remain visible longer
     * @return a [RemoteModifier] that assigns vertical collapsible `priority` to the child
     */
    @Stable
    public fun RemoteModifier.collapsiblePriority(priority: Float): RemoteModifier =
        then(CollapsiblePriorityModifier(CollapsiblePriority.VERTICAL, RemoteFloat(priority)))
}

internal object RemoteCollapsibleColumnScopeInstance : RemoteCollapsibleColumnScope

internal class RemoteCollapsibleColumnNode : RemoteLayoutNode() {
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
            WriterOp.StartCollapsibleColumn(
                remoteModifier,
                horizontalAlignment.toRemote(layoutDirection),
                verticalArrangement.toRemote(),
            ),
        )
        renderChildren(creationState, remoteCanvas)
        // KMP (rc-players): written through a `WriterOp`, where upstream calls `document` here.
        remoteCanvas.writeLayout(WriterOp.EndCollapsibleColumn)
    }
}

/**
 * A collapsible column layout that organizes its children vertically.
 *
 * When available vertical space is insufficient, children are hidden (collapsed) rather than shrunk
 * or wrapped. Children are hidden based on their
 * [RemoteCollapsibleColumnScope.collapsiblePriority], with lower priority items being hidden first.
 * Children without priority set have the highest priority.
 *
 * Children can be configured with [RemoteCollapsibleColumnScope.weight] and
 * [RemoteCollapsibleColumnScope.collapsiblePriority] to control how they behave when the column is
 * collapsed.
 *
 * Example of hiding lower-priority children when vertical space is constrained:
 *
 * @sample ee.schimke.composeai.rccreation.compose.samples.RemoteCollapsibleColumnSample
 * @param modifier modifier to apply to this layout. Defaults to [RemoteModifier].
 * @param verticalArrangement The [RemoteArrangement.Vertical] of the children. Defaults to
 *   [RemoteArrangement.Top].
 * @param horizontalAlignment The [RemoteAlignment.Horizontal] of the children. Defaults to
 *   [RemoteAlignment.Start].
 * @param content children of the column
 */
@RemoteComposable
@Composable
public fun RemoteCollapsibleColumn(
    modifier: RemoteModifier = RemoteModifier,
    verticalArrangement: RemoteArrangement.Vertical = RemoteArrangement.Top,
    horizontalAlignment: RemoteAlignment.Horizontal = RemoteAlignment.Start,
    content: @RemoteComposable @Composable RemoteCollapsibleColumnScope.() -> Unit,
) {
    RemoteLayoutNode(
        factory = ::RemoteCollapsibleColumnNode,
        update = {
            set(modifier) { nodeModifier -> this.modifier = nodeModifier }
            set(horizontalAlignment) { nodeHorizontalAlignment ->
                this.horizontalAlignment = nodeHorizontalAlignment
            }
            set(verticalArrangement) { nodeVerticalArrangement ->
                this.verticalArrangement = nodeVerticalArrangement
            }
        },
        content = { RemoteCollapsibleColumnScopeInstance.content() },
    )
}
