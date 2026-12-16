package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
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
import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextFromFloat
import ee.schimke.composeai.rcplayer.protocol.RcTextLength
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.protocol.RcTheme
import ee.schimke.composeai.rcplayer.protocol.RcValueStringChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.random.Random
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

/**
 * An action's copied text against what the frame painted: the text as its op last computed it, as
 * AndroidX copies the stored text (`ValueStringChangeActionOperation.java:91`).
 */
class RcActionCopiedTextTest {
  @Test
  fun aTapCopiesTheTextTheFrameJustPaintedForGeneratedDocuments() {
    val random = Random(GENERATOR_SEED)
    repeat(GENERATED_DOCUMENTS) { index ->
      val generated = GeneratedDocument(random)
      val operations = generated.operations()
      val draws = generated.draws()
      val theme = THEMES.random(random)
      val player = FramePlayer(operations, theme, draws = draws)

      player.frame()
      val events = List(EVENTS_AFTER_FIRST_FRAME) { CopiedTextEvent.entries.random(random) }
      events.forEach { event ->
        when (event) {
          CopiedTextEvent.FRAME -> player.frame()
          CopiedTextEvent.GATED_FRAME -> player.frame(gateClockDraws = true)
          CopiedTextEvent.HOST_WRITE ->
            player.state.setFloat(generated.numberId(), FRACTIONS.random(random))
          CopiedTextEvent.REFUSED_FRAME -> player.refusedFrame()
          CopiedTextEvent.VERSION_IN_PLACE -> player.absorb(generated.withNewConstants(operations))
          CopiedTextEvent.DRAW_LEAVES ->
            if (draws.isNotEmpty()) player.leave(drawIndex = random.nextInt(draws.size))
        }
      }
      val painted = numberIds.map { player.painted(it) } + numberIds.map { player.paintedDrawn(it) }
      val copied =
        numberIds.map { player.copied(it) } +
          numberIds.map { if (player.paintedDrawn(it) == null) null else player.copiedDrawn(it) }

      assertEquals(
        painted,
        copied,
        "document $index, theme $theme, events $events: $operations, draws $draws",
      )
    }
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
  fun aTapSendsWhatACanvasThatLeftTheScreenLastDrew() {
    // As AndroidX keeps the last computed text: the canvas drew its text, then stopped drawing.
    val countId = FIRST_NUMBER_ID
    val player =
      FramePlayer(
        listOf(RcTextData(countId + DRAWN_TEXT_ID_OFFSET, "base")),
        draws = listOf(listOf(drawnText(countId))),
      )
    player.frame()
    val painted = player.paintedDrawn(countId)
    player.leave(drawIndex = 0)
    player.frame()

    assertEquals(painted, player.copiedDrawn(countId))
  }

  @Test
  fun aTapCopiesTheTextADataMapLookupInASkippedCanvasLastDrew() {
    // Codex r8: a string lookup is a computed text too; the gate skips its canvas.
    val drawnId = FIRST_NUMBER_ID + DRAWN_TEXT_ID_OFFSET
    val mapped = "mapped"
    val player =
      FramePlayer(
        listOf(
          RcTextData(KEY_TEXT_ID, KEY),
          RcTextData(MAPPED_TEXT_ID, mapped),
          RcIdMap(MAP_ID, listOf(RcDataMapEntry(KEY, RcIdMap.TYPE_STRING, MAPPED_TEXT_ID))),
        ),
        draws = listOf(listOf(RcDataMapLookup(drawnId, MAP_ID, KEY_TEXT_ID))),
      )
    player.frame()
    player.frame(gateClockDraws = true)

    assertEquals(mapped, player.copiedDrawn(FIRST_NUMBER_ID))
  }

  @Test
  fun aTapCopiesATextWrittenOverWhatTheFrameComputed() {
    // AndroidX stores a write over the computed text, and a copy reads the store.
    val player = FramePlayer(emptyList())
    player.frame()
    val written = "written"

    player.state.setText(FIRST_NUMBER_ID + TEXT_ID_OFFSET, written)

    assertEquals(written, player.copied(FIRST_NUMBER_ID))
  }

  @Test
  fun aTapCopiesTheFramesTextUntilTheNextFrameComputesItAgain() {
    // AndroidX copies the stored text (ValueStringChangeActionOperation.java:91): a host write
    // reaches a copy once a frame has formatted it.
    val countId = FIRST_NUMBER_ID
    val (initialCount, writtenCount) = Pair(3f, 7f)
    val player = FramePlayer(listOf(RcFloatConstant(countId, RcFloatWord.literal(initialCount))))
    player.frame()

    player.state.setFloat(countId, writtenCount)
    val beforeFrame = player.copied(countId)
    player.frame()
    val afterFrame = player.copied(countId)

    assertEquals("$initialCount", beforeFrame)
    assertEquals("$writtenCount", afterFrame)
  }

  @Test
  fun aTapAfterAVersionTakenInPlaceCopiesWhatTheUnchangedCanvasLastDrew() {
    // Codex r9 P1: the version changes another value; the canvas is not drawn again.
    val countId = FIRST_NUMBER_ID
    val otherId = FIRST_NUMBER_ID + 1
    val count = 3f
    fun numbers(other: Float) =
      listOf(
        RcFloatConstant(countId, RcFloatWord.literal(count)),
        RcFloatConstant(otherId, RcFloatWord.literal(other)),
      )
    val player = FramePlayer(numbers(other = 0f), draws = listOf(listOf(drawnText(countId))))
    player.frame()

    player.absorb(numbers(other = 1f))

    assertEquals(player.paintedDrawn(countId), player.copiedDrawn(countId))
  }

  @Test
  fun aVersionThatReplacesAComputedTextsDeclarationCopiesTheNewDeclaration() {
    val countId = FIRST_NUMBER_ID
    val drawnId = countId + DRAWN_TEXT_ID_OFFSET
    val replaced = "replaced"
    val player =
      FramePlayer(
        listOf(RcTextData(drawnId, "declared")),
        draws = listOf(listOf(drawnText(countId))),
      )
    player.frame()

    player.absorb(listOf(RcTextData(drawnId, replaced)))

    assertEquals(replaced, player.copiedDrawn(countId))
  }

  @Test
  fun aTapAfterARefusedFrameCopiesWhatTheLastFrameThatSucceededComputed() {
    val countId = FIRST_NUMBER_ID
    val (count, refusedCount) = Pair(3f, 7f)
    val player =
      FramePlayer(
        listOf(RcFloatConstant(countId, RcFloatWord.literal(count))),
        draws = listOf(listOf(drawnText(countId))),
      )
    player.frame()
    player.state.setFloat(countId, refusedCount)

    player.refusedFrame()

    assertEquals("$count", player.copied(countId))
    assertEquals(player.paintedDrawn(countId), player.copiedDrawn(countId))
  }

  @Test
  fun aTapAfterARefusedFirstFrameComputesTheTextAgainAsMainDoes() {
    // Until a frame computes a text, an action keeps main's path; AndroidX's load-pass value is a
    // separate task.
    val countId = FIRST_NUMBER_ID
    val (count, refusedCount) = Pair(3f, 7f)
    val player =
      FramePlayer(
        listOf(
          RcFloatConstant(countId, RcFloatWord.literal(count)),
          RcTextData(countId + DRAWN_TEXT_ID_OFFSET, "declared"),
        ),
        draws = listOf(listOf(drawnText(countId))),
      )
    player.state.setFloat(countId, refusedCount)

    player.refusedFrame()

    assertEquals("$refusedCount", player.copiedDrawn(countId))
  }

  @Test
  fun aSecondTapBeforeTheFirstFrameComputesTheTextFromAWriteBetweenTheTaps() {
    // As on main: what a tap computes is no frame's text, so the next tap computes it again.
    val countId = FIRST_NUMBER_ID
    val (count, writtenCount) = Pair(3f, 7f)
    val player = FramePlayer(listOf(RcFloatConstant(countId, RcFloatWord.literal(count))))
    player.copied(countId)

    player.state.setFloat(countId, writtenCount)

    assertEquals("$writtenCount", player.copied(countId))
  }

  @Test
  fun aRedeclaredTextCopiesItsNewDeclarationOverWhatTheLastFrameComputed() {
    // Codex r10 P2 4: redeclare and absorb replace a declaration alike.
    val countId = FIRST_NUMBER_ID
    val drawnId = countId + DRAWN_TEXT_ID_OFFSET
    val replaced = "replaced"
    val player =
      FramePlayer(
        listOf(RcTextData(drawnId, "declared")),
        draws = listOf(listOf(drawnText(countId))),
      )
    player.frame()

    player.state.redeclare(listOf(RcTextData(drawnId, replaced)))

    assertEquals(replaced, player.copiedDrawn(countId))
  }

  @Test
  fun aFrameRefusedInsideAFrameThatSucceedsLeavesTheTextsBeforeIt() {
    val countId = FIRST_NUMBER_ID
    val (count, refusedCount) = Pair(3f, 7f)
    val player = FramePlayer(listOf(RcFloatConstant(countId, RcFloatWord.literal(count))))
    player.frame()

    player.state.runFrame {
      assertFailsWith<IllegalArgumentException> {
        player.state.runFrame {
          player.state.setFloat(countId, refusedCount)
          player.state.applyTextOperation(numberText(countId))
          throw IllegalArgumentException("refused")
        }
      }
    }

    assertEquals("$count", player.copied(countId))
  }

  @Test
  fun aFrameThatSucceedsInsideARefusedFrameIsRefusedWithIt() {
    val countId = FIRST_NUMBER_ID
    val (count, refusedCount) = Pair(3f, 7f)
    val player = FramePlayer(listOf(RcFloatConstant(countId, RcFloatWord.literal(count))))
    player.frame()

    assertFailsWith<IllegalArgumentException> {
      player.state.runFrame {
        player.state.runFrame {
          player.state.setFloat(countId, refusedCount)
          player.state.applyTextOperation(numberText(countId))
        }
        throw IllegalArgumentException("refused")
      }
    }

    assertEquals("$count", player.copied(countId))
  }

  @Test
  fun aFrameAroundARefusedFrameReadsTheTextsBeforeTheRefusedOne() {
    // Codex r11 P2 1 (Nested.kt): the outer frame's merge read the refused "7".
    val countId = FIRST_NUMBER_ID
    val (count, refusedCount) = Pair(3f, 7f)
    val player =
      FramePlayer(
        listOf(
          RcFloatConstant(countId, RcFloatWord.literal(count)),
          RcTextData(SUFFIX_TEXT_ID, SUFFIX),
        ),
      )
    player.state.applyTextOperation(numberText(countId))

    player.state.runFrame {
      assertFailsWith<IllegalArgumentException> {
        player.state.runFrame {
          player.state.setFloat(countId, refusedCount)
          player.state.applyTextOperation(numberText(countId))
          throw IllegalArgumentException("refused")
        }
      }
      player.state.applyTextOperation(
        RcTextMerge(MERGED_TEXT_ID, countId + TEXT_ID_OFFSET, SUFFIX_TEXT_ID),
      )
    }

    assertEquals("$count$SUFFIX", player.state.text(MERGED_TEXT_ID))
  }

  @Test
  fun aTapAfterARefusedFrameCopiesTheTextTheHostWroteOverIt() {
    // Codex r11 P2 1 (Nested.kt): the refused frame's "9" replaced the host's text.
    val countId = FIRST_NUMBER_ID
    val (count, refusedCount) = Pair(3f, 9f)
    val written = "host"
    val player = FramePlayer(listOf(RcFloatConstant(countId, RcFloatWord.literal(count))))
    player.frame()
    player.state.setText(countId + TEXT_ID_OFFSET, written)

    assertFailsWith<IllegalArgumentException> {
      player.state.runFrame {
        player.state.setFloat(countId, refusedCount)
        player.state.applyTextOperation(numberText(countId))
        throw IllegalArgumentException("refused")
      }
    }

    assertEquals(written, player.copied(countId))
  }

  @Test
  fun aRefusedFrameLeavesNoTextItsRunActionWrote() {
    // Codex r11 P2 2 (chain.rc), in the Kotlin player: the refused write reached the next copy.
    val countId = FIRST_NUMBER_ID
    val (count, refusedCount) = Pair(3f, 7f)
    val declared = "old"
    val player =
      FramePlayer(
        listOf(
          RcFloatConstant(countId, RcFloatWord.literal(count)),
          RcTextData(RUN_ACTION_TARGET_ID, declared),
        ),
      )
    player.frame()

    assertFailsWith<IllegalArgumentException> {
      player.state.runFrame {
        player.state.setFloat(countId, refusedCount)
        player.state.applyTextOperation(numberText(countId))
        player.state.executeRunAction(
          listOf(
            RcLinkedNode.Operation(
              RcValueStringChangeAction(RUN_ACTION_TARGET_ID, countId + TEXT_ID_OFFSET),
            ),
          ),
        )
        throw IllegalArgumentException("refused")
      }
    }

    assertEquals(declared, player.copiedText(RUN_ACTION_TARGET_ID))
  }

  @Test
  fun aVersionThatDropsAStringLookupNeedsAStateOfItsOwn() {
    // Codex r10 P2 5: taken in place, the dropped lookup's text stayed for an action.
    val drawnId = FIRST_NUMBER_ID + DRAWN_TEXT_ID_OFFSET
    val lookup = RcDataMapLookup(drawnId, MAP_ID, KEY_TEXT_ID)
    val declarations =
      listOf(
        RcTextData(drawnId, "stored"),
        RcTextData(KEY_TEXT_ID, KEY),
        RcTextData(MAPPED_TEXT_ID, "mapped"),
        RcIdMap(MAP_ID, listOf(RcDataMapEntry(KEY, RcIdMap.TYPE_STRING, MAPPED_TEXT_ID))),
      )
    fun seed(operations: List<RcOperation>) =
      RcPlayerStateSeed(RcDocument(RcHeader(RcVersion(1, 0, 0)), operations))
    val state = RcPlayerState(seed(declarations + lookup))

    val takenInPlace = state.absorb(seed(declarations))

    assertEquals(false, takenInPlace)
  }
}

/** The whole-number text of number [numberId] the state walk formats. */
private fun numberText(numberId: Int) =
  RcTextFromFloat(
    numberId + TEXT_ID_OFFSET,
    reference(numberId),
    digitsBefore = 255,
    digitsAfter = 2,
    flags = 517,
  )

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
  private val draws: List<List<RcOperation>> = emptyList(),
) {
  /** The state-walk texts of each number as the last frame that succeeded painted them. */
  private var shownTexts = emptyMap<Int, String?>()

  /** What each draw read when it last ran, and so what a change to would draw it again. */
  private val drawnReads = mutableMapOf<Int, Map<Int, Any?>>()

  /** The texts each draw drew when it last ran: a draw the gate skips still shows them. */
  private val drawnTexts = mutableMapOf<Int, String?>()

  private val events = mutableListOf<RcPlayerEvent>()

  private fun documentOf(numbers: List<RcOperation>) =
    RcDocument(
      RcHeader(RcVersion(1, 0, 0)),
      listOf(RcTextData(ACTION_NAME_ID, ACTION_NAME)) +
        (FIRST_NUMBER_ID until FIRST_NUMBER_ID + NUMBER_IDS).map {
          RcFloatConstant(it, RcFloatWord.literal(0f))
        } +
        numbers +
        // The texts read in no theme, whatever the numbers left open.
        RcTheme(RcTheme.UNSPECIFIED) +
        numberIds.map(::numberText) +
        draws.flatMap { listOf(drawingBox()) + it + CONTAINER_END },
    )

  private val document = documentOf(numbers)
  val state = RcPlayerState(RcPlayerStateSeed(document), eventSink = events::add)

  /** Each function's definition and flat body, as [function] writes them. */
  private val functions =
    numbers.indices
      .filter { numbers[it] is RcFloatFunctionDefine }
      .associate { start ->
        val define = numbers[start] as RcFloatFunctionDefine
        define.id to Pair(define, numbers.drop(start + 1).takeWhile { it != CONTAINER_END })
      }
  private val linked = RcDocumentLinker.link(document).operations

  /** The draws that left the composition. */
  private val leftDraws = mutableSetOf<Int>()

  fun leave(drawIndex: Int) {
    leftDraws += drawIndex
  }

  /** A later version of the document with other [numbers] that the state takes in place. */
  fun absorb(numbers: List<RcOperation>) {
    check(state.absorb(RcPlayerStateSeed(documentOf(numbers))))
  }

  fun frame(gateClockDraws: Boolean = false) {
    val painted = paint(gateClockDraws)
    drawnReads += painted.reads
    drawnTexts += painted.texts
    shownTexts = numberIds.associateWith { state.text(textId(it)) }
  }

  /** A frame the host refuses once it is painted, as a snapshot it cannot show. */
  fun refusedFrame() {
    assertFailsWith<IllegalArgumentException> {
      state.runFrame {
        paint(gateClockDraws = false)
        throw IllegalArgumentException("refused")
      }
    }
  }

  /** What one frame's draws read and drew, which only a frame that succeeds keeps. */
  private class PaintedFrame(val reads: Map<Int, Map<Int, Any?>>, val texts: Map<Int, String?>)

  private fun paint(gateClockDraws: Boolean): PaintedFrame {
    state.beginFrame()
    state.applyLayoutContentStateOperations(linked, requestedTheme)
    val reads = mutableMapOf<Int, Map<Int, Any?>>()
    val texts = mutableMapOf<Int, String?>()
    draws.forEachIndexed { index, operations ->
      if (index in leftDraws) return@forEachIndexed
      val drawReads = outsideReads(operations).associateWith(::valueOf)
      if (gateClockDraws && drawnReads[index] == drawReads) return@forEachIndexed
      operations.forEach(::draw)
      reads[index] = drawReads
      operations.filterIsInstance<RcTextFromFloat>().forEach {
        texts[it.outId] = state.text(it.outId)
      }
    }
    return PaintedFrame(reads, texts)
  }

  private fun draw(operation: RcOperation) {
    when (operation) {
      is RcFloatExpression -> state.applyFloatExpression(operation)
      is RcIntegerExpression -> state.applyIntegerExpression(operation)
      // As the Compose draw pass runs a call (`RcComposePlayer` drawOperations): the arguments
      // into the parameters, then the body.
      is RcFloatFunctionCall -> {
        val (define, body) = functions.getValue(operation.functionId)
        define.parameterIds.zip(operation.arguments) { id, argument ->
          state.setFloat(id, state.resolve(argument))
        }
        body.forEach(::draw)
      }
      is RcDataMapLookup -> state.applyDataOperation(operation)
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
      // The generator's integer expressions are literals.
      is RcIntegerExpression -> emptyList()
      is RcTextFromFloat -> listOfNotNull(operation.value.referencedId)
      is RcFloatFunctionCall -> {
        val (define, body) = functions.getValue(operation.functionId)
        body.flatMap(::readIds) - define.parameterIds.toSet()
      }
      else -> emptyList()
    }

  private fun valueOf(id: Int): Any? = Triple(state.float(id), state.integer(id), state.text(id))

  fun painted(numberId: Int): String? = shownTexts[numberId]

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

private val numberIds = FIRST_NUMBER_ID until FIRST_NUMBER_ID + NUMBER_IDS

/** What happens to a player between its frames, in the generated sequences. */
private enum class CopiedTextEvent {
  FRAME,
  GATED_FRAME,
  HOST_WRITE,
  REFUSED_FRAME,
  VERSION_IN_PLACE,
  DRAW_LEAVES,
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

  fun numberId() = FIRST_NUMBER_ID + random.nextInt(NUMBER_IDS)

  /** [operations] with each number constant at another value: a version taken in place. */
  fun withNewConstants(operations: List<RcOperation>): List<RcOperation> = operations.map {
    if (it is RcFloatConstant) RcFloatConstant(it.id, RcFloatWord.literal(FRACTIONS.random(random)))
    else it
  }
}

private const val ACTION_NAME = "ha"
private const val ACTION_NAME_ID = 1
private const val FIRST_NUMBER_ID = 60
private const val NUMBER_IDS = 5
private const val TEXT_ID_OFFSET = 100
private const val BOX_ID = 200
private const val CONTENT_ID = 201
private const val LIST_ID = 202

private const val FUNCTION_ID = 203
private const val KEY_TEXT_ID = 206
private const val MAPPED_TEXT_ID = 207
private const val MAP_ID = 208
private const val KEY = "k"
private const val SUFFIX_TEXT_ID = 209
private const val MERGED_TEXT_ID = 210
private const val SUFFIX = "k"
private const val RUN_ACTION_TARGET_ID = 211
private const val PARAMETER_ID = 70
private const val DRAWN_TEXT_ID_OFFSET = 200
private const val MAX_DRAWS = 2

/** The generator's item kinds: the leaves first, then those that nest a block. */
private const val LEAF_ITEM_KINDS = 7
private const val ITEM_KINDS = 11

/**
 * Events after the first frame, enough for each kind to follow each other kind; before it an action
 * computes the text again, as on main.
 */
private const val EVENTS_AFTER_FIRST_FRAME = 10
private const val GENERATOR_SEED = 1173
private const val GENERATED_DOCUMENTS = 2000
private const val MAX_DEPTH = 3
private const val MAX_BLOCK_ITEMS = 5

/** Values whose integer view differs from them, and a negative zero. */
private val FRACTIONS = listOf(1.75f, -0.25f, 2f, -0f, 0.5f)
private val THEMES = listOf(RcTheme.UNSPECIFIED, RcTheme.LIGHT, RcTheme.DARK)
private val CONTAINER_END = RcNoArg(RcOpcodes.CONTAINER_END)

/** AndroidX AnimatedFloatExpression ADD. */
private const val ADD_OPERATOR = 1

/** A float word that reads the value at [id]: a NaN whose payload is the id (`Utils.asNan`). */
private fun reference(id: Int) = RcFloatWord(0x7fc00000 or id)

/** The NaN-boxed word for AndroidX float operator [index]. */
private fun operator(index: Int) =
  RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + index)
