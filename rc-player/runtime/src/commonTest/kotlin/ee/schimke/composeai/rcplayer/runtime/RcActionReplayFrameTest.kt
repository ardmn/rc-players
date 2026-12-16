package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcConditionalOperations
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedActionValue
import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextFromFloat
import ee.schimke.composeai.rcplayer.protocol.RcTheme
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
      val operations = GeneratedDocument(random).operations()
      val theme = THEMES.random(random)
      val player = FramePlayer(operations, theme)

      repeat(FRAMES_TO_SETTLE) { player.frame() }
      val painted = (FIRST_NUMBER_ID until FIRST_NUMBER_ID + NUMBER_IDS).map { player.painted(it) }
      val copied = (FIRST_NUMBER_ID until FIRST_NUMBER_ID + NUMBER_IDS).map { player.copied(it) }

      assertEquals(painted, copied, "document $index, theme $theme: $operations")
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
}

/** `id = input + 1`. */
private fun plusOne(id: Int, inputId: Int) =
  RcFloatExpression(
    id,
    listOf(reference(inputId), RcFloatWord.literal(1f), operator(ADD_OPERATOR)),
    null,
  )

/**
 * A player over [numbers] plus a whole-number text of each number id, framed by the state walk the
 * Compose player runs each frame.
 */
private class FramePlayer(
  numbers: List<RcOperation>,
  val requestedTheme: Int = RcTheme.UNSPECIFIED,
  afterTexts: List<RcOperation> = emptyList(),
) {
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
        afterTexts,
    )
  val state = RcPlayerState(document, eventSink = events::add)
  private val linked = RcDocumentLinker.link(document).operations

  fun frame() {
    state.beginFrame()
    state.applyLayoutContentStateOperations(linked, requestedTheme)
  }

  fun painted(numberId: Int): String? = state.text(textId(numberId))

  /** The text a tap that sends number [numberId]'s text sends. */
  fun copied(numberId: Int): String? = copiedText(textId(numberId))

  /** The text a tap that sends text [textId] sends. */
  private fun copiedText(textId: Int): String? {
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
    } + block(depth = 0)

  private fun block(depth: Int): List<RcOperation> =
    (0 until random.nextInt(1, MAX_BLOCK_ITEMS)).flatMap { item(depth) }

  private fun item(depth: Int): List<RcOperation> {
    val canNest = depth < MAX_DEPTH
    return when (random.nextInt(if (canNest) 9 else 5)) {
      0 -> listOf(RcTheme(THEMES.random(random)))
      1 -> listOf(RcIntegerExpression(numberId(), mask = 0, values = listOf(random.nextInt(3))))
      2 -> listOf(literalExpression())
      3,
      4 -> listOf(sumExpression())
      5 -> listOf(RcLayoutContent(CONTENT_ID)) + block(depth + 1) + CONTAINER_END
      6 -> listOf(RcNoArg(RcOpcodes.CANVAS_OPERATIONS)) + block(depth + 1) + CONTAINER_END
      7 ->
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
