package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcClickArea
import ee.schimke.composeai.rcplayer.protocol.RcColorAttribute
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcColorExpression
import ee.schimke.composeai.rcplayer.protocol.RcColorTheme
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcConditionalOperations
import ee.schimke.composeai.rcplayer.protocol.RcDataMapEntry
import ee.schimke.composeai.rcplayer.protocol.RcDataMapLookup
import ee.schimke.composeai.rcplayer.protocol.RcDebugMessage
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDynamicFloatList
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatList
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHapticFeedback
import ee.schimke.composeai.rcplayer.protocol.RcHapticType
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHostAction
import ee.schimke.composeai.rcplayer.protocol.RcHostMetadataAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedActionValue
import ee.schimke.composeai.rcplayer.protocol.RcIdList
import ee.schimke.composeai.rcplayer.protocol.RcIdLookup
import ee.schimke.composeai.rcplayer.protocol.RcIdMap
import ee.schimke.composeai.rcplayer.protocol.RcImageAttribute
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcLongConstant
import ee.schimke.composeai.rcplayer.protocol.RcLoopOperation
import ee.schimke.composeai.rcplayer.protocol.RcMatrixConstant
import ee.schimke.composeai.rcplayer.protocol.RcMatrixExpression
import ee.schimke.composeai.rcplayer.protocol.RcMatrixVectorMath
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcPathExpression
import ee.schimke.composeai.rcplayer.protocol.RcRootContentBehavior
import ee.schimke.composeai.rcplayer.protocol.RcRootContentDescription
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcSystemVariables
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextFromFloat
import ee.schimke.composeai.rcplayer.protocol.RcTextLength
import ee.schimke.composeai.rcplayer.protocol.RcTextLookup
import ee.schimke.composeai.rcplayer.protocol.RcTextLookupInt
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.protocol.RcTextSubtext
import ee.schimke.composeai.rcplayer.protocol.RcTextTransform
import ee.schimke.composeai.rcplayer.protocol.RcTheme
import ee.schimke.composeai.rcplayer.protocol.RcTimeAttribute
import ee.schimke.composeai.rcplayer.protocol.RcTimeAttributeType
import ee.schimke.composeai.rcplayer.protocol.RcUpdateDynamicFloatList
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatExpressionChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerExpressionChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueStringChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWakeIn
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class RcPlayerStateTest {
  @Test
  fun floatResultsFeedIntegerExpressionsWithoutLosingTheirFloatValue() {
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(RcFloatConstant(51, RcFloatWord.literal(1.75f))),
        ),
      )
    val expression = RcIntegerExpression(52, 1, listOf(51))
    for ((value, expected) in
      listOf(
        1.75f to 1,
        -2.75f to -2,
        Float.MIN_VALUE to 0,
        Float.MAX_VALUE to Int.MAX_VALUE,
        -Float.MAX_VALUE to Int.MIN_VALUE,
        Float.NaN to 0,
      )) {
      state.setFloat(51, value)
      state.applyIntegerExpression(expression)
      assertEquals(expected, state.integer(52))
      assertEquals(value.toRawBits(), state.resolve(RcFloatWord(0x7fc00000 or 51)).toRawBits())
    }
    state.setInteger(51, Int.MAX_VALUE)
    state.applyIntegerExpression(expression)
    assertEquals(Int.MAX_VALUE, state.integer(52), "Integer state must retain all 32 bits")
  }

  @Test
  fun namedFloatActionsAndRestorationRefreshTheIntegerView() {
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(
            RcFloatConstant(51, RcFloatWord.literal(1.75f)),
            RcNamedVariable(51, RcNamedVariable.FLOAT_TYPE, "page"),
          ),
        ),
      )
    assertEquals(1, state.integer(51))
    state.setNamedValue("page", RcNamedValue.FloatValue(-2.75f))
    assertEquals(-2, state.integer(51))
    state.executeClick(
      RcClickActionBlock(
        listOf(RcLinkedNode.Operation(RcValueFloatChangeAction(51, RcFloatWord.literal(3.5f)))),
      ),
    )
    assertEquals(3, state.integer(51))
    state.clearNamedValue("page")
    assertEquals(1, state.integer(51))
    state.applyFloatExpression(
      RcFloatExpression(
        53,
        listOf(
          RcFloatWord(0x7fc00000 or 51),
          RcFloatWord.literal(2f),
          RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + 3),
        ),
        null,
      ),
    )
    assertEquals(3, state.integer(53))
  }

  @Test
  fun integerValuesAlsoPopulateTheSharedFloatNamespace() {
    val reference = RcFloatWord(0x7fc00000 or 51)
    val state =
      RcPlayerState(RcDocument(RcHeader(RcVersion(1, 0, 0)), listOf(RcIntegerConstant(51, 1))))

    assertEquals(1f, state.resolve(reference))

    state.setInteger(51, 7)
    assertEquals(7f, state.resolve(reference))
  }

  @Test
  fun componentGeometryPublishesAllEightKindsAndConverges() {
    var invalidations = 0
    val bindings =
      RcComponentValue.VALID_TYPES.map { RcComponentValue(it, componentId = 7, valueId = 100 + it) }
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(0, 1, 0)),
          bindings +
            RcFloatExpression(
              200,
              listOf(
                RcFloatWord(0x7fc00000 or 100),
                RcFloatWord.literal(2f),
                RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + 4),
              ),
              null,
            ),
        ),
        onInvalidated = { invalidations += 1 },
      )
    val first = RcComponentGeometry(40f, 30f, 2f, 3f, 12f, 13f)

    assertTrue(state.publishComponentGeometry(7, first))
    assertEquals(
      listOf(40f, 30f, 2f, 3f, 12f, 13f, 40f, 30f),
      RcComponentValue.VALID_TYPES.map { state.resolve(RcFloatWord(0x7fc00000 or (100 + it))) },
    )
    assertEquals(20f, state.resolve(RcFloatWord(0x7fc00000 or 200)))
    assertEquals(1, invalidations)
    assertFalse(state.publishComponentGeometry(7, first))
    assertEquals(1, invalidations, "stable geometry must not schedule another measure pass")

    assertTrue(state.publishComponentContentSize(7, width = 75f, height = 80f))
    assertEquals(75f, state.resolve(RcFloatWord(0x7fc00000 or 106)))
    assertEquals(80f, state.resolve(RcFloatWord(0x7fc00000 or 107)))
    assertEquals(2, invalidations)

    assertTrue(state.publishComponentGeometry(7, first.copy(width = 41f)))
    assertEquals(41f, state.resolve(RcFloatWord(0x7fc00000 or 100)))
    assertEquals(20.5f, state.resolve(RcFloatWord(0x7fc00000 or 200)))
    assertEquals(75f, state.resolve(RcFloatWord(0x7fc00000 or 106)))
    assertEquals(3, invalidations)
  }

  /** A width published as value 100, and an expression 200 = width / 2 over it. */
  private fun widthAndHalf(onInvalidated: () -> Unit) =
    RcPlayerState(
      RcDocument(
        RcHeader(RcVersion(0, 1, 0)),
        listOf(
          RcComponentValue(RcComponentValue.WIDTH, componentId = 7, valueId = 100),
          RcFloatExpression(
            200,
            listOf(
              RcFloatWord(0x7fc00000 or 100),
              RcFloatWord.literal(2f),
              RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + 4),
            ),
            null,
          ),
        ),
      ),
      onInvalidated = onInvalidated,
    )

  private val halved = RcFloatWord(0x7fc00000 or 200)

  @Test
  fun geometryOnlyDrawingReadsRepaintsInsteadOfInvalidating() {
    var invalidations = 0
    var repaints = 0
    val state = widthAndHalf { invalidations++ }
    state.onRepaint = { repaints++ }
    // The document's own evaluation (composition) reads the width to compute the expression,
    // and only a paint pass reads the result.
    state.document.operations
      .filterIsInstance<RcFloatExpression>()
      .forEach(state::applyFloatExpression)
    state.beginPaint()
    state.resolve(halved)
    state.endPaint()

    assertTrue(state.publishComponentGeometry(7, RcComponentGeometry(40f, 30f, 0f, 0f, 0f, 0f)))
    assertEquals(20f, state.resolve(halved), "the expression is refreshed before the repaint")
    assertEquals(1, repaints)
    assertEquals(0, invalidations, "nothing laid out reads the width: no recomposition")
  }

  @Test
  fun geometryReadOutsideDrawingStillInvalidates() {
    var invalidations = 0
    var repaints = 0
    val state = widthAndHalf { invalidations++ }
    state.onRepaint = { repaints++ }
    state.document.operations
      .filterIsInstance<RcFloatExpression>()
      .forEach(state::applyFloatExpression)
    // Read outside a paint pass — a layout modifier sized by the expression.
    state.resolve(halved)

    assertTrue(state.publishComponentGeometry(7, RcComponentGeometry(40f, 30f, 0f, 0f, 0f, 0f)))
    assertEquals(1, invalidations)
    assertEquals(0, repaints)
  }

  @Test
  fun aReadOfAHugeIdDoesNotSizeAnAllocation() {
    val state = widthAndHalf {}
    // An unvalidated wire id: tracked sparsely, not by growing a bitset to cover it.
    assertEquals(null, state.integer(Int.MAX_VALUE))
    assertEquals(null, state.integer(Int.MAX_VALUE))
  }

  @Test
  fun geometryWithoutARepaintHookAlwaysInvalidates() {
    var invalidations = 0
    val state = widthAndHalf { invalidations++ }
    state.beginPaint()
    state.resolve(halved)
    state.endPaint()

    assertTrue(state.publishComponentGeometry(7, RcComponentGeometry(40f, 30f, 0f, 0f, 0f, 0f)))
    assertEquals(1, invalidations)
  }

  @Test
  fun evaluatesEveryAndroidXConditionalTypeIncludingChangedState() {
    val state = RcPlayerState(RcDocument(RcHeader(RcVersion(1, 0, 0)), emptyList()))
    fun condition(type: Int, left: Float = 2f, right: Float = 3f) =
      RcConditionalOperations(type, RcFloatWord.literal(left), RcFloatWord.literal(right))

    assertFalse(state.evaluateConditional(condition(RcConditionalOperations.EQUAL)))
    assertTrue(state.evaluateConditional(condition(RcConditionalOperations.NOT_EQUAL)))
    assertTrue(state.evaluateConditional(condition(RcConditionalOperations.LESS_THAN)))
    assertTrue(state.evaluateConditional(condition(RcConditionalOperations.LESS_THAN_OR_EQUAL)))
    assertFalse(state.evaluateConditional(condition(RcConditionalOperations.GREATER_THAN)))
    assertFalse(state.evaluateConditional(condition(RcConditionalOperations.GREATER_THAN_OR_EQUAL)))
    assertFalse(state.evaluateConditional(condition(99)))

    val changed = condition(RcConditionalOperations.CHANGED, 0f, 0f)
    assertFalse(state.evaluateConditional(changed))
    state.setFloat(40, 1f)
    val dynamicChanged =
      RcConditionalOperations(
        RcConditionalOperations.CHANGED,
        RcFloatWord(0x7fc00000 or 40),
        RcFloatWord.literal(0f),
      )
    assertTrue(state.evaluateConditional(dynamicChanged))
    assertFalse(state.evaluateConditional(dynamicChanged))
    state.setFloat(40, 2f)
    assertTrue(state.evaluateConditional(dynamicChanged))
  }

  @Test
  fun loopUsesExclusiveUntilDynamicValuesAndAResourceBound() {
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(
            RcFloatConstant(10, RcFloatWord.literal(1f)),
            RcFloatConstant(11, RcFloatWord.literal(2f)),
            RcFloatConstant(12, RcFloatWord.literal(7f)),
          ),
        ),
      )
    val operation =
      RcLoopOperation(
        20,
        RcFloatWord(0x7fc00000 or 10),
        RcFloatWord(0x7fc00000 or 11),
        RcFloatWord(0x7fc00000 or 12),
      )
    val values = mutableListOf<Float>()

    state.forEachLoopValue(operation) { value ->
      assertEquals(value, state.resolve(RcFloatWord(0x7fc00000 or 20)))
      values += value
    }

    assertEquals(listOf(1f, 3f, 5f), values)
    assertFailsWith<IllegalArgumentException> {
      state.forEachLoopValue(
        RcLoopOperation(
          0,
          RcFloatWord.literal(0f),
          RcFloatWord.literal(0.00001f),
          RcFloatWord.literal(1f),
        ),
      ) {}
    }
    val zeroIterations = mutableListOf<Float>()
    state.forEachLoopValue(
      RcLoopOperation(
        0,
        RcFloatWord.literal(3f),
        RcFloatWord.literal(-1f),
        RcFloatWord.literal(0f),
      ),
      zeroIterations::add,
    )
    assertTrue(zeroIterations.isEmpty())
  }

  @Test
  fun loopRefreshesHoistedExpressionsThatReadItsIndex() {
    // The writer hoists `i * 20` and its scale to the header, outside the loop that writes i.
    val mul = RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + 3)
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(
            RcFloatExpression(43, listOf(RcFloatWord(0x7fc00000 or 42)), null),
            RcFloatExpression(
              44,
              listOf(RcFloatWord(0x7fc00000 or 43), RcFloatWord.literal(20f), mul),
              null,
            ),
            RcFloatExpression(
              45,
              listOf(RcFloatWord(0x7fc00000 or 44), RcFloatWord.literal(2f), mul),
              null,
            ),
          ),
        ),
      )
    val xs = mutableListOf<Float>()

    state.forEachLoopValue(
      RcLoopOperation(
        42,
        RcFloatWord.literal(0f),
        RcFloatWord.literal(1f),
        RcFloatWord.literal(3f),
      ),
    ) {
      xs += state.resolve(RcFloatWord(0x7fc00000 or 45))
    }

    assertEquals(listOf(0f, 40f, 80f), xs)
  }

  @Test
  fun debugMessageResolvesTextAndDynamicFloatIntoATypedEvent() {
    val events = mutableListOf<RcPlayerEvent>()
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(RcTextData(10, "layout bounds"), RcFloatConstant(11, RcFloatWord.literal(37.5f))),
        ),
        eventSink = events::add,
      )

    state.emitDebugMessage(
      RcDebugMessage(10, RcFloatWord(0x7fc00000 or 11), RcDebugMessage.SHOW_USAGE),
    )

    assertEquals(RcPlayerEvent.DebugMessage("layout bounds", 37.5f, 1), events.single())
  }

  @Test
  fun evaluatesEveryAndroidXTimeAttributeAgainstAnInjectedFrameClock() {
    val clock =
      object : RcTimeSource {
        override fun currentTimeMillis(): Long = 1_000_000L

        override fun snapshot(epochMillis: Long) =
          RcTimeSnapshot(
            epochMillis = epochMillis,
            year = 2026,
            month = 8,
            dayOfMonth = 3,
            dayOfYear = 215,
            hour = 16,
            minute = 30,
            second = 45,
            isoDayOfWeek = 1,
          )
      }
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0)),
        listOf(RcLongConstant(10, 2_000_000L), RcLongConstant(11, 200_000L)),
      )
    val state = RcPlayerState(document, timeSource = clock)
    state.beginFrame(epochMillis = 1_500_000L)

    val cases =
      listOf(
        RcTimeAttributeType.FromNowSeconds to 500_000L.toFloat() * .001f,
        RcTimeAttributeType.FromNowMinutes to (500.0 / 60.0).toFloat(),
        RcTimeAttributeType.FromNowHours to (500.0 / 3600.0).toFloat(),
        RcTimeAttributeType.FromArgumentSeconds to 1_800_000L.toFloat() * .001f,
        RcTimeAttributeType.FromArgumentMinutes to 30f,
        RcTimeAttributeType.FromArgumentHours to .5f,
        RcTimeAttributeType.Second to 45f,
        RcTimeAttributeType.Minute to 30f,
        RcTimeAttributeType.Hour to 16f,
        RcTimeAttributeType.DayOfMonth to 3f,
        RcTimeAttributeType.MonthZeroBased to 7f,
        RcTimeAttributeType.DayOfWeekZeroBased to 0f,
        RcTimeAttributeType.Year to 2026f,
        RcTimeAttributeType.FromDocumentLoadSeconds to 1_000_000L.toFloat() * .001f,
        RcTimeAttributeType.DayOfYear to 215f,
      )
    cases.forEachIndexed { index, (type, expected) ->
      val operation = RcTimeAttribute(100 + index, 10, type, listOf(11))
      state.applyTimeAttribute(operation)
      assertEquals(expected, state.resolve(RcFloatWord(0x7fc00000 or operation.outId)))
    }

    state.setFloat(150, 77f)
    state.applyTimeAttribute(RcTimeAttribute(150, 10, RcTimeAttributeType(13), emptyList()))
    assertEquals(77f, state.resolve(RcFloatWord(0x7fc00000 or 150)))
    assertFailsWith<IllegalArgumentException> {
      state.applyTimeAttribute(
        RcTimeAttribute(151, 10, RcTimeAttributeType.FromArgumentSeconds, emptyList()),
      )
    }
  }

  @Test
  fun wakeInResolvesDynamicFloatsAsALocalPlayerEffect() {
    val effects = mutableListOf<RcPlayerEffect>()
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(RcFloatConstant(12, RcFloatWord.literal(.25f))),
        ),
        effectSink = effects::add,
      )

    state.requestWakeIn(RcWakeIn(RcFloatWord(0x7fc00000 or 12)))

    assertEquals(RcPlayerEffect.WakeIn(.25f), effects.single())
  }

  @Test
  fun clickAreasResolveBoundsReplaceEqualRegistrationsAndDispatchEveryOverlap() {
    val events = mutableListOf<RcPlayerEvent>()
    val first =
      RcClickArea(
        55,
        10,
        RcFloatWord.literal(0f),
        RcFloatWord.literal(0f),
        RcFloatWord.literal(20f),
        RcFloatWord.literal(20f),
        11,
      )
    val overlap =
      RcClickArea(
        56,
        12,
        RcFloatWord.literal(0f),
        RcFloatWord.literal(0f),
        RcFloatWord.literal(20f),
        RcFloatWord.literal(20f),
        13,
      )
    val replacement =
      first.copy(
        contentDescriptionId = 14,
        left = RcFloatWord(0x7fc00000 or 30),
        right = RcFloatWord.literal(15f),
        metadataId = 15,
      )
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(
            RcTextData(10, "First"),
            RcTextData(11, "first-meta"),
            RcTextData(12, "Second"),
            RcTextData(13, "second-meta"),
            RcTextData(14, "First"),
            RcTextData(15, "first-meta"),
            RcFloatConstant(30, RcFloatWord.literal(5f)),
            first,
            overlap,
            replacement,
          ),
        ),
        eventSink = events::add,
      )

    assertEquals(2, state.clickAreas.size)
    assertEquals(2, state.executeClickAreasAt(5f, 10f))
    assertEquals(
      listOf<RcPlayerEvent>(
        RcPlayerEvent.HostActionMetadata(56, "second-meta"),
        RcPlayerEvent.HostActionMetadata(55, "first-meta"),
      ),
      events,
    )
    assertEquals(0, state.executeClickAreasAt(20f, 10f))
  }

  @Test
  fun multiClickActionsDispatchInWireOrderAndInvalidate() {
    val events = mutableListOf<RcPlayerEvent>()
    var invalidations = 0
    val state =
      RcPlayerState(
        RcDocument(RcHeader(RcVersion(1, 0, 0)), emptyList()),
        eventSink = events::add,
        onInvalidated = { invalidations++ },
      )

    state.executeClick(
      RcClickActionBlock(
        listOf(
          RcLinkedNode.Operation(RcTextData(90, "preloaded action data")),
          RcLinkedNode.Operation(RcValueIntegerChangeAction(20, 4)),
          RcLinkedNode.Operation(RcHostAction(73)),
        ),
        RcClickActionType.DOUBLE,
      ),
    )

    assertEquals(4, state.integer(20))
    assertEquals(listOf<RcPlayerEvent>(RcPlayerEvent.HostAction(73)), events)
    assertEquals(1, invalidations)
  }

  @Test
  fun hapticActionsUseTheLocalEffectChannelAndPreserveTheRawType() {
    val effects = mutableListOf<RcPlayerEffect>()
    val events = mutableListOf<RcPlayerEvent>()
    val state =
      RcPlayerState(
        RcDocument(RcHeader(RcVersion(1, 0, 0)), emptyList()),
        eventSink = events::add,
        effectSink = effects::add,
      )

    state.executeClick(
      RcClickActionBlock(
        listOf(
          RcLinkedNode.Operation(RcHapticFeedback(RcHapticType(42))),
          RcLinkedNode.Operation(RcHostAction(73)),
        ),
        RcClickActionType.SINGLE,
      ),
    )

    assertEquals(listOf<RcPlayerEffect>(RcPlayerEffect.HapticFeedback(RcHapticType(42))), effects)
    assertEquals(listOf<RcPlayerEvent>(RcPlayerEvent.HostAction(73)), events)
    assertFailsWith<IllegalArgumentException> {
      state.performHapticFeedback(RcHapticFeedback(RcHapticType(-1)))
    }
  }

  @Test
  fun anActionSendsTheTextItsOpsComputeFromCurrentValues() {
    // A slider's release: a payload a canvas formats from its touch value. Between frames the
    // computed text reads as it was at load; the action computes it again from the moved value.
    val events = mutableListOf<RcPlayerEvent>()
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(
            RcTextData(1, "ha"),
            RcFloatConstant(2, RcFloatWord.literal(30f)),
            RcTextData(3, "ticks="),
            RcTextFromFloat(4, RcFloatWord(0x7fc00000 or 2), 255, 0, 517),
            RcTextMerge(5, 3, 4),
          ),
        ),
        eventSink = events::add,
      )
    state.setFloat(2, 50f)
    state.beginFrame()

    state.executeTouch(
      RcTouchActionBlock(
        RcTouchActionType.UP,
        listOf(RcLinkedNode.Operation(RcHostNamedAction(1, RcHostNamedActionValue.TextValue(5)))),
      ),
    )

    assertEquals(
      listOf<RcPlayerEvent>(
        RcPlayerEvent.HostNamedAction("ha", RcHostActionValue.TextValue("ticks=50")),
      ),
      events,
    )
  }

  @Test
  fun anActionSendsTheTextOfAnExpressionOverAnExpressionFromCurrentValues() {
    // A host write since the last frame reaches a number a text formats through two expressions:
    // the action computes both again, inner first, as it does the text.
    val (nameId, writtenId, innerId, outerId, formattedId) = listOf(1, 2, 3, 4, 5)
    // Apart, so a stale read shows; each expression adds `added`.
    val (initialValue, writtenValue, added) = Triple(30, 50, 1)
    val variableAndOperator = 0b101
    val addOperator = RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + 1)
    fun integerPlus(id: Int, input: Int) =
      RcIntegerExpression(id, variableAndOperator, listOf(input, added, RcIntegerExpression.ADD))
    fun floatPlus(id: Int, input: Int) =
      RcFloatExpression(
        id,
        listOf(reference(input), RcFloatWord.literal(added.toFloat()), addOperator),
        null,
      )
    val chains =
      mapOf(
        "integer" to
          listOf(
            RcIntegerConstant(writtenId, initialValue),
            integerPlus(innerId, writtenId),
            integerPlus(outerId, innerId),
          ),
        "float" to
          listOf(
            RcFloatConstant(writtenId, RcFloatWord.literal(initialValue.toFloat())),
            floatPlus(innerId, writtenId),
            floatPlus(outerId, innerId),
          ),
        // An integer expression reads a float expression's id through its integer view.
        "float into integer" to
          listOf(
            RcFloatConstant(writtenId, RcFloatWord.literal(initialValue.toFloat())),
            floatPlus(innerId, writtenId),
            integerPlus(outerId, innerId),
          ),
      )
    for ((chain, expressions) in chains) {
      val events = mutableListOf<RcPlayerEvent>()
      val state =
        RcPlayerState(
          RcDocument(
            RcHeader(RcVersion(1, 0, 0)),
            listOf(RcTextData(nameId, "ha")) + expressions + wholeNumberText(formattedId, outerId),
          ),
          eventSink = events::add,
        )
      state.beginFrame()
      expressions.forEach { expression ->
        when (expression) {
          is RcIntegerExpression -> state.applyIntegerExpression(expression)
          is RcFloatExpression -> state.applyFloatExpression(expression)
          else -> {}
        }
      }
      if (chain == "integer") {
        state.setInteger(writtenId, writtenValue)
      } else {
        state.setFloat(writtenId, writtenValue.toFloat())
      }

      state.executeTouch(
        RcTouchActionBlock(
          RcTouchActionType.UP,
          listOf(
            RcLinkedNode.Operation(
              RcHostNamedAction(nameId, RcHostNamedActionValue.TextValue(formattedId)),
            ),
          ),
        ),
      )

      val sent = "${writtenValue + 2 * added}"
      assertEquals(
        listOf<RcPlayerEvent>(
          RcPlayerEvent.HostNamedAction("ha", RcHostActionValue.TextValue(sent)),
        ),
        events,
        chain,
      )
    }
  }

  @Test
  fun anActionLeavesANumberAnExpressionAccumulatesAsTheLastFrameLeftIt() {
    // x = x + 1 reads its own output: computing it again for the copy would add again per tap.
    val (nameId, accumulatedId, formattedId) = Triple(1, 2, 5)
    val (initialValue, added) = Pair(20f, 1f)
    val accumulate =
      RcFloatExpression(
        accumulatedId,
        listOf(
          reference(accumulatedId),
          RcFloatWord.literal(added),
          RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + 1),
        ),
        null,
      )
    val events = mutableListOf<RcPlayerEvent>()
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(
            RcTextData(nameId, "ha"),
            RcFloatConstant(accumulatedId, RcFloatWord.literal(initialValue)),
            accumulate,
            wholeNumberText(formattedId, accumulatedId),
          ),
        ),
        eventSink = events::add,
      )
    state.beginFrame()
    state.applyFloatExpression(accumulate)

    repeat(2) {
      state.executeTouch(
        RcTouchActionBlock(
          RcTouchActionType.UP,
          listOf(
            RcLinkedNode.Operation(
              RcHostNamedAction(nameId, RcHostNamedActionValue.TextValue(formattedId)),
            ),
          ),
        ),
      )
    }

    val drawn = "${(initialValue + added).toInt()}"
    assertEquals(
      List<RcPlayerEvent>(2) {
        RcPlayerEvent.HostNamedAction("ha", RcHostActionValue.TextValue(drawn))
      },
      events,
    )
    assertEquals(initialValue + added, state.float(accumulatedId))
  }

  @Test
  fun anActionLeavesANumberAConditionalLoopOrThemeWritesAsTheLastFrameLeftIt() {
    // The expression runs only when its branch does, as its loop runs (here never), or in a theme.
    val (nameId, writtenId, formattedId) = Triple(1, 2, 5)
    val (initialValue, branchValue) = Pair(20f, 80f)
    val containerEnd = RcNoArg(RcOpcodes.CONTAINER_END)
    val scopes =
      listOf(
        RcConditionalOperations(
          RcConditionalOperations.EQUAL,
          RcFloatWord.literal(0f),
          RcFloatWord.literal(1f),
        ) to containerEnd,
        RcLoopOperation(
          9,
          RcFloatWord.literal(0f),
          RcFloatWord.literal(1f),
          RcFloatWord.literal(0f),
        ) to containerEnd,
        RcTheme(RcTheme.LIGHT) to RcTheme(RcTheme.UNSPECIFIED),
      )
    for ((scope, scopeEnd) in scopes) {
      val events = mutableListOf<RcPlayerEvent>()
      val state =
        RcPlayerState(
          RcDocument(
            RcHeader(RcVersion(1, 0, 0)),
            listOf(
              RcTextData(nameId, "ha"),
              RcFloatConstant(writtenId, RcFloatWord.literal(initialValue)),
              scope,
              RcFloatExpression(writtenId, listOf(RcFloatWord.literal(branchValue)), null),
              scopeEnd,
              wholeNumberText(formattedId, writtenId),
            ),
          ),
          eventSink = events::add,
        )
      state.beginFrame()

      state.executeTouch(
        RcTouchActionBlock(
          RcTouchActionType.UP,
          listOf(
            RcLinkedNode.Operation(
              RcHostNamedAction(nameId, RcHostNamedActionValue.TextValue(formattedId)),
            ),
          ),
        ),
      )

      assertEquals(
        listOf<RcPlayerEvent>(
          RcPlayerEvent.HostNamedAction(
            "ha",
            RcHostActionValue.TextValue("${initialValue.toInt()}"),
          ),
        ),
        events,
        "$scope",
      )
      assertEquals(initialValue, state.float(writtenId), "$scope")
    }
  }

  @Test
  fun anActionSendsARandomNumberAsTheFrameDrewIt() {
    // A random draw is not a function of its inputs: computing it again would send another value.
    val (nameId, randomId, formattedId) = Triple(1, 2, 5)
    // AndroidX AnimatedFloatExpression RAND and MUL; the draw is scaled so two draws differ.
    val (randomOperator, multiplyOperator) = Pair(39, 3)
    val scale = 1_000_000f
    val draw =
      RcFloatExpression(
        randomId,
        listOf(operator(randomOperator), RcFloatWord.literal(scale), operator(multiplyOperator)),
        null,
      )
    val events = mutableListOf<RcPlayerEvent>()
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(RcTextData(nameId, "ha"), draw, wholeNumberText(formattedId, randomId)),
        ),
        eventSink = events::add,
      )
    state.beginFrame()
    state.applyFloatExpression(draw)
    val drawnValue = state.float(randomId)

    state.executeTouch(sendTextAction(nameId, formattedId))

    assertEquals(listOf(hostText("${requireNotNull(drawnValue).toInt()}")), events)
    assertEquals(drawnValue, state.float(randomId))
  }

  @Test
  fun anActionSendsTheTextOfALongExpressionChainFromCurrentValues() {
    // Each expression adds one to the one before; the action computes them all without recursion.
    val (nameId, writtenId, formattedId) = Triple(1, 2, 5)
    val chainStartId = 100
    // Deep enough to overflow a recursive walk, within the linker's node budget.
    val chainLength = 50_000
    val (initialValue, writtenValue) = Pair(0f, 7f)
    val addOperator = RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + 1)
    val chain =
      (0 until chainLength).map { position ->
        val inputId = if (position == 0) writtenId else chainStartId + position - 1
        RcFloatExpression(
          chainStartId + position,
          listOf(reference(inputId), RcFloatWord.literal(1f), addOperator),
          null,
        )
      }
    val events = mutableListOf<RcPlayerEvent>()
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(
            RcTextData(nameId, "ha"),
            RcFloatConstant(writtenId, RcFloatWord.literal(initialValue)),
          ) + chain + wholeNumberText(formattedId, chainStartId + chainLength - 1),
        ),
        eventSink = events::add,
      )
    state.beginFrame()
    state.setFloat(writtenId, writtenValue)

    state.executeTouch(sendTextAction(nameId, formattedId))

    assertEquals(listOf(hostText("${(writtenValue + chainLength).toInt()}")), events)
  }

  @Test
  fun anActionLeavesANumberTwoExpressionsDeclareAsTheLastFrameLeftIt() {
    // Which declaration a frame ran last is the draw's to know.
    val (nameId, writtenId, declaredId, formattedId) = listOf(1, 2, 3, 5)
    val (initialValue, writtenValue) = Pair(30f, 50f)
    val declarations =
      listOf(1f, 2f).map { added ->
        RcFloatExpression(
          declaredId,
          listOf(reference(writtenId), RcFloatWord.literal(added), operator(ADD_OPERATOR)),
          null,
        )
      }
    val events = mutableListOf<RcPlayerEvent>()
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(
            RcTextData(nameId, "ha"),
            RcFloatConstant(writtenId, RcFloatWord.literal(initialValue)),
          ) + declarations + wholeNumberText(formattedId, declaredId),
        ),
        eventSink = events::add,
      )
    state.beginFrame()
    declarations.forEach(state::applyFloatExpression)
    val drawnValue = requireNotNull(state.float(declaredId))
    state.setFloat(writtenId, writtenValue)

    state.executeTouch(sendTextAction(nameId, formattedId))

    assertEquals(listOf(hostText("${drawnValue.toInt()}")), events)
  }

  @Test
  fun anActionKeepsTheSignOfAZeroTheFrameStored() {
    // AndroidX writes only a value != the one held (RemoteComposeState.java:300): 0 * -1 over an
    // unset 0 keeps +0, so copySign(42, x) is 42 in the frame, as an action must send it.
    val (nameId, zeroId, signedId, formattedId) = listOf(1, 60, 61, 5)
    val signedValue = 42f
    val zero =
      RcFloatExpression(
        zeroId,
        listOf(RcFloatWord.literal(0f), RcFloatWord.literal(-1f), operator(MUL_OPERATOR)),
        null,
      )
    val signed =
      RcFloatExpression(
        signedId,
        listOf(RcFloatWord.literal(signedValue), reference(zeroId), operator(COPY_SIGN_OPERATOR)),
        null,
      )
    val events = mutableListOf<RcPlayerEvent>()
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(RcTextData(nameId, "ha"), zero, signed, wholeNumberText(formattedId, signedId)),
        ),
        eventSink = events::add,
      )
    state.beginFrame()
    state.applyFloatExpression(zero)
    state.applyFloatExpression(signed)

    state.executeTouch(sendTextAction(nameId, formattedId))

    assertEquals(listOf(hostText("${signedValue.toInt()}")), events)
  }

  @Test
  fun anActionKeepsAParentsThemeAfterAChildContainerResetsIt() {
    // The parent's DARK still holds after its child's UNSPECIFIED, so the expression is skipped.
    val (nameId, writtenId, formattedId, childId) = listOf(1, 2, 5, 101)
    val (initialValue, themedValue) = Pair(20f, 80f)
    val events = mutableListOf<RcPlayerEvent>()
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(
            RcTextData(nameId, "ha"),
            RcFloatConstant(writtenId, RcFloatWord.literal(initialValue)),
            RcTheme(RcTheme.DARK),
            RcLayoutContent(childId),
            RcTheme(RcTheme.UNSPECIFIED),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcFloatExpression(writtenId, listOf(RcFloatWord.literal(themedValue)), null),
            RcTheme(RcTheme.UNSPECIFIED),
            wholeNumberText(formattedId, writtenId),
          ),
        ),
        eventSink = events::add,
      )
    state.beginFrame()

    state.executeTouch(sendTextAction(nameId, formattedId))

    assertEquals(listOf(hostText("${initialValue.toInt()}")), events)
  }

  @Test
  fun anActionDoesNotCarryAChildContainersThemeIntoItsParent() {
    // The child's DARK ends with the child, so the parent's expression after it recomputes.
    val (nameId, countId, computedId, formattedId, childId) = listOf(1, 2, 3, 5, 101)
    val (initialCount, writtenCount) = Pair(3f, 7f)
    val computed =
      RcFloatExpression(
        computedId,
        listOf(reference(countId), RcFloatWord.literal(1f), operator(ADD_OPERATOR)),
        null,
      )
    val events = mutableListOf<RcPlayerEvent>()
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(
            RcTextData(nameId, "ha"),
            RcFloatConstant(countId, RcFloatWord.literal(initialCount)),
            RcLayoutContent(childId),
            RcTheme(RcTheme.DARK),
            RcNoArg(RcOpcodes.CONTAINER_END),
            computed,
            wholeNumberText(formattedId, computedId),
          ),
        ),
        eventSink = events::add,
      )
    state.beginFrame()
    state.applyFloatExpression(computed)
    state.setFloat(countId, writtenCount)

    state.executeTouch(sendTextAction(nameId, formattedId))

    assertEquals(listOf(hostText("${(writtenCount + 1).toInt()}")), events)
  }

  @Test
  fun anActionDoesNotCarryAConditionalsThemeIntoItsParent() {
    // A conditional is a container: its DARK ends with it, so the expression after recomputes.
    val (nameId, countId, computedId, formattedId) = listOf(1, 60, 61, 5)
    val (initialCount, writtenCount) = Pair(3f, 7f)
    val computed =
      RcFloatExpression(
        computedId,
        listOf(reference(countId), RcFloatWord.literal(1f), operator(ADD_OPERATOR)),
        null,
      )
    val events = mutableListOf<RcPlayerEvent>()
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(
            RcTextData(nameId, "ha"),
            RcFloatConstant(countId, RcFloatWord.literal(initialCount)),
            RcConditionalOperations(
              RcConditionalOperations.EQUAL,
              RcFloatWord.literal(0f),
              RcFloatWord.literal(0f),
            ),
            RcTheme(RcTheme.DARK),
            RcNoArg(RcOpcodes.CONTAINER_END),
            computed,
            wholeNumberText(formattedId, computedId),
          ),
        ),
        eventSink = events::add,
      )
    state.beginFrame()
    state.applyFloatExpression(computed)
    state.setFloat(countId, writtenCount)

    state.executeTouch(sendTextAction(nameId, formattedId))

    assertEquals(listOf(hostText("${(writtenCount + 1).toInt()}")), events)
  }

  @Test
  fun anActionLeavesNumbersInACycleAsTheLastFrameLeftThem() {
    // a = b + 1 and b = a + 1: neither has a value an action could compute again.
    val (nameId, firstId, secondId, writtenId, formattedId) = listOf(1, 2, 3, 4, 5)
    val (initialValue, writtenValue) = Pair(10f, 50f)
    fun plusOne(id: Int, inputId: Int) =
      RcFloatExpression(
        id,
        listOf(reference(inputId), RcFloatWord.literal(1f), operator(ADD_OPERATOR)),
        null,
      )
    val cycle = listOf(plusOne(firstId, secondId), plusOne(secondId, firstId))
    val events = mutableListOf<RcPlayerEvent>()
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(
            RcTextData(nameId, "ha"),
            RcFloatConstant(firstId, RcFloatWord.literal(initialValue)),
            RcFloatConstant(secondId, RcFloatWord.literal(initialValue)),
            RcFloatConstant(writtenId, RcFloatWord.literal(initialValue)),
          ) + cycle + wholeNumberText(formattedId, firstId),
        ),
        eventSink = events::add,
      )
    state.beginFrame()
    cycle.forEach(state::applyFloatExpression)
    val drawnValue = requireNotNull(state.float(firstId))
    state.setFloat(writtenId, writtenValue)

    state.executeTouch(sendTextAction(nameId, formattedId))

    assertEquals(listOf(hostText("${drawnValue.toInt()}")), events)
  }

  @Test
  fun anActionSendsTheValueItWroteOverAnExpression() {
    // A write stops the expression (overrideFloat); the copy reads the write, not the expression.
    val (nameId, writtenId, computedId, formattedId) = listOf(1, 2, 3, 5)
    val (initialValue, overrideValue) = Pair(30f, 70f)
    val computed =
      RcFloatExpression(
        computedId,
        listOf(reference(writtenId), RcFloatWord.literal(1f), operator(ADD_OPERATOR)),
        null,
      )
    val events = mutableListOf<RcPlayerEvent>()
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(
            RcTextData(nameId, "ha"),
            RcFloatConstant(writtenId, RcFloatWord.literal(initialValue)),
            computed,
            wholeNumberText(formattedId, computedId),
          ),
        ),
        eventSink = events::add,
      )
    state.beginFrame()
    state.applyFloatExpression(computed)

    state.executeTouch(
      RcTouchActionBlock(
        RcTouchActionType.UP,
        listOf(
          RcLinkedNode.Operation(
            RcValueFloatChangeAction(computedId, RcFloatWord.literal(overrideValue)),
          ),
          RcLinkedNode.Operation(
            RcHostNamedAction(nameId, RcHostNamedActionValue.TextValue(formattedId)),
          ),
        ),
      ),
    )

    assertEquals(listOf(hostText("${overrideValue.toInt()}")), events)
  }

  @Test
  fun anActionSendsTheTextALookupPicksByAnIndexTheHostChangedSinceTheFrame() {
    // A select's index is its own expression over the condition: the copy reads the condition now.
    val (nameId, conditionId, indexId, listId, pickedId) = listOf(1, 2, 3, 12, 5)
    val (offId, onId) = Pair(10, 11)
    val copyIndex = RcIntegerExpression(indexId, 1, listOf(conditionId))
    val events = mutableListOf<RcPlayerEvent>()
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(
            RcTextData(nameId, "ha"),
            RcIntegerConstant(conditionId, 1),
            copyIndex,
            RcTextData(offId, "Off"),
            RcTextData(onId, "On"),
            RcIdList(listId, listOf(offId, onId)),
            RcTextLookup(pickedId, listId, reference(indexId)),
          ),
        ),
        eventSink = events::add,
      )
    state.beginFrame()
    state.applyIntegerExpression(copyIndex)
    state.setInteger(conditionId, 0)

    state.executeTouch(
      RcTouchActionBlock(
        RcTouchActionType.UP,
        listOf(
          RcLinkedNode.Operation(
            RcHostNamedAction(nameId, RcHostNamedActionValue.TextValue(pickedId)),
          ),
        ),
      ),
    )

    assertEquals(
      listOf<RcPlayerEvent>(
        RcPlayerEvent.HostNamedAction("ha", RcHostActionValue.TextValue("Off")),
      ),
      events,
    )
    assertEquals(1, state.integer(indexId))
  }

  @Test
  fun anActionLeavesATextAConditionalOrLoopComputesAsTheLastFrameLeftIt() {
    // The merge runs only when its branch does, or as many times as its loop runs (here none);
    // replaying it for the action would send a text no frame computed.
    val scopes =
      listOf(
        RcConditionalOperations(
          RcConditionalOperations.EQUAL,
          RcFloatWord.literal(0f),
          RcFloatWord.literal(1f),
        ),
        RcLoopOperation(
          9,
          RcFloatWord.literal(0f),
          RcFloatWord.literal(1f),
          RcFloatWord.literal(0f),
        ),
      )
    for (scope in scopes) {
      val events = mutableListOf<RcPlayerEvent>()
      val state =
        RcPlayerState(
          RcDocument(
            RcHeader(RcVersion(1, 0, 0)),
            listOf(
              RcTextData(1, "ha"),
              RcTextData(3, "a"),
              RcTextData(4, "b"),
              RcTextData(5, "initial"),
              scope,
              RcTextMerge(5, 3, 4),
              RcNoArg(RcOpcodes.CONTAINER_END),
            ),
          ),
          eventSink = events::add,
        )
      state.beginFrame()

      state.executeTouch(
        RcTouchActionBlock(
          RcTouchActionType.UP,
          listOf(RcLinkedNode.Operation(RcHostNamedAction(1, RcHostNamedActionValue.TextValue(5)))),
        ),
      )

      assertEquals(
        listOf<RcPlayerEvent>(
          RcPlayerEvent.HostNamedAction("ha", RcHostActionValue.TextValue("initial")),
        ),
        events,
        "$scope",
      )
    }
  }

  @Test
  fun aTextNotYetProducedReadsAsEmptyAndAnEmptyPathExpressionDrawsNothing() {
    // As AndroidX reads them: a merge, length or substring over a text no operation has produced
    // yet is over "", a range past the text selects what there is, and a path over no points is
    // none. Each used to throw, and a throw while drawing takes the whole document down.
    val state =
      RcPlayerState(RcDocument(RcHeader(RcVersion(1, 0, 0)), listOf(RcTextData(1, "abc"))))
    state.beginFrame()
    listOf(
        RcTextMerge(10, 1, 99),
        RcTextLength(11, 99),
        RcTextSubtext(12, 99, RcFloatWord.literal(0f), RcFloatWord.literal(2f)),
        RcTextSubtext(13, 1, RcFloatWord.literal(1f), RcFloatWord.literal(10f)),
        RcTextSubtext(14, 1, RcFloatWord.literal(5f), RcFloatWord.literal(-1f)),
      )
      .forEach(state::applyTextOperation)
    state.applyPathExpression(
      RcPathExpression(
        id = 20,
        flags = 0,
        min = RcFloatWord.literal(0f),
        max = RcFloatWord.literal(1f),
        count = RcFloatWord.literal(0f),
        expressionX = listOf(RcFloatWord.literal(0f)),
        expressionY = listOf(RcFloatWord.literal(0f)),
      ),
    )
    assertEquals("abc", state.text(10))
    assertEquals(0f, state.float(11))
    assertEquals("", state.text(12))
    assertEquals("bc", state.text(13))
    assertEquals("", state.text(14))
    assertEquals(emptyList(), state.path(20)?.words)
  }

  @Test
  fun anActionLeavesATextAnOpAppendsToAsTheLastFrameLeftIt() {
    // The frame's merge appends to its own output; running it again would append twice.
    val events = mutableListOf<RcPlayerEvent>()
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(
            RcTextData(1, "ha"),
            RcTextData(3, "b"),
            RcTextData(5, "a"),
            RcTextMerge(5, 5, 3),
          ),
        ),
        eventSink = events::add,
      )
    state.beginFrame()
    val drawn = state.text(5)

    repeat(2) {
      state.executeTouch(
        RcTouchActionBlock(
          RcTouchActionType.UP,
          listOf(RcLinkedNode.Operation(RcHostNamedAction(1, RcHostNamedActionValue.TextValue(5)))),
        ),
      )
    }

    assertEquals(
      List<RcPlayerEvent>(2) {
        RcPlayerEvent.HostNamedAction("ha", RcHostActionValue.TextValue(drawn!!))
      },
      events,
    )
  }

  @Test
  fun touchLifecycleActionsDispatchAndInvalidate() {
    val events = mutableListOf<RcPlayerEvent>()
    var invalidations = 0
    val state =
      RcPlayerState(
        RcDocument(RcHeader(RcVersion(1, 0, 0)), emptyList()),
        eventSink = events::add,
        onInvalidated = { invalidations++ },
      )

    state.executeTouch(
      RcTouchActionBlock(
        RcTouchActionType.CANCEL,
        listOf(
          RcLinkedNode.Operation(RcValueIntegerChangeAction(20, 4)),
          RcLinkedNode.Operation(RcHostAction(73)),
        ),
      ),
    )

    assertEquals(4, state.integer(20))
    assertEquals(listOf<RcPlayerEvent>(RcPlayerEvent.HostAction(73)), events)
    assertEquals(1, invalidations)
  }

  @Test
  fun runActionExecutesInWireOrderWithoutSchedulingClickInvalidation() {
    val events = mutableListOf<RcPlayerEvent>()
    var invalidations = 0
    val state =
      RcPlayerState(
        RcDocument(RcHeader(RcVersion(1, 0, 0)), listOf(RcTextData(10, "paint-action"))),
        eventSink = events::add,
        onInvalidated = { invalidations++ },
      )

    state.executeRunAction(
      listOf(
        RcLinkedNode.Operation(RcValueIntegerChangeAction(20, 4)),
        RcLinkedNode.Operation(RcHostNamedAction(10, RcHostNamedActionValue.IntegerValue(20))),
      ),
    )

    assertEquals(4, state.integer(20))
    assertEquals(
      listOf<RcPlayerEvent>(
        RcPlayerEvent.HostNamedAction("paint-action", RcHostActionValue.IntegerValue(4)),
      ),
      events,
    )
    assertEquals(0, invalidations)
  }

  @Test
  fun namedHostActionsSnapshotEveryAndroidXPayloadType() {
    val events = mutableListOf<RcPlayerEvent>()
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(
            RcTextData(10, "preview-action"),
            RcTextData(11, "payload"),
            RcFloatConstant(20, RcFloatWord.literal(2.5f)),
            RcIntegerConstant(21, 7),
            RcFloatList(22, listOf(RcFloatWord.literal(1f), RcFloatWord.literal(3f))),
          ),
        ),
        eventSink = events::add,
      )

    state.executeClick(
      RcClickActionBlock(
        listOf(
          RcLinkedNode.Operation(RcHostNamedAction(10, RcHostNamedActionValue.None)),
          RcLinkedNode.Operation(RcHostNamedAction(10, RcHostNamedActionValue.FloatValue(20))),
          RcLinkedNode.Operation(RcHostNamedAction(10, RcHostNamedActionValue.IntegerValue(21))),
          RcLinkedNode.Operation(RcHostNamedAction(10, RcHostNamedActionValue.TextValue(11))),
          RcLinkedNode.Operation(RcHostNamedAction(10, RcHostNamedActionValue.FloatListValue(22))),
        ),
      ),
    )

    assertEquals(
      listOf<RcPlayerEvent>(
        RcPlayerEvent.HostNamedAction("preview-action", RcHostActionValue.None),
        RcPlayerEvent.HostNamedAction("preview-action", RcHostActionValue.FloatValue(2.5f)),
        RcPlayerEvent.HostNamedAction("preview-action", RcHostActionValue.IntegerValue(7)),
        RcPlayerEvent.HostNamedAction("preview-action", RcHostActionValue.TextValue("payload")),
        RcPlayerEvent.HostNamedAction(
          "preview-action",
          RcHostActionValue.FloatListValue(listOf(1f, 3f)),
        ),
      ),
      events,
    )
  }

  @Test
  fun clickActionsMutateValuesInWireOrderAndEmitTypedHostEvents() {
    val events = mutableListOf<RcPlayerEvent>()
    var invalidations = 0
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0)),
        listOf(
          RcTextData(11, "selected"),
          RcTextData(12, "save"),
          RcTextData(13, "from-preview"),
          RcFloatConstant(42, RcFloatWord.literal(7.5f)),
          RcIntegerExpression(31, 1 shl 2, listOf(2, 3, RcIntegerExpression.ADD)),
          RcFloatExpression(
            32,
            listOf(
              RcFloatWord.literal(2f),
              RcFloatWord.literal(3f),
              RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + 1),
            ),
            null,
          ),
        ),
      )
    val state =
      RcPlayerState(document, eventSink = events::add, onInvalidated = { invalidations++ })

    state.executeClick(
      RcClickActionBlock(
        listOf(
          RcLinkedNode.Operation(RcValueIntegerChangeAction(20, 4)),
          RcLinkedNode.Operation(RcValueStringChangeAction(21, 11)),
          RcLinkedNode.Operation(RcValueFloatChangeAction(22, RcFloatWord(0x7fc0002a))),
          RcLinkedNode.Operation(RcValueIntegerExpressionChangeAction(23L, 31L)),
          RcLinkedNode.Operation(RcValueFloatExpressionChangeAction(24, 32)),
          RcLinkedNode.Operation(RcHostNamedAction(12, RcHostNamedActionValue.IntegerValue(23))),
          RcLinkedNode.Operation(RcHostMetadataAction(78, 13)),
          RcLinkedNode.Operation(RcHostAction(77)),
        ),
      ),
    )

    assertEquals(4, state.integer(20))
    assertEquals("selected", state.text(21))
    assertEquals(7.5f, state.resolve(RcFloatWord(0x7fc00016)))
    assertEquals(5, state.integer(23))
    assertEquals(5f, state.resolve(RcFloatWord(0x7fc00018)))
    assertEquals(
      listOf<RcPlayerEvent>(
        RcPlayerEvent.HostNamedAction("save", RcHostActionValue.IntegerValue(5)),
        RcPlayerEvent.HostActionMetadata(78, "from-preview"),
        RcPlayerEvent.HostAction(77),
      ),
      events,
    )
    assertEquals(1, invalidations)
  }

  /**
   * `rememberMutableRemoteFloat(0.5f)` is declared as a constant float expression that the flat
   * operation list replays every frame. A value-change action writes through AndroidX's
   * `overrideFloat`, which makes the id ignore the declaration from then on; without that the next
   * frame put the declared value back and no stepper, slider or switch ever visibly moved.
   */
  @Test
  fun anActionWriteSurvivesTheDeclarationsThatReplayEveryFrame() {
    val declaredFloat = RcFloatExpression(50, listOf(RcFloatWord.literal(0.5f)), null)
    val declaredInteger = RcIntegerExpression(51, 1 shl 2, listOf(2, 3, RcIntegerExpression.ADD))
    val stepUp =
      RcFloatExpression(
        52,
        listOf(
          RcFloatWord(0x7fc00000 or 50),
          RcFloatWord.literal(0.25f),
          RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + 1),
        ),
        null,
      )
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(declaredFloat, declaredInteger, stepUp),
        ),
      )
    state.applyFloatExpression(declaredFloat)
    state.applyIntegerExpression(declaredInteger)
    assertEquals(0.5f, state.resolve(RcFloatWord(0x7fc00000 or 50)))
    assertEquals(5, state.integer(51))

    val click =
      RcClickActionBlock(
        listOf(
          RcLinkedNode.Operation(RcValueFloatExpressionChangeAction(50, 52)),
          RcLinkedNode.Operation(RcValueIntegerChangeAction(51, 9)),
        ),
      )
    state.executeClick(click)
    // The next frame replays the declarations, exactly as the document's operation list does.
    state.beginFrame()
    state.applyFloatExpression(declaredFloat)
    state.applyIntegerExpression(declaredInteger)
    assertEquals(0.75f, state.resolve(RcFloatWord(0x7fc00000 or 50)))
    assertEquals(9, state.integer(51))

    // And it is a value the action keeps owning: the second press steps from the first.
    state.executeClick(click)
    state.applyFloatExpression(declaredFloat)
    assertEquals(1.0f, state.resolve(RcFloatWord(0x7fc00000 or 50)))
  }

  @Test
  fun dynamicFloatListsResolveReferencesUpdateAndResetWhenResized() {
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(0, 1, 0)),
          listOf(
            RcFloatConstant(7, RcFloatWord.literal(3f)),
            RcFloatConstant(8, RcFloatWord.literal(1f)),
            RcFloatConstant(9, RcFloatWord.literal(12f)),
          ),
        ),
      )
    val list = RcDynamicFloatList(0x200070, RcFloatWord(0x7fc00000 or 7))

    state.applyDataOperation(list)
    state.applyDataOperation(
      RcUpdateDynamicFloatList(
        0x200070,
        RcFloatWord(0x7fc00000 or 8),
        RcFloatWord(0x7fc00000 or 9),
      ),
    )
    state.applyDataOperation(
      RcUpdateDynamicFloatList(0x200070, RcFloatWord.literal(99f), RcFloatWord.literal(100f)),
    )

    state.applyFloatExpression(
      RcFloatExpression(
        10,
        listOf(
          RcFloatWord(0xff800000.toInt() or 0x200070),
          RcFloatWord.literal(1f),
          RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + 32),
        ),
        null,
      ),
    )

    assertContentEquals(floatArrayOf(0f, 12f, 0f), state.floatValues(0x200070))
    assertEquals(12f, state.resolve(RcFloatWord(0x7fc00000 or 10)))
    state.setFloat(7, 2f)
    state.applyDataOperation(list)
    assertContentEquals(floatArrayOf(0f, 0f), state.floatValues(0x200070))
  }

  @Test
  fun integerExpressionsResolveDynamicIdsAndFeedTheIntegerStore() {
    val state =
      RcPlayerState(RcDocument(RcHeader(RcVersion(0, 1, 0)), listOf(RcIntegerConstant(7, 11))))
    val mask = (1 shl 0) or (1 shl 2)

    state.applyIntegerExpression(
      RcIntegerExpression(8, mask, listOf(7, 5, RcIntegerExpression.ADD)),
    )

    assertEquals(16, state.integer(8))
  }

  @Test
  fun colorExpressionsCoverInterpolationHsvArgbAndDynamicAlpha() {
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(0, 1, 0)),
          listOf(
            RcColorConstant(7, 0xff000000.toInt()),
            RcColorConstant(8, 0xffffffff.toInt()),
            RcFloatConstant(20, RcFloatWord.literal(.25f)),
          ),
        ),
      )

    state.applyColorExpression(
      RcColorExpression(30, RcColorExpression.ID_ID_INTERPOLATE, 7, 8, .5f.toRawBits()),
    )
    state.applyColorExpression(
      RcColorExpression(
        31,
        (128 shl 16) or RcColorExpression.HSV_MODE,
        .5f.toRawBits(),
        1f.toRawBits(),
        1f.toRawBits(),
      ),
    )
    state.applyColorExpression(
      RcColorExpression(
        32,
        (512 shl 16) or RcColorExpression.ARGB_MODE,
        .25f.toRawBits(),
        .5f.toRawBits(),
        .75f.toRawBits(),
      ),
    )
    state.applyColorExpression(
      RcColorExpression(
        33,
        (20 shl 16) or RcColorExpression.IDARGB_MODE,
        1f.toRawBits(),
        0f.toRawBits(),
        0f.toRawBits(),
      ),
    )

    assertEquals(0xffbababa.toInt(), state.color(30))
    assertEquals(0x8000ffff.toInt(), state.color(31))
    assertEquals(0x804080bf.toInt(), state.color(32))
    assertEquals(0x40ff0000, state.color(33))
  }

  @Test
  fun colorThemeUsesTheSameLightExactMatchAsAndroidX() {
    val state = RcPlayerState(RcDocument(RcHeader(RcVersion(0, 1, 0)), emptyList()))
    val operation = RcColorTheme(40, 2, 3, 4, 0xffeeeeee.toInt(), 0xff111111.toInt())

    state.applyColorTheme(operation, RcTheme.LIGHT)
    assertEquals(0xffeeeeee.toInt(), state.color(40))
    state.applyColorTheme(operation, RcTheme.DARK)
    assertEquals(0xff111111.toInt(), state.color(40))
    state.applyColorTheme(operation, RcTheme.UNSPECIFIED)
    assertEquals(0xff111111.toInt(), state.color(40))
  }

  @Test
  fun colorAttributesMatchAndroidXNormalizedComponents() {
    val state =
      RcPlayerState(
        RcDocument(RcHeader(RcVersion(0, 1, 0)), listOf(RcColorConstant(7, 0x804080c0.toInt()))),
      )
    val expected =
      listOf(7f / 12f, 2f / 3f, 192f / 255f, 64f / 255f, 128f / 255f, 192f / 255f, 128f / 255f)

    expected.forEachIndexed { type, value ->
      val outId = 20 + type
      state.applyColorAttribute(RcColorAttribute(outId, 7, type))
      assertEquals(value, state.resolve(RcFloatWord(0x7fc00000 + outId)), 0.000001f)
    }
  }

  @Test
  fun imageAttributesReportALoadedUrlBitmapsOwnSize() {
    val url = "https://example.com/a.png".encodeToByteArray()
    val document =
      RcDocument(
        RcHeader(RcVersion(0, 1, 0)),
        listOf(
          RcBitmapData(7, 1, 1, RcBitmapData.TYPE_PNG, RcBitmapData.ENCODING_URL, url),
          RcBitmapData(8, 13, 17, RcBitmapData.TYPE_RAW8, 0, ByteArray(221)),
        ),
      )
    val state = RcPlayerState(document)
    val width = RcImageAttribute(20, 7, RcImageAttribute.IMAGE_WIDTH, emptyList())

    state.applyImageAttribute(width)
    assertEquals(1f, state.resolve(RcFloatWord(0x7fc00014)))

    state.setLoadedImageSize(7, 640, 480)
    state.setLoadedImageSize(8, 26, 34)
    state.applyImageAttribute(width)
    state.applyImageAttribute(RcImageAttribute(21, 7, RcImageAttribute.IMAGE_HEIGHT, emptyList()))
    state.applyImageAttribute(RcImageAttribute(22, 8, RcImageAttribute.IMAGE_WIDTH, emptyList()))

    assertEquals(640f, state.resolve(RcFloatWord(0x7fc00014)))
    assertEquals(480f, state.resolve(RcFloatWord(0x7fc00015)))
    // A declared size that is not a placeholder stays authoritative.
    assertEquals(13f, state.resolve(RcFloatWord(0x7fc00016)))
  }

  @Test
  fun imageAttributesUseAuthoritativeDeclaredDimensions() {
    val document =
      RcDocument(
        RcHeader(RcVersion(0, 1, 0)),
        listOf(RcBitmapData(7, 13, 17, RcBitmapData.TYPE_RAW8, 0, ByteArray(221))),
      )
    val state = RcPlayerState(document)

    state.applyImageAttribute(RcImageAttribute(20, 7, RcImageAttribute.IMAGE_WIDTH, emptyList()))
    state.applyImageAttribute(RcImageAttribute(21, 7, RcImageAttribute.IMAGE_HEIGHT, emptyList()))

    assertEquals(13f, state.resolve(RcFloatWord(0x7fc00014)))
    assertEquals(17f, state.resolve(RcFloatWord(0x7fc00015)))
  }

  @Test
  fun exposesLastRootMetadataAndNamedVariables() {
    val first = RcRootContentBehavior(0, 34, 2, 1)
    val last = RcRootContentBehavior(0, 34, 2, 4)
    val document =
      RcDocument(
        RcHeader(RcVersion(0, 1, 0)),
        listOf(
          first,
          RcTextData(8, "Weather card"),
          RcRootContentDescription(8),
          RcNamedVariable(9, 1, "USER:temperature"),
          last,
        ),
      )

    val state = RcPlayerState(document)

    assertEquals(last, state.rootContentBehavior)
    assertEquals("Weather card", state.rootContentDescription)
    assertEquals(9, state.namedVariable("USER:temperature")?.id)
  }

  @Test
  fun appliesTypedHostOverridesByAndroidXVariableName() {
    val document =
      RcDocument(
        RcHeader(RcVersion(0, 1, 0)),
        listOf(RcNamedVariable(9, RcNamedVariable.FLOAT_TYPE, "USER:temperature")),
      )

    val state = RcPlayerState(document, mapOf("USER:temperature" to RcNamedValue.FloatValue(21.5f)))

    assertEquals(
      21.5f,
      state.resolve(ee.schimke.composeai.rcplayer.protocol.RcFloatWord(0x7fc00009)),
    )
    assertFailsWith<IllegalArgumentException> {
      state.setNamedValue("USER:temperature", RcNamedValue.Text("wrong type"))
    }
  }

  @Test
  fun evaluatesAndroidXMatrixVectorMath() {
    val matrix =
      RcMatrixConstant(
        20,
        0,
        listOf(1f, 0f, 0f, 2f, 0f, 1f, 0f, 3f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f)
          .map(RcFloatWord::literal),
      )
    val state = RcPlayerState(RcDocument(RcHeader(RcVersion(0, 1, 0)), listOf(matrix)))

    state.applyMatrixVectorMath(
      RcMatrixVectorMath(
        type = 0,
        outputs = listOf(30, 31),
        matrixId = 20,
        inputs = listOf(RcFloatWord.literal(4f), RcFloatWord.literal(5f)),
      ),
    )

    assertEquals(6f, state.resolve(RcFloatWord(0x7fc00000 or 30)))
    assertEquals(8f, state.resolve(RcFloatWord(0x7fc00000 or 31)))
  }

  @Test
  fun matrixExpressionResolvesVariablesBeforeVectorMath() {
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(0, 1, 0)),
          listOf(RcFloatConstant(12, RcFloatWord.literal(6f))),
        ),
      )
    val expression =
      RcMatrixExpression(
        id = 20,
        type = 0,
        expression =
          listOf(
            RcFloatWord(0x7fc00000 or 12),
            RcFloatWord.literal(7f),
            RcMatrixEvaluator.operator(8),
          ),
      )

    state.applyMatrixExpression(expression)
    state.applyMatrixVectorMath(
      RcMatrixVectorMath(
        type = 0,
        outputs = listOf(30, 31),
        matrixId = 20,
        inputs = listOf(RcFloatWord.literal(1f), RcFloatWord.literal(2f)),
      ),
    )

    assertEquals(7f, state.resolve(RcFloatWord(0x7fc00000 or 30)))
    assertEquals(9f, state.resolve(RcFloatWord(0x7fc00000 or 31)))
  }

  @Test
  fun evaluatesTextOperationsInWireOrder() {
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(0, 1, 0)),
          listOf(RcTextData(1, "Remote"), RcTextData(2, " Compose")),
        ),
      )

    state.applyTextOperation(RcTextMerge(3, 1, 2))
    state.applyTextOperation(RcTextSubtext(4, 3, RcFloatWord.literal(7f), RcFloatWord.literal(-1f)))
    state.applyTextOperation(RcTextLength(5, 4))
    state.applyTextOperation(
      RcTextTransform(6, 3, RcFloatWord.literal(0f), RcFloatWord.literal(-1f), 2),
    )

    assertEquals("Compose", state.text(4))
    assertEquals(7f, state.resolve(RcFloatWord(0x7fc00000 or 5)))
    assertEquals("REMOTE COMPOSE", state.text(6))
  }

  @Test
  fun replaysLayoutContentDataOperationsAfterEveryFrameReset() {
    // The shape WatchScreenRemote uses: a card title chosen at render time out of an id list, with
    // the index computed by an integer expression sitting in the same LayoutComponentContent.
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(0, 1, 0)),
          listOf(
            RcTextData(66, "Morning run (0)"),
            RcTextData(67, "Morning run"),
            RcIdList(2097194, listOf(66, 67)),
          ),
        ),
      )
    val operations =
      listOf<RcLinkedNode>(
        RcLinkedNode.Operation(RcIntegerExpression(69, 0, listOf(1))),
        RcLinkedNode.Operation(RcTextLookupInt(70, 2097194, 69)),
      )

    // beginFrame resets derived text, so a single application at load would not survive a frame.
    state.beginFrame()
    assertNull(state.text(70))

    state.applyContentStateOperations(operations)
    assertEquals("Morning run", state.text(70))

    state.beginFrame()
    assertNull(state.text(70))
    state.applyContentStateOperations(operations)
    assertEquals("Morning run", state.text(70))
  }

  @Test
  fun replaysFloatProducersBeforeTheTextOperationsThatReadThem() {
    val state = RcPlayerState(RcDocument(RcHeader(RcVersion(0, 1, 0)), emptyList()))
    state.setFloat(10, 2f)
    val operations =
      listOf<RcLinkedNode>(
        RcLinkedNode.Operation(
          RcFloatExpression(
            11,
            listOf(
              RcFloatWord(0x7fc00000 or 10),
              RcFloatWord.literal(3f),
              RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + 3),
            ),
            null,
          ),
        ),
        RcLinkedNode.Operation(RcTextFromFloat(12, RcFloatWord(0x7fc00000 or 11), 1, 0, 0)),
      )

    state.beginFrame()
    state.applyContentStateOperations(operations)

    // Without the float expression the reference resolves to its own NaN bits and formats as junk.
    assertEquals("6", state.text(12))
  }

  @Test
  fun replaysColorExpressionsUsedByLayoutModifiers() {
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(0, 1, 0)),
          listOf(RcColorConstant(7, 0xff000000.toInt()), RcColorConstant(8, 0xffffffff.toInt())),
        ),
      )
    val operations =
      listOf<RcLinkedNode>(
        RcLinkedNode.Operation(
          RcColorExpression(30, RcColorExpression.ID_ID_INTERPOLATE, 7, 8, .5f.toRawBits()),
        ),
      )

    assertEquals(0, state.color(30))
    state.applyContentStateOperations(operations)

    assertEquals(0xffbababa.toInt(), state.color(30))
  }

  @Test
  fun preservesParentThemeWithoutLeakingAChildThemeIntoItsSibling() {
    val state = RcPlayerState(RcDocument(RcHeader(RcVersion(0, 1, 0)), emptyList()))
    val tree =
      listOf(
        RcLinkedNode.Container(
          RcRootLayout(1),
          listOf(
            RcLinkedNode.Operation(RcTheme(RcTheme.LIGHT)),
            RcLinkedNode.Container(
              RcLayoutContent(2),
              listOf(
                RcLinkedNode.Operation(
                  RcColorTheme(30, 0, 0, 0, 0xffeeeeee.toInt(), 0xff111111.toInt()),
                ),
              ),
            ),
            RcLinkedNode.Container(
              RcLayoutContent(3),
              listOf(
                RcLinkedNode.Operation(RcTheme(RcTheme.DARK)),
                RcLinkedNode.Operation(
                  RcColorTheme(31, 0, 0, 0, 0xffabcdef.toInt(), 0xff123456.toInt()),
                ),
              ),
            ),
            RcLinkedNode.Container(
              RcLayoutContent(4),
              listOf(
                RcLinkedNode.Operation(
                  RcColorTheme(32, 0, 0, 0, 0xfffedcba.toInt(), 0xff654321.toInt()),
                ),
              ),
            ),
          ),
        ),
      )

    state.applyLayoutContentStateOperations(tree, RcTheme.LIGHT)

    assertEquals(0xffeeeeee.toInt(), state.color(30))
    assertEquals(0, state.color(31))
    assertEquals(0xfffedcba.toInt(), state.color(32))
  }

  @Test
  fun replaysTheValuesACanvasOperationsBlockPublishesForItsLaterSiblings() {
    // The block's *draw* is the draw phase's business, but the ids it publishes are read by
    // siblings that come later in the document and resolve during composition, which runs first.
    // AndroidX executes one flat list in wire order and always sees them; skipping the scope left
    // them at 0. `remote-m3`'s disabled button is the case that showed it: the label's alpha comes
    // from a `ColorAttribute` over the container colour decomposed inside the block, so the label
    // rendered fully transparent over a container the same chain painted correctly.
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(0, 1, 0)),
          listOf(RcColorConstant(7, 0x80ffffff.toInt())),
        ),
      )
    val tree =
      listOf(
        RcLinkedNode.Container(
          RcRootLayout(1),
          listOf(
            RcLinkedNode.Container(
              RcLayoutContent(2),
              listOf(
                RcLinkedNode.Container(
                  RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
                  listOf(
                    RcLinkedNode.Operation(RcColorAttribute(30, 7, RcColorAttribute.COLOR_ALPHA)),
                  ),
                ),
                // The sibling that reads it — the shape the label's colour chain has.
                RcLinkedNode.Operation(
                  RcFloatExpression(31, listOf(RcFloatWord(0x7fc00000 or 30)), null),
                ),
              ),
            ),
          ),
        ),
      )

    state.applyLayoutContentStateOperations(tree)

    assertEquals(0.5019608f, state.resolve(RcFloatWord(0x7fc00000 or 30)))
    assertEquals(0.5019608f, state.resolve(RcFloatWord(0x7fc00000 or 31)))
  }

  @Test
  fun replaysColorAttributesAfterTheColorExpressionsTheyRead() {
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(0, 1, 0)),
          listOf(RcColorConstant(7, 0xff000000.toInt()), RcColorConstant(8, 0xffffffff.toInt())),
        ),
      )
    val operations =
      listOf<RcLinkedNode>(
        RcLinkedNode.Operation(
          RcColorExpression(30, RcColorExpression.ID_ID_INTERPOLATE, 7, 8, .5f.toRawBits()),
        ),
        RcLinkedNode.Operation(RcColorAttribute(31, 30, RcColorAttribute.COLOR_BRIGHTNESS)),
      )

    state.applyContentStateOperations(operations)

    assertEquals(0.7294118f, state.resolve(RcFloatWord(0x7fc00000 or 31)))
  }

  @Test
  fun evaluatesAndroidXCollectionLookupsIntoTypedStores() {
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(0, 1, 0)),
          listOf(
            RcTextData(1, "zero"),
            RcTextData(2, "one"),
            RcTextData(3, "temperature"),
            RcIntegerConstant(4, 1),
            RcFloatConstant(5, RcFloatWord.literal(21.5f)),
            RcIdList(10, listOf(1, 2)),
            RcIdMap(11, listOf(RcDataMapEntry("temperature", RcIdMap.TYPE_FLOAT, 5))),
          ),
        ),
      )

    state.applyTextOperation(RcTextLookup(20, 10, RcFloatWord.literal(1f)))
    state.applyTextOperation(RcTextLookupInt(21, 10, 4))
    state.applyDataOperation(RcIdLookup(22, 10, RcFloatWord.literal(0f)))
    state.applyDataOperation(RcDataMapLookup(23, 11, 3))

    assertEquals("one", state.text(20))
    assertEquals("one", state.text(21))
    assertEquals(1, state.integer(22))
    assertEquals(21.5f, state.resolve(RcFloatWord(0x7fc00000 or 23)))
  }

  @Test
  fun aLookupThatSwitchesToAConstantNoLongerReadsTheClock() {
    val pulse =
      RcFloatExpression(
        6,
        listOf(RcFloatWord(0x7fc00000 or RcSystemVariables.CONTINUOUS_SEC)),
        animation = null,
      )
    val state =
      RcPlayerState(
        RcDocument(
          RcHeader(RcVersion(0, 1, 0)),
          listOf(
            RcTextData(3, "value"),
            RcFloatConstant(5, RcFloatWord.literal(21.5f)),
            pulse,
            RcIdMap(11, listOf(RcDataMapEntry("value", RcIdMap.TYPE_FLOAT, 6))),
            RcIdMap(12, listOf(RcDataMapEntry("value", RcIdMap.TYPE_FLOAT, 5))),
          ),
        ),
      )
    state.applyFloatExpression(pulse)
    val output = RcFloatWord(0x7fc00000 or 23)

    state.applyDataOperation(RcDataMapLookup(23, 11, 3))
    state.forgetRecentClockReads()
    state.resolve(output)
    assertTrue(state.readContinuousClockRecently, "the copy of the pulse did not read the clock")

    state.applyDataOperation(RcDataMapLookup(23, 12, 3))
    state.forgetRecentClockReads()
    state.resolve(output)
    assertFalse(state.readContinuousClockRecently, "the constant still read the clock")
  }
}

/** A float word that reads the value at [id]: a NaN whose payload is the id (`Utils.asNan`). */
private fun reference(id: Int) = RcFloatWord(0x7fc00000 or id)

/**
 * `TextFromFloat` of the value at [valueId] as its whole digits: up to 255 before the point, none
 * after; flags 517 are AndroidX `PAD_AFTER_NONE or PAD_PRE_NONE or OPTIONS_ROUNDING`.
 */
private fun wholeNumberText(outId: Int, valueId: Int) =
  RcTextFromFloat(outId, reference(valueId), digitsBefore = 255, digitsAfter = 0, flags = 517)

/** A touch-up that sends text [textId] as the host action named by text [nameId]. */
private fun sendTextAction(nameId: Int, textId: Int) =
  RcTouchActionBlock(
    RcTouchActionType.UP,
    listOf(
      RcLinkedNode.Operation(RcHostNamedAction(nameId, RcHostNamedActionValue.TextValue(textId))),
    ),
  )

/** The event a host action named "ha" sends with [text]. */
private fun hostText(text: String): RcPlayerEvent =
  RcPlayerEvent.HostNamedAction("ha", RcHostActionValue.TextValue(text))

/** AndroidX AnimatedFloatExpression ADD. */
private const val ADD_OPERATOR = 1

/** AndroidX AnimatedFloatExpression MUL. */
private const val MUL_OPERATOR = 3

/** AndroidX AnimatedFloatExpression COPY_SIGN. */
private const val COPY_SIGN_OPERATOR = 12

/** The NaN-boxed word for AndroidX float operator [index]. */
private fun operator(index: Int) =
  RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + index)
