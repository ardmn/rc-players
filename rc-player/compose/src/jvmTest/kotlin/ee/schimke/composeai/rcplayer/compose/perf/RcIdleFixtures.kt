package ee.schimke.composeai.rcplayer.compose.perf

import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcDrawTextAnchored
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcImpulseProcess
import ee.schimke.composeai.rcplayer.protocol.RcImpulseStart
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcSystemVariables
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWakeIn
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier

/**
 * The P0 fixture faces of `docs/design/RC_IDLE_BENCHMARKS.md` §6, reduced to the clock or value
 * read that decides their schedule: each draws one bar whose width is the value it shows.
 */
internal object RcIdleFixtures {
  const val COMPLICATION_NAME: String = "watchface.complication.top.value"
  private const val COMPLICATION_ID = 42

  /** A digital face showing seconds: needs one frame per second, on the boundary. */
  val secondsFace: RcDocument = bar(RcFloatWord(NAN_REFERENCE or RcSystemVariables.TIME_IN_SEC))

  /** A digital HH:MM face (the ambient shape): needs one frame per minute, on the boundary. */
  val minutesFace: RcDocument = bar(RcFloatWord(NAN_REFERENCE or RcSystemVariables.TIME_IN_MIN))

  /** A date display (day of the month) and no time: needs a frame per minute, to catch midnight. */
  val dateFace: RcDocument = bar(RcFloatWord(NAN_REFERENCE or RcSystemVariables.DAY_OF_MONTH))

  /** HH:MM:SS: reads minutes and seconds, so it needs the seconds' frame each second. */
  val secondsAndMinutesFace: RcDocument =
    bar(
      RcFloatWord(NAN_REFERENCE or RcSystemVariables.TIME_IN_SEC),
      after =
        listOf(
          RcDraw4(
            RcOpcodes.DRAW_RECT,
            RcFloatWord.literal(0f),
            RcFloatWord.literal(0f),
            RcFloatWord(NAN_REFERENCE or RcSystemVariables.TIME_IN_MIN),
            RcFloatWord.literal(1f),
          ),
        ),
    )

  /** A face reading a continuous clock (a sweeping hand): every vsync, by design. */
  val continuousFace: RcDocument =
    bar(RcFloatWord(NAN_REFERENCE or RcSystemVariables.CONTINUOUS_SEC))

  /** A bar as wide as the minute of the hour (`TIME_IN_MIN % 60`): changes once a minute. */
  val minuteOfHourBar: RcDocument =
    expressionBar(
      listOf(
        RcFloatWord(NAN_REFERENCE or RcSystemVariables.TIME_IN_MIN),
        RcFloatWord.literal(60f),
        RcFloatWord(OPERATOR or (OPERATOR_OFFSET + MOD)),
      ),
    )

  /**
   * A bar sweeping the width once a second (`CONTINUOUS_SEC % 1 * 60`): a continuous clock whose
   * every frame moves it, as a sweeping hand does.
   */
  val sweepingBar: RcDocument =
    expressionBar(
      listOf(
        RcFloatWord(NAN_REFERENCE or RcSystemVariables.CONTINUOUS_SEC),
        RcFloatWord.literal(1f),
        RcFloatWord(OPERATOR or (OPERATOR_OFFSET + MOD)),
        RcFloatWord.literal(60f),
        RcFloatWord(OPERATOR or (OPERATOR_OFFSET + MUL)),
      ),
    )

  /** A face that asks to be woken every two seconds ([RcWakeIn]) and reads no clock. */
  val wakeInFace: RcDocument =
    bar(RcFloatWord.literal(30f), after = listOf(RcWakeIn(RcFloatWord.literal(2f))))

  /**
   * A face that asks to be woken every second: 1000 ms is not a whole number of 16 ms vsyncs, so
   * each wake lands between frames and draws on the next.
   */
  val wakeEverySecondFace: RcDocument =
    bar(RcFloatWord.literal(30f), after = listOf(RcWakeIn(RcFloatWord.literal(1f))))

  /**
   * A face running a one-second impulse from the start: while it processes, each draw asks for the
   * next frame ([RcImpulseProcess] requests one).
   */
  val impulseFace: RcDocument =
    bar(
      RcFloatWord.literal(30f),
      after =
        listOf(
          RcImpulseStart(RcFloatWord.literal(1f), RcFloatWord.literal(0f)),
          RcImpulseProcess,
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
    )

  /** A static face: one frame, then nothing. */
  val staticFace: RcDocument = bar(RcFloatWord.literal(30f))

  /** A face showing one host complication value and no clock: frames only when the value lands. */
  val complicationFace: RcDocument =
    bar(
      RcFloatWord(NAN_REFERENCE or COMPLICATION_ID),
      RcFloatConstant(COMPLICATION_ID, RcFloatWord.literal(10f)),
      RcNamedVariable(COMPLICATION_ID, RcNamedVariable.FLOAT_TYPE, COMPLICATION_NAME),
    )

  /**
   * A bar as wide as the second of the minute (`TIME_IN_SEC % 60`), so a render shows which second
   * it drew: on a plain canvas, which reads the clock in draw, or ([inLayout]) inside a layout tree
   * (root, content, one canvas component), which reads it in composition.
   */
  fun secondOfMinuteBar(inLayout: Boolean): RcDocument {
    val second =
      RcFloatExpression(
        WIDTH_ID,
        listOf(
          RcFloatWord(NAN_REFERENCE or RcSystemVariables.TIME_IN_SEC),
          RcFloatWord.literal(60f),
          RcFloatWord(OPERATOR or (OPERATOR_OFFSET + MOD)),
        ),
        null,
      )
    val drawing =
      listOf(
        RcPaintData(listOf(4, 0xffff0000.toInt())),
        RcDraw4(
          RcOpcodes.DRAW_RECT,
          RcFloatWord.literal(0f),
          RcFloatWord.literal(0f),
          RcFloatWord(NAN_REFERENCE or WIDTH_ID),
          RcFloatWord.literal(10f),
        ),
      )
    val operations =
      if (!inLayout) {
        listOf(second) + drawing
      } else {
        listOf(
          second,
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCanvasLayout(3, 30),
          RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(60f)),
          RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(10f)),
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
        ) +
          drawing +
          // Root, content, the canvas component and its operation block.
          List(4) { RcNoArg(RcOpcodes.CONTAINER_END) }
      }
    return RcDocument(
      RcHeader(RcVersion(1, 0, 0), legacyWidth = 60, legacyHeight = 10, modern = false),
      operations,
    )
  }

  /**
   * A seconds face with one float expression (the bar's width, twice the second) and one text
   * label: the work counters' fixture, since the bars above evaluate nothing and measure no text.
   */
  val labelledSecondsFace: RcDocument =
    bar(
      RcFloatWord(NAN_REFERENCE or WIDTH_ID),
      RcFloatExpression(
        WIDTH_ID,
        listOf(
          RcFloatWord(NAN_REFERENCE or RcSystemVariables.TIME_IN_SEC),
          RcFloatWord.literal(2f),
          RcFloatWord(OPERATOR or (OPERATOR_OFFSET + MUL)),
        ),
        null,
      ),
      RcTextData(LABEL_ID, "SEC"),
      after =
        listOf(
          RcDrawTextAnchored(
            LABEL_ID,
            RcFloatWord.literal(30f),
            RcFloatWord.literal(5f),
            RcFloatWord.literal(0f),
            RcFloatWord.literal(0f),
            0,
          ),
        ),
    )

  /** A bar whose width is the float expression [words] (reverse Polish, as the wire has it). */
  private fun expressionBar(words: List<RcFloatWord>): RcDocument =
    bar(
      RcFloatWord(NAN_REFERENCE or WIDTH_ID),
      RcFloatExpression(WIDTH_ID, words, null),
    )

  val dynamicWake =
    bar(
      RcFloatWord.literal(30f),
      RcFloatConstant(COMPLICATION_ID, RcFloatWord.literal(10f)),
      RcNamedVariable(COMPLICATION_ID, RcNamedVariable.FLOAT_TYPE, COMPLICATION_NAME),
      after = listOf(RcWakeIn(RcFloatWord(NAN_REFERENCE or COMPLICATION_ID))),
    )

  private fun bar(
    width: RcFloatWord,
    vararg prelude: RcOperation,
    after: List<RcOperation> = emptyList(),
  ): RcDocument =
    RcDocument(
      RcHeader(RcVersion(1, 0, 0), legacyWidth = 60, legacyHeight = 10, modern = false),
      listOf(
        *prelude,
        RcPaintData(listOf(4, 0xffff0000.toInt())),
        RcDraw4(
          RcOpcodes.DRAW_RECT,
          RcFloatWord.literal(0f),
          RcFloatWord.literal(0f),
          width,
          RcFloatWord.literal(10f),
        ),
        *after.toTypedArray(),
      ),
    )

  private const val NAN_REFERENCE = 0x7fc00000
  private const val OPERATOR = 0xff800000.toInt()
  private const val OPERATOR_OFFSET = 0x310000
  private const val MUL = 3
  private const val MOD = 5
  private const val WIDTH_ID = 51
  private const val LABEL_ID = 52
}
