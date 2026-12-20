@file:Suppress("RestrictedApiAndroidX")

package ee.schimke.composeai.rcplayer.compat

import androidx.compose.remote.core.RemoteComposeBuffer
import androidx.compose.remote.core.WireBuffer
import androidx.compose.remote.core.operations.AddMesh2D
import androidx.compose.remote.core.operations.BinaryData
import androidx.compose.remote.core.operations.BitmapData
import androidx.compose.remote.core.operations.BitmapFontData as AndroidxBitmapFontData
import androidx.compose.remote.core.operations.BitmapTextMeasure as AndroidxBitmapTextMeasure
import androidx.compose.remote.core.operations.DrawBitmapFontText
import androidx.compose.remote.core.operations.DrawBitmapFontTextOnPath
import androidx.compose.remote.core.operations.DrawBitmapTextAnchored
import androidx.compose.remote.core.operations.DrawMesh2D
import androidx.compose.remote.core.operations.DrawToBitmap
import androidx.compose.remote.core.operations.Header
import androidx.compose.remote.core.operations.IncludeReferencedOperations
import androidx.compose.remote.core.operations.MapRcDocVariables
import androidx.compose.remote.core.operations.MatrixFromMesh2D
import androidx.compose.remote.core.operations.ParticlesCompare
import androidx.compose.remote.core.operations.ParticlesCreate
import androidx.compose.remote.core.operations.ParticlesLoop
import androidx.compose.remote.core.operations.PlaySound
import androidx.compose.remote.core.operations.ReferencedOperations
import androidx.compose.remote.core.operations.ShaderData
import androidx.compose.remote.core.operations.Skip
import androidx.compose.remote.core.operations.SoundData
import androidx.compose.remote.core.operations.SoundExpression
import androidx.compose.remote.core.operations.Utils
import androidx.compose.remote.core.operations.layout.ComponentStart
import androidx.compose.remote.core.operations.layout.ContainerEnd
import androidx.compose.remote.core.operations.layout.managers.RcDocLayout as AndroidxRcDocLayout
import androidx.compose.remote.core.operations.layout.managers.TextInputLayout as AndroidxTextInputLayout
import androidx.compose.remote.core.operations.loom.PatternArgument
import androidx.compose.remote.core.operations.loom.PatternBlock
import androidx.compose.remote.core.operations.loom.PatternDefine
import androidx.compose.remote.core.operations.loom.PatternForEach
import androidx.compose.remote.core.operations.loom.PatternInflation
import androidx.compose.remote.core.operations.utilities.AnimatedFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcAddMesh2D
import ee.schimke.composeai.rcplayer.protocol.RcBinaryData
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcBitmapFontData
import ee.schimke.composeai.rcplayer.protocol.RcBitmapTextMeasure
import ee.schimke.composeai.rcplayer.protocol.RcComponentStart
import ee.schimke.composeai.rcplayer.protocol.RcDocLayout
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmapFontTextRun
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmapFontTextRunOnPath
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmapTextAnchored
import ee.schimke.composeai.rcplayer.protocol.RcDrawMesh2D
import ee.schimke.composeai.rcplayer.protocol.RcDrawToBitmap
import ee.schimke.composeai.rcplayer.protocol.RcIncludeReferencedOperations
import ee.schimke.composeai.rcplayer.protocol.RcMacroArgument
import ee.schimke.composeai.rcplayer.protocol.RcMacroBlock
import ee.schimke.composeai.rcplayer.protocol.RcMacroCall
import ee.schimke.composeai.rcplayer.protocol.RcMacroDefine
import ee.schimke.composeai.rcplayer.protocol.RcMacroForEach
import ee.schimke.composeai.rcplayer.protocol.RcMapRcDocVariables
import ee.schimke.composeai.rcplayer.protocol.RcMatrixFromMesh2D
import ee.schimke.composeai.rcplayer.protocol.RcParticleCompare
import ee.schimke.composeai.rcplayer.protocol.RcParticleDefine
import ee.schimke.composeai.rcplayer.protocol.RcParticleLoop
import ee.schimke.composeai.rcplayer.protocol.RcPlaySound
import ee.schimke.composeai.rcplayer.protocol.RcReferencedOperations
import ee.schimke.composeai.rcplayer.protocol.RcShaderData
import ee.schimke.composeai.rcplayer.protocol.RcSkip
import ee.schimke.composeai.rcplayer.protocol.RcSoundData
import ee.schimke.composeai.rcplayer.protocol.RcSoundExpression
import ee.schimke.composeai.rcplayer.protocol.RcTextInputLayout
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertTrue

/**
 * Cross-checks experimental operation bytes against the AndroidX writer, independently of CMP's
 * encoder. These are deliberately separate from renderer snapshots: a renderer can ignore an
 * operation and still produce plausible pixels, while these tests pin every field on the wire.
 */
class AndroidxExperimentalOperationCompatibilityTest {
  @Test
  fun structuralAndReferenceOperationsUseAndroidxWriterBytes() {
    val buffer = header()
    ComponentStart.apply(buffer, ComponentStart.LAYOUT_BOX, 41, 120f, 80f)
    ContainerEnd.apply(buffer)
    ReferencedOperations.apply(buffer, 42)
    ContainerEnd.apply(buffer)
    IncludeReferencedOperations.apply(buffer, 42)
    val skipOffset = Skip.apply(buffer, Skip.SKIP_IF_API_LESS_THAN, 1, 0)
    Skip.applyEndSkip(buffer, skipOffset)

    val bytes = bytes(buffer)
    val operations = RcDocumentCodec.decode(bytes).operations

    assertIs<RcComponentStart>(operations[0])
    assertEquals(41, (operations[0] as RcComponentStart).componentId)
    assertIs<RcReferencedOperations>(operations[2])
    assertIs<RcIncludeReferencedOperations>(operations[4])
    // Skip is a stream directive, not a retained document operation. Its false, empty frame still
    // proves the AndroidX header is consumed without corrupting the following stream boundary.
    assertTrue(operations.none { it is RcSkip })
  }

  @Test
  fun loomMacroOperationsUseAndroidxWriterBytes() {
    val buffer = header()
    val definitionOffset = PatternDefine.apply(buffer, 50, intArrayOf(60, 61))
    PatternArgument.apply(buffer, 0)
    PatternBlock.apply(buffer, 1)
    ContainerEnd.apply(buffer)
    PatternDefine.applyEnd(buffer, definitionOffset)
    PatternInflation.apply(buffer, 50, intArrayOf(70, 71))
    ContainerEnd.apply(buffer)
    PatternForEach.apply(buffer, 80, 81)
    ContainerEnd.apply(buffer)

    val bytes = bytes(buffer)
    val operations = RcDocumentCodec.decode(bytes).operations

    val definition = assertIs<RcMacroDefine>(operations[0])
    assertEquals(50, definition.id)
    assertEquals(listOf(60, 61), definition.parameterIds)
    assertIs<RcMacroArgument>(RcDocumentCodec.decodeOperations(definition.body)[0])
    assertIs<RcMacroBlock>(RcDocumentCodec.decodeOperations(definition.body)[1])
    assertIs<RcMacroCall>(operations[1])
    assertIs<RcMacroForEach>(operations[3])
    assertContentEquals(bytes, RcDocumentCodec.encode(RcDocumentCodec.decode(bytes)))
  }

  @Test
  fun bitmapFontOperationsUseAndroidxWriterBytes() {
    val buffer = header()
    val glyphs =
      arrayOf(
        AndroidxBitmapFontData.Glyph("AB", 91, (-1).toShort(), 2, 3, 4, 10, 12),
        AndroidxBitmapFontData.Glyph("A", 92, 0, 0, 1, 0, 8, 12),
      )
    AndroidxBitmapFontData.apply(buffer, 90, glyphs, linkedMapOf("AA" to (-2).toShort()))
    DrawBitmapFontText.apply(buffer, 100, 90, 0, -1, 10f, 20f, 1.5f)
    DrawBitmapFontTextOnPath.apply(buffer, 100, 90, 101, 0, -1, -2f, 1.5f)
    AndroidxBitmapTextMeasure.apply(
      buffer,
      102,
      100,
      90,
      AndroidxBitmapTextMeasure.MEASURE_WIDTH,
      1.5f,
    )
    DrawBitmapTextAnchored.apply(buffer, 100, 90, 0f, -1f, 40f, 30f, 0f, 1f, 1.5f)

    val bytes = bytes(buffer)
    val operations = RcDocumentCodec.decode(bytes).operations

    assertEquals(2, assertIs<RcBitmapFontData>(operations[0]).glyphs.size)
    assertIs<RcDrawBitmapFontTextRun>(operations[1])
    assertIs<RcDrawBitmapFontTextRunOnPath>(operations[2])
    assertIs<RcBitmapTextMeasure>(operations[3])
    assertIs<RcDrawBitmapTextAnchored>(operations[4])
    assertContentEquals(bytes, RcDocumentCodec.encode(RcDocumentCodec.decode(bytes)))
  }

  @Test
  fun soundOperationsUseAndroidxWriterBytes() {
    val buffer = header()
    SoundData.apply(buffer, 110, byteArrayOf(0x53, 0x43, 1, 16))
    SoundExpression.apply(
      buffer,
      111,
      .75f,
      .5f,
      1.25f,
      floatArrayOf(SoundExpression.TYPE_TONE_NAN, 440f, .1f, SoundExpression.WAVEFORM_SINE),
    )
    PlaySound.apply(buffer, 110)
    PlaySound.apply(buffer, 111)

    val bytes = bytes(buffer)
    val operations = RcDocumentCodec.decode(bytes).operations

    assertIs<RcSoundData>(operations[0])
    assertIs<RcSoundExpression>(operations[1])
    assertEquals(listOf(110, 111), operations.filterIsInstance<RcPlaySound>().map { it.soundId })
    assertContentEquals(bytes, RcDocumentCodec.encode(RcDocumentCodec.decode(bytes)))
  }

  @Test
  fun graphicsResourceOperationsUseAndroidxWriterBytes() {
    val buffer = header()
    ShaderData.apply(
      buffer,
      120,
      121,
      hashMapOf("tint" to floatArrayOf(0.25f, 0.5f, 0.75f, 1f)),
      hashMapOf("mode" to intArrayOf(2, 3)),
      hashMapOf("image" to 122),
    )
    DrawToBitmap.apply(buffer, 122, DrawToBitmap.MODE_NO_INITIALIZE, 0xff336699.toInt())

    val bytes = bytes(buffer)
    val operations = RcDocumentCodec.decode(bytes).operations

    val shader = assertIs<RcShaderData>(operations[0])
    assertEquals(120, shader.shaderId)
    assertEquals(121, shader.shaderTextId)
    assertEquals(listOf(2, 3), shader.intUniforms.getValue("mode"))
    assertEquals(122, shader.bitmapUniforms.getValue("image"))
    val target = assertIs<RcDrawToBitmap>(operations[1])
    assertEquals(DrawToBitmap.MODE_NO_INITIALIZE, target.mode)
    assertEquals(0xff336699.toInt(), target.color)
    assertContentEquals(bytes, RcDocumentCodec.encode(RcDocumentCodec.decode(bytes)))
  }

  /**
   * alpha22's component offscreen buffers as AndroidX's own writer produces them:
   * `createOffscreenBitmap` with and without a component id, and the `DrawToBitmap` that
   * `drawComponentToBitmap(componentId, bitmapId)` starts with.
   */
  @Test
  fun componentOffscreenBuffersUseAndroidxWriterBytes() {
    val buffer = RemoteComposeBuffer()
    buffer.addHeader(
      shortArrayOf(Header.DOC_WIDTH, Header.DOC_HEIGHT, Header.DOC_PROFILES),
      arrayOf<Any>(120, 80, ANDROIDX_EXPERIMENTAL_PROFILE),
    )
    buffer.createOffscreenBitmap(820)
    buffer.createOffscreenBitmap(821, 15)
    buffer.drawOnBitmap(821, DrawToBitmap.MODE_COMPONENT_ID, 15)
    buffer.drawOnBitmap(0, 0, 0)

    val bytes = bytes(buffer.buffer)
    val operations = RcDocumentCodec.decode(bytes).operations

    val active = assertIs<RcBitmapData>(operations[0])
    assertEquals(820, active.imageId)
    assertEquals(BitmapData.ENCODING_COMPONENT_OFFSCREEN_BUFFER.toInt(), active.encoding)
    assertEquals(RcBitmapData.ENCODING_COMPONENT_OFFSCREEN_BUFFER, active.encoding)
    assertEquals(BitmapData.TYPE_RAW8888.toInt(), active.type)
    assertEquals(1 to 1, active.width to active.height)
    assertEquals(0, active.data.size)
    val named = assertIs<RcBitmapData>(operations[1])
    assertContentEquals(byteArrayOf(0, 0, 0, 15), named.data)
    val capture = assertIs<RcDrawToBitmap>(operations[2])
    assertEquals(DrawToBitmap.MODE_COMPONENT_ID, RcDrawToBitmap.MODE_COMPONENT_ID)
    assertEquals(RcDrawToBitmap(821, RcDrawToBitmap.MODE_COMPONENT_ID, 15), capture)
    assertEquals(RcDrawToBitmap(0, 0, 0), operations[3])
    assertContentEquals(bytes, RcDocumentCodec.encode(RcDocumentCodec.decode(bytes)))
  }

  @Test
  fun particleOperationsUseAndroidxWriterBytes() {
    val buffer = header()
    val variables = intArrayOf(131, 132)
    val references =
      variables.map { floatArrayOf(AnimatedFloatExpression.asNan(it)) }.toTypedArray()
    ParticlesCreate.apply(
      buffer,
      130,
      variables,
      arrayOf(floatArrayOf(12f), floatArrayOf(24f)),
      2,
    )
    ParticlesLoop.apply(buffer, 130, floatArrayOf(0f), references)
    ContainerEnd.apply(buffer)
    ParticlesCompare.apply(
      buffer,
      130,
      0x102.toShort(),
      0f,
      2f,
      floatArrayOf(1f),
      references,
      emptyArray(),
    )
    ContainerEnd.apply(buffer)

    val bytes = bytes(buffer)
    val operations = RcDocumentCodec.decode(bytes).operations

    val definition = assertIs<RcParticleDefine>(operations[0])
    assertEquals(2, definition.particleCount)
    assertEquals(listOf(131, 132), definition.variableIds)
    assertIs<RcParticleLoop>(operations[1])
    val compare = assertIs<RcParticleCompare>(operations[3])
    assertEquals(0x102, compare.flags)
    assertEquals(2, compare.firstEquations.size)
    assertTrue(compare.secondEquations.isEmpty())
    assertContentEquals(bytes, RcDocumentCodec.encode(RcDocumentCodec.decode(bytes)))
  }

  /**
   * alpha23's 2D meshes, every supply format: a parametric grid (with `u`, `v` and a clock id in
   * its expressions), an antialiased one carrying its skirt width, literal 32-bit and half-float
   * meshes, a spline strip, and the draw and matrix operations that reference them.
   */
  @Test
  fun mesh2DOperationsUseAndroidxWriterBytes() {
    val buffer = header()
    val time = Utils.asNan(30)
    val expressions =
      arrayOf(
        floatArrayOf(AnimatedFloatExpression.VAR1, 100f, AnimatedFloatExpression.MUL),
        floatArrayOf(AnimatedFloatExpression.VAR2, 50f, AnimatedFloatExpression.MUL),
        null,
        null,
        null,
        floatArrayOf(1f, AnimatedFloatExpression.VAR1, AnimatedFloatExpression.SUB),
        floatArrayOf(time, AnimatedFloatExpression.SIN),
        floatArrayOf(AnimatedFloatExpression.VAR1),
        null,
      )
    AddMesh2D.apply(
      buffer,
      140,
      AddMesh2D.TYPE_EXPRESSION,
      0,
      4,
      3,
      0,
      0,
      expressions,
      null,
      null,
      null,
      null,
    )
    AddMesh2D.apply(
      buffer,
      141,
      AddMesh2D.TYPE_EXPRESSION,
      0,
      4,
      3,
      AddMesh2D.FLAG_ANTIALIAS,
      0,
      expressions,
      null,
      null,
      null,
      null,
      Utils.asNan(31),
    )
    val indices = intArrayOf(0, 1, 2, 2, 1, 3)
    val verts = floatArrayOf(0f, 0f, 10f, 0f, 0f, 10f, 10f, 10f)
    val uv = floatArrayOf(0f, 0f, 1f, 0f, 0f, 1f, 1f, 1f)
    val colors = intArrayOf(0xffff0000.toInt(), 0xff00ff00.toInt(), 0xff0000ff.toInt(), -1)
    AddMesh2D.apply(
      buffer,
      142,
      AddMesh2D.TYPE_VALUES,
      0,
      2,
      2,
      0,
      0,
      null,
      indices,
      verts,
      uv,
      colors,
    )
    AddMesh2D.apply(
      buffer,
      143,
      AddMesh2D.TYPE_F16_VALUES,
      0,
      2,
      2,
      0,
      0,
      null,
      indices,
      verts,
      uv,
      null,
    )
    AddMesh2D.applySplineRoundStrip(buffer, 144, 8, 150, floatArrayOf(2f, 6f, 2f), null)
    DrawMesh2D.apply(buffer, 140, DrawMesh2D.BLEND_MODULATE, 122)
    MatrixFromMesh2D.apply(buffer, 142, 0.5f, Utils.asNan(32), MatrixFromMesh2D.FLAG_FULL)

    val bytes = bytes(buffer)
    val operations = RcDocumentCodec.decode(bytes).operations

    val grid = assertIs<RcAddMesh2D>(operations[0])
    assertEquals(140, grid.meshId)
    assertEquals(RcAddMesh2D.TYPE_EXPRESSION, grid.type)
    assertEquals(4 to 3, grid.uCount to grid.vCount)
    assertEquals(RcAddMesh2D.EXPRESSION_GROUPS, grid.expressions.size)
    assertEquals(3, grid.expression(RcAddMesh2D.EXP_X).size)
    assertTrue(grid.expression(RcAddMesh2D.EXP_TEX_U).isEmpty())
    assertEquals(30, grid.expression(RcAddMesh2D.EXP_COLOR_G).first().referencedId)
    assertEquals(null, grid.antialiasWidth)
    val antialiased = assertIs<RcAddMesh2D>(operations[1])
    assertEquals(31, antialiased.antialiasWidth?.referencedId)
    val values = assertIs<RcAddMesh2D>(operations[2])
    assertEquals(indices.toList(), values.indices)
    assertEquals(verts.toList(), values.vertices.map { it.value })
    assertEquals(colors.toList(), values.colors)
    val halves = assertIs<RcAddMesh2D>(operations[3])
    assertEquals(verts.toList(), halves.vertices.map { it.value })
    assertEquals(uv.toList(), halves.uv)
    val strip = assertIs<RcAddMesh2D>(operations[4])
    assertEquals(RcAddMesh2D.TYPE_SPLINE_ROUND_STRIP, strip.type)
    assertEquals(RcAddMesh2D.LAYOUT_PATH_STRIP, strip.layout)
    assertEquals(150, strip.aux)
    assertEquals(listOf(2f, 6f, 2f), strip.widths.map { it.value })
    assertEquals(RcDrawMesh2D(140, RcDrawMesh2D.BLEND_MODULATE, 122), operations[5])
    val matrix = assertIs<RcMatrixFromMesh2D>(operations[6])
    assertEquals(32, matrix.v.referencedId)
    assertEquals(RcMatrixFromMesh2D.FLAG_FULL, matrix.flags)
    assertContentEquals(bytes, RcDocumentCodec.encode(RcDocumentCodec.decode(bytes)))
  }

  @Test
  fun embeddedDocumentOperationsUseAndroidxWriterBytes() {
    val buffer = header()
    val payload = byteArrayOf(0x04, 0x8c.toByte(), 0x00, 0x00, 0x01, 0x02)
    BinaryData.apply(buffer, 50, BinaryData.TYPE_RC_DOC, 0, payload)
    AndroidxRcDocLayout.apply(buffer, 10, -1, 50)
    ContainerEnd.apply(buffer)
    MapRcDocVariables.apply(buffer, 10, MapRcDocVariables.MAP_FORWARD, 60, 61)
    MapRcDocVariables.apply(buffer, 10, MapRcDocVariables.MAP_HOST_ACTION, 62, 999)

    val bytes = bytes(buffer)
    val operations = RcDocumentCodec.decode(bytes).operations

    val binary = assertIs<RcBinaryData>(operations[0])
    assertEquals(50, binary.id)
    assertEquals(RcBinaryData.TYPE_RC_DOC, binary.type)
    assertEquals(0, binary.flags)
    assertContentEquals(payload, binary.data)
    assertEquals(RcDocLayout(10, -1, 50), operations[1])
    assertEquals(
      RcMapRcDocVariables(10, RcMapRcDocVariables.MAP_FORWARD, 60, 61),
      operations[3],
    )
    assertEquals(
      RcMapRcDocVariables(10, RcMapRcDocVariables.MAP_HOST_ACTION, 62, 999),
      operations[4],
    )
    assertContentEquals(bytes, RcDocumentCodec.encode(RcDocumentCodec.decode(bytes)))
  }

  @Test
  fun textInputLayoutUsesAndroidxWriterBytes() {
    val buffer = header()
    AndroidxTextInputLayout.apply(
      buffer,
      10,
      -1,
      58,
      AndroidxTextInputLayout.KEYBOARD_NUMBER,
      AndroidxTextInputLayout.IME_ACTION_SEARCH,
      AndroidxTextInputLayout.FLAG_SINGLE_LINE,
      0,
      AndroidxTextInputLayout.FILTER_NONE,
      59,
      AndroidxTextInputLayout.CONTENT_TYPE_NONE,
    )
    ContainerEnd.apply(buffer)

    val bytes = bytes(buffer)
    val operations = RcDocumentCodec.decode(bytes).operations

    assertEquals(
      RcTextInputLayout(
        componentId = 10,
        animationId = -1,
        textId = 58,
        keyboardType = AndroidxTextInputLayout.KEYBOARD_NUMBER,
        imeAction = AndroidxTextInputLayout.IME_ACTION_SEARCH,
        inputFlags = AndroidxTextInputLayout.FLAG_SINGLE_LINE,
        hintId = 59,
      ),
      operations[0],
    )
    assertContentEquals(bytes, RcDocumentCodec.encode(RcDocumentCodec.decode(bytes)))
  }

  private fun header(): WireBuffer =
    WireBuffer().also {
      Header.apply(
        it,
        8,
        shortArrayOf(
          Header.DOC_WIDTH,
          Header.DOC_HEIGHT,
          Header.DOC_DENSITY_AT_GENERATION,
          Header.DOC_PROFILES,
        ),
        arrayOf<Any>(120, 80, 1f, ANDROIDX_EXPERIMENTAL_PROFILE),
      )
    }

  private fun bytes(buffer: WireBuffer): ByteArray = buffer.buffer.copyOf(buffer.size())

  private companion object {
    /** AndroidX namespace (0x200) plus its experimental bit (0x1). */
    const val ANDROIDX_EXPERIMENTAL_PROFILE = 0x201
  }
}
