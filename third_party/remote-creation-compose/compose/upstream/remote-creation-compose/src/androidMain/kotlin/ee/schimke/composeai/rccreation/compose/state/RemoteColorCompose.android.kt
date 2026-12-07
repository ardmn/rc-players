/*
 * Copyright 2026 The Android Open Source Project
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

@file:kotlin.jvm.JvmName("RemoteColorComposeKt")

package ee.schimke.composeai.rccreation.compose.state

import androidx.compose.runtime.Stable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb

/**
 * Creates a [RemoteColor] from a literal [Color] value.
 *
 * @param color The [Color] value.
 * @return A [RemoteColor] representing the constant color.
 */
@Stable public fun RemoteColor(color: Color): RemoteColor = RemoteColor(color.toArgb())

// KMP (rc-players): `createThemedRemoteColor(@ColorRes …)` is not carried: it reads Android
// resources.

/** Extension property to convert a [Color] to a [RemoteColor]. */
@Stable
public val Color.rc: RemoteColor
    get() = RemoteColor(this.toArgb())

/**
 * Converts this [RemoteColor] to a [Color] if it has a constant value.
 *
 * @return the constant [Color] value of this [RemoteColor]
 * @throws IllegalStateException if this state does not have a constant value.
 */
@Stable public fun RemoteColor.toConstantColor(): Color = Color(constantValue)

/**
 * Converts this [RemoteColor] to a [Color] if it has a constant value, or null otherwise.
 *
 * @return the constant [Color] value of this [RemoteColor], or `null` if it is dynamic
 */
@Stable
public fun RemoteColor.toConstantColorOrNull(): Color? = constantValueOrNull?.let { Color(it) }
