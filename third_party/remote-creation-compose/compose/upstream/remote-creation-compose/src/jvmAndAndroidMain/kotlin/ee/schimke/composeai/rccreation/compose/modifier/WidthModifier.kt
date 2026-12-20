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

@file:kotlin.jvm.JvmName("WidthModifierKt")
@file:kotlin.jvm.JvmMultifileClass

package ee.schimke.composeai.rccreation.compose.modifier

import androidx.annotation.RestrictTo
import androidx.compose.runtime.Stable
import ee.schimke.composeai.rccreation.common.DimensionModifierOperation.Type
import ee.schimke.composeai.rccreation.common.RemoteModifierOperation
import ee.schimke.composeai.rccreation.compose.layout.RemoteIntrinsicSize
import ee.schimke.composeai.rccreation.compose.state.InternalRemoteStateScope
import ee.schimke.composeai.rccreation.compose.state.RemoteDp
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteStateScope
import ee.schimke.composeai.rccreation.compose.state.rf

internal data class WidthModifier(public val type: Type, public val value: RemoteFloat) :
    RemoteModifier.Element {
    internal constructor(
        typeInt: Int,
        value: RemoteFloat,
    ) : this(Type.fromInt(typeInt), value)

    // KMP (rc-players): `RemoteWriter` takes a `RemoteModifierOperation`, where upstream builds
    // `remote-creation-core`'s `RecordingModifier.Element`.
    override fun RemoteStateScope.toRemoteModifierOperation(): RemoteModifierOperation =
        with(this as InternalRemoteStateScope) {
            RemoteModifierOperation.Width(type.ordinal, value.floatId)
        }

    override fun toString(): String = "WidthModifier(type=$type, value=$value)"
}

/**
 * Sets the width of the content using [RemoteDp].
 *
 * @param width The width to apply in [RemoteDp].
 * @return a [RemoteModifier] that sets the width to `width`
 */
@Stable
public fun RemoteModifier.width(width: RemoteDp): RemoteModifier =
    then(WidthModifier(Type.EXACT_DP, width.value))

/**
 * Sets the width of the content using [RemoteFloat].
 *
 * @param width The width to apply in pixels (not scaled by density; use the [RemoteDp] overload for
 *   density-independent sizing).
 * @return a [RemoteModifier] that sets the width to `width`
 */
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
@Stable
public fun RemoteModifier.width(width: RemoteFloat): RemoteModifier =
    then(WidthModifier(Type.EXACT, width))

/**
 * Fills the maximum available width.
 *
 * @param fraction The fraction of the maximum width to use, between `0f` and `1f`. Defaults to
 *   `1f`.
 * @return a [RemoteModifier] that fills [fraction] of the maximum available width
 */
@Stable
public fun RemoteModifier.fillMaxWidth(fraction: RemoteFloat = RemoteFloat(1f)): RemoteModifier =
    then(WidthModifier(Type.FILL, fraction))

@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
public fun RemoteModifier.fillMaxWidth(fraction: Float): RemoteModifier =
    then(WidthModifier(Type.FILL, RemoteFloat(fraction)))

/**
 * Fills the parent's maximum available width.
 *
 * @param fraction The fraction of the parent's maximum width to use.
 * @return a [RemoteModifier] that fills [fraction] of the parent's maximum width
 */
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
public fun RemoteModifier.fillParentMaxWidth(fraction: Float): RemoteModifier =
    then(WidthModifier(Type.FILL_PARENT_MAX_WIDTH, RemoteFloat(fraction)))

/**
 * Fills the parent's maximum available width.
 *
 * @param fraction The fraction of the parent's maximum width to use.
 * @return a [RemoteModifier] that fills [fraction] of the parent's maximum width
 */
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
@Stable
public fun RemoteModifier.fillParentMaxWidth(fraction: RemoteFloat = 1f.rf): RemoteModifier =
    then(WidthModifier(Type.FILL_PARENT_MAX_WIDTH, fraction))

@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
public fun RemoteModifier.width(width: Int): RemoteModifier =
    then(WidthModifier(Type.EXACT, width.rf))

/**
 * Sets the width of the content to be its intrinsic size.
 *
 * @param intrinsicSize The intrinsic size to apply.
 * @return a [RemoteModifier] that sets the width to [intrinsicSize]
 */
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
public fun RemoteModifier.width(intrinsicSize: RemoteIntrinsicSize): RemoteModifier =
    then(WidthModifier(intrinsicSize.value, 0f.rf))
