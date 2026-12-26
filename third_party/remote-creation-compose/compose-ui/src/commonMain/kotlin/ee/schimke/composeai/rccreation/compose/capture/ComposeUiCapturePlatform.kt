/*
 * Copyright 2026 Yuri Schimke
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

package ee.schimke.composeai.rccreation.compose.capture

import androidx.compose.runtime.Composable
import androidx.compose.runtime.ProvidedValue
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import ee.schimke.composeai.rccreation.common.Profile
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.layout.RemoteLayoutDirection

/**
 * Compose UI's side of a capture: content may read `LocalDensity`, `LocalInspectionMode` and
 * `LocalLayoutDirection`, a nested `LocalLayoutDirection` turns the remote layout too, and an
 * [ImageBitmap] is carried inline as what [encodePng] makes of it. Without [encodePng] bitmaps are
 * dropped: common code has no image encoder of its own.
 */
public class ComposeUiCapturePlatform(
    private val encodePng: ((ImageBitmap) -> ByteArray?)? = null,
) : RemoteCapturePlatform {
    override fun encodePng(image: Any): RemotePngImage? {
        val bitmap = image as? ImageBitmap ?: return null
        return encodePng?.invoke(bitmap)?.let { RemotePngImage(it, bitmap.width, bitmap.height) }
    }

    override fun locals(
        displayInfo: RemoteCreationDisplayInfo,
        layoutDirection: RemoteLayoutDirection,
    ): List<ProvidedValue<*>> =
        listOf(
            LocalDensity provides Density(displayInfo.density, displayInfo.fontScale),
            LocalInspectionMode provides displayInfo.isInspectionMode,
            LocalLayoutDirection provides layoutDirection.toLayoutDirection(),
            // As upstream's Android capture: follows a nested LocalLayoutDirection.
            LocalRemoteLayoutDirection providesComputed
                {
                    LocalLayoutDirection.currentValue.toRemoteLayoutDirection()
                },
        )
}

/**
 * [captureCommonRemoteDocument] with Compose UI's types: content may read Compose UI's composition
 * locals, and each [ImageBitmap] it draws is written as [encodePng] encodes it.
 */
public suspend fun captureCommonRemoteDocument(
    creationDisplayInfo: RemoteCreationDisplayInfo,
    remoteDensity: RemoteDensity = RemoteDensity.from(creationDisplayInfo),
    layoutDirection: LayoutDirection = LayoutDirection.Ltr,
    profile: Profile = RcPlatformProfiles.ANDROIDX,
    encodePng: ((ImageBitmap) -> ByteArray?)?,
    content: @Composable @RemoteComposable () -> Unit,
): ByteArray =
    captureCommonRemoteDocument(
        creationDisplayInfo = creationDisplayInfo,
        remoteDensity = remoteDensity,
        layoutDirection = layoutDirection.toRemoteLayoutDirection(),
        profile = profile,
        platform = ComposeUiCapturePlatform(encodePng),
        content = content,
    )

private fun LayoutDirection.toRemoteLayoutDirection(): RemoteLayoutDirection =
    when (this) {
        LayoutDirection.Ltr -> RemoteLayoutDirection.Ltr
        LayoutDirection.Rtl -> RemoteLayoutDirection.Rtl
    }

private fun RemoteLayoutDirection.toLayoutDirection(): LayoutDirection =
    if (this == RemoteLayoutDirection.Rtl) LayoutDirection.Rtl else LayoutDirection.Ltr
