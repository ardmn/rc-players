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

// LOCAL PATCH (rc-players): the scope a sprite of `RemoteTextureAtlas.kt` is drawn in. Not shared
// with `:rc-creation-androidx` (see `BindingSeam.kt`): AndroidX's `RemoteDrawScope` is sealed, so
// there it is a class.

package ee.schimke.composeai.rccreation.compose.layout

import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemotePaint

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

internal fun spriteDrawScope(
    remoteCanvas: RemoteCanvas,
    size: RemoteSize,
    tint: RemotePaint,
): RemoteSpriteDrawScope = RemoteCanvasSpriteDrawScope(remoteCanvas, size, tint)
