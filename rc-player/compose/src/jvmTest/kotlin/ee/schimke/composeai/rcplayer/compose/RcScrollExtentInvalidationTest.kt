package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.ExperimentalComposeRuntimeApi
import androidx.compose.runtime.RecomposeScope
import androidx.compose.runtime.Recomposer
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.tooling.CompositionObserver
import androidx.compose.runtime.tooling.CompositionObserverHandle
import androidx.compose.runtime.tooling.CompositionRegistrationObserver
import androidx.compose.runtime.tooling.ObservableComposition
import androidx.compose.runtime.tooling.observe
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.layout.layout
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcHostNames
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcScrollModifier
import ee.schimke.composeai.rcplayer.protocol.RcTextFromFloat
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcTouchExpression
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * A scroll's extents reach only their readers: none means no work, one means no whole-tree
 * recomposition. Resizing the player moves every scroll's viewport, as an animated card width
 * would.
 */
@OptIn(ExperimentalTestApi::class, ExperimentalComposeRuntimeApi::class)
class RcScrollExtentInvalidationTest {
  @Test
  fun aScrollNobodyReadsDoesNotRecomposeWhenItsViewportChanges() {
    val run = resize(document(scrolls = 1), WIDTHS)

    assertEquals(maximumAt(WIDTHS.last()), run.finalMaximum, "the published maximum")
    assertEquals(0, run.topLevelPasses, "top-level passes while the viewport changed")
    assertEquals(0, run.recomposedScopes, "player scopes recomposed\n${run.details}")
  }

  @Test
  fun manyScrollsNobodyReadsDoNotRecomposeWhileTheirViewportsAnimate() {
    val run = resize(document(scrolls = MANY), animation())

    assertEquals(maximumAt(animation().last()), run.finalMaximum, "the published maximum")
    assertEquals(0, run.topLevelPasses, "top-level passes while $MANY viewports animated")
    assertEquals(0, run.recomposedScopes, "player scopes recomposed\n${run.details}")
  }

  @Test
  fun aReaderOfTheMaximumShowsItAfterEachViewportChange() {
    val shown = mutableListOf<Float>()
    resize(document(scrolls = 1, reads = MAXIMUM), WIDTHS, settle = true) { shown += readout() }

    assertEquals(WIDTHS.map(::maximumAt), shown)
  }

  /**
   * Content that fits keeps the maximum at 0 while the viewport changes, and this player publishes
   * the content length as maximum plus viewport, so only the viewport moves the reader.
   */
  @Test
  fun aReaderOfTheContentLengthShowsItAfterEachViewportChangeWhileTheContentFits() {
    val shown = mutableListOf<Float>()
    resize(document(scrolls = 1, reads = CONTENT_LENGTH), FITTING_WIDTHS, settle = true) {
      shown += readout()
    }

    assertEquals(FITTING_WIDTHS.map(Int::toFloat), shown)
  }

  /**
   * The AndroidX shape: a scroll's own touch expression names its maximum (and a paged stop its
   * content length), but reads them live during a gesture, so it is not a reader.
   */
  @Test
  fun aScrollWhoseOnlyReaderIsItsOwnTouchExpressionDoesNotRecompose() {
    val run = resize(document(scrolls = MANY, touch = true), animation())

    assertEquals(maximumAt(animation().last()), run.finalMaximum, "the published maximum")
    assertEquals(0, run.topLevelPasses, "top-level passes while $MANY viewports animated")
    assertEquals(0, run.recomposedScopes, "player scopes recomposed\n${run.details}")
  }

  /** The declaration of a scroll's starting position writes it; it is not a reader. */
  @Test
  fun aScrollWithAStartingPositionNobodyReadsDoesNotRecompose() {
    val run = resize(document(scrolls = 1, startPosition = START_POSITION), WIDTHS)

    assertEquals(maximumAt(WIDTHS.last()), run.finalMaximum, "the published maximum")
    assertEquals(0, run.topLevelPasses, "top-level passes while the viewport changed")
  }

  /** With per-value invalidation off, a reader is still told, through the whole player. */
  @Test
  fun aReaderOfTheMaximumShowsItWithPerValueInvalidationOff() {
    val shown = mutableListOf<Float>()
    RcValueVersions.enabled = false
    try {
      resize(document(scrolls = 1, reads = MAXIMUM), WIDTHS, settle = true) { shown += readout() }
    } finally {
      RcValueVersions.enabled = true
    }

    assertEquals(WIDTHS.map(::maximumAt), shown)
  }

  /** A narrower range clamps the position, so a reader of the position alone is told too. */
  @Test
  fun aReaderOfThePositionShowsItClampedByEachNarrowerRange() {
    val shown = mutableListOf<Float>()
    val widths = listOf(START_POSITION_CLAMPED_WIDTH, MAX_WIDTH - CELL_PX)
    resize(
      document(scrolls = 1, reads = POSITION, startPosition = START_POSITION),
      widths,
      settle = true,
    ) {
      shown += readout()
    }

    assertEquals(widths.map(::maximumAt), shown)
  }

  /**
   * While the viewport animates, a frame recomposes the player's top level (which evaluates the
   * document's derived values, as for a host write) and the reader, never the tree: the scopes it
   * recomposes are as many beside [MANY] scrolls as beside one.
   */
  @Test
  fun anAnimatingViewportRecomposesAsManyScopesBesideManyScrollsAsBesideOne() {
    val one = resize(document(scrolls = 1, reads = MAXIMUM), animation())
    val many = resize(document(scrolls = MANY, reads = MAXIMUM), animation())

    assertTrue(one.topLevelPasses > 0, "the reader's maximum changed while the viewport animated")
    assertTrue(one.recomposedScopes > 0, "the counter saw the reader recompose")
    assertEquals(
      one.recomposedScopes,
      many.recomposedScopes,
      "player scopes recomposed beside 1 and $MANY scrolls\n${many.details}",
    )
  }

  /**
   * A scroll loads its extents as AndroidX's `loadFloat` (ScrollModifierOperation.java:285-286).
   */
  @Test
  fun aHostPinnedScrollExtentKeepsTheHostsValueAsItsViewportChanges() {
    val run = resizeWithHostScrollValues()

    for (variable in listOf(MAXIMUM_NAME, CONTENT_LENGTH_NAME)) {
      assertEquals(
        expected = HOST_SCROLL_VALUES.getValue(variable),
        actual = run.finalState?.float(ROW_IDS + SCROLL_VARIABLES.getValue(variable)),
        message = variable,
      )
    }
  }

  /**
   * The scroll owns its position, as AndroidX's ScrollModifier overrides it
   * (ScrollModifier.kt:125).
   */
  @Test
  fun aScrollTakesAHostPinnedPositionBack() {
    val run = resizeWithHostScrollValues()
    val positionId = ROW_IDS + POSITION

    assertTrue(
      run.finalState?.float(positionId) != HOST_SCROLL_VALUES.getValue(POSITION_NAME),
      "the host's position",
    )
    assertEquals(expected = false, actual = run.finalState?.isFloatOverridden(positionId))
  }

  private fun resizeWithHostScrollValues(): Run =
    resize(
      document = document(scrolls = 1, namesFirstScrollsVariables = true),
      widths = WIDTHS,
      hostValues = HOST_SCROLL_VALUES,
    )

  private class Run(
    /** The player's state once the last width has settled. */
    val finalState: RcPlayerState?,
    val topLevelPasses: Int,
    val recomposedScopes: Int,
    val details: String,
  ) {
    /** The first scroll's maximum offset once the last width has settled. */
    val finalMaximum: Float?
      get() = finalState?.float(ROW_IDS + MAXIMUM)
  }

  /**
   * Plays [document] at the first of [widths], then one frame at each of the others (or, to
   * [settle], until the size animation the player runs for a new width has ended), and counts what
   * those frames recomposed. [check] runs once the document settles and after each width.
   */
  private fun resize(
    document: RcDocument,
    widths: List<Int>,
    settle: Boolean = false,
    hostValues: Map<String, Float> = emptyMap(),
    check: SkikoComposeUiTest.() -> Unit = {},
  ): Run {
    var topLevelPasses = 0
    var playerState: RcPlayerState? = null
    val scopes = RecomposedScopes()
    runSkikoComposeUiTest(
      size = Size(MAX_WIDTH.toFloat(), HEIGHT.toFloat()),
      density = Density(1f),
    ) {
      val width = mutableIntStateOf(widths.first())
      setContent {
        RcComposePlayerResolved(
          prepared = remember { RcPreparedDocument(document) },
          // Read at measure time, so a new width lays the player out again without recomposing it.
          modifier =
            Modifier.layout { measurable, _ ->
              val placeable = measurable.measure(Constraints.fixed(width.intValue, HEIGHT))
              layout(placeable.width, placeable.height) { placeable.place(0, 0) }
            },
          theme = RcPlayerTheme.System.resolve(),
          namedValues =
            rememberRcNamedValues(
              *hostValues
                .map { (name, value) -> name to RcNamedValue.FloatValue(value) }
                .toTypedArray(),
            ),
          onEvent = {},
          typefaces = RcTypefaceLoader.Default,
          systemColors = { null },
          customComponents = RcCustomComponentRegistry.Empty,
          onStateChanged = {
            topLevelPasses += 1
            playerState = it
          },
        )
      }
      waitForIdle()
      check()
      mainClock.autoAdvance = false
      topLevelPasses = 0
      scopes.attach()
      try {
        for (next in widths.drop(1)) {
          width.intValue = next
          // Two frames: the one that lays the new width out, and the one after it that the extent
          // the layout published can schedule.
          if (settle) mainClock.advanceTimeBy(SETTLE_MILLIS)
          else {
            mainClock.advanceTimeByFrame()
            mainClock.advanceTimeByFrame()
          }
          check()
        }
        // Counted through the end of the size animation, so a late pass or scope is seen too.
        mainClock.advanceTimeBy(SETTLE_MILLIS)
      } finally {
        scopes.close()
      }
    }
    return Run(
      playerState,
      topLevelPasses,
      scopes.recomposed,
      scopes.details.joinToString("\n"),
    )
  }

  /** The number the reader shows, from its text's semantics. */
  private fun SkikoComposeUiTest.readout(): Float =
    onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsProperties.Text), useUnmergedTree = true)
      .fetchSemanticsNodes()
      .flatMap { node -> node.config.getOrNull(SemanticsProperties.Text).orEmpty() }
      .single()
      .text
      .trim()
      .toFloat()

  /** The maximum offset of a scroll [width] wide. */
  private fun maximumAt(width: Int): Float = (CONTENT_PX - width).coerceAtLeast(0).toFloat()

  /** A width per frame, as a host animating the card's width would hand the player. */
  private fun animation(): List<Int> = (0..FRAMES).map { MIN_WIDTH + it * WIDTH_STEP }

  /**
   * [scrolls] full-width scroll rows; a text shows the first one's [reads] variable, if given, and
   * a host can write the first one's [SCROLL_VARIABLES] by name when [namesFirstScrollsVariables].
   */
  private fun document(
    scrolls: Int,
    reads: Int? = null,
    touch: Boolean = false,
    startPosition: Float? = null,
    namesFirstScrollsVariables: Boolean = false,
  ): RcDocument {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    fun row(index: Int): List<RcOperation> {
      val base = ROW_IDS + index * ROW_ID_STRIDE
      val cells =
        (0 until CELLS).flatMap { cell ->
          listOf(
            RcCanvasLayout(base + CELL_IDS + cell, -1),
            RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(CELL_PX.toFloat())),
            RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(ROW_PX.toFloat())),
            RcBackgroundModifier(
              flags = 0,
              colorId = 0,
              reserved1 = 0,
              reserved2 = 0,
              red = RcFloatWord.literal(cell / CELLS.toFloat()),
              green = RcFloatWord.literal(0f),
              blue = RcFloatWord.literal(1f),
              alpha = RcFloatWord.literal(1f),
              shapeType = RcBackgroundModifier.SHAPE_RECTANGLE,
            ),
            end,
          )
        }
      return listOf(
        RcRowLayout(base, -1, 1, 4, RcFloatWord.literal(0f)),
        RcWidthModifier(RcDimensionType.FILL, RcFloatWord.literal(1f)),
        RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(ROW_PX.toFloat())),
        RcScrollModifier(
          RcScrollModifier.HORIZONTAL,
          reference(base + POSITION),
          reference(base + MAXIMUM),
          reference(base + CONTENT_LENGTH),
        ),
      ) +
        (if (touch) listOf(pagedTouch(base)) else emptyList()) +
        // Closes the scroll modifier, which links its children (a touch expression) like a
        // container.
        listOf(end, RcLayoutContent(base + 1)) +
        cells +
        listOf(end, end)
    }
    val scrollNames: List<RcOperation> =
      if (namesFirstScrollsVariables) {
        SCROLL_VARIABLES.map { (name, variable) ->
          RcNamedVariable(
            id = ROW_IDS + variable,
            type = RcNamedVariable.FLOAT_TYPE,
            name = RcHostNames.userName(name),
          )
        }
      } else emptyList()
    val readerText: List<RcOperation> =
      scrollNames +
        listOfNotNull(
          startPosition?.let { RcFloatConstant(ROW_IDS + POSITION, RcFloatWord.literal(it)) },
          reads?.let { RcTextFromFloat(READER_TEXT_ID, reference(ROW_IDS + it), 4, 0, 0) },
        )
    val readerComponent: List<RcOperation> =
      if (reads != null) {
        listOf(
          RcTextLayout(
            componentId = READER_ID,
            animationId = -1,
            textId = READER_TEXT_ID,
            color = 0xff000000.toInt(),
            fontSize = RcFloatWord.literal(READER_FONT_SIZE),
            fontStyle = 0,
            fontWeight = RcFloatWord.literal(READER_FONT_WEIGHT),
            fontFamilyId = -1,
            textAlignAndFlags = RcTextLayout.ALIGN_LEFT,
            overflow = RcTextLayout.OVERFLOW_CLIP,
            maxLines = 1,
          ),
          end,
        )
      } else emptyList()
    return RcDocument(
      RcHeader(RcVersion(1, 0, 0), legacyWidth = MAX_WIDTH, legacyHeight = HEIGHT, modern = false),
      readerText +
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcColumnLayout(3, -1, 1, 1, RcFloatWord.literal(0f)),
          RcWidthModifier(RcDimensionType.FILL, RcFloatWord.literal(1f)),
          RcHeightModifier(RcDimensionType.FILL, RcFloatWord.literal(1f)),
          RcLayoutContent(4),
        ) +
        readerComponent +
        (0 until scrolls).flatMap(::row) +
        listOf(end, end, end, end),
    )
  }

  /** A paged stop over the scroll's own maximum and content length, as AndroidX writes one. */
  private fun pagedTouch(base: Int) =
    RcTouchExpression(
      id = base + POSITION,
      defaultValue = RcFloatWord.literal(0f),
      min = RcFloatWord.literal(0f),
      max = reference(base + MAXIMUM),
      velocityId = RcFloatWord.literal(Float.NaN),
      touchEffects = 0,
      expression = listOf(reference(base + POSITION)),
      stopMode = RcTouchExpression.STOP_NOTCHES_EVEN,
      stopSpec = listOf(RcFloatWord.literal(CELLS.toFloat()), reference(base + CONTENT_LENGTH)),
      easingSpec = emptyList(),
    )

  private fun reference(id: Int) = RcFloatWord(NAN_REFERENCE or id)

  /** Counts the player's scopes that compose after [attach]. */
  private class RecomposedScopes : CompositionObserver {
    private val handles = mutableListOf<CompositionObserverHandle>()
    var recomposed = 0
    /** Where the first [MAX_DETAILS] of them are, for a failure message. */
    val details = mutableListOf<String>()

    fun attach() {
      Recomposer.runningRecomposers.value.forEach { info ->
        info
          .observe(
            object : CompositionRegistrationObserver {
              override fun onCompositionRegistered(composition: ObservableComposition) {
                handles += composition.setObserver(this@RecomposedScopes)
              }

              override fun onCompositionUnregistered(composition: ObservableComposition) {}
            },
          )
          ?.let(handles::add)
      }
    }

    fun close() = handles.forEach { it.dispose() }

    override fun onScopeEnter(scope: RecomposeScope) {
      val player =
        Throwable().stackTrace.filter {
          it.className.startsWith(PLAYER) && !it.className.startsWith(TEST)
        }
      if (player.isEmpty()) return
      recomposed++
      if (details.size < MAX_DETAILS) {
        details +=
          player.take(2).joinToString(" < ") {
            it.className.substringAfterLast('.') + "." + it.methodName + ":" + it.lineNumber
          }
      }
    }

    override fun onBeginComposition(composition: ObservableComposition) {}

    override fun onEndComposition(composition: ObservableComposition) {}

    override fun onReadInScope(scope: RecomposeScope, value: Any) {}

    override fun onScopeExit(scope: RecomposeScope) {}

    override fun onScopeInvalidated(scope: RecomposeScope, value: Any?) {}

    override fun onScopeDisposed(scope: RecomposeScope) {}
  }

  private companion object {
    const val PLAYER = "ee.schimke.composeai.rcplayer."
    val TEST: String = RcScrollExtentInvalidationTest::class.java.name
    const val MAX_DETAILS = 20

    const val MAX_WIDTH = 400
    const val MIN_WIDTH = 100
    const val WIDTH_STEP = 2
    const val HEIGHT = 400
    const val CELLS = 5
    const val CELL_PX = 60
    const val CONTENT_PX = CELLS * CELL_PX
    /** Past a 120 px scroll's maximum offset (180), so the first frame clamps it. */
    const val START_POSITION = 200f
    const val START_POSITION_CLAMPED_WIDTH = 120
    const val ROW_PX = 20
    const val FRAMES = 30
    const val SETTLE_MILLIS = 2_000L
    const val MANY = 12
    val WIDTHS = listOf(120, 150, 180, 240)
    /** Wider than the content, so the maximum stays 0. */
    val FITTING_WIDTHS = listOf(320, 360, 400)

    const val READER_ID = 5
    const val READER_FONT_SIZE = 12f
    /** A regular weight. */
    const val READER_FONT_WEIGHT = 400f
    /** The quiet NaN whose payload names a variable, as AndroidX `Utils.asNan` boxes it. */
    const val NAN_REFERENCE = 0x7fc00000
    const val READER_TEXT_ID = 60
    const val ROW_IDS = 100
    const val ROW_ID_STRIDE = 100
    const val CELL_IDS = 10
    const val POSITION = 41
    const val MAXIMUM = 42
    const val CONTENT_LENGTH = 43

    /** A scroll's variables by the name a host writes them with. */
    val SCROLL_VARIABLES =
      mapOf(
        POSITION_NAME to POSITION,
        MAXIMUM_NAME to MAXIMUM,
        CONTENT_LENGTH_NAME to CONTENT_LENGTH,
      )
    const val POSITION_NAME = "position"
    const val MAXIMUM_NAME = "maximum"
    const val CONTENT_LENGTH_NAME = "contentLength"

    /**
     * Values no layout of this document produces, one per scroll variable; the position is past the
     * content, so the scroll it drives clamps it and its own write would differ.
     */
    val HOST_SCROLL_VALUES =
      mapOf(
        POSITION_NAME to 2f * CONTENT_PX,
        MAXIMUM_NAME to HOST_MAXIMUM,
        CONTENT_LENGTH_NAME to HOST_CONTENT_LENGTH,
      )
    const val HOST_MAXIMUM = 13f
    const val HOST_CONTENT_LENGTH = 17f
  }
}
