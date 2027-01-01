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

package ee.schimke.composeai.rccreation.androidx.layout

import androidx.compose.remote.creation.compose.layout.RemoteCanvas
import androidx.compose.remote.creation.compose.layout.RemoteSize
import androidx.compose.remote.creation.compose.state.RemoteFloat
import androidx.compose.remote.creation.compose.state.RemotePaint
import ee.schimke.composeai.rccreation.androidx.AndroidxInternals

/**
 * What a sprite is drawn in: its own [size], with the origin at its top left.
 *
 * A class, where `:rc-creation-compose`'s is an interface: AndroidX's `RemoteDrawScope` is sealed.
 */
public class RemoteSpriteDrawScope
internal constructor(
  remoteCanvas: RemoteCanvas,
  private val spriteSize: RemoteSize,
  /** Fills in the particle's color and alpha, with the particles' blend mode. */
  public val tint: RemotePaint,
) : AndroidxInternals.DrawScope(remoteCanvas) {
  override val width: RemoteFloat
    get() = spriteSize.width

  override val height: RemoteFloat
    get() = spriteSize.height
}

internal fun spriteDrawScope(
  remoteCanvas: RemoteCanvas,
  size: RemoteSize,
  tint: RemotePaint,
): RemoteSpriteDrawScope = RemoteSpriteDrawScope(remoteCanvas, size, tint)
