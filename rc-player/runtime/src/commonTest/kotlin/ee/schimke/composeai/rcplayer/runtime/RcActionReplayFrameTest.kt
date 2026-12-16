package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcColorAttribute
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcConditionalOperations
import ee.schimke.composeai.rcplayer.protocol.RcDataMapEntry
import ee.schimke.composeai.rcplayer.protocol.RcDataMapLookup
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatFunctionCall
import ee.schimke.composeai.rcplayer.protocol.RcFloatFunctionDefine
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedActionValue
import ee.schimke.composeai.rcplayer.protocol.RcIdList
import ee.schimke.composeai.rcplayer.protocol.RcIdLookup
import ee.schimke.composeai.rcplayer.protocol.RcIdMap
import ee.schimke.composeai.rcplayer.protocol.RcImageAttribute
import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcMatrixConstant
import ee.schimke.composeai.rcplayer.protocol.RcMatrixVectorMath
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextFromFloat
import ee.schimke.composeai.rcplayer.protocol.RcTextLength
import ee.schimke.composeai.rcplayer.protocol.RcTheme
import ee.schimke.composeai.rcplayer.protocol.RcTimeAttribute
import ee.schimke.composeai.rcplayer.protocol.RcTimeAttributeType
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.random.Random
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * An action's copied text against the frame's own walk
 * ([RcPlayerState.applyLayoutContentStateOperations]).
 */
class RcActionReplayFrameTest {
  @Test
  fun aTapCopiesTheTextTheFrameJustPaintedForGeneratedDocuments() {
    val random = Random(GENERATOR_SEED)
    repeat(GENERATED_DOCUMENTS) { index ->
      val generated = GeneratedDocument(random)
      val operations = generated.operations()
      val draws = generated.draws()
      val theme = THEMES.random(random)
      val player = FramePlayer(operations, theme, draws = draws)

      repeat(FRAMES_TO_SETTLE) { player.frame() }
      repeat(GATED_FRAMES) { player.frame(gateClockDraws = true) }
      val numberIds = FIRST_NUMBER_ID until FIRST_NUMBER_ID + NUMBER_IDS
      val painted = numberIds.map { player.painted(it) } + numberIds.map { player.paintedDrawn(it) }
      val copied =
        numberIds.map { player.copied(it) } +
          numberIds.map { if (player.paintedDrawn(it) == null) null else player.copiedDrawn(it) }

      assertEquals(painted, copied, "document $index, theme $theme: $operations, draws $draws")
    }
  }

  @Test
  fun anEqualIntegerWriteKeepsTheFractionTheFrameKept() {
    // Codex r7 equal-frac.rc: an integer 1 over 1.75 changes neither view, so y = x * 4 is 7.
    val (xId, yId) = Pair(FIRST_NUMBER_ID, FIRST_NUMBER_ID + 1)
    val (fraction, multiplier) = Pair(1.75f, 4f)
    val player =
      FramePlayer(
        listOf(
          RcFloatConstant(xId, RcFloatWord.literal(fraction)),
          RcIntegerExpression(xId, mask = 0, values = listOf(fraction.toInt())),
          RcFloatExpression(
            yId,
            listOf(reference(xId), RcFloatWord.literal(multiplier), operator(MUL_OPERATOR)),
            null,
          ),
        ),
      )
    player.frame()

    assertEquals("${fraction * multiplier}", player.copied(yId))
  }

  @Test
  fun aBoxsOwnThemeDoesNotReachTheContentTheFrameRuns() {
    // Codex r7 theme-skip-midbox.rc: the frame skips a box's own operations, its THEME included,
    // so the content inherits the parent's DARK and LIGHT never runs the 80.
    val writtenId = FIRST_NUMBER_ID
    val (initialValue, contentValue) = Pair(20f, 80f)
    val player =
      FramePlayer(
        listOf(
          RcFloatConstant(writtenId, RcFloatWord.literal(initialValue)),
          RcTheme(RcTheme.DARK),
          RcBoxLayout(BOX_ID, animationId = 0, horizontalPositioning = 0, verticalPositioning = 0),
          RcTheme(RcTheme.UNSPECIFIED),
          RcLayoutContent(CONTENT_ID),
          RcFloatExpression(writtenId, listOf(RcFloatWord.literal(contentValue)), null),
          CONTAINER_END,
          CONTAINER_END,
          RcTheme(RcTheme.UNSPECIFIED),
        ),
        requestedTheme = RcTheme.LIGHT,
      )
    player.frame()

    assertEquals("$initialValue", player.copied(writtenId))
  }

  @Test
  fun aBoxsOwnThemeDoesNotStopTheContentTheFrameRuns() {
    // The reverse: a DARK among the box's own operations never applies, so the content's
    // expression runs every frame and a tap reads the host's write through it.
    val (countId, computedId) = Pair(FIRST_NUMBER_ID, FIRST_NUMBER_ID + 1)
    val (initialCount, writtenCount) = Pair(3f, 7f)
    val player =
      FramePlayer(
        listOf(
          RcFloatConstant(countId, RcFloatWord.literal(initialCount)),
          RcBoxLayout(BOX_ID, animationId = 0, horizontalPositioning = 0, verticalPositioning = 0),
          RcTheme(RcTheme.DARK),
          RcLayoutContent(CONTENT_ID),
          RcFloatExpression(
            computedId,
            listOf(reference(countId), RcFloatWord.literal(1f), operator(ADD_OPERATOR)),
            null,
          ),
          CONTAINER_END,
          CONTAINER_END,
        ),
        requestedTheme = RcTheme.LIGHT,
      )
    player.frame()
    player.state.setFloat(countId, writtenCount)

    assertEquals("${writtenCount + 1}", player.copied(computedId))
  }

  @Test
  fun aBoxsOwnExpressionTheCanvasOperationsReplaceKeepsItsValue() {
    // Codex r7 theme-skip-shadow.rc: an explicit CanvasOperations is what the box draws
    // (RcLayoutTree.canvasOperations), so the box's own expression never runs.
    val writtenId = FIRST_NUMBER_ID
    val (initialValue, shadowedValue) = Pair(20f, 80f)
    val player =
      FramePlayer(
        listOf(
          RcFloatConstant(writtenId, RcFloatWord.literal(initialValue)),
          RcBoxLayout(BOX_ID, animationId = 0, horizontalPositioning = 0, verticalPositioning = 0),
          RcFloatExpression(writtenId, listOf(RcFloatWord.literal(shadowedValue)), null),
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          RcNoArg(RcOpcodes.MATRIX_SAVE),
          RcNoArg(RcOpcodes.MATRIX_RESTORE),
          CONTAINER_END,
          CONTAINER_END,
        ),
      )
    player.frame()

    assertEquals("$initialValue", player.copied(writtenId))
  }

  @Test
  fun aTapKeepsWhatAProducerTheLatestFrameDidNotRunLeft() {
    // A conditional's body ran in an earlier frame's draw and not in the latest one: the frame
    // paints what it left, so a tap must not compute it again from the host's write.
    val (countId, computedId) = Pair(FIRST_NUMBER_ID, FIRST_NUMBER_ID + 1)
    val (initialCount, writtenCount) = Pair(3f, 7f)
    val computed =
      RcFloatExpression(
        computedId,
        listOf(reference(countId), RcFloatWord.literal(1f), operator(ADD_OPERATOR)),
        null,
      )
    val player =
      FramePlayer(
        listOf(
          RcFloatConstant(countId, RcFloatWord.literal(initialCount)),
          RcConditionalOperations(
            RcConditionalOperations.EQUAL,
            RcFloatWord.literal(0f),
            RcFloatWord.literal(0f),
          ),
          computed,
          CONTAINER_END,
        ),
      )
    player.state.beginFrame()
    player.state.applyFloatExpression(computed)
    player.frame()
    player.state.setFloat(countId, writtenCount)

    assertEquals("${initialCount + 1}", player.copied(computedId))
  }

  @Test
  fun aTapKeepsAValueTheFrameComputedBeforeItsInputWasWritten() {
    // y = x + 1 runs before x = count + 1, so the frame's y read the last frame's x.
    val (countId, readerId, writtenId) =
      Triple(FIRST_NUMBER_ID, FIRST_NUMBER_ID + 1, FIRST_NUMBER_ID + 2)
    val player =
      FramePlayer(
        listOf(
          RcFloatConstant(countId, RcFloatWord.literal(3f)),
          plusOne(readerId, inputId = writtenId),
          plusOne(writtenId, inputId = countId),
        ),
      )
    player.frame()
    val painted = player.painted(readerId)

    assertEquals(painted, player.copied(readerId))
  }

  @Test
  fun aTapKeepsATextTheFrameFormattedBeforeItsNumberWasWritten() {
    // The texts run before x = count + 1, so the frame's text formatted the last frame's x.
    val (countId, writtenId) = Pair(FIRST_NUMBER_ID, FIRST_NUMBER_ID + 1)
    val player =
      FramePlayer(
        listOf(RcFloatConstant(countId, RcFloatWord.literal(3f))),
        afterTexts = listOf(plusOne(writtenId, inputId = countId)),
      )
    player.frame()
    val painted = player.painted(writtenId)

    assertEquals(painted, player.copied(writtenId))
  }

  @Test
  fun aTapCopiesWhatACanvasTheClockGateSkippedLastDrew() {
    // The clock gate skips a canvas whose last draw read no clock: it still shows that draw's
    // text, and the frame's reset left the base text in the player.
    val (countId, computedId) = Pair(FIRST_NUMBER_ID, FIRST_NUMBER_ID + 1)
    val count = 3f
    val player =
      FramePlayer(
        listOf(RcFloatConstant(countId, RcFloatWord.literal(count))),
        draws =
          listOf(
            listOf(
              plusOne(computedId, inputId = countId),
              drawnText(computedId),
            ),
          ),
      )
    player.frame()
    player.frame(gateClockDraws = true)

    assertEquals("${count + 1}", player.copiedDrawn(computedId))
  }

  @Test
  fun aTapCopiesTheTextASkippedCanvasShowsOfANumberTheFrameWroteAgain() {
    // The frame writes the canvas's number again after its last draw, so the text is not computed
    // again: the tap sends the text the canvas still shows.
    val countId = FIRST_NUMBER_ID
    val count = 3f
    val player =
      FramePlayer(
        listOf(RcFloatExpression(countId, listOf(RcFloatWord.literal(count)), null)),
        draws = listOf(listOf(drawnText(countId))),
      )
    player.frame()
    player.frame(gateClockDraws = true)

    assertEquals("$count", player.copiedDrawn(countId))
  }

  @Test
  fun aTapSendsTheBaseTextOfACanvasDrawThatRanNoLongerWritingIt() {
    // The canvas drew its text in the first frame only: the latest frame shows the base text.
    val countId = FIRST_NUMBER_ID
    val drawnId = countId + DRAWN_TEXT_ID_OFFSET
    val baseText = "base"
    val player =
      FramePlayer(
        listOf(RcTextData(drawnId, baseText)),
        draws = listOf(listOf(drawnText(countId))),
      )
    player.frame()
    player.draws.single().clear()
    player.frame()

    assertEquals(baseText, player.copiedDrawn(countId))
  }

  @Test
  fun aTapSendsTheBaseTextOfACanvasThatLeftTheScreen() {
    // The canvas drew its text, then left the composition: the screen shows the base text.
    val countId = FIRST_NUMBER_ID
    val baseText = "base"
    val player =
      FramePlayer(
        listOf(RcTextData(countId + DRAWN_TEXT_ID_OFFSET, baseText)),
        draws = listOf(listOf(drawnText(countId))),
      )
    player.frame()
    player.leave(drawIndex = 0)
    player.frame()

    assertEquals(baseText, player.copiedDrawn(countId))
  }

  @Test
  fun aTapCopiesWhatAParentCanvasTheGateSkippedDrewAfterItsChild() {
    // A canvas draws its child's content inside its own draw, then its own text: both skipped
    // in the latest frame, the parent's text is still the parent draw's.
    val player = FramePlayer(emptyList())
    val state = player.state
    val (parent, child) = Pair(RcDrawBlock(), RcDrawBlock())
    val parentText = drawnText(FIRST_NUMBER_ID)
    state.beginFrame()
    state.beginDraw(parent)
    state.beginDraw(child)
    state.endDraw()
    state.applyTextOperation(parentText)
    state.endDraw()
    state.beginFrame()

    assertEquals("0.0", player.copiedText(parentText.outId))
  }

  @Test
  fun aTextOfANumberAFunctionAlsoWritesKeepsTheFramesValue() {
    // The frame's text read the walk's 20; the call writes the number as the frame draws, after.
    val (countId, outputId) = Pair(FIRST_NUMBER_ID, FIRST_NUMBER_ID + 1)
    val stepValue = 20f
    val player =
      FramePlayer(
        listOf(RcFloatConstant(countId, RcFloatWord.literal(1f))) +
          function(PARAMETER_ID, sumOf(outputId, PARAMETER_ID, countId)) +
          RcFloatExpression(outputId, listOf(RcFloatWord.literal(stepValue)), null),
        draws = listOf(listOf(RcFloatFunctionCall(FUNCTION_ID, listOf(RcFloatWord.literal(3f))))),
      )
    player.frame()

    assertEquals("$stepValue", player.painted(outputId))
    assertEquals("$stepValue", player.copied(outputId))
  }

  @Test
  fun aTapLeavesWhatACanvasDrawThatRanNoLongerWrites() {
    // A draw that ran in the latest frame without the conditional's body: the body's value is
    // the earlier frame's, so a tap must not compute it again from the host's write.
    val (countId, computedId) = Pair(FIRST_NUMBER_ID, FIRST_NUMBER_ID + 1)
    val (initialCount, writtenCount) = Pair(3f, 7f)
    val computed = plusOne(computedId, inputId = countId)
    val player =
      FramePlayer(
        listOf(RcFloatConstant(countId, RcFloatWord.literal(initialCount))),
        draws = listOf(listOf(computed)),
      )
    player.frame()
    player.draws.single().clear()
    player.frame()
    player.state.setFloat(countId, writtenCount)

    assertEquals("${initialCount + 1}", player.copied(computedId))
  }

  @Test
  fun aFunctionsOutputIsSentAsItsLastCallLeftIt() {
    // A function body runs per call, outside the frame's operations, as on the Swift player
    // (NativeSwiftDocumentDecoder functionOutputs): a tap sends its output as last written.
    val (countId, parameterId, outputId) =
      Triple(FIRST_NUMBER_ID, FIRST_NUMBER_ID + 1, FIRST_NUMBER_ID + 2)
    val (argument, writtenCount) = Pair(3f, 7f)
    val body = sumOf(outputId, parameterId, countId)
    val player =
      FramePlayer(
        listOf(RcFloatConstant(countId, RcFloatWord.literal(1f))) + function(parameterId, body),
        draws =
          listOf(
            listOf(
              RcFloatFunctionCall(FUNCTION_ID, listOf(RcFloatWord.literal(argument))),
              drawnText(outputId),
            ),
          ),
      )
    player.frame()
    val painted = player.paintedDrawn(outputId)
    player.state.setFloat(countId, writtenCount)

    assertEquals(painted, player.copiedDrawn(outputId))
  }

  @Test
  fun aLookupThatWritesANumberAfterItsReaderKeepsTheReadersValue() {
    // y = x + 1 runs before the lookup writes x, so the frame's y read the last frame's x.
    val (writtenId, readerId) = Pair(FIRST_NUMBER_ID, FIRST_NUMBER_ID + 1)
    val player =
      FramePlayer(
        listOf(
          RcIdList(LIST_ID, listOf(FIRST_NUMBER_ID + 4)),
          plusOne(readerId, inputId = writtenId),
          RcIdLookup(writtenId, LIST_ID, RcFloatWord.literal(0f)),
        ),
      )
    player.frame()
    val painted = player.painted(readerId)

    assertEquals(painted, player.copied(readerId))
  }

  @Test
  fun aNumberEveryOtherWriterWritesAfterItsReaderKeepsTheReadersValue() {
    // y = x + 1 runs before each writer an action does not run writes x, in the frame's walk or
    // in a draw after it: the frame's y read the last frame's x.
    val (writtenId, readerId) = Pair(FIRST_NUMBER_ID, FIRST_NUMBER_ID + 1)
    val walkWriters =
      mapOf(
        "ColorAttribute" to
          listOf(
            RcColorConstant(COLOR_ID, RED),
            RcColorAttribute(writtenId, COLOR_ID, RcColorAttribute.COLOR_RED),
          ),
        "DataMapLookup" to
          listOf(
            RcTextData(KEY_TEXT_ID, KEY),
            RcFloatConstant(MAPPED_ID, RcFloatWord.literal(5f)),
            RcIdMap(MAP_ID, listOf(RcDataMapEntry(KEY, RcIdMap.TYPE_FLOAT, MAPPED_ID))),
            RcDataMapLookup(writtenId, MAP_ID, KEY_TEXT_ID),
          ),
        "ImageAttribute" to
          listOf(
            RcBitmapData(IMAGE_ID, IMAGE_WIDTH, 1, 0, RcBitmapData.ENCODING_INLINE, ByteArray(0)),
            RcImageAttribute(writtenId, IMAGE_ID, RcImageAttribute.IMAGE_WIDTH, emptyList()),
          ),
      )
    val drawWriters =
      mapOf(
        "TimeAttribute" to RcTimeAttribute(writtenId, TIME_ID, RcTimeAttributeType.Year),
        "MatrixVectorMath" to
          RcMatrixVectorMath(
            type = 0,
            outputs = listOf(writtenId),
            matrixId = MATRIX_ID,
            inputs = listOf(RcFloatWord.literal(5f)),
          ),
      )
    val players =
      walkWriters.mapValues { (_, writer) ->
        FramePlayer(listOf(plusOne(readerId, inputId = writtenId)) + writer)
      } +
        drawWriters.mapValues { (_, writer) ->
          FramePlayer(
            listOf(IDENTITY_MATRIX, plusOne(readerId, writtenId)),
            draws = listOf(listOf(writer)),
          )
        }

    players.forEach { (writer, player) ->
      player.frame()

      assertEquals(player.painted(readerId), player.copied(readerId), writer)
    }
  }

  @Test
  fun aTextLengthWrittenOverAnExpressionIsNotComputedAgain() {
    // The length writes x after its expression did, so the frame paints the length.
    val (writtenId, expressionValue) = Pair(FIRST_NUMBER_ID, 20f)
    val player =
      FramePlayer(
        listOf(
          RcFloatExpression(writtenId, listOf(RcFloatWord.literal(expressionValue)), null),
          RcTextLength(writtenId, ACTION_NAME_ID),
        ),
      )
    player.frame()

    assertEquals("${ACTION_NAME.length.toFloat()}", player.copied(writtenId))
  }
}

/** `id = input + 1`. */
private fun plusOne(id: Int, inputId: Int) =
  RcFloatExpression(
    id,
    listOf(reference(inputId), RcFloatWord.literal(1f), operator(ADD_OPERATOR)),
    null,
  )

/** `id = left + right`. */
private fun sumOf(id: Int, leftId: Int, rightId: Int) =
  RcFloatExpression(id, listOf(reference(leftId), reference(rightId), operator(ADD_OPERATOR)), null)

/** A text a canvas draws of number [numberId]. */
private fun drawnText(numberId: Int) =
  RcTextFromFloat(
    numberId + DRAWN_TEXT_ID_OFFSET,
    reference(numberId),
    digitsBefore = 255,
    digitsAfter = 2,
    flags = 517,
  )

/** A box whose own operations the frame's walk skips and its canvas draws. */
private fun drawingBox() =
  RcBoxLayout(BOX_ID, animationId = 0, horizontalPositioning = 0, verticalPositioning = 0)

/** A one-parameter `FloatFunctionDefine` around [body]. */
private fun function(parameterId: Int, body: RcOperation): List<RcOperation> =
  listOf(RcFloatFunctionDefine(FUNCTION_ID, listOf(parameterId)), body, CONTAINER_END)

/**
 * A player over [numbers] plus a whole-number text of each number id, framed by the state walk the
 * Compose player runs each frame, then by each of [draws]' canvas draws, which the clock gate skips
 * as it does (`RcClockDrawGate`) when the frame asks for it and nothing the draw read changed.
 */
private class FramePlayer(
  numbers: List<RcOperation>,
  val requestedTheme: Int = RcTheme.UNSPECIFIED,
  afterTexts: List<RcOperation> = emptyList(),
  draws: List<List<RcOperation>> = emptyList(),
) {
  val draws: List<MutableList<RcOperation>> = draws.map { it.toMutableList() }
  private val drawBlocks = draws.map { RcDrawBlock() }

  /** What each draw read when it last ran, and so what a change to would draw it again. */
  private val drawnReads = mutableMapOf<Int, Map<Int, Any?>>()

  /** The texts each draw drew when it last ran: a draw the gate skips still shows them. */
  private val drawnTexts = mutableMapOf<Int, String?>()

  private val events = mutableListOf<RcPlayerEvent>()
  private val document =
    RcDocument(
      RcHeader(RcVersion(1, 0, 0)),
      listOf(RcTextData(ACTION_NAME_ID, ACTION_NAME)) +
        (FIRST_NUMBER_ID until FIRST_NUMBER_ID + NUMBER_IDS).map {
          RcFloatConstant(it, RcFloatWord.literal(0f))
        } +
        numbers +
        // The texts read in no theme, whatever the numbers left open.
        RcTheme(RcTheme.UNSPECIFIED) +
        (FIRST_NUMBER_ID until FIRST_NUMBER_ID + NUMBER_IDS).map {
          RcTextFromFloat(
            textId(it),
            reference(it),
            digitsBefore = 255,
            digitsAfter = 2,
            flags = 517,
          )
        } +
        afterTexts +
        draws.flatMap { listOf(drawingBox()) + it + CONTAINER_END },
    )
  val state = RcPlayerState(document, eventSink = events::add)

  /** Each function's definition and flat body, as [function] writes them. */
  private val functions =
    numbers.indices
      .filter { numbers[it] is RcFloatFunctionDefine }
      .associate { start ->
        val define = numbers[start] as RcFloatFunctionDefine
        define.id to Pair(define, numbers.drop(start + 1).takeWhile { it != CONTAINER_END })
      }
  private val linked = RcDocumentLinker.link(document).operations

  /** The draws that left the composition, as their blocks were retired. */
  private val leftDraws = mutableSetOf<Int>()

  fun leave(drawIndex: Int) {
    leftDraws += drawIndex
    drawBlocks[drawIndex].retire()
  }

  fun frame(gateClockDraws: Boolean = false) {
    state.beginFrame()
    state.applyLayoutContentStateOperations(linked, requestedTheme)
    draws.forEachIndexed { index, operations ->
      if (index in leftDraws) return@forEachIndexed
      val reads = outsideReads(operations).associateWith(::valueOf)
      if (gateClockDraws && drawnReads[index] == reads) return@forEachIndexed
      state.beginDraw(drawBlocks[index])
      try {
        operations.forEach(::draw)
      } finally {
        state.endDraw()
      }
      drawnReads[index] = reads
      operations.filterIsInstance<RcTextFromFloat>().forEach {
        drawnTexts[it.outId] = state.text(it.outId)
      }
    }
  }

  private fun draw(operation: RcOperation) {
    when (operation) {
      is RcFloatExpression -> state.applyFloatExpression(operation)
      is RcIntegerExpression -> state.applyIntegerExpression(operation)
      is RcTimeAttribute -> state.applyTimeAttribute(operation)
      is RcMatrixVectorMath -> state.applyMatrixVectorMath(operation)
      // As the Compose draw pass runs a call (`RcComposePlayer` drawOperations): the arguments
      // into the parameters, then the body.
      is RcFloatFunctionCall -> {
        val (define, body) = functions.getValue(operation.functionId)
        define.parameterIds.zip(operation.arguments) { id, argument ->
          state.setFloat(id, state.resolve(argument))
        }
        body.forEach(::draw)
      }
      else -> state.applyTextOperation(operation)
    }
  }

  /**
   * The ids [operations] read before writing them: what Compose observes the draw read, and so
   * what, changed, draws it again.
   */
  private fun outsideReads(operations: List<RcOperation>): Set<Int> {
    val written = mutableSetOf<Int>()
    val reads = mutableSetOf<Int>()
    operations.forEach { operation ->
      reads += readIds(operation) - written
      written += writtenIds(operation)
    }
    return reads
  }

  private fun writtenIds(operation: RcOperation): List<Int> =
    when (operation) {
      is RcFloatExpression -> listOf(operation.id)
      is RcIntegerExpression -> listOf(operation.outId)
      is RcTextFromFloat -> listOf(operation.outId)
      is RcFloatFunctionCall -> {
        val (define, body) = functions.getValue(operation.functionId)
        define.parameterIds + body.flatMap(::writtenIds)
      }
      else -> emptyList()
    }

  private fun readIds(operation: RcOperation): List<Int> =
    when (operation) {
      is RcFloatExpression -> operation.expression.mapNotNull { it.referencedId }
      is RcIntegerExpression -> RcActionReplay.inputs(operation)
      is RcTextFromFloat -> listOfNotNull(operation.value.referencedId)
      is RcFloatFunctionCall -> {
        val (define, body) = functions.getValue(operation.functionId)
        body.flatMap(::readIds) - define.parameterIds.toSet()
      }
      else -> emptyList()
    }

  private fun valueOf(id: Int): Any? = Triple(state.float(id), state.integer(id), state.text(id))

  fun painted(numberId: Int): String? = state.text(textId(numberId))

  /** A draw's text of number [numberId] as its latest draw painted it. */
  fun paintedDrawn(numberId: Int): String? = drawnTexts[numberId + DRAWN_TEXT_ID_OFFSET]

  /** The text a tap that sends a draw's text of number [numberId] sends. */
  fun copiedDrawn(numberId: Int): String? = copiedText(numberId + DRAWN_TEXT_ID_OFFSET)

  /** The text a tap that sends number [numberId]'s text sends. */
  fun copied(numberId: Int): String? = copiedText(textId(numberId))

  /** The text a tap that sends text [textId] sends. */
  fun copiedText(textId: Int): String? {
    events.clear()
    state.executeTouch(
      RcTouchActionBlock(
        RcTouchActionType.UP,
        listOf(
          RcLinkedNode.Operation(
            RcHostNamedAction(ACTION_NAME_ID, RcHostNamedActionValue.TextValue(textId)),
          ),
        ),
      ),
    )
    val sent = events.single() as RcPlayerEvent.HostNamedAction
    return (sent.value as RcHostActionValue.TextValue).value
  }

  private fun textId(numberId: Int) = numberId + TEXT_ID_OFFSET
}

/**
 * A random document over [NUMBER_IDS] number ids: constants with fractions, float and integer
 * expressions (equal writes, self reads), themes, boxes with own operations and content, canvas
 * operations and conditionals, nested.
 */
private class GeneratedDocument(private val random: Random) {
  fun operations(): List<RcOperation> =
    (FIRST_NUMBER_ID until FIRST_NUMBER_ID + NUMBER_IDS).map {
      RcFloatConstant(it, RcFloatWord.literal(FRACTIONS.random(random)))
    } +
      RcIdList(LIST_ID, (FIRST_NUMBER_ID until FIRST_NUMBER_ID + NUMBER_IDS).toList()) +
      function(PARAMETER_ID, sumOf(numberId(), PARAMETER_ID, numberId())) +
      block(depth = 0)

  /** Canvas draws of flat operations, each with what it draws of a number. */
  fun draws(): List<List<RcOperation>> =
    List(random.nextInt(MAX_DRAWS + 1)) {
      List(random.nextInt(1, MAX_BLOCK_ITEMS)) {
        when (random.nextInt(5)) {
          0 -> literalExpression()
          1 -> sumExpression()
          2 -> integerExpression()
          3 ->
            RcFloatFunctionCall(FUNCTION_ID, listOf(RcFloatWord.literal(FRACTIONS.random(random))))
          else -> drawnText(numberId())
        }
      }
    }

  private fun block(depth: Int): List<RcOperation> =
    (0 until random.nextInt(1, MAX_BLOCK_ITEMS)).flatMap { item(depth) }

  private fun item(depth: Int): List<RcOperation> {
    val canNest = depth < MAX_DEPTH
    return when (random.nextInt(if (canNest) ITEM_KINDS else LEAF_ITEM_KINDS)) {
      0 -> listOf(RcTheme(THEMES.random(random)))
      1 -> listOf(integerExpression())
      2 -> listOf(literalExpression())
      3,
      4 -> listOf(sumExpression())
      5 -> listOf(RcTextLength(numberId(), numberId() + TEXT_ID_OFFSET))
      6 -> listOf(RcIdLookup(numberId(), LIST_ID, RcFloatWord.literal(random.nextInt(2).toFloat())))
      7 -> listOf(RcLayoutContent(CONTENT_ID)) + block(depth + 1) + CONTAINER_END
      8 -> listOf(RcNoArg(RcOpcodes.CANVAS_OPERATIONS)) + block(depth + 1) + CONTAINER_END
      9 ->
        listOf(
          RcConditionalOperations(
            RcConditionalOperations.EQUAL,
            RcFloatWord.literal(0f),
            RcFloatWord.literal(random.nextInt(2).toFloat()),
          ),
        ) + block(depth + 1) + CONTAINER_END
      else ->
        listOf(
          RcBoxLayout(BOX_ID, animationId = 0, horizontalPositioning = 0, verticalPositioning = 0),
        ) +
          block(depth + 1) +
          (if (random.nextBoolean()) {
            listOf(RcLayoutContent(CONTENT_ID)) + block(depth + 1) + CONTAINER_END
          } else {
            emptyList()
          }) +
          CONTAINER_END
    }
  }

  private fun integerExpression() =
    RcIntegerExpression(numberId(), mask = 0, values = listOf(random.nextInt(3)))

  private fun literalExpression() =
    RcFloatExpression(numberId(), listOf(RcFloatWord.literal(FRACTIONS.random(random))), null)

  /** `out = a + b`, where `a` may be `out` itself. */
  private fun sumExpression() =
    RcFloatExpression(
      numberId(),
      listOf(reference(numberId()), reference(numberId()), operator(ADD_OPERATOR)),
      null,
    )

  private fun numberId() = FIRST_NUMBER_ID + random.nextInt(NUMBER_IDS)
}

private const val ACTION_NAME = "ha"
private const val ACTION_NAME_ID = 1
private const val FIRST_NUMBER_ID = 60
private const val NUMBER_IDS = 5
private const val TEXT_ID_OFFSET = 100
private const val BOX_ID = 200
private const val CONTENT_ID = 201
private const val LIST_ID = 202
private const val COLOR_ID = 205
private const val KEY_TEXT_ID = 206
private const val MAPPED_ID = 207
private const val MAP_ID = 208
private const val IMAGE_ID = 209
private const val TIME_ID = 210
private const val MATRIX_ID = 211
private const val RED = 0xffff0000.toInt()
private const val KEY = "k"
private const val IMAGE_WIDTH = 3

private const val MATRIX_SIDE = 4

/** A 4 x 4 identity `MatrixConstant`, row by row: ones on the diagonal. */
private val IDENTITY_MATRIX =
  RcMatrixConstant(
    MATRIX_ID,
    type = 0,
    values =
      List(MATRIX_SIDE * MATRIX_SIDE) {
        RcFloatWord.literal(if (it % (MATRIX_SIDE + 1) == 0) 1f else 0f)
      },
  )
private const val FUNCTION_ID = 203
private const val PARAMETER_ID = 70
private const val DRAWN_TEXT_ID_OFFSET = 200
private const val MAX_DRAWS = 2

/** The generator's item kinds: the leaves first, then those that nest a block. */
private const val LEAF_ITEM_KINDS = 7
private const val ITEM_KINDS = 11

/** Frames the clock gate may skip a draw in, as one elsewhere in the document reads the clock. */
private const val GATED_FRAMES = 2
private const val GENERATOR_SEED = 1173
private const val GENERATED_DOCUMENTS = 2000
private const val MAX_DEPTH = 3
private const val MAX_BLOCK_ITEMS = 5

/** Enough frames for a chain of forward reads over every number id to settle. */
private const val FRAMES_TO_SETTLE = NUMBER_IDS + 1

/** Values whose integer view differs from them, and a negative zero. */
private val FRACTIONS = listOf(1.75f, -0.25f, 2f, -0f, 0.5f)
private val THEMES = listOf(RcTheme.UNSPECIFIED, RcTheme.LIGHT, RcTheme.DARK)
private val CONTAINER_END = RcNoArg(RcOpcodes.CONTAINER_END)

/** AndroidX AnimatedFloatExpression ADD and MUL. */
private const val ADD_OPERATOR = 1
private const val MUL_OPERATOR = 3

/** A float word that reads the value at [id]: a NaN whose payload is the id (`Utils.asNan`). */
private fun reference(id: Int) = RcFloatWord(0x7fc00000 or id)

/** The NaN-boxed word for AndroidX float operator [index]. */
private fun operator(index: Int) =
  RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + index)
