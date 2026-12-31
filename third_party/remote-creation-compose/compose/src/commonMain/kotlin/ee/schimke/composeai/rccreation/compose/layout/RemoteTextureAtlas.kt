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

// LOCAL PATCH (rc-players): the sprites of `RemoteParticlesState.kt`, after Compose UI's
// `TextureAtlas` (ui-graphics 1.14.0-alpha03).

package ee.schimke.composeai.rccreation.compose.layout

import ee.schimke.composeai.rccreation.compose.state.RemoteBlendMode
import ee.schimke.composeai.rccreation.compose.state.RemoteBlendModeColorFilter
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteImageBitmap
import ee.schimke.composeai.rccreation.compose.state.RemotePaint
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.rf

/**
 * What particles are drawn as: Compose UI's `TextureAtlas`, by the index of
 * [RemoteParticle .spriteIndex].
 *
 * A document keeps a sprite as its drawing, not as pixels in one image, so a sprite is sharp at any
 * size and its drawing is repeated for each particle: keep it to a shape or two.
 *
 * ```
 * val atlas = RemoteTextureAtlas {
 *     addSprite(RemoteSize(8.rdp.toPx(), 8.rdp.toPx())) { drawOval(tint) }
 *     addSprite { drawRect(tint) }
 * }
 * ```
 */
public class RemoteTextureAtlas internal constructor(internal val sprites: List<Sprite>) {
    /** How many sprites there are; their indices are `0 until spriteCount`. */
    public val spriteCount: Int
        get() = sprites.size

    internal class Sprite(val size: RemoteSize, val onDraw: RemoteSpriteDrawScope.() -> Unit)
}

/** Builds a [RemoteTextureAtlas] of the sprites [block] adds, of which there must be one. */
public fun RemoteTextureAtlas(block: RemoteTextureAtlasScope.() -> Unit): RemoteTextureAtlas {
    val sprites = RemoteTextureAtlasScope().apply(block).sprites.toList()
    require(sprites.isNotEmpty()) { "A texture atlas needs at least one sprite" }
    return RemoteTextureAtlas(sprites)
}

/** Adds sprites to a [RemoteTextureAtlas]; the first has index 0. */
public class RemoteTextureAtlasScope internal constructor() {
    internal val sprites = mutableListOf<RemoteTextureAtlas.Sprite>()

    /**
     * Adds a drawing. It is stretched from [size] (64 dp square by default) to each particle's
     * width and height, and is not clipped.
     *
     * Draw with [RemoteSpriteDrawScope.tint] to follow the particle's color and alpha. (Compose UI
     * multiplies the drawing by them, which a document can't do to one.)
     */
    public fun addSprite(
        size: RemoteSize = RemoteSize(64.rdp.toPx(), 64.rdp.toPx()),
        onDraw: RemoteSpriteDrawScope.() -> Unit,
    ) {
        sprites += RemoteTextureAtlas.Sprite(size, onDraw)
    }

    /**
     * Adds an image, multiplied by the particle's color unless that is always white, and with the
     * particle's alpha.
     */
    public fun addImage(image: RemoteImageBitmap) {
        addSprite(RemoteSize(image.width, image.height)) {
            val tint = tint
            drawImage(
                image,
                paint =
                    RemotePaint {
                        color = tint.color
                        blendMode = tint.blendMode
                        if (tint.color.constantValueOrNull != RemoteColor.White.constantValue) {
                            // The paint has the alpha already.
                            colorFilter =
                                RemoteBlendModeColorFilter(
                                    tint.color.copy(alpha = 1f.rf),
                                    RemoteBlendMode.Modulate,
                                )
                        }
                    },
            )
        }
    }
}

/** What a sprite is drawn in: its own [size], with the origin at its top left. */
public sealed interface RemoteSpriteDrawScope : RemoteDrawScope {
    /** Fills in the particle's color and alpha, with the particles' blend mode. */
    public val tint: RemotePaint
}

internal class RemoteCanvasSpriteDrawScope(
    remoteCanvas: RemoteCanvas,
    private val spriteSize: RemoteSize,
    override val tint: RemotePaint,
) : RemoteCanvasDrawScope(remoteCanvas), RemoteSpriteDrawScope {
    override val width: RemoteFloat
        get() = spriteSize.width

    override val height: RemoteFloat
        get() = spriteSize.height
}
