package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcColorExpression
import ee.schimke.composeai.rcplayer.protocol.RcConditionalOperations
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcDrawTextAnchored
import ee.schimke.composeai.rcplayer.protocol.RcDynamicFloatList
import ee.schimke.composeai.rcplayer.protocol.RcFitBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerAttribute
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerModifier
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcHostNames
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcLoopOperation
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextFromFloat
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextLength
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcVisibilityModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthInModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.protocol.RcZIndexModifier
import ee.schimke.composeai.rcplayer.runtime.RcFloatExpressionEvaluator
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.seconds
import kotlin.time.measureTimedValue
import org.jetbrains.skia.Bitmap

/**
 * Every value AndroidX's `setNamed*Override` takes (NaN, the infinities, strings past
 * `Limits.MAX_STRING_SIZE`) reaches each float and text consumer without a crash or a hung frame.
 * The float and text documents are the Swift `NativeSwiftHostValueEdgeTests` fixtures.
 */
class RcHostValueEdgeRenderTest {

  @Test(timeout = 120_000)
  fun everyFloatConsumerTakesNonFiniteHostValues() =
    assertRenders(floatRuns(floatConsumers, EDGE_FLOATS))

  /**
   * The consumers the Swift fixtures lack (a text's and a paint's font size, a loop nest bounded by
   * the host) take every edge float, the huge and the negative ones too.
   */
  @Test(timeout = 120_000)
  fun everyFontSizeAndLoopTakesNonFiniteHugeAndNegativeHostValues() =
    assertRenders(floatRuns(playerOnlyConsumers, EDGE_FLOATS + HUGE_AND_NEGATIVE_FLOATS))

  /**
   * Every float consumer takes sizes past what a Compose `Constraints` holds, and their negatives,
   * on one axis and both, as AndroidX takes a size up to the space it has
   * (LegacyMeasurePolicy.java:45).
   */
  @Test(timeout = 120_000)
  fun everyFloatConsumerTakesSizesPastComposeConstraints() =
    assertRenders(
      floatRuns(floatConsumers + playerOnlyConsumers + bothAxes, CONSTRAINT_LIMIT_FLOATS),
    )

  @Test(timeout = 120_000)
  fun everyTextConsumerTakesAStringFarOverADocumentString() =
    assertRenders(
      textConsumers.flatMap { consumer ->
        LONG_TEXTS.map { text -> HostValueRun(consumer, "${text.length} chars", textValue(text)) }
      },
    )

  /**
   * A megabyte of one word renders in time in a `TextLayout`, a merge and a `CoreText`: Skia's line
   * breaking is quadratic in a word too long for a line.
   */
  @Test(timeout = 120_000)
  fun aMegabyteWordLaysOutInTime() {
    val consumers =
      textConsumers.filter { it.name != "long-text-length-as-width" } +
        ConsumerDocument("core-text", coreTextDocument(fontSize = literal(TEXT_SIZE))) +
        ConsumerDocument("text-in-fit-box", fitBoxTextDocument())

    assertRenders(
      consumers.map { consumer -> HostValueRun(consumer, "1 MB", textValue(MEGABYTE_WORD)) },
    )
  }

  /** The documents the Swift test renders are the ones rendered here. */
  @Test
  fun theSwiftFixturesAreTheseDocuments() {
    val directory =
      File(requireNotNull(System.getProperty(FIXTURE_PROPERTY)) { "$FIXTURE_PROPERTY not set" })
    val expected =
      (floatConsumers + textConsumers).associate {
        "${it.name}.rc" to RcDocumentCodec.encode(it.document)
      }
    val index =
      (floatConsumers.map { "${it.name}\t$FLOAT_KIND" } +
          textConsumers.map { "${it.name}\t$TEXT_KIND" })
        .joinToString("\n", postfix = "\n")
    if (System.getProperty(UPDATE_PROPERTY) == "true") {
      directory.deleteRecursively()
      directory.mkdirs()
      expected.forEach { (name, bytes) -> File(directory, name).writeBytes(bytes) }
      File(directory, INDEX).writeText(index)
    }

    assertEquals(
      index,
      File(directory, INDEX).readText(),
      "regenerate with -P$UPDATE_PROPERTY=true",
    )
    for ((name, bytes) in expected) {
      assertTrue(
        File(directory, name).readBytes().contentEquals(bytes),
        "$name differs; regenerate with -P$UPDATE_PROPERTY=true",
      )
    }
  }

  /** A document whose consumer named [name] reads the host's float or text. */
  private class ConsumerDocument(val name: String, val document: RcDocument)

  /** One render: [consumer] with the host's value set to [hostValue], described as [label]. */
  private class HostValueRun(
    val consumer: ConsumerDocument,
    val label: String,
    val hostValue: HostValue,
  )

  /** A value written under the host's float or text name. */
  private class HostValue(val name: String, val namedValue: RcNamedValue)

  private fun floatRuns(consumers: List<ConsumerDocument>, values: List<Float>) =
    consumers.flatMap { consumer ->
      values.map { hostFloat ->
        val hostValue = HostValue(FLOAT_NAME, RcNamedValue.FloatValue(hostFloat))
        HostValueRun(consumer, "$hostFloat", hostValue)
      }
    }

  private fun textValue(text: String) = HostValue(TEXT_NAME, RcNamedValue.Text(text))

  /**
   * Renders every run, and fails with every one that threw, drew at another width or took longer
   * than [MAX_RENDER_TIME] for its frames, not only the first.
   */
  private fun assertRenders(runs: List<HostValueRun>) {
    val failures = runs.mapNotNull { run ->
      val label = "${run.consumer.name} with ${run.label}"
      val (result, elapsed) =
        measureTimedValue {
          runCatching {
            render(run.consumer.document, mapOf(run.hostValue.name to run.hostValue.namedValue))
          }
        }
      result.fold(
        onSuccess = { bitmap ->
          when {
            bitmap.width != WIDTH -> "$label drew ${bitmap.width} wide"
            elapsed > MAX_RENDER_TIME -> "$label took $elapsed"
            else -> null
          }
        },
        onFailure = { error ->
          val at = error.stackTrace.firstOrNull { "rcplayer" in it.className }
          "$label: $error at $at"
        },
      )
    }

    assertTrue(failures.isEmpty(), failures.joinToString("\n"))
  }

  /** A canvas box drawing a rect, with [modifiers] and [data] declared before the layout. */
  private fun canvas(
    name: String,
    modifiers: List<RcOperation> = emptyList(),
    data: List<RcOperation> = emptyList(),
    draws: List<RcOperation> = listOf(canvasSquare()),
  ) =
    ConsumerDocument(
      name,
      document(
        data +
          listOf(RcRootLayout(1), RcLayoutContent(2), RcCanvasLayout(3, 30)) +
          modifiers +
          listOf(
            RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
            RcPaintData(listOf(RcPaintBundleTags.COLOR, PURPLE)),
          ) +
          draws +
          List(4) { END },
      ),
    )

  /** A text component showing [textId], after [data]. */
  private fun text(
    name: String,
    textId: Int,
    data: List<RcOperation> = emptyList(),
    fontSize: RcFloatWord = literal(TEXT_SIZE),
  ) =
    ConsumerDocument(
      name,
      document(
        data +
          listOf(
            RcRootLayout(1),
            RcBoxLayout(3, 30, 1, 1),
            RcLayoutContent(4),
            textLayout(textId, fontSize),
            RcLayoutContent(6),
          ) +
          List(5) { END },
      ),
    )

  private fun textLayout(textId: Int, fontSize: RcFloatWord) =
    RcTextLayout(
      componentId = TEXT_COMPONENT_ID,
      animationId = TEXT_ANIMATION_ID,
      textId = textId,
      color = INK,
      fontSize = fontSize,
      fontStyle = 0,
      fontWeight = literal(NORMAL_WEIGHT),
      fontFamilyId = -1,
      textAlignAndFlags = RcTextLayout.ALIGN_LEFT,
      overflow = RcTextLayout.OVERFLOW_CLIP,
      maxLines = Int.MAX_VALUE,
    )

  private val floatConsumers: List<ConsumerDocument> =
    listOf(
      canvas("width", listOf(RcWidthModifier(RcDimensionType.EXACT, HOST))),
      canvas("height", listOf(RcHeightModifier(RcDimensionType.EXACT, HOST))),
      canvas("padding", listOf(RcPaddingModifier(HOST, HOST, HOST, HOST))),
      canvas("offset", listOf(RcOffsetModifier(HOST, HOST))),
      canvas("width-in", listOf(RcWidthInModifier(HOST, HOST))),
      canvas("z-index", listOf(RcZIndexModifier(HOST))),
      canvas("alpha", listOf(layer(RcGraphicsLayerModifier.ALPHA))),
      canvas("rotation", listOf(layer(RcGraphicsLayerModifier.ROTATION_Z))),
      canvas("scale", listOf(layer(RcGraphicsLayerModifier.SCALE_X))),
      canvas(
        "color-interpolation",
        data =
          listOf(
            RcColorConstant(COLOR_A, RED),
            RcColorConstant(COLOR_B, BLUE),
            RcColorExpression(
              COLOR_OUT,
              RcColorExpression.ID_ID_INTERPOLATE,
              COLOR_A,
              COLOR_B,
              HOST.bits,
            ),
          ),
        draws = listOf(RcPaintData(listOf(RcPaintBundleTags.COLOR_ID, COLOR_OUT)), canvasSquare()),
      ),
      canvas(
        "animated-expression",
        listOf(RcWidthModifier(RcDimensionType.EXACT, rcFloatReference(ANIMATED))),
        data =
          listOf(
            RcFloatExpression(
              ANIMATED,
              listOf(HOST, literal(2f), MULTIPLY),
              listOf(literal(ANIMATION_SECONDS)),
            ),
          ),
      ),
      canvas(
        "conditional",
        draws =
          listOf(
            RcConditionalOperations(
              RcConditionalOperations.LESS_THAN,
              HOST,
              literal(CONDITION_BOUND),
            ),
            canvasSquare(),
            END,
          ),
      ),
      canvas("visibility", listOf(RcVisibilityModifier(HOST_ID))),
      ConsumerDocument("weight", weightDocument()),
      canvas("dynamic-list-length", data = listOf(RcDynamicFloatList(LIST, HOST))),
      canvas("canvas-geometry", draws = listOf(rect(HOST, HOST, HOST, HOST))),
      text(
        "text-from-float",
        FORMATTED,
        listOf(RcTextFromFloat(FORMATTED, HOST, FORMAT_DIGITS, FORMAT_DIGITS, 0)),
      ),
    )

  /** Rendered here only: the Swift fixtures above do not include them yet. */
  private val playerOnlyConsumers: List<ConsumerDocument> =
    listOf(
      text("text-size", HOST_TEXT_ID, fontSize = HOST),
      ConsumerDocument("core-text-size", coreTextDocument(fontSize = HOST)),
      // AndroidX's autosize search never ends on an infinite bound (CoreText.java:720-739).
      ConsumerDocument(
        "core-text-autosize-max",
        coreTextDocument(literal(TEXT_SIZE), autosize(maximum = HOST, minimum = literal(UNSET))),
      ),
      ConsumerDocument(
        "core-text-autosize-bounds",
        coreTextDocument(literal(TEXT_SIZE), autosize(maximum = HOST, minimum = HOST)),
      ),
      canvas(
        "paint-text-size",
        draws =
          listOf(
            RcPaintData(listOf(RcPaintBundleTags.TEXT_SIZE, HOST.bits)),
            RcDrawTextAnchored(
              HOST_TEXT_ID,
              literal(TEXT_X),
              literal(TEXT_BASELINE),
              literal(0f),
              literal(0f),
              0,
            ),
          ),
      ),
      canvas(
        "nested-loop",
        draws =
          listOf(
            RcLoopOperation(0, literal(0f), literal(1f), HOST),
            RcLoopOperation(0, literal(0f), literal(1f), HOST),
            rect(literal(0f), literal(0f), literal(1f), literal(1f)),
            END,
            END,
          ),
      ),
    )

  private val bothAxes: ConsumerDocument =
    canvas(
      "width-and-height",
      listOf(
        RcWidthModifier(RcDimensionType.EXACT, HOST),
        RcHeightModifier(RcDimensionType.EXACT, HOST),
      ),
    )

  private val textConsumers: List<ConsumerDocument> =
    listOf(
      text("long-text", HOST_TEXT_ID),
      text("long-text-merge", MERGED, listOf(RcTextMerge(MERGED, HOST_TEXT_ID, HOST_TEXT_ID))),
      canvas(
        "long-text-length-as-width",
        listOf(RcWidthModifier(RcDimensionType.EXACT, rcFloatReference(LENGTH))),
        data = listOf(RcTextLength(LENGTH, HOST_TEXT_ID)),
      ),
    )

  /**
   * The host's text in a box in a `FitBox`, which asks its child's intrinsic height at the box's
   * width (the width fits, so the height is asked).
   */
  private fun fitBoxTextDocument(): RcDocument =
    document(
      listOf(
        RcRootLayout(1),
        RcFitBoxLayout(3, 30, 1, 1),
        RcLayoutContent(4),
        RcBoxLayout(7, 70, 1, 1),
        RcWidthModifier(RcDimensionType.EXACT, literal(FIT_BOX_CHILD_WIDTH)),
        RcLayoutContent(8),
        textLayout(HOST_TEXT_ID, literal(TEXT_SIZE)),
        RcLayoutContent(6),
      ) + List(7) { END },
    )

  private fun autosize(maximum: RcFloatWord, minimum: RcFloatWord) =
    listOf(
      RcTextStyleProperty.BooleanValue(RcTextStylePropertyIds.P_AUTOSIZE, true),
      RcTextStyleProperty.FloatValue(RcTextStylePropertyIds.P_MIN_FONT_SIZE, minimum),
      RcTextStyleProperty.FloatValue(RcTextStylePropertyIds.P_MAX_FONT_SIZE, maximum),
    )

  /** A `CoreText` showing the host's text at [fontSize], in a box. */
  private fun coreTextDocument(
    fontSize: RcFloatWord,
    extra: List<RcTextStyleProperty> = emptyList(),
  ): RcDocument =
    document(
      listOf(
        RcRootLayout(1),
        RcLayoutContent(2),
        RcBoxLayout(3, 30, 1, 1),
        RcLayoutContent(4),
        RcCoreText(
          textId = HOST_TEXT_ID,
          properties =
            listOf(
              RcTextStyleProperty.IntValue(RcTextStylePropertyIds.P_ID, TEXT_COMPONENT_ID),
              RcTextStyleProperty.IntValue(
                RcTextStylePropertyIds.P_ANIMATION_ID,
                TEXT_ANIMATION_ID,
              ),
              RcTextStyleProperty.IntValue(RcTextStylePropertyIds.P_COLOR, INK),
              RcTextStyleProperty.FloatValue(RcTextStylePropertyIds.P_FONT_SIZE, fontSize),
            ) + extra,
        ),
        END,
      ) + List(4) { END },
    )

  /** A row of a fixed box and a box weighted by the host's float. */
  private fun weightDocument(): RcDocument =
    document(
      listOf(
        RcRootLayout(1),
        RcLayoutContent(2),
        RcRowLayout(3, 30, 1, 1, literal(0f)),
        RcWidthModifier(RcDimensionType.EXACT, literal(WIDTH.toFloat())),
        RcLayoutContent(4),
        RcBoxLayout(5, 50, 1, 1),
        RcWidthModifier(RcDimensionType.EXACT, literal(FIXED_BOX_WIDTH)),
        RcLayoutContent(51),
        END,
        END,
        RcBoxLayout(6, 60, 1, 1),
        RcWidthModifier(RcDimensionType.WEIGHT, HOST),
        RcLayoutContent(61),
        END,
        END,
      ) + List(4) { END },
    )

  private fun document(operations: List<RcOperation>): RcDocument =
    RcDocument(
      RcHeader(RcVersion(1, 0, 0), legacyWidth = WIDTH, legacyHeight = HEIGHT, modern = false),
      listOf(
        RcFloatConstant(HOST_ID, literal(1f)),
        RcNamedVariable(HOST_ID, RcNamedVariable.FLOAT_TYPE, FLOAT_NAME),
        RcTextData(HOST_TEXT_ID, "seed"),
        RcNamedVariable(HOST_TEXT_ID, RcNamedVariable.STRING_TYPE, TEXT_NAME),
      ) + operations,
    )

  private fun render(document: RcDocument, values: Map<String, RcNamedValue>): Bitmap {
    val namedValues = mutableStateMapOf<String, RcNamedValue>().apply { putAll(values) }
    val scene =
      ImageComposeScene(width = WIDTH, height = HEIGHT, density = Density(1f)) {
        RcComposePlayer(document, namedValues = namedValues)
      }
    try {
      val bitmap = Bitmap().apply { allocN32Pixels(WIDTH, HEIGHT) }
      // A few frames, so an animation steps and a deferred layout pass runs.
      for (frame in 0 until FRAMES) scene.render(frame * FRAME_NANOS)
      check(scene.render(FRAMES * FRAME_NANOS).readPixels(bitmap))
      return bitmap
    } finally {
      scene.close()
    }
  }

  private fun canvasSquare() =
    rect(literal(0f), literal(0f), literal(CANVAS_SQUARE_SIDE), literal(CANVAS_SQUARE_SIDE))

  private fun rect(left: RcFloatWord, top: RcFloatWord, right: RcFloatWord, bottom: RcFloatWord) =
    RcDraw4(RcOpcodes.DRAW_RECT, left, top, right, bottom)

  private fun layer(attribute: Int) =
    RcGraphicsLayerModifier(listOf(RcGraphicsLayerAttribute.FloatValue(attribute, HOST)))

  companion object {
    const val FIXTURE_PROPERTY: String = "rc.hostValueEdges.fixtures"
    const val UPDATE_PROPERTY: String = "rc.hostValueEdges.update"
    private const val INDEX = "index.tsv"
    private const val FLOAT_KIND = "float"
    private const val TEXT_KIND = "text"

    /** The host's names: the Swift test writes its values under the same ones. */
    private val FLOAT_NAME = RcHostNames.userName("v")
    private val TEXT_NAME = RcHostNames.userName("s")

    private const val WIDTH = 100
    private const val HEIGHT = 60
    private const val FRAMES = 4
    private const val FRAME_NANOS = 16_000_000L

    /**
     * A case's frames, composition included. A loop nest the host could run forever stops at
     * AndroidX's `Limits.MAX_OP_COUNT` operations a frame, a few milliseconds of rects.
     */
    private val MAX_RENDER_TIME = 3.seconds

    private const val HOST_ID = 100
    private const val HOST_TEXT_ID = 101
    private const val ANIMATED = 110
    private const val COLOR_A = 120
    private const val COLOR_B = 121
    private const val COLOR_OUT = 122
    private const val LIST = 130
    private const val FORMATTED = 140
    private const val LENGTH = 141
    private const val MERGED = 142
    private const val TEXT_COMPONENT_ID = 5
    private const val TEXT_ANIMATION_ID = 50

    /** The document sizes the Swift fixtures were written with; any in-bounds size would do. */
    private const val CANVAS_SQUARE_SIDE = 40f
    private const val FIXED_BOX_WIDTH = 30f
    private const val FIT_BOX_CHILD_WIDTH = 60f
    private const val TEXT_SIZE = 12f
    private const val TEXT_X = 10f
    private const val TEXT_BASELINE = 30f
    private const val CONDITION_BOUND = 10f
    private const val ANIMATION_SECONDS = 0.5f
    private const val FORMAT_DIGITS = 2

    /** CSS and Android's normal font weight. */
    private const val NORMAL_WEIGHT = 400f

    /** AndroidX's "no bound" for an autosize limit. */
    private const val UNSET = -1f

    private const val PURPLE = 0xff6750a4.toInt()
    private const val INK = 0xff101828.toInt()
    private const val RED = 0xffff0000.toInt()
    private const val BLUE = 0xff0000ff.toInt()

    private val END = RcNoArg(RcOpcodes.CONTAINER_END)
    private val HOST = rcFloatReference(HOST_ID)

    /** AndroidX `AnimatedFloatExpression.MUL` (AnimatedFloatExpression.java:44). */
    private val MULTIPLY =
      RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + 3)

    /** The non-finite values, a negative zero, and a value past `Int`'s range. */
    private val EDGE_FLOATS = NON_FINITE_FLOATS + listOf(-0f, PAST_INT_FLOAT)

    /** Past the values the Swift fixtures are rendered with: far past any size, and below zero. */
    private val HUGE_AND_NEGATIVE_FLOATS = listOf(1e30f, -1e30f, -5f, Float.MAX_VALUE)

    /**
     * Around the sizes a Compose `Constraints` can hold: 2^18 - 2 px on one axis, 2^18 - 1 the
     * first it cannot, 2^20, 2^24 past which floats skip integers, up to past `Int`.
     */
    private val CONSTRAINT_LIMIT_FLOATS =
      (listOf(
            (1 shl CONSTRAINTS_SIZE_BITS) - 2,
            (1 shl CONSTRAINTS_SIZE_BITS) - 1,
            1 shl (CONSTRAINTS_SIZE_BITS + 2),
            1 shl FLOAT_SIGNIFICAND_BITS,
          )
          .map { it.toFloat() } + listOf(1e9f, PAST_INT_FLOAT))
        .let { sizes -> sizes + sizes.map { -it } }

    /** AndroidX `Limits.MAX_STRING_SIZE` (Limits.java:42), the longest string a document holds. */
    private const val ANDROIDX_MAX_STRING_SIZE = 4_000

    /** Far past the document limit, in UTF-16 chars. */
    private const val FAR_PAST_LIMIT_CHARS = 25 * ANDROIDX_MAX_STRING_SIZE

    /** One word just past the limit, then words and emoji far past it. */
    private val LONG_TEXTS =
      listOf(
        "x".repeat(ANDROIDX_MAX_STRING_SIZE + 1),
        "word ".repeat(FAR_PAST_LIMIT_CHARS / "word ".length),
        "😀".repeat(FAR_PAST_LIMIT_CHARS / "😀".length),
      )

    private fun literal(value: Float) = RcFloatWord.literal(value)
  }
}
