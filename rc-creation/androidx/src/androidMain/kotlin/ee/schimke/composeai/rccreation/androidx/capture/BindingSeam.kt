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

package ee.schimke.composeai.rccreation.androidx.capture

import androidx.compose.remote.creation.RcPlayersPaintReset
import androidx.compose.remote.creation.compose.action.RemoteAction
import androidx.compose.remote.creation.compose.capture.RemoteComposeCaptureState
import androidx.compose.remote.creation.compose.capture.writer
import androidx.compose.remote.creation.compose.layout.RemoteCanvas
import androidx.compose.remote.creation.compose.state.BaseRemoteStateCacheKey
import androidx.compose.remote.creation.compose.state.MutableRemoteValue
import androidx.compose.remote.creation.compose.state.RemoteImageBitmap
import androidx.compose.remote.creation.compose.state.RemoteNamedCacheKey
import androidx.compose.remote.creation.compose.state.RemoteOperationCacheKey
import androidx.compose.remote.creation.compose.state.RemotePaint
import androidx.compose.remote.creation.compose.state.RemoteStateCacheKey
import androidx.compose.remote.creation.compose.state.RemoteValue
import ee.schimke.composeai.rccreation.androidx.AndroidxInternals
import ee.schimke.composeai.rccreation.androidx.common.Mesh2D

// `BindingSeam.kt` of `:rc-creation-compose` for AndroidX's library: the same functions, which the
// shared source calls.

/** What a body drew, to be written inside the operation that runs it. */
internal class RecordedBody(private val canvas: RemoteCanvas, private val body: Any) {
  /**
   * A body isn't run on every frame, or not once: what the player's paint is where it starts and
   * after it is not known, and an expression it writes is only up to date inside it. rc-players'
   * own writer keeps track of both; for AndroidX's it is done here.
   */
  fun write() {
    val state = AndroidxInternals.creationState(canvas)
    val written = AndroidxInternals.written(state)
    RcPlayersPaintReset.sendNextPaintWhole(state.writer)
    AndroidxInternals.writeBody(canvas, body)
    RcPlayersPaintReset.sendNextPaintWhole(state.writer)
    AndroidxInternals.forgetSince(
      state,
      written,
      { it is RemoteOperationCacheKey && !it.isMutable() },
      { it !is RemoteNamedCacheKey },
    )
  }

  private fun RemoteStateCacheKey.isMutable() =
    (this as? BaseRemoteStateCacheKey)?.getState() is MutableRemoteValue<*>
}

/** Records what [body] draws, apart from what is around it. */
@Suppress("UNUSED_PARAMETER") // AndroidX's canvas moves no expression out of a body.
internal fun RemoteCanvas.recordBody(
  boundKeys: Set<RemoteStateCacheKey> = emptySet(),
  body: () -> Unit,
): RecordedBody = RecordedBody(this, AndroidxInternals.recordBody(this, body))

/** Records an operation that [write] writes; see `:rc-creation-compose`'s. */
internal fun RemoteCanvas.recordOperation(
  conditional: Boolean = false,
  reads: List<RemoteValue<*>> = emptyList(),
  write: (RemoteComposeCaptureState) -> Unit,
) {
  val state = AndroidxInternals.creationState(this)
  AndroidxInternals.recordOperation(this, conditional, reads.toTypedArray()) {
    state.withConstantsAhead { write(state) }
  }
}

/** [recordOperation] for one that draws with [paint], or with the paint in use for null. */
internal fun RemoteCanvas.recordDrawing(
  paint: RemotePaint?,
  reads: List<RemoteValue<*>>,
  write: (RemoteComposeCaptureState) -> Unit,
) {
  val state = AndroidxInternals.creationState(this)
  AndroidxInternals.recordDrawing(this, paint, reads.toTypedArray()) { write(state) }
}

/** Writes the definition of a particle system (`ParticlesCreate`). */
internal fun RemoteComposeCaptureState.writeParticles(
  id: Int,
  variableIds: IntArray,
  initialValues: Array<FloatArray>,
  count: Int,
) {
  writer.buffer.addParticles(id, variableIds, initialValues, count)
}

/** Writes an operation that runs [action] each time the player paints it. */
internal fun RemoteComposeCaptureState.writeRunAction(action: RemoteAction) {
  // Resolved first: it can write the expression whose value it sets.
  val resolved = with(action) { toRemoteAction() }
  writer.startRunActions()
  writer.addAction(resolved)
  writer.endRunActions()
}

/** Writes a parametric mesh and draws it; see `:rc-creation-compose`'s. */
internal fun RemoteComposeCaptureState.writeMesh2D(
  layout: Int,
  uCount: Int,
  vCount: Int,
  channels: List<FloatArray?>,
  antialiasWidth: Float?,
  image: RemoteImageBitmap?,
) {
  val (x, y, texU, texV, alpha) = channels
  val (red, green, blue) = channels.drop(5)
  val meshId =
    if (antialiasWidth == null) {
      writer.addMesh2D(
        layout, uCount, vCount, x, y, texU, texV, alpha, red, green, blue, null, 0, 0,
      )
    } else {
      writer.addMesh2DAntialias(
        layout, uCount, vCount, x, y, texU, texV, alpha, red, green, blue, null, antialiasWidth, 0,
      )
    }
  writer.drawMesh2D(meshId, Mesh2D.BLEND_MODULATE, image?.let { getId(it) } ?: 0)
}
