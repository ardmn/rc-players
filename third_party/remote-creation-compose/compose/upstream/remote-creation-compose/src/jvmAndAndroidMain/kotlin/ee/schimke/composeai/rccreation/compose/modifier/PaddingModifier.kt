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
import ee.schimke.composeai.rccreation.compose.capture.RemoteDensityBehavior
import ee.schimke.composeai.rccreation.compose.layout.RemoteLayoutDirection
import ee.schimke.composeai.rccreation.compose.layout.RemotePaddingValues
import ee.schimke.composeai.rccreation.compose.state.InternalRemoteStateScope
import ee.schimke.composeai.rccreation.compose.state.RemoteDp
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteStateScope
import ee.schimke.composeai.rccreation.compose.state.densityBehavior
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.rf

internal data class PaddingModifier(
    public val start: RemoteFloat? = null,
    public val top: RemoteFloat? = null,
    public val end: RemoteFloat? = null,
    public val bottom: RemoteFloat? = null,
    internal val startDp: RemoteDp? = null,
    internal val topDp: RemoteDp? = null,
    internal val endDp: RemoteDp? = null,
    internal val bottomDp: RemoteDp? = null,
) : RemoteModifier.Element {

    public constructor(
        start: RemoteDp,
        top: RemoteDp,
        end: RemoteDp,
        bottom: RemoteDp,
    ) : this(startDp = start, topDp = top, endDp = end, bottomDp = bottom)

    init {
        require(
            (start == null || !start.hasConstantValue || start.constantValue >= 0f) and
                (top == null || !top.hasConstantValue || top.constantValue >= 0f) and
                (end == null || !end.hasConstantValue || end.constantValue >= 0f) and
                (bottom == null || !bottom.hasConstantValue || bottom.constantValue >= 0f) and
                (startDp == null || !startDp.hasConstantValue || startDp.constantValue >= 0f) and
                (topDp == null || !topDp.hasConstantValue || topDp.constantValue >= 0f) and
                (endDp == null || !endDp.hasConstantValue || endDp.constantValue >= 0f) and
                (bottomDp == null || !bottomDp.hasConstantValue || bottomDp.constantValue >= 0f),
        ) {
            "Padding must be non-negative"
        }
    }

    // KMP (rc-players): `RemoteWriter` takes a `RemoteModifierOperation`, where upstream builds
    // `remote-creation-core`'s `RecordingModifier.Element`.
    override fun RemoteStateScope.toRemoteModifierOperation(): RemoteModifierOperation =
        with(this as InternalRemoteStateScope) {
            RemoteModifierOperation.Padding(
                resolveStart(this).floatId,
                resolveTop(this).floatId,
                resolveEnd(this).floatId,
                resolveBottom(this).floatId,
            )
        }
}

internal fun PaddingModifier.resolveStart(scope: RemoteStateScope): RemoteFloat =
    if (scope.densityBehavior == RemoteDensityBehavior.Dp) {
        startDp?.value ?: (start!! / scope.density.density)
    } else {
        startDp?.toPx(scope.density) ?: start!!
    }

internal fun PaddingModifier.resolveTop(scope: RemoteStateScope): RemoteFloat =
    if (scope.densityBehavior == RemoteDensityBehavior.Dp) {
        topDp?.value ?: (top!! / scope.density.density)
    } else {
        topDp?.toPx(scope.density) ?: top!!
    }

internal fun PaddingModifier.resolveEnd(scope: RemoteStateScope): RemoteFloat =
    if (scope.densityBehavior == RemoteDensityBehavior.Dp) {
        endDp?.value ?: (end!! / scope.density.density)
    } else {
        endDp?.toPx(scope.density) ?: end!!
    }

internal fun PaddingModifier.resolveBottom(scope: RemoteStateScope): RemoteFloat =
    if (scope.densityBehavior == RemoteDensityBehavior.Dp) {
        bottomDp?.value ?: (bottom!! / scope.density.density)
    } else {
        bottomDp?.toPx(scope.density) ?: bottom!!
    }

internal fun PaddingModifier.resolveLeft(scope: RemoteStateScope): RemoteFloat =
    if (scope.layoutDirection == RemoteLayoutDirection.Ltr) resolveStart(scope)
    else resolveEnd(scope)

internal fun PaddingModifier.resolveRight(scope: RemoteStateScope): RemoteFloat =
    if (scope.layoutDirection == RemoteLayoutDirection.Ltr) resolveEnd(scope)
    else resolveStart(scope)

/**
 * Adds padding to each edge of the content.
 *
 * @param start Padding at the start edge. Defaults to `0f.rf`.
 * @param top Padding at the top edge. Defaults to `0f.rf`.
 * @param end Padding at the end edge. Defaults to `0f.rf`.
 * @param bottom Padding at the bottom edge. Defaults to `0f.rf`.
 * @return a [RemoteModifier] that applies padding to each edge
 * @throws IllegalArgumentException if any constant padding value is negative.
 */
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
@Stable
public fun RemoteModifier.padding(
    start: RemoteFloat = 0f.rf,
    top: RemoteFloat = 0f.rf,
    end: RemoteFloat = 0f.rf,
    bottom: RemoteFloat = 0f.rf,
): RemoteModifier = then(PaddingModifier(start = start, top = top, end = end, bottom = bottom))

/**
 * Adds [all] padding to each edge of the content.
 *
 * @param all Padding in pixels applied to all four edges.
 * @return a [RemoteModifier] that applies [all] padding to all edges
 * @throws IllegalArgumentException if [all] is a negative constant.
 */
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
@Stable
public fun RemoteModifier.padding(all: RemoteFloat): RemoteModifier = padding(all, all, all, all)

/**
 * Adds [horizontal] padding to the start and end edges, and [vertical] padding to the top and
 * bottom edges.
 *
 * @param horizontal Padding in pixels applied to the start and end edges. Defaults to `0f.rf`.
 * @param vertical Padding in pixels applied to the top and bottom edges. Defaults to `0f.rf`.
 * @return a [RemoteModifier] that applies [horizontal] and [vertical] padding
 * @throws IllegalArgumentException if [horizontal] or [vertical] is a negative constant.
 */
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
@Stable
public fun RemoteModifier.padding(
    horizontal: RemoteFloat = 0f.rf,
    vertical: RemoteFloat = 0f.rf,
): RemoteModifier = padding(start = horizontal, top = vertical, end = horizontal, bottom = vertical)

/**
 * Adds padding defined by the [paddingValues] object.
 *
 * @param paddingValues The [RemotePaddingValues] describing the padding for each edge.
 * @return a [RemoteModifier] that applies [paddingValues]
 * @throws IllegalArgumentException if any constant padding value in [paddingValues] is negative.
 */
@Stable
public fun RemoteModifier.padding(paddingValues: RemotePaddingValues): RemoteModifier =
    padding(
        start = paddingValues.start,
        top = paddingValues.top,
        end = paddingValues.end,
        bottom = paddingValues.bottom,
    )

/**
 * Adds [all] padding to each edge of the content.
 *
 * @param all Padding in [RemoteDp] applied to all four edges.
 * @return a [RemoteModifier] that applies [all] padding to all edges
 * @throws IllegalArgumentException if [all] is a negative constant.
 */
@Stable
public fun RemoteModifier.padding(all: RemoteDp): RemoteModifier =
    padding(start = all, top = all, end = all, bottom = all)

/**
 * Adds padding to each edge of the content using [RemoteDp] values.
 *
 * @param start Padding at the start edge. Defaults to `0.rdp`.
 * @param top Padding at the top edge. Defaults to `0.rdp`.
 * @param end Padding at the end edge. Defaults to `0.rdp`.
 * @param bottom Padding at the bottom edge. Defaults to `0.rdp`.
 * @return a [RemoteModifier] that applies padding to each edge
 * @throws IllegalArgumentException if any constant padding value is negative.
 */
@Stable
public fun RemoteModifier.padding(
    start: RemoteDp = 0.rdp,
    top: RemoteDp = 0.rdp,
    end: RemoteDp = 0.rdp,
    bottom: RemoteDp = 0.rdp,
): RemoteModifier {
    return then(PaddingModifier(start = start, top = top, end = end, bottom = bottom))
}

/**
 * Adds [horizontal] padding to the start and end edges, and [vertical] padding to the top and
 * bottom edges.
 *
 * @param horizontal Padding in [RemoteDp] applied to the start and end edges. Defaults to `0.rdp`.
 * @param vertical Padding in [RemoteDp] applied to the top and bottom edges. Defaults to `0.rdp`.
 * @return a [RemoteModifier] that applies [horizontal] and [vertical] padding
 * @throws IllegalArgumentException if [horizontal] or [vertical] is a negative constant.
 */
@Stable
public fun RemoteModifier.padding(
    horizontal: RemoteDp = 0.rdp,
    vertical: RemoteDp = 0.rdp,
): RemoteModifier = padding(start = horizontal, top = vertical, end = horizontal, bottom = vertical)
