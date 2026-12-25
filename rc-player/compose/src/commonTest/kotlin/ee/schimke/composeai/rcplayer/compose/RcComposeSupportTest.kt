package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.Alignment
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.semantics.Role
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcAccessibilitySemantics
import ee.schimke.composeai.rcplayer.protocol.RcAnimationSpec
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCanvasContent
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcCollapsibleColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcCollapsibleRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcColorAttribute
import ee.schimke.composeai.rcplayer.protocol.RcColorExpression
import ee.schimke.composeai.rcplayer.protocol.RcColorTheme
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcConditionalOperations
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcCustomLayout
import ee.schimke.composeai.rcplayer.protocol.RcDataMapEntry
import ee.schimke.composeai.rcplayer.protocol.RcDataMapLookup
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFitBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatFunctionCall
import ee.schimke.composeai.rcplayer.protocol.RcFloatFunctionDefine
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcFlowLayout
import ee.schimke.composeai.rcplayer.protocol.RcFontData
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerAttribute
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerModifier
import ee.schimke.composeai.rcplayer.protocol.RcHapticFeedback
import ee.schimke.composeai.rcplayer.protocol.RcHapticType
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcHostMetadataAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedActionValue
import ee.schimke.composeai.rcplayer.protocol.RcIdList
import ee.schimke.composeai.rcplayer.protocol.RcIdMap
import ee.schimke.composeai.rcplayer.protocol.RcImageAttribute
import ee.schimke.composeai.rcplayer.protocol.RcImpulseProcess
import ee.schimke.composeai.rcplayer.protocol.RcImpulseStart
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression
import ee.schimke.composeai.rcplayer.protocol.RcLayoutAnimation
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcLoopOperation
import ee.schimke.composeai.rcplayer.protocol.RcMarqueeModifier
import ee.schimke.composeai.rcplayer.protocol.RcMultiClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcMultiClickType
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcOperationProfile
import ee.schimke.composeai.rcplayer.protocol.RcOperationProfiles
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextAttribute
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextLookup
import ee.schimke.composeai.rcplayer.protocol.RcTextLookupInt
import ee.schimke.composeai.rcplayer.protocol.RcTextMeasure
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.protocol.RcTextStyle
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import ee.schimke.composeai.rcplayer.protocol.RcTimeAttribute
import ee.schimke.composeai.rcplayer.protocol.RcTimeAttributeType
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatExpressionChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerExpressionChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWakeIn
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue

val RcComposeSupportTest by testSuite {
  test("custom components require a declared and registered host renderer") {
    val custom = RcCustomLayout(3, 30, 42, emptyList())
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val layout = listOf(RcRootLayout(1), RcLayoutContent(2), custom, end, end, end)
    val missingConfig = RcDocument(header, layout).composeSupportReport()
    assertEquals(
      listOf("config text id 42 is not declared"),
      missingConfig.issues.map { it.detail },
    )

    val document = RcDocument(header, listOf(RcTextData(42, "slot:hero")) + layout)
    assertEquals(
      "host custom component 'slot:hero' is not registered",
      document.composeSupportReport().issues.single().detail,
    )
    assertTrue(
      document.composeSupportReport(availableCustomComponents = setOf("slot:hero")).fullyRenderable,
    )
  }

  test("a NaN padding edge is no inset") {
    // Compose's `Dp.roundToPx` takes NaN to 0 px (Density.kt:55-57, `Math.round`).
    val finiteEdge = 10f

    val bothNaN = rcCombinedPaddingPixels(first = Float.NaN, second = Float.NaN)
    val leadingNaN = rcCombinedPaddingPixels(first = Float.NaN, second = finiteEdge)
    val trailingNaN = rcCombinedPaddingPixels(first = finiteEdge, second = Float.NaN)

    assertEquals(0, bothNaN)
    assertEquals(finiteEdge.toInt(), leadingNaN)
    assertEquals(finiteEdge.toInt(), trailingNaN)
  }

  test("omitted matrix pivot uses the origin") {
    assertEquals(Offset.Zero, rcMatrixPivot(Float.NaN, Float.NaN))
    assertEquals(Offset.Zero, rcMatrixPivot(Float.NaN, 12f))
    assertEquals(Offset(3f, 4f), rcMatrixPivot(3f, 4f))
  }

  test("dp typed operation values follow document density behavior") {
    assertEquals(52f, rcDpTypedPixels(52f, 2f, RcHeader.DENSITY_BEHAVIOR_LEGACY))
    assertEquals(52f, rcDpTypedPixels(52f, 2f, RcHeader.DENSITY_BEHAVIOR_PIXELS))
    assertEquals(104f, rcDpTypedPixels(52f, 2f, RcHeader.DENSITY_BEHAVIOR_DP))
  }

  test("literal text font sizes are dp typed but variables are pixels") {
    val literal = RcFloatWord.literal(14f)
    val variable = RcFloatWord(0x7f800000 or 42)
    assertEquals(14f, rcTextFontSizePixels(literal, 14f, 2f, RcHeader.DENSITY_BEHAVIOR_LEGACY))
    assertEquals(14f, rcTextFontSizePixels(literal, 14f, 2f, RcHeader.DENSITY_BEHAVIOR_PIXELS))
    assertEquals(28f, rcTextFontSizePixels(literal, 14f, 2f, RcHeader.DENSITY_BEHAVIOR_DP))
    assertEquals(30f, rcTextFontSizePixels(variable, 30f, 2f, RcHeader.DENSITY_BEHAVIOR_DP))
  }

  test("dimension constraints retain their AndroidX legacy exception") {
    assertEquals(52f, rcDimensionConstraintDp(52f, 2f, RcHeader.DENSITY_BEHAVIOR_LEGACY))
    assertEquals(26f, rcDimensionConstraintDp(52f, 2f, RcHeader.DENSITY_BEHAVIOR_PIXELS))
    assertEquals(52f, rcDimensionConstraintDp(52f, 2f, RcHeader.DENSITY_BEHAVIOR_DP))
  }

  test("bounded control flow is shared by wasm and iOS profiles") {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val document =
      RcDocument(
        header,
        listOf(
          RcConditionalOperations(
            RcConditionalOperations.LESS_THAN,
            RcFloatWord.literal(1f),
            RcFloatWord.literal(2f),
          ),
          RcLoopOperation(
            20,
            RcFloatWord.literal(0f),
            RcFloatWord.literal(1f),
            RcFloatWord.literal(3f),
          ),
          end,
          end,
        ),
      )

    assertTrue(document.composeSupportReport(RcOperationProfiles.CMP_WASM_ALPHA18).fullyRenderable)
    assertTrue(document.composeSupportReport(RcOperationProfiles.CMP_IOS_ALPHA18).fullyRenderable)
  }

  test("malformed or unbounded control flow is rejected clearly") {
    val document =
      RcDocument(
        header,
        listOf(
          RcConditionalOperations(99, RcFloatWord.literal(1f), RcFloatWord.literal(2f)),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcLoopOperation(
            20,
            RcFloatWord.literal(0f),
            RcFloatWord.literal(0f),
            RcFloatWord.literal(3f),
          ),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
      )

    assertEquals(
      listOf("condition type 99 is not implemented", "literal step cannot be zero"),
      document.composeSupportReport(RcOperationProfiles.CMP_WASM_ALPHA18).issues.map { it.detail },
    )
  }

  test("diagnostics are portable and require their text declaration") {
    val valid =
      RcDocument(
        header,
        listOf(
          ee.schimke.composeai.rcplayer.protocol.RcTextData(10, "debug"),
          ee.schimke.composeai.rcplayer.protocol.RcRemark("comment"),
          ee.schimke.composeai.rcplayer.protocol.RcDebugMessage(10, RcFloatWord.literal(1f), 0),
        ),
      )

    assertTrue(valid.composeSupportReport(RcOperationProfiles.CMP_WASM_ALPHA18).fullyRenderable)
    assertTrue(valid.composeSupportReport(RcOperationProfiles.CMP_IOS_ALPHA18).fullyRenderable)

    val invalid =
      RcDocument(
        header,
        listOf(
          ee.schimke.composeai.rcplayer.protocol.RcDebugMessage(99, RcFloatWord.literal(1f), 0),
        ),
      )
    assertEquals(
      "text id 99 is not declared",
      invalid.composeSupportReport(RcOperationProfiles.CMP_WASM_ALPHA18).issues.single().detail,
    )
  }

  test("text ids produced by runtime text operations count as declared") {
    val document =
      RcDocument(
        header,
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcTextData(66, "Heart rate"),
          RcTextData(67, "Morning run"),
          RcIdList(2097194, listOf(66, 67)),
          RcIntegerConstant(69, 1),
          RcTextLookupInt(70, 2097194, 69),
          RcCoreText(70, listOf(RcTextStyleProperty.IntValue(1, 10))),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcTextLookup(71, 2097194, RcFloatWord.literal(0f)),
          RcCoreText(71, listOf(RcTextStyleProperty.IntValue(1, 11))),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcTextMerge(72, 66, 67),
          RcCoreText(72, listOf(RcTextStyleProperty.IntValue(1, 12))),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcLayoutContent(3),
        ) + List(3) { RcNoArg(RcOpcodes.CONTAINER_END) },
      )

    assertEquals(
      emptyList(),
      document.composeSupportReport(RcOperationProfiles.CMP_WASM_ALPHA18).issues.map { it.detail },
    )
    assertTrue(document.composeSupportReport(RcOperationProfiles.CMP_IOS_ALPHA18).fullyRenderable)
  }

  test("data map lookup declares text only for maps that can yield a string") {
    fun document(entryType: Int) =
      RcDocument(
        header,
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcTextData(40, "temperature"),
          RcFloatConstant(41, RcFloatWord.literal(21.5f)),
          RcIdMap(42, listOf(RcDataMapEntry("temperature", entryType, 41))),
          RcDataMapLookup(43, 42, 40),
          RcCoreText(43, listOf(RcTextStyleProperty.IntValue(1, 10))),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcLayoutContent(3),
        ) + List(3) { RcNoArg(RcOpcodes.CONTAINER_END) },
      )

    assertTrue(
      document(RcIdMap.TYPE_STRING)
        .composeSupportReport(RcOperationProfiles.CMP_WASM_ALPHA18)
        .fullyRenderable,
    )
    // A float entry writes the float store, so the CoreText would render empty rather than fail.
    assertEquals(
      "text id 43 is not declared",
      document(RcIdMap.TYPE_FLOAT)
        .composeSupportReport(RcOperationProfiles.CMP_WASM_ALPHA18)
        .issues
        .single()
        .detail,
    )
  }

  test("portable animation specs are shared by wasm and iOS profiles") {
    val document = RcDocument(header, listOf(animationSpec()))

    assertTrue(document.composeSupportReport(RcOperationProfiles.CMP_WASM_ALPHA18).fullyRenderable)
    assertTrue(document.composeSupportReport(RcOperationProfiles.CMP_IOS_ALPHA18).fullyRenderable)
  }

  test("particle exit variants are rejected clearly on both cmp profiles") {
    val document =
      RcDocument(header, listOf(animationSpec().copy(exitAnimation = RcLayoutAnimation.Particle)))

    val wasm = document.composeSupportReport(RcOperationProfiles.CMP_WASM_ALPHA18)
    val ios = document.composeSupportReport(RcOperationProfiles.CMP_IOS_ALPHA18)
    assertEquals("exit animation 7 requires ParticleAnimation", wasm.issues.single().detail)
    assertEquals(wasm.issues, ios.issues)
  }

  test("impulse containers are shared by wasm and iOS profiles") {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val document =
      RcDocument(
        header,
        listOf(
          RcImpulseStart(RcFloatWord.literal(1f), RcFloatWord.literal(0f)),
          RcImpulseProcess,
          end,
          end,
        ),
      )

    assertTrue(document.composeSupportReport(RcOperationProfiles.CMP_WASM_ALPHA18).fullyRenderable)
    assertTrue(document.composeSupportReport(RcOperationProfiles.CMP_IOS_ALPHA18).fullyRenderable)
  }

  test("time scheduling is shared by wasm and iOS profiles") {
    val document =
      RcDocument(
        header,
        listOf(
          RcTimeAttribute(20, 0, RcTimeAttributeType.Second),
          RcWakeIn(RcFloatWord.literal(.5f)),
        ),
      )

    assertTrue(document.composeSupportReport(RcOperationProfiles.CMP_WASM_ALPHA18).fullyRenderable)
    assertTrue(document.composeSupportReport(RcOperationProfiles.CMP_IOS_ALPHA18).fullyRenderable)
  }

  test("haptic feedback is an action in both cmp profiles") {
    val document =
      RcDocument(
        header,
        listOf(
          RcMultiClickModifier(RcMultiClickType.SINGLE),
          RcHapticFeedback(RcHapticType.Confirm),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
      )

    assertTrue(document.composeSupportReport(RcOperationProfiles.CMP_WASM_ALPHA18).fullyRenderable)
    assertTrue(document.composeSupportReport(RcOperationProfiles.CMP_IOS_ALPHA18).fullyRenderable)
  }

  test("marquee is shared by wasm and iOS profiles") {
    val document =
      RcDocument(
        header,
        listOf(
          RcMarqueeModifier(
            iterations = 3,
            animationMode = 1,
            repeatDelayMillis = RcFloatWord.literal(250f),
            initialDelayMillis = RcFloatWord.literal(500f),
            spacing = RcFloatWord.literal(12f),
            velocity = RcFloatWord.literal(40f),
          ),
        ),
      )

    assertTrue(document.composeSupportReport(RcOperationProfiles.CMP_WASM_ALPHA18).fullyRenderable)
    assertTrue(document.composeSupportReport(RcOperationProfiles.CMP_IOS_ALPHA18).fullyRenderable)
  }

  test("rejects invalid marquee timeline before rendering") {
    val issues = marqueeIssues(repeatDelayMillis = Float.NaN, velocity = 0f)

    assertEquals(listOf("repeat delay must be finite"), issues)
  }

  test("accepts any marquee velocity") {
    val velocities = listOf(-1f, 0f, Float.NaN, Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY)

    val issues = velocities.flatMap { marqueeIssues(repeatDelayMillis = 0f, velocity = it) }

    assertEquals(emptyList(), issues)
  }

  test("action support rejects missing names metadata and expressions precisely") {
    val issues =
      RcDocument(
          header,
          listOf(
            RcHostNamedAction(10, RcHostNamedActionValue.None),
            RcHostMetadataAction(77, 11),
            RcValueIntegerExpressionChangeAction(20L, 31L),
            RcValueFloatExpressionChangeAction(21, 32),
          ),
        )
        .composeSupportReport()
        .issues
        .map { it.detail }

    assertEquals(
      listOf(
        "name text id 10 is not declared",
        "metadata text id 11 is not declared",
        "integer expression id 31 is not declared",
        "float expression id 32 is not declared",
      ),
      issues,
    )
  }

  test("maps every AndroidX accessibility role to compose") {
    assertEquals(
      listOf(
        Role.Button,
        Role.Checkbox,
        Role.Switch,
        Role.RadioButton,
        Role.Tab,
        Role.Image,
        Role.DropdownList,
        Role.ValuePicker,
        Role.Carousel,
        null,
      ),
      (0..RcAccessibilitySemantics.ROLE_UNKNOWN).map(::androidXSemanticsRole),
    )
  }

  test("accessibility support validates text and action boundaries") {
    val semantics =
      RcAccessibilitySemantics(
        contentDescriptionId = 10,
        role = RcAccessibilitySemantics.ROLE_BUTTON,
        textId = 11,
        stateDescriptionId = 12,
        mode = RcAccessibilitySemantics.MODE_MERGE,
        enabled = false,
        clickable = false,
      )
    val valid =
      RcDocument(
        header,
        listOf(
          RcTextData(10, "Submit"),
          RcTextData(11, "Send"),
          RcTextData(12, "Unavailable"),
          semantics,
        ),
      )
    assertTrue(valid.composeSupportReport().fullyRenderable)

    val issues =
      RcDocument(
          header,
          listOf(
            RcRootLayout(1),
            RcLayoutContent(2),
            RcCanvasLayout(3, 30),
            semantics.copy(textId = 99, clickable = true),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcNoArg(RcOpcodes.CONTAINER_END),
          ),
        )
        .composeSupportReport()
        .issues
        .map { it.detail }
    assertEquals(
      listOf(
        "content description text id 10 is not declared",
        "text text id 99 is not declared",
        "state description text id 12 is not declared",
        "clickable semantics requires a ClickModifierOperation on the same component",
      ),
      issues,
    )
  }

  test("rejects unsupported layout compute variants precisely") {
    val document =
      RcDocument(
        header,
        listOf(
          ee.schimke.composeai.rcplayer.protocol.RcDynamicFloatList(
            42,
            ee.schimke.composeai.rcplayer.protocol.RcFloatWord.literal(6f),
          ),
          ee.schimke.composeai.rcplayer.protocol.RcLayoutCompute(
            type = 9,
            boundsId = 42,
            animateChanges = true,
          ),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
      )

    val details =
      document
        .composeSupportReport()
        .issues
        .filter { it.operation == "LayoutComputeOperation" }
        .map { it.detail }
    assertEquals(
      listOf("type 9 is not implemented", "animated measure transitions are not implemented"),
      details,
    )
  }

  test("align by uses AndroidX maximum anchor for every row child") {
    assertContentEquals(
      intArrayOf(20, 0, 30),
      alignByCrossPositions(100, 40, 4, listOf(10f, 30f, 0f)),
    )
    assertContentEquals(
      intArrayOf(50, 30, 60),
      alignByCrossPositions(100, 40, 2, listOf(10f, 30f, 0f)),
    )
  }

  test("reports paint subcommands that the renderer cannot honor") {
    // 99 is no paint subcommand AndroidX writes, so the renderer has nothing to honor.
    val document = RcDocument(header, listOf(RcPaintData(listOf(99))))

    val support = document.composeSupportReport()

    assertFalse(support.fullyRenderable)
    assertEquals("paint command 99 is not implemented", support.issues.single().detail)
  }

  test("path effects are renderable when dashed or cleared") {
    val pathEffect = 25
    // PaintPathEffects.dash(0f, 10f, 5f), then setPathEffect(null).
    val dash = listOf(pathEffect or (5 shl 16), 1, 0f.toBits(), 2, 10f.toBits(), 5f.toBits())
    val document = RcDocument(header, listOf(RcPaintData(dash + pathEffect)))

    assertTrue(document.composeSupportReport().fullyRenderable)
  }

  test("a path effect the player does not draw is skippable") {
    val pathEffect = 25
    // PaintPathEffects.discrete(4f, 2f): drawn solid, so the document still plays.
    val document =
      RcDocument(
        header,
        listOf(RcPaintData(listOf(pathEffect or (3 shl 16), 2, 4f.toBits(), 2f.toBits()))),
      )

    val report = document.composeSupportReport()

    assertTrue(report.playable)
    assertEquals(RcComposeSupportSeverity.SKIPPABLE, report.issues.single().severity)
    assertEquals("path effect type 2 is not implemented", report.issues.single().detail)
  }

  test("a malformed dash is skippable and a truncated one blocks") {
    val pathEffect = 25
    // Three intervals: Skia takes an even count, so the stroke draws solid.
    val odd =
      listOf(pathEffect or (6 shl 16), 1, 0f.toBits(), 3, 1f.toBits(), 2f.toBits(), 3f.toBits())
    val oddReport = RcDocument(header, listOf(RcPaintData(odd))).composeSupportReport()
    assertTrue(oddReport.playable)
    assertEquals(
      "dash path effect with 3 intervals is malformed",
      oddReport.issues.single().detail,
    )

    val truncated = RcDocument(header, listOf(RcPaintData(listOf(pathEffect or (5 shl 16), 1))))
    assertEquals(
      "paint command 25 is truncated",
      truncated.composeSupportReport().blockingIssues.single().detail,
    )
  }

  test("stroke miter consumes exactly one operand word") {
    val strokeMiter = 6
    val color = 4
    val valid =
      RcDocument(
        header,
        listOf(RcPaintData(listOf(strokeMiter, 10f.toBits(), color, 0xff123456.toInt()))),
      )
    val truncated = RcDocument(header, listOf(RcPaintData(listOf(strokeMiter))))

    assertTrue(valid.composeSupportReport().fullyRenderable)
    assertEquals(
      "paint command 6 is truncated",
      truncated.composeSupportReport().issues.single().detail,
    )
  }

  test("accepts the sampling hints that carry no operand word") {
    // IMAGE_FILTER_QUALITY, ANTI_ALIAS and FILTER_BITMAP pack their value in the command's high
    // bits. Compose owns anti-aliasing and bitmap filtering, so the renderer consumes and ignores
    // them; rejecting one used to reject the paint bundle it sat in, texture and all.
    val document =
      RcDocument(
        header,
        listOf(RcPaintData(listOf(10 or (1 shl 16), 14 or (1 shl 16), 17 or (1 shl 16), 4, 0))),
      )

    assertTrue(document.composeSupportReport().fullyRenderable)
  }

  test("accepts shader reset and rejects external shader ids") {
    assertTrue(
      RcDocument(header, listOf(RcPaintData(listOf(9, 0)))).composeSupportReport().fullyRenderable,
    )
    val issue =
      RcDocument(header, listOf(RcPaintData(listOf(9, 42)))).composeSupportReport().issues.single()
    assertEquals("shader id 42 is not declared", issue.detail)
  }

  test("accepts clear color filter and supported font axes") {
    val fontAxes = 23 or (3 shl 16)
    val document =
      RcDocument(
        header,
        listOf(
          RcPaintData(
            listOf(
              21,
              fontAxes,
              0x77676874,
              RcFloatWord.literal(650f).bits,
              0x6974616c,
              RcFloatWord.literal(1f).bits,
              0x736c6e74,
              RcFloatWord.literal(0f).bits,
            ),
          ),
        ),
      )

    assertTrue(document.composeSupportReport().fullyRenderable)
  }

  test("accepts layout text font axes and still rejects malformed pairs") {
    // The renderer instances the host's face at these axes (see `fontVariationSettings`), so a
    // document carrying them must load — this gate rejecting them is what kept the catalog's
    // variable-font specimens off the browser lane entirely.
    fun coreText(tags: List<Int>, values: List<RcFloatWord>) =
      RcDocument(
        header,
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcTextData(42, "Hamburg"),
          RcTextData(43, "wght"),
          RcCoreText(
            textId = 42,
            properties =
              listOf(
                RcTextStyleProperty.IntArrayValue(20, tags),
                RcTextStyleProperty.FloatArrayValue(21, values),
              ),
          ),
          RcLayoutContent(3),
        ) + List(4) { RcNoArg(RcOpcodes.CONTAINER_END) },
      )

    assertTrue(
      coreText(listOf(43), listOf(RcFloatWord.literal(700f)))
        .composeSupportReport()
        .fullyRenderable,
    )
    // Positional arrays of different lengths cannot say which value belongs to which axis.
    assertEquals(
      "font axis arrays have different sizes",
      coreText(listOf(43), emptyList()).composeSupportReport().issues.single().detail,
    )
  }

  test("rejects malformed or unsupported font axes") {
    val invalidCount =
      RcDocument(header, listOf(RcPaintData(listOf(23 or (9 shl 16)))))
        .composeSupportReport()
        .issues
        .single()
    assertEquals("font axis count 9 is invalid", invalidCount.detail)

    // Any axis is instanced, whether its tag is a text id (what AndroidX writes) or a packed
    // four-character code; only a tag that names nothing is a fault.
    assertTrue(
      RcDocument(
          header,
          listOf(RcTextData(44, "ROND"), RcPaintData(listOf(23 or (1 shl 16), 44, 0))),
        )
        .composeSupportReport()
        .fullyRenderable,
    )
    assertTrue(
      RcDocument(header, listOf(RcPaintData(listOf(23 or (1 shl 16), 0x77647468, 0)))) // wdth
        .composeSupportReport()
        .fullyRenderable,
    )
    val undeclared =
      RcDocument(header, listOf(RcPaintData(listOf(23 or (1 shl 16), 44, 0))))
        .composeSupportReport()
        .issues
        .single()
    assertEquals("font axis tag 44 is not declared", undeclared.detail)
    // A declared tag must still be a four-character OpenType tag: instancing a face at "width"
    // fails and drops the whole family to the default.
    val malformed =
      RcDocument(
          header,
          listOf(RcTextData(44, "width"), RcPaintData(listOf(23 or (1 shl 16), 44, 0))),
        )
        .composeSupportReport()
        .issues
        .single()
    assertEquals("font axis tag \"width\" is not a four-character OpenType tag", malformed.detail)
  }

  test("accepts inline gradients and color filters") {
    val document =
      RcDocument(
        header,
        listOf(
          RcPaintData(
            listOf(
              11,
              2,
              0xffff0000.toInt(),
              0xff0000ff.toInt(),
              0,
              RcFloatWord.literal(0f).bits,
              RcFloatWord.literal(0f).bits,
              RcFloatWord.literal(100f).bits,
              RcFloatWord.literal(100f).bits,
              0,
              13 or (5 shl 16),
              0xffffffff.toInt(),
              20 or (5 shl 16),
              42,
            ),
          ),
        ),
      )

    assertTrue(document.composeSupportReport().fullyRenderable)
  }

  /**
   * AndroidX writes and plays up to 255 colours (the descriptor's low byte); only the first 16 can
   * be colour ids. A smooth multi-stop fade samples more than 16.
   */
  test("accepts gradients up to the wire limit of colors") {
    fun gradient(colors: Int) =
      RcDocument(
        header,
        listOf(
          RcPaintData(
            listOf(11, colors) +
              List(colors) { 0xff000000.toInt() or it } +
              listOf(0) +
              List(4) { RcFloatWord.literal(it * 10f).bits } +
              listOf(0),
          ),
        ),
      )

    assertTrue(gradient(64).composeSupportReport().fullyRenderable)
    assertTrue(gradient(MAX_GRADIENT_COLORS).composeSupportReport().fullyRenderable)
  }

  test("a gradient colour past the id mask is never an id") {
    // Bit 0 marks the first colour as an id; colour 32 must not read it back through a wrapped
    // shift.
    assertTrue(isGradientColorId(1, 0))
    assertFalse(isGradientColorId(1, 32))
    assertFalse(isGradientColorId(0xffff, GRADIENT_COLOR_ID_SLOTS))
  }

  test("rejects malformed gradient stops") {
    val issue =
      RcDocument(
          header,
          listOf(RcPaintData(listOf(11, 2, 0xffff0000.toInt(), 0xff0000ff.toInt(), 1, 0))),
        )
        .composeSupportReport()
        .issues
        .single()

    assertEquals("gradient stop count 1 does not match 2 colors", issue.detail)
  }

  /**
   * `remote-creation-compose` writes the layer's shape as an int attribute, `SHAPE_RECT` for
   * Compose's default `RectangleShape`, so almost every layer it emits carries one. Refusing it
   * refused every such document, a mirrored page indicator among them.
   */
  test("a layer with the writers shape and blur attributes is renderable") {
    val document =
      RcDocument(
        header,
        listOf(
          RcGraphicsLayerModifier(
            listOf(
              RcGraphicsLayerAttribute.FloatValue(
                RcGraphicsLayerModifier.SCALE_X,
                RcFloatWord.literal(-1f),
              ),
              RcGraphicsLayerAttribute.IntValue(
                RcGraphicsLayerModifier.COMPOSITING_STRATEGY,
                1,
              ),
              RcGraphicsLayerAttribute.FloatValue(
                RcGraphicsLayerModifier.TRANSLATION_Z,
                RcFloatWord.literal(4f),
              ),
              RcGraphicsLayerAttribute.FloatValue(
                RcGraphicsLayerModifier.BLUR_RADIUS_X,
                RcFloatWord.literal(4f),
              ),
              RcGraphicsLayerAttribute.IntValue(
                RcGraphicsLayerModifier.BLUR_TILE_MODE,
                RcGraphicsLayerModifier.TILE_MODE_DECAL,
              ),
              RcGraphicsLayerAttribute.IntValue(
                RcGraphicsLayerModifier.SHAPE,
                RcGraphicsLayerModifier.SHAPE_ROUND_RECT,
              ),
              RcGraphicsLayerAttribute.FloatValue(
                RcGraphicsLayerModifier.SHAPE_RADIUS,
                RcFloatWord.literal(40f),
              ),
            ),
          ),
        ),
      )

    assertEquals(
      emptyList(),
      document.composeSupportReport(RcOperationProfiles.CMP_DESKTOP_ALPHA18).issues,
    )
  }

  /** An attribute written as the wrong kind is not guessed at. */
  test("a layer attribute of the wrong kind is still refused") {
    val attribute =
      RcGraphicsLayerAttribute.FloatValue(RcGraphicsLayerModifier.SHAPE, RcFloatWord.literal(1f))
    val issue =
      RcDocument(header, listOf(RcGraphicsLayerModifier(listOf(attribute))))
        .composeSupportReport(RcOperationProfiles.CMP_DESKTOP_ALPHA18)
        .issues
        .single()
    assertEquals(
      "attribute ${attribute.index} is not implemented by the CMP graphics backend",
      issue.detail,
    )
  }

  test("wasm profile accepts graphics layers") {
    val document =
      RcDocument(
        header,
        listOf(
          RcGraphicsLayerModifier(
            listOf(
              RcGraphicsLayerAttribute.FloatValue(
                RcGraphicsLayerModifier.ROTATION_Z,
                RcFloatWord.literal(-8f),
              ),
            ),
          ),
        ),
      )

    assertTrue(document.composeSupportReport(RcOperationProfiles.CMP_WASM_ALPHA18).fullyRenderable)
    assertTrue(document.composeSupportReport(RcOperationProfiles.CMP_IOS_ALPHA18).fullyRenderable)
  }

  test("accepts implemented extended core text fields") {
    val document =
      RcDocument(
        header,
        listOf(
          RcTextStyle(
            listOf(
              RcTextStyleProperty.IntValue(1, 100),
              RcTextStyleProperty.IntValue(15, 2),
              RcTextStyleProperty.IntValue(16, 1),
              RcTextStyleProperty.IntValue(17, 1),
              RcTextStyleProperty.BooleanValue(18, true),
              RcTextStyleProperty.BooleanValue(19, true),
              RcTextStyleProperty.BooleanValue(22, true),
              RcTextStyleProperty.FloatValue(25, RcFloatWord.literal(8f)),
              RcTextStyleProperty.FloatValue(26, RcFloatWord.literal(32f)),
            ),
          ),
        ),
      )

    assertTrue(document.composeSupportReport().fullyRenderable)
  }

  test("rejects inter character justification that compose cannot represent") {
    val document =
      RcDocument(
        header,
        listOf(
          RcTextStyle(
            listOf(RcTextStyleProperty.IntValue(1, 100), RcTextStyleProperty.IntValue(17, 2)),
          ),
        ),
      )

    val issue = document.composeSupportReport().issues.single()

    assertEquals("TextStyle", issue.operation)
    assertEquals("justification mode 2 is not implemented", issue.detail)
  }

  test("accepts all AndroidX ellipsis placements") {
    listOf(
        RcTextLayout.OVERFLOW_ELLIPSIS,
        RcTextLayout.OVERFLOW_START_ELLIPSIS,
        RcTextLayout.OVERFLOW_MIDDLE_ELLIPSIS,
      )
      .forEach { overflow ->
        val document =
          RcDocument(
            header,
            listOf(
              RcTextData(42, "A line long enough to truncate"),
              RcRootLayout(1),
              RcLayoutContent(2),
              RcCoreText(
                42,
                listOf(
                  RcTextStyleProperty.IntValue(1, 10),
                  RcTextStyleProperty.IntValue(10, overflow),
                  RcTextStyleProperty.IntValue(11, 1),
                ),
              ),
              RcNoArg(RcOpcodes.CONTAINER_END),
              RcNoArg(RcOpcodes.CONTAINER_END),
              RcNoArg(RcOpcodes.CONTAINER_END),
            ),
          )

        val report = document.composeSupportReport()
        assertTrue(report.fullyRenderable, "overflow $overflow: ${report.issues}")
      }
  }

  test("accepts a font data id as the family with no name declared") {
    // AndroidX's creation API names an embedded font by the `FontData` id itself, with no text.
    val style =
      RcTextStyle(listOf(RcTextStyleProperty.IntValue(1, 100), RcTextStyleProperty.IntValue(8, 42)))
    assertTrue(
      RcDocument(header, listOf(RcFontData(42, 0, byteArrayOf(1)), style))
        .composeSupportReport()
        .fullyRenderable,
    )
  }

  test("canvas text may name an embedded font") {
    val font = RcFontData(42, 0, byteArrayOf(1))
    // `RcPaint.setTypeface(fontDataId)`: the font-data bit (1024) set on the TYPEFACE style.
    val byFontData = RcPaintData(listOf(16 or ((400 or 1024) shl 16), 42))
    // The same id without the bit and with no family-name text, as AndroidX also resolves it.
    val byBareId = RcPaintData(listOf(16 or (400 shl 16), 42))
    assertTrue(RcDocument(header, listOf(font, byFontData)).composeSupportReport().fullyRenderable)
    assertTrue(RcDocument(header, listOf(font, byBareId)).composeSupportReport().fullyRenderable)
    assertEquals(
      "FontData font 42 is not declared",
      RcDocument(header, listOf(byFontData)).composeSupportReport().issues.single().detail,
    )
    assertEquals(
      "font family name id 42 is not declared",
      RcDocument(header, listOf(byBareId)).composeSupportReport().issues.single().detail,
    )
  }

  test("accepts embedded font references and rejects missing ones") {
    fun document(fonts: List<RcFontData>, family: String? = "BrandFace") =
      RcDocument(
        header,
        fonts +
          (family?.let { listOf(RcTextData(42, it)) } ?: emptyList()) +
          RcTextStyle(
            listOf(RcTextStyleProperty.IntValue(1, 100), RcTextStyleProperty.IntValue(8, 42)),
          ),
      )

    val missingName = document(emptyList(), family = null).composeSupportReport().issues.single()
    assertEquals("TextStyle", missingName.operation)
    assertEquals("font family name id 42 is not declared", missingName.detail)
    val missing = document(emptyList()).composeSupportReport().issues.single()
    assertEquals("TextStyle", missing.operation)
    assertEquals("custom font family BrandFace (42) has no DataFont", missing.detail)
    assertTrue(
      document(listOf(RcFontData(42, 0, byteArrayOf(1)))).composeSupportReport().fullyRenderable,
    )
    assertTrue(document(emptyList(), family = "sans-serif").composeSupportReport().fullyRenderable)
    assertTrue(
      document(emptyList(), family = "google:Orbitron")
        .composeSupportReport(availableFontFamilies = setOf("Orbitron"))
        .fullyRenderable,
    )
    // A host's *default* face is a nameable family like any other — the browser lane's manifest
    // gives it a name (`Roboto Flex`) and loads it, so a document naming it must pass rather than
    // be rejected for having no `DataFont`. This is the contract behind loading every manifest
    // role, not just `named` / `generic`.
    assertTrue(
      document(emptyList(), family = "google:Roboto Flex")
        .composeSupportReport(availableFontFamilies = setOf("Roboto Flex"))
        .fullyRenderable,
    )
    val unsupportedApple =
      document(emptyList(), family = "apple:system").composeSupportReport().issues.single()
    assertEquals(
      "custom font family apple:system (42) has no DataFont",
      unsupportedApple.detail,
    )
    assertTrue(
      document(emptyList(), family = "apple:system")
        .composeSupportReport(availableFontFamilies = setOf("apple:system"))
        .fullyRenderable,
    )
    assertTrue(
      document(emptyList(), family = "apple:Any Local Family")
        .composeSupportReport(availableFontFamilies = setOf("apple:*"))
        .fullyRenderable,
    )
  }

  /**
   * AndroidX lays out only a `RootLayoutComponent`; a component outside one is never measured and
   * paints at zero size, so the document plays with no layout tree (`text_style_and_layout_text`).
   */
  test("accepts layout components outside a root") {
    val document = RcDocument(header, listOf(RcCanvasContent(3), RcNoArg(RcOpcodes.CONTAINER_END)))

    assertTrue(document.composeSupportReport().fullyRenderable)
  }

  test("accepts canvas content within canvas layout") {
    val operations =
      listOf(
        RcRootLayout(1),
        RcLayoutContent(2),
        RcCanvasLayout(3, 30),
        RcLayoutContent(4),
        RcCanvasContent(5),
      ) + List(5) { RcNoArg(RcOpcodes.CONTAINER_END) }

    assertTrue(RcDocument(header, operations).composeSupportReport().fullyRenderable)
  }

  test("accepts draw content only when attached to a component canvas block") {
    val valid =
      listOf(
        RcRootLayout(1),
        RcLayoutContent(2),
        RcBoxLayout(3, 30, 1, 4),
        RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
        RcNoArg(RcOpcodes.DRAW_CONTENT),
        RcNoArg(RcOpcodes.CONTAINER_END),
        RcLayoutContent(4),
        RcNoArg(RcOpcodes.CONTAINER_END),
        RcNoArg(RcOpcodes.CONTAINER_END),
        RcNoArg(RcOpcodes.CONTAINER_END),
        RcNoArg(RcOpcodes.CONTAINER_END),
      )
    assertTrue(RcDocument(header, valid).composeSupportReport().fullyRenderable)

    val issue =
      RcDocument(header, listOf(RcNoArg(RcOpcodes.DRAW_CONTENT)))
        .composeSupportReport()
        .issues
        .single()
    assertEquals("DrawContent", issue.operation)
  }

  test("accepts the implemented baseline paint delta") {
    val colorCommand = 4
    val strokeStyleCommand = 8 or (1 shl 16)
    val document =
      RcDocument(
        header,
        listOf(RcPaintData(listOf(colorCommand, 0xff123456.toInt(), strokeStyleCommand))),
      )

    assertTrue(document.composeSupportReport().fullyRenderable)
  }

  test("accepts root content canvas layout with implemented dimensions") {
    val document =
      RcDocument(
        header,
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCanvasLayout(3, 30),
          RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(100f)),
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
      )

    assertTrue(document.composeSupportReport().fullyRenderable)
  }

  test("accepts weight dimensions and text data inside click actions") {
    val document =
      RcDocument(
        header,
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCanvasLayout(3, 30),
          RcWidthModifier(RcDimensionType.WEIGHT, RcFloatWord.literal(1f)),
          RcClickModifier,
          RcTextData(42, "actionName"),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
          RcNoArg(RcOpcodes.CONTAINER_END),
        ),
      )

    assertTrue(document.composeSupportReport().fullyRenderable)
  }

  test("accepts wrap dimensions and still rejects intrinsic ones") {
    // WRAP needs no modifier: sizing to the content is what Compose does when nothing says
    // otherwise, which is also how AndroidX's embedded player implements it. Reporting it as
    // unimplemented refused every `RemoteButton` — they wrap their label row
    // (compose-ai-tools#4166).
    fun sized(type: Int) =
      RcDocument(
        header,
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcBoxLayout(3, -1, 2, 2),
          RcWidthModifier(type, RcFloatWord.literal(1f)),
          RcHeightModifier(type, RcFloatWord.literal(1f)),
          RcLayoutContent(4),
        ) + List(4) { RcNoArg(RcOpcodes.CONTAINER_END) },
      )

    assertTrue(sized(RcDimensionType.WRAP).composeSupportReport().fullyRenderable)
    // An intrinsic dimension does need a measurement pass the player has not implemented, and
    // dropping it silently sizes from the parent instead — so it stays a reported gap.
    assertEquals(
      listOf("dimension type 4 is not implemented", "dimension type 4 is not implemented"),
      sized(RcDimensionType.INTRINSIC_MIN).composeSupportReport().issues.map { it.detail },
    )
  }

  test("accepts a text colour published by an expression or a theme") {
    // A colour id is declared by whatever *publishes* it, not only by a literal. The player writes
    // all three into one colour store, so a style reading a computed id resolves like any other;
    // counting only `ColorConstant` refused documents it renders (compose-ai-tools#4166).
    fun coreText(declaration: RcOperation) =
      RcDocument(
        header,
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcTextData(42, "5.2 km · 28 min"),
          declaration,
          RcCoreText(textId = 42, properties = listOf(RcTextStyleProperty.IntValue(4, 74))),
          RcLayoutContent(3),
        ) + List(4) { RcNoArg(RcOpcodes.CONTAINER_END) },
      )

    assertTrue(
      coreText(RcColorExpression(outId = 74, modeAndAlpha = 5, first = 1, second = 2, third = 3))
        .composeSupportReport()
        .fullyRenderable,
    )
    assertTrue(
      coreText(
          RcColorTheme(
            outId = 74,
            colorGroupId = 0,
            lightModeIndex = -1,
            darkModeIndex = -1,
            lightModeFallback = 0xff112233.toInt(),
            darkModeFallback = 0xff332211.toInt(),
          ),
        )
        .composeSupportReport()
        .fullyRenderable,
    )
    // Nothing publishes 74 here, so the style still reads a colour that would resolve to 0.
    assertEquals(
      "dynamic color id 74 is not declared",
      coreText(RcTextData(43, "unrelated")).composeSupportReport().issues.single().detail,
    )
  }

  test("maps every AndroidX box alignment") {
    val expected =
      mapOf(
        (1 to 4) to Alignment.TopStart,
        (2 to 4) to Alignment.TopCenter,
        (3 to 4) to Alignment.TopEnd,
        (1 to 2) to Alignment.CenterStart,
        (2 to 2) to Alignment.Center,
        (3 to 2) to Alignment.CenterEnd,
        (1 to 5) to Alignment.BottomStart,
        (2 to 5) to Alignment.BottomCenter,
        (3 to 5) to Alignment.BottomEnd,
      )

    expected.forEach { (positions, alignment) ->
      assertEquals(alignment, boxAlignment(positions.first, positions.second))
    }
  }

  test("places out of table box positions at start and top like AndroidX") {
    // AndroidX `BoxLayout.internalLayoutMeasure`: horizontal is a 1..3 switch and vertical a 2..5
    // one, both defaulting to offset 0. So 0 ("unset"), END (3) on the vertical axis, TOP (4) on
    // the horizontal one and anything else land at start/top rather than refusing the document.
    assertEquals(Alignment.TopStart, boxAlignment(0, 0))
    assertEquals(Alignment.TopStart, boxAlignment(1, 1))
    assertEquals(Alignment.TopStart, boxAlignment(8, 3))
    assertEquals(Alignment.TopStart, boxAlignment(-1, 99))
    assertEquals(Alignment.TopCenter, boxAlignment(2, 1))
    assertEquals(Alignment.CenterStart, boxAlignment(4, 2))
    assertEquals(Alignment.BottomStart, boxAlignment(5, 5))
    assertEquals(Alignment.TopEnd, boxAlignment(3, 0))
  }

  test("places out of table row and column cross positions at start and top like AndroidX") {
    listOf(0, 1, 3, 6, 7, 8, -1, 99).forEach {
      assertEquals(Alignment.Top, rowAlignment(it), "row vertical $it")
    }
    assertEquals(Alignment.CenterVertically, rowAlignment(2))
    assertEquals(Alignment.Bottom, rowAlignment(5))
    listOf(0, 4, 5, 6, 7, 8, -1, 99).forEach {
      assertEquals(Alignment.Start, columnAlignment(it), "column horizontal $it")
    }
    assertEquals(Alignment.CenterHorizontally, columnAlignment(2))
    assertEquals(Alignment.End, columnAlignment(3))
    // alignBy rows share the vertical switch.
    assertContentEquals(
      intArrayOf(20, 0, 30),
      alignByCrossPositions(100, 40, 1, listOf(10f, 30f, 0f)),
    )
  }

  test("places out of table row and column main positions at start like AndroidX") {
    // RowLayout's main axis handles 1/2/3/6/7/8 and ColumnLayout's 2/4/5/6/7/8; TOP/BOTTOM on a
    // row and START/END on a column fall to the default, which is the origin.
    listOf(0, 4, 5, 9, -1).forEach { assertEquals(1, androidXRowMainPosition(it), "row main $it") }
    listOf(1, 2, 3, 6, 7, 8).forEach { assertEquals(it, androidXRowMainPosition(it)) }
    listOf(0, 1, 3, 9, -1).forEach {
      assertEquals(4, androidXColumnMainPosition(it), "column main $it")
    }
    listOf(2, 4, 5, 6, 7, 8).forEach { assertEquals(it, androidXColumnMainPosition(it)) }
    assertContentEquals(
      intArrayOf(0, 15),
      arrangeLinear(100, intArrayOf(10, 20), androidXColumnMainPosition(3), 5, false),
    )
  }

  test("reports no issue for out of table layout positions") {
    val zero = RcFloatWord.literal(0f)
    val report =
      RcDocument(
          header,
          listOf(
            RcBoxLayout(2, 20, 0, 0),
            RcBoxLayout(3, 30, 1, 1),
            RcBoxLayout(4, 40, 8, 3),
            RcFitBoxLayout(5, 50, 0, 1),
            RcRowLayout(6, 60, 4, 1, zero),
            RcColumnLayout(7, 70, 4, 1, zero),
            RcFlowLayout(8, 80, 0, 1, zero, maxItemsInEachRow = 1, maxLines = 1),
            RcCollapsibleRowLayout(9, 90, 5, 0, zero),
            RcCollapsibleColumnLayout(10, 100, 0, 3, zero),
          ),
        )
        .composeSupportReport()

    assertEquals(
      emptyList(),
      report.issues.filter { "position" in it.detail },
      "out-of-table positions are placed at start/top, not refused",
    )
  }

  test("matches AndroidX linear positioning including additive spacing") {
    val sizes = intArrayOf(10, 20)

    assertContentEquals(intArrayOf(0, 15), arrangeLinear(100, sizes, 1, 5, false))
    assertContentEquals(intArrayOf(33, 48), arrangeLinear(100, sizes, 2, 5, false))
    assertContentEquals(intArrayOf(65, 80), arrangeLinear(100, sizes, 3, 5, false))
    assertContentEquals(intArrayOf(0, 85), arrangeLinear(100, sizes, 6, 5, false))
    assertContentEquals(intArrayOf(23, 62), arrangeLinear(100, sizes, 7, 5, false))
    assertContentEquals(intArrayOf(18, 68), arrangeLinear(100, sizes, 8, 5, false))
    assertContentEquals(intArrayOf(90, 65), arrangeLinear(100, sizes, 1, 5, true))
  }

  test("accepts built in and named typefaces and rejects unmapped android font ids") {
    val typeface = 16 or (600 shl 16)

    assertTrue(
      RcDocument(header, listOf(RcPaintData(listOf(typeface, 3))))
        .composeSupportReport()
        .fullyRenderable,
    )
    // Above 10, a font type is the text id of a family name — `RcPaint.setTypeface(String)` —
    // held to CoreText's rule: renderable only when the host supplies the family.
    val named =
      RcDocument(header, listOf(RcTextData(42, "Roboto Flex"), RcPaintData(listOf(typeface, 42))))
    assertTrue(
      named.composeSupportReport(availableFontFamilies = setOf("roboto flex")).fullyRenderable,
    )
    assertEquals(
      "custom font family Roboto Flex (42) has no DataFont",
      named.composeSupportReport().issues.single().detail,
    )
    assertEquals(
      "font family name id 42 is not declared",
      RcDocument(header, listOf(RcPaintData(listOf(typeface, 42))))
        .composeSupportReport()
        .issues
        .single()
        .detail,
    )
    assertEquals(
      "font id 5 is not implemented",
      RcDocument(header, listOf(RcPaintData(listOf(typeface, 5))))
        .composeSupportReport()
        .issues
        .single()
        .detail,
    )
    // The font-data bit makes 42 a `FontData` id: renderable when the document embeds one under it
    // (see `canvasTextMayNameAnEmbeddedFont`), and refused when it does not.
    assertEquals(
      "FontData font 42 is not declared",
      RcDocument(
          header,
          listOf(RcTextData(42, "Roboto Flex"), RcPaintData(listOf(16 or (1024 shl 16), 42))),
        )
        .composeSupportReport()
        .issues
        .single()
        .detail,
    )
  }

  test("rejects unknown text attribute mode before rendering") {
    val issue =
      RcDocument(header, listOf(RcTextAttribute(3, 4, 99))).composeSupportReport().issues.single()

    assertEquals("TextMeasurement", issue.operation)
    assertEquals("type 99 is not implemented", issue.detail)
  }

  test("text length selector belongs to text attribute only") {
    assertTrue(
      RcDocument(header, listOf(RcTextAttribute(3, 4, 6))).composeSupportReport().fullyRenderable,
    )
    val issues = RcDocument(header, listOf(RcTextMeasure(3, 4, 6))).composeSupportReport().issues
    assertEquals(1, issues.size, issues.toString())
    val issue = issues.single()

    assertEquals("TextMeasurement", issue.operation)
    assertEquals("type 6 is not implemented", issue.detail)
  }

  test("rejects bitmap sources that need an unconfigured host") {
    val document =
      RcDocument(header, listOf(RcBitmapData(1, 1, 1, RcBitmapData.TYPE_PNG, 1, byteArrayOf(1))))
    val issue = document.composeSupportReport().issues.single()

    assertEquals("encoding 1 requires an image host", issue.detail)
    assertTrue(document.composeSupportReport(allowExternalImagePlaceholders = true).fullyRenderable)
  }

  test("rejects truncated raw bitmap before rendering") {
    val issue =
      RcDocument(header, listOf(RcBitmapData(1, 2, 2, RcBitmapData.TYPE_RAW8888, 0, ByteArray(15))))
        .composeSupportReport()
        .issues
        .single()

    assertEquals("raw RGBA payload is truncated", issue.detail)
  }

  test("rejects unknown image attribute mode") {
    val issue =
      RcDocument(header, listOf(RcImageAttribute(2, 1, 7, emptyList())))
        .composeSupportReport()
        .issues
        .single()

    assertEquals("type 7 is not implemented", issue.detail)
  }

  test("rejects unknown color attribute mode") {
    val issue =
      RcDocument(header, listOf(RcColorAttribute(2, 1, 9))).composeSupportReport().issues.single()

    assertEquals("type 9 is not implemented", issue.detail)
  }

  test("rejects unknown color expression mode") {
    val issue =
      RcDocument(header, listOf(RcColorExpression(2, 9, 0, 0, 0)))
        .composeSupportReport()
        .issues
        .single()

    assertEquals("mode 9 is not implemented", issue.detail)
  }

  test("rejects integer variables that require call arguments") {
    val issue =
      RcDocument(header, listOf(RcIntegerExpression(2, 1, listOf(RcIntegerExpression.VAR1))))
        .composeSupportReport()
        .issues
        .single()

    assertEquals("IntegerExpression", issue.operation)
    assertEquals("variable token 24 has no standalone arguments", issue.detail)
  }

  test("rejects malformed integer expression stacks") {
    val issue =
      RcDocument(header, listOf(RcIntegerExpression(2, 1, listOf(RcIntegerExpression.ADD))))
        .composeSupportReport()
        .issues
        .single()

    assertEquals("stack underflow at value 0", issue.detail)
  }

  test("rejects missing and over applied float functions") {
    val missing =
      RcDocument(header, listOf(RcFloatFunctionCall(40, emptyList())))
        .composeSupportReport()
        .issues
        .single()
    assertEquals("function 40 is not defined", missing.detail)

    val overApplied =
      RcDocument(
          header,
          listOf(
            RcFloatFunctionDefine(40, listOf(7)),
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcFloatFunctionCall(40, listOf(RcFloatWord.literal(1f), RcFloatWord.literal(2f))),
          ),
        )
        .composeSupportReport()
        .issues
        .single()
    assertEquals("2 arguments exceed 1 parameters", overApplied.detail)
  }

  test("lenient mode plays an operation only the profile excludes") {
    // The wear-m3-catalog#321 shape, reduced: an operation the player decodes and the shared
    // renderer draws, sitting outside the profile the backend advertises. Strict mode refuses the
    // whole document over it; lenient mode plays it.
    val document =
      RcDocument(
        header,
        listOf(
          RcGraphicsLayerModifier(
            listOf(
              RcGraphicsLayerAttribute.FloatValue(
                RcGraphicsLayerModifier.ROTATION_Z,
                RcFloatWord.literal(-8f),
              ),
            ),
          ),
        ),
      )

    // A backend that advertises a subset; graphics layers were the wasm profile's own case until
    // they were shown to render there.
    val subset =
      RcOperationProfile(
        "subset",
        RcOperationProfiles.CMP_WASM_ALPHA18.opcodes - RcOpcodes.MODIFIER_GRAPHICS_LAYER,
      )
    val report = document.composeSupportReport(subset)

    assertFalse(report.fullyRenderable)
    assertTrue(report.playable)
    assertEquals(emptyList(), report.blockingIssues)
    assertEquals(
      RcComposeSupportSeverity.SKIPPABLE,
      report.issues.single().severity,
      "A profile is an advertised subset, not a capability boundary",
    )
    report.requirePlayable()
    report.requireRenderable(lenient = true)
    assertFailsWith<IllegalArgumentException> { report.requireRenderable(lenient = false) }
  }

  test("lenient mode still refuses what would throw mid draw") {
    // 99 is no paint subcommand: `applyPaint` has a branch for the paint bundle and errors inside
    // it, so this one takes the composition down rather than leaving a hole. No mode can play it.
    val document = RcDocument(header, listOf(RcPaintData(listOf(99))))

    val report = document.composeSupportReport()

    assertFalse(report.playable)
    assertEquals(RcComposeSupportSeverity.BLOCKING, report.issues.single().severity)
    val failure = assertFailsWith<IllegalArgumentException> { report.requirePlayable() }
    assertTrue(
      failure.message!!.contains("paint command 99 is not implemented"),
      "Lenient mode names the issue it could not skip: ${failure.message}",
    )
    assertFailsWith<IllegalArgumentException> { report.requireRenderable(lenient = true) }
  }

  test("lenient mode changes nothing for a document that was already renderable") {
    val document = RcDocument(header, listOf(animationSpec()))

    val report = document.composeSupportReport(RcOperationProfiles.CMP_IOS_ALPHA18)

    assertTrue(report.fullyRenderable)
    assertTrue(report.playable)
    report.requireRenderable(lenient = true)
    report.requireRenderable(lenient = false)
  }
}

private fun marqueeIssues(repeatDelayMillis: Float, velocity: Float): List<String> =
  RcDocument(
      header,
      listOf(
        RcMarqueeModifier(
          iterations = 1,
          animationMode = 0,
          repeatDelayMillis = RcFloatWord.literal(repeatDelayMillis),
          initialDelayMillis = RcFloatWord.literal(0f),
          spacing = RcFloatWord.literal(0f),
          velocity = RcFloatWord.literal(velocity),
        ),
      ),
    )
    .composeSupportReport()
    .issues
    .map { it.detail }

private val header = RcHeader(RcVersion(0, 1, 0), modern = false)

private fun animationSpec() =
  RcAnimationSpec(
    animationId = 1,
    motionDurationMillis = RcFloatWord.literal(300f),
    motionEasingType = 1,
    visibilityDurationMillis = RcFloatWord.literal(300f),
    visibilityEasingType = 1,
    enterAnimation = RcLayoutAnimation.FadeIn,
    exitAnimation = RcLayoutAnimation.FadeOut,
  )
