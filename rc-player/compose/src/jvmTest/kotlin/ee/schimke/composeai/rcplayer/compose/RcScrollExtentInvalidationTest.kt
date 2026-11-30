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
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcScrollModifier
import ee.schimke.composeai.rcplayer.protocol.RcTextFromFloat
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * A scroll's published extents (its maximum offset and its content length) reach only what reads
 * them, as AndroidX's `RemoteComposeState.updateFloat` marks only an id's listeners dirty: a
 * document that reads neither does no work when they change, and one that reads them recomposes its
 * readers, never the whole tree.
 *
 * The scrolls are horizontal rows that fill the player's width over [CELLS] cells, so resizing the
 * player moves each scroll's viewport and maximum offset on every frame, as a host animating the
 * card's width would.
 */
@OptIn(ExperimentalTestApi::class, ExperimentalComposeRuntimeApi::class)
class RcScrollExtentInvalidationTest {
  @Test
  fun aScrollNobodyReadsDoesNotRecomposeWhenItsViewportChanges() {
    val run = resize(document(scrolls = 1, reader = false), WIDTHS)

    assertEquals(0, run.topLevelPasses, "top-level passes while the viewport changed")
    assertEquals(0, run.recomposedScopes, "player scopes recomposed\n${run.details}")
  }

  @Test
  fun manyScrollsNobodyReadsDoNotRecomposeWhileTheirViewportsAnimate() {
    val run = resize(document(scrolls = MANY, reader = false), animation())

    assertEquals(0, run.topLevelPasses, "top-level passes while $MANY viewports animated")
    assertEquals(0, run.recomposedScopes, "player scopes recomposed\n${run.details}")
  }

  @Test
  fun aReaderOfTheMaximumShowsItAfterEachViewportChange() {
    val shown = mutableListOf<Float>()
    resize(document(scrolls = 1, reader = true), WIDTHS, settle = true) { shown += readout() }

    assertEquals(WIDTHS.map { (CELLS * CELL_PX - it).toFloat() }, shown)
  }

  /**
   * While the viewport animates, a frame recomposes the player's top level (which evaluates the
   * document's derived values, as for a host write) and the reader, never the tree: the scopes it
   * recomposes are as many beside [MANY] scrolls as beside one.
   */
  @Test
  fun anAnimatingViewportRecomposesOnlyTheReaderOfItsMaximum() {
    val one = resize(document(scrolls = 1, reader = true), animation())
    val many = resize(document(scrolls = MANY, reader = true), animation())

    assertTrue(one.topLevelPasses > 0, "the reader's maximum changed while the viewport animated")
    assertEquals(
      one.recomposedScopes,
      many.recomposedScopes,
      "player scopes recomposed beside 1 and $MANY scrolls\n${many.details}",
    )
  }

  /** The cost the tests above pin, printed for the PR: passes, scopes and wall time per width. */
  @Test
  fun measureAnimatingViewports() {
    // Warms the JIT up, so the first configuration's frames are not the slowest for that alone.
    resize(document(scrolls = MANY, reader = true), animation())
    for ((scrolls, reader) in listOf(1 to false, 1 to true, MANY to false, MANY to true)) {
      val frames = animation()
      // Wall time is noisy in a test: the fastest of a few runs.
      val runs = List(MEASURED_RUNS) { resize(document(scrolls, reader), frames) }
      val run = runs.first()
      println(
        "scroll-extents scrolls=$scrolls reader=$reader widths=${frames.size - 1} " +
          "topLevelPasses=${run.topLevelPasses} recomposedScopes=${run.recomposedScopes} " +
          "microsPerWidth=${runs.minOf { it.frameNanos } / (frames.size - 1) / 1_000}",
      )
    }
  }

  private class Run(
    val topLevelPasses: Int,
    val recomposedScopes: Int,
    val frameNanos: Long,
    val details: String,
  )

  /**
   * Plays [document] at the first of [widths], then one frame at each of the others (or, to
   * [settle], until the size animation the player runs for a new width has ended), and counts what
   * those frames recomposed. [check] runs once the document settles and after each width.
   */
  private fun resize(
    document: RcDocument,
    widths: List<Int>,
    settle: Boolean = false,
    check: SkikoComposeUiTest.() -> Unit = {},
  ): Run {
    var topLevelPasses = 0
    var frameNanos = 0L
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
          namedValues = rememberRcNamedValues(),
          onEvent = {},
          typefaces = RcTypefaceLoader.Default,
          systemColors = { null },
          customComponents = RcCustomComponentRegistry.Empty,
          onStateChanged = { topLevelPasses += 1 },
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
          val start = System.nanoTime()
          // Two frames: the one that lays the new width out, and the one after it that the extent
          // the layout published can schedule.
          if (settle) mainClock.advanceTimeBy(SETTLE_MILLIS)
          else {
            mainClock.advanceTimeByFrame()
            mainClock.advanceTimeByFrame()
          }
          frameNanos += System.nanoTime() - start
          check()
        }
      } finally {
        scopes.close()
      }
    }
    return Run(topLevelPasses, scopes.recomposed, frameNanos, scopes.details.joinToString("\n"))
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

  /** A width per frame, as a host animating the card's width would hand the player. */
  private fun animation(): List<Int> = (0..FRAMES).map { MIN_WIDTH + it * WIDTH_STEP }

  /**
   * A column of [scrolls] horizontal scroll rows, each filling the player's width over [CELLS]
   * cells, and, when [reader], a text above them showing the first scroll's maximum offset.
   */
  private fun document(scrolls: Int, reader: Boolean): RcDocument {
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
        // Closes the scroll modifier, which links its children (a touch expression) like a
        // container.
        end,
        RcLayoutContent(base + 1),
      ) + cells + listOf(end, end)
    }
    val readerText: List<RcOperation> =
      if (reader) listOf(RcTextFromFloat(READER_TEXT_ID, reference(ROW_IDS + MAXIMUM), 4, 0, 0))
      else emptyList()
    val readerComponent: List<RcOperation> =
      if (reader) {
        listOf(
          RcTextLayout(
            componentId = READER_ID,
            animationId = -1,
            textId = READER_TEXT_ID,
            color = 0xff000000.toInt(),
            fontSize = RcFloatWord.literal(12f),
            fontStyle = 0,
            fontWeight = RcFloatWord.literal(400f),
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

  private fun reference(id: Int) = RcFloatWord(0x7fc00000 or id)

  /** Counts the player's scopes that compose after [attach]. */
  private class RecomposedScopes : CompositionObserver {
    private val handles = mutableListOf<CompositionObserverHandle>()
    var recomposed = 0
    /** Where the first [MAX_DETAILS] of them are, for a failure message. */
    val details = mutableListOf<String>()

    fun attach() {
      Recomposer.runningRecomposers.value.forEach { info ->
        val field = info.javaClass.declaredFields.first { it.type == Recomposer::class.java }
        field.isAccessible = true
        val recomposer = field.get(info) as Recomposer
        handles +=
          recomposer.observe(
            object : CompositionRegistrationObserver {
              override fun onCompositionRegistered(composition: ObservableComposition) {
                handles += composition.setObserver(this@RecomposedScopes)
              }

              override fun onCompositionUnregistered(composition: ObservableComposition) {}
            },
          )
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
    const val ROW_PX = 20
    const val FRAMES = 30
    const val SETTLE_MILLIS = 2_000L
    const val MEASURED_RUNS = 3
    const val MANY = 12
    val WIDTHS = listOf(120, 150, 180, 240)

    const val READER_ID = 5
    const val READER_TEXT_ID = 60
    const val ROW_IDS = 100
    const val ROW_ID_STRIDE = 100
    const val CELL_IDS = 10
    const val POSITION = 41
    const val MAXIMUM = 42
    const val CONTENT_LENGTH = 43
  }
}
