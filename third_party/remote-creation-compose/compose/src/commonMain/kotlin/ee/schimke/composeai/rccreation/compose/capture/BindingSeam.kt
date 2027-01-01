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

// LOCAL PATCH (rc-players): what rc-players' additions to this library need of its canvas and its
// writer. The files that call this (`RemoteParticles.kt`, `RemoteParticlesState.kt`,
// `RemoteTextureAtlas.kt`, `RemoteMesh2D.kt`, `RemoteRuntimeShader.kt`, `RemoteMeshColor.kt`) are
// one source with two bindings: `:rc-creation-androidx` compiles the same text against AndroidX's
// own creation library, with its own version of this file. So they reach a library's internals only
// through here. See docs/design/RC_CREATION_BINDINGS.md.

package ee.schimke.composeai.rccreation.compose.capture

import ee.schimke.composeai.rccreation.common.Mesh2D
import ee.schimke.composeai.rccreation.compose.action.RemoteAction
import ee.schimke.composeai.rccreation.compose.action.resolveAction
import ee.schimke.composeai.rccreation.compose.layout.RemoteCanvas
import ee.schimke.composeai.rccreation.compose.state.RemoteImageBitmap
import ee.schimke.composeai.rccreation.compose.state.RemotePaint
import ee.schimke.composeai.rccreation.compose.state.RemoteStateCacheKey
import ee.schimke.composeai.rccreation.compose.state.RemoteValue

/** What a body drew, to be written inside the operation that runs it. */
internal class RecordedBody(
    private val span: CanvasOperationBuffer.Span,
    private val state: RemoteComposeCaptureState,
) {
    fun write() {
        span.record(state.writer, state)
    }
}

/**
 * Records what [body] draws, apart from what is around it. [boundKeys] are the values the operation
 * that runs it binds, which mean nothing outside it.
 */
internal fun RemoteCanvas.recordBody(
    boundKeys: Set<RemoteStateCacheKey> = emptySet(),
    body: () -> Unit,
): RecordedBody {
    val span = buffer.recordInChildSpan(body)
    if (boundKeys.isNotEmpty()) span.boundKeys = boundKeys
    return RecordedBody(span, creationState)
}

/**
 * Records an operation that [write] writes. [conditional] says that what it holds is not run on
 * every frame, and [reads] is what it reads, apart from what only means something inside it.
 */
internal fun RemoteCanvas.recordOperation(
    conditional: Boolean = false,
    reads: List<RemoteValue<*>> = emptyList(),
    write: (RemoteComposeCaptureState) -> Unit,
) {
    val state = creationState
    val op =
        buffer.recordRenderingOp(CanvasOp.Draw(switchesCanvas = conditional) { _ -> write(state) })
    if (reads.isNotEmpty()) buffer.addRoots(op, *reads.toTypedArray())
}

/** [recordOperation] for one that draws with [paint], or with the paint in use for null. */
internal fun RemoteCanvas.recordDrawing(
    paint: RemotePaint?,
    reads: List<RemoteValue<*>>,
    write: (RemoteComposeCaptureState) -> Unit,
) {
    val state = creationState
    val op = recordRenderingOp(paint) { write(state) }
    buffer.addRoots(op, *reads.toTypedArray())
}

/** Writes the definition of a particle system (`ParticlesCreate`). */
internal fun RemoteComposeCaptureState.writeParticles(
    id: Int,
    variableIds: IntArray,
    initialValues: Array<FloatArray>,
    count: Int,
) {
    writer.addParticles(id, variableIds, initialValues, count)
}

/** Writes an operation that runs [action] each time the player paints it. */
internal fun RemoteComposeCaptureState.writeRunAction(action: RemoteAction) {
    writer.runAction(resolveAction(action))
}

/**
 * Writes a parametric mesh and draws it. [channels] are x, y, texU, texV, alpha, red, green and
 * blue, in `AddMesh2D`'s group order; null when absent.
 */
internal fun RemoteComposeCaptureState.writeMesh2D(
    layout: Int,
    uCount: Int,
    vCount: Int,
    channels: List<FloatArray?>,
    antialiasWidth: Float?,
    image: RemoteImageBitmap?,
) {
    val meshId =
        writer.addMesh2D(
            layout = layout,
            uCount = uCount,
            vCount = vCount,
            x = channels[0],
            y = channels[1],
            texU = channels[2],
            texV = channels[3],
            alpha = channels[4],
            red = channels[5],
            green = channels[6],
            blue = channels[7],
            antialiasWidth = antialiasWidth,
        )
    writer.drawMesh2D(
        meshId,
        imageId = image?.let { getId(it) } ?: 0,
        blend = Mesh2D.BLEND_MODULATE,
    )
}
