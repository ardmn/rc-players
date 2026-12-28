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

import androidx.compose.runtime.ProvidedValue
import ee.schimke.composeai.rccreation.common.PngBytes
import ee.schimke.composeai.rccreation.compose.layout.RemoteLayoutDirection
import ee.schimke.composeai.rccreation.compose.state.RemoteConstantCacheKey
import ee.schimke.composeai.rccreation.compose.state.RemoteImageBitmap
import kotlin.concurrent.Volatile

// LOCAL PATCH (rc-players): this module has no Compose UI, as AndroidX's common creation module has
// none, so it builds for targets Compose UI is not published for (Linux). What a capture took from
// Compose UI comes through this instead.

/**
 * What a UI toolkit adds to a capture: how its images are encoded, and the composition locals its
 * content expects. `:rc-creation-compose-ui` has Compose UI's (`ComposeUiCapturePlatform`); a
 * server that authors without a UI toolkit needs [None].
 */
public interface RemoteCapturePlatform {
    /**
     * [image], a toolkit's own, as PNG bytes; null when it cannot be encoded, which drops it. A
     * [RemoteDocumentSession] asks once for each image and keeps the answer; on the JVM and Android
     * it may forget an image compared by reference (it inherits `equals`) once that is garbage
     * collected. If this throws, its render fails and the next one asks again.
     */
    public fun encodePng(image: Any): RemotePngImage?

    /** The composition locals the toolkit's own code reads, for content captured for a display. */
    public fun locals(
        displayInfo: RemoteCreationDisplayInfo,
        layoutDirection: RemoteLayoutDirection,
    ): List<ProvidedValue<*>>

    /** No UI toolkit: only images that are already encoded ([RemotePngImage]) are written. */
    public object None : RemoteCapturePlatform {
        override fun encodePng(image: Any): RemotePngImage? = null

        override fun locals(
            displayInfo: RemoteCreationDisplayInfo,
            layoutDirection: RemoteLayoutDirection,
        ): List<ProvidedValue<*>> = emptyList()
    }
}

/**
 * A PNG file's [bytes] and the size of the picture in it, in pixels. The bytes are not copied, and
 * must not change afterwards: use a new array for another picture.
 */
public class RemotePngImage(
    public val bytes: ByteArray,
    public val width: Int,
    public val height: Int,
) {
    /** [bytes], hashed once however often the picture is written. */
    internal val file: PngBytes
        get() = hashedFile ?: PngBytes(bytes).also { hashedFile = it }

    // Not `lazy`, which is one more object for every picture that a session keeps.
    @Volatile private var hashedFile: PngBytes? = null

    override fun equals(other: Any?): Boolean =
        this === other ||
            other is RemotePngImage &&
                width == other.width &&
                height == other.height &&
                bytes.contentEquals(other.bytes)

    override fun hashCode(): Int = (file.hashCode() * 31 + width) * 31 + height
}

/** A [RemoteImageBitmap] of a picture that is already encoded, carried inline in the document. */
public fun RemoteImageBitmap(png: RemotePngImage): RemoteImageBitmap =
    RemoteImageBitmap(
        constantValueOrNull = png,
        cacheKey = RemoteConstantCacheKey(png),
        declaredWidth = png.width,
        declaredHeight = png.height,
        idProvider = { creationState -> creationState.document.addBitmap(png) },
    )

/** [image] as it is written: as given when already encoded, or by the platform's encoder. */
internal fun RemoteCapturePlatform.pngOf(image: Any): RemotePngImage? =
    image as? RemotePngImage ?: encodePng(image)
