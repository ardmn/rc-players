package ee.schimke.composeai.rcplayer.edit

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.edit.RcProfileViolation.Kind
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBorderModifier
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcColorAttribute
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcConditionalOperations
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeaderProperty
import ee.schimke.composeai.rcplayer.protocol.RcHeaderValue
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcImageLayout
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcMacroCall
import ee.schimke.composeai.rcplayer.protocol.RcMacroDefine
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcRemark
import ee.schimke.composeai.rcplayer.protocol.RcSkip
import ee.schimke.composeai.rcplayer.protocol.RcSystemVariables
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

val RcTargetProfileTest by testSuite {
  test("density inside a macro requires per display adaptation") {
    val body = RcWireWriter()
    fun ref(id: Int) = RcFloatWord(0x7fc00000 or id)
    val zero = RcFloatWord.literal(0f)
    RcDocumentCodec.encodeOperation(
      body,
      RcFloatExpression(
        70,
        listOf(ref(ee.schimke.composeai.rcplayer.protocol.RcSystemVariables.DENSITY)),
        null,
      ),
    )
    RcDocumentCodec.encodeOperation(body, RcPaddingModifier(ref(70), zero, zero, zero))
    val source =
      document(
        RcMacroDefine(500, emptyList(), body.toByteArray()),
        RcMacroCall(500, emptyList()),
        END,
      )
    val target = RcTargetProfiles.WIDGETS_V6
    assertTrue(source.needsDisplay(target))
    for (density in listOf(1f, 3f)) {
      val result = source.adaptTo(target, emptySet(), RcDisplay(density))
      assertEquals(
        density,
        result.document.operations.filterIsInstance<RcPaddingModifier>().single().left.value,
      )
    }
  }

  test("a dp size and a padding of the density are written in for android16") {
    val density = ref(ee.schimke.composeai.rcplayer.protocol.RcSystemVariables.DENSITY)
    val source =
      document(
        RcFloatConstant(70, RcFloatWord.literal(40f)),
        *box(
            1,
            RcWidthModifier(RcDimensionType.EXACT_DP, ref(70)),
            RcHeightModifier(RcDimensionType.EXACT_DP, RcFloatWord.literal(32f)),
            padding(density),
          )
          .toTypedArray(),
      )
    val adapted =
      source.adaptTo(RcTargetProfiles.WIDGETS_V6, emptySet(), RcDisplay(3f)).document.operations
    assertTrue(RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(120f)) in adapted)
    assertTrue(RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(96f)) in adapted)
    assertTrue(padding(RcFloatWord.literal(3f)) in adapted)

    // A document with its exact sizes in dp keeps the number.
    val literalsOnly = RcTargetProfiles.ANDROIDX.without(RcPlayerFeature.VARIABLE_FLOAT_FIELDS)
    val inDp =
      androidxDocument(*source.operations.toTypedArray()).let {
        val behavior = RcHeaderValue.IntValue(RcHeader.DENSITY_BEHAVIOR_DP)
        val property = RcHeaderProperty(RcHeader.DOC_DENSITY_BEHAVIOR, behavior)
        it.copy(header = it.header.copy(properties = it.header.properties + property))
      }
    val kept = inDp.adaptTo(literalsOnly, emptySet(), RcDisplay(3f)).document.operations
    assertTrue(RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(40f)) in kept)

    // Each depends on the display alone, and only where it is written in.
    fun needsDisplay(modifier: RcOperation, target: RcTargetProfile = RcTargetProfiles.WIDGETS_V6) =
      document(*box(1, modifier).toTypedArray()).needsDisplay(target)
    val dp = RcWidthModifier(RcDimensionType.EXACT_DP, RcFloatWord.literal(40f))
    assertTrue(needsDisplay(dp))
    assertTrue(needsDisplay(padding(density)))
    assertFalse(needsDisplay(dp, RcTargetProfiles.WIDGETS_V7))
    assertFalse(needsDisplay(RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(40f))))
  }

  test("the profile tables follow AndroidX") {
    val v6 = RcTargetProfiles.WIDGETS_V6.supportedOpcodes
    assertTrue(RcOpcodes.LAYOUT_TEXT in v6 && RcOpcodes.DATA_SHADER in v6)
    assertFalse(RcOpcodes.CORE_TEXT in v6 || RcOpcodes.DATA_FONT in v6 || RcOpcodes.REM in v6)

    assertTrue(RcOpcodes.CORE_TEXT in RcTargetProfiles.ANDROIDX.supportedOpcodes)
    assertFalse(RcOpcodes.MACRO_CALL in RcTargetProfiles.ANDROIDX.supportedOpcodes)
    assertTrue(RcOpcodes.MACRO_CALL in RcTargetProfiles.ANDROIDX_EXPERIMENTAL.supportedOpcodes)

    val wear = RcTargetProfiles.WEAR_WIDGETS.supportedOpcodes
    assertTrue(RcOpcodes.DATA_FONT in wear)
    // Wear widgets carry core text, though AndroidX's list leaves it out (b/485509245).
    assertTrue(RcOpcodes.CORE_TEXT in wear && RcOpcodes.TEXT_STYLE in wear)

    // Two profiles intersect: what both players read.
    val both = RcTargetProfile.of(7, RcProfiles.ANDROIDX or RcProfiles.WIDGETS).supportedOpcodes
    assertTrue(RcOpcodes.CORE_TEXT in both)
    assertFalse(RcOpcodes.DATA_FONT in both)
  }

  test("an AndroidX document fails on baklava widgets for each reason") {
    val document =
      androidxDocument(
        RcFloatConstant(60, RcFloatWord.literal(0.5f)),
        RcNamedVariable(60, RcNamedVariable.FLOAT_TYPE, "USER:fade"),
        image(ref(60)),
        RcFloatExpression(61, listOf(RcFloatWord.literal(1f), ref(0x310_000 + 50)), null),
        coreText,
      )

    val violations = document.validateFor(RcTargetProfiles.WIDGETS_V6)

    assertEquals(
      listOf(
        Kind.HEADER_API_LEVEL to null,
        Kind.DYNAMIC_VALUE to 2,
        Kind.FLOAT_OPERATOR to 3,
        Kind.UNSUPPORTED_OPERATION to 4,
      ),
      violations.map { it.kind to it.operationIndex },
    )
    assertEquals(
      "CORE_TEXT is not supported by Launcher widgets (Android 16, API level 6)",
      violations.last().message,
    )
    assertTrue(document.validateFor(RcTargetProfiles.ANDROIDX).isEmpty())
  }

  /** Android 16's player reads a property header too: only the level it declares matters. */
  test("a level six property header plays on baklava widgets") {
    val document =
      RcDocument(
        RcHeader(
          RcVersion(1, 0, 0),
          properties =
            listOf(
              RcHeaderProperty(RcHeader.DOC_WIDTH, RcHeaderValue.IntValue(200)),
              RcHeaderProperty(RcHeader.DOC_HEIGHT, RcHeaderValue.IntValue(100)),
            ),
        ),
        listOf(RcFloatConstant(60, RcFloatWord.literal(0.5f)), image(RcFloatWord.literal(0.5f))),
      )

    assertTrue(document.header.modern)
    assertEquals(emptyList(), document.validateFor(RcTargetProfiles.WIDGETS_V6))
  }

  test("adapting for baklava folds constants drops remarks and writes the level six header") {
    val document =
      androidxDocument(
        RcRemark("generated"),
        RcFloatConstant(60, RcFloatWord.literal(0.5f)),
        image(ref(60)),
        END,
      )

    val adaptation = document.adaptTo(RcTargetProfiles.WIDGETS_V6)

    assertTrue(adaptation.isPlayable, adaptation.violations.toString())
    val adapted = assertRoundTrips(adaptation.document)
    assertEquals(RcVersion(1, 0, 0), adapted.header.version)
    assertFalse(adapted.header.modern)
    assertEquals(200 to 100, adapted.header.width to adapted.header.height)
    assertEquals(
      listOf(RcFloatConstant(60, RcFloatWord.literal(0.5f)), image(RcFloatWord.literal(0.5f)), END),
      adapted.operations,
    )
  }

  test("a host bound value is not folded until it is hardcoded") {
    val document =
      androidxDocument(
        RcFloatConstant(60, RcFloatWord.literal(0.5f)),
        RcNamedVariable(60, RcNamedVariable.FLOAT_TYPE, "USER:fade"),
        image(ref(60)),
        END,
      )
    assertEquals(listOf(Kind.DYNAMIC_VALUE), document.adaptTo(RcTargetProfiles.WIDGETS_V6).kinds())

    val baked =
      document
        .hardcodeNamedValues(mapOf("fade" to RcHardcodedValue.FloatValue(0.25f)))
        .adaptTo(RcTargetProfiles.WIDGETS_V6)
    assertTrue(baked.isPlayable, baked.violations.toString())
  }

  /** Android 16 reads paddings, backgrounds and borders as literals: newer writers do not. */
  test("baklava reads paddings backgrounds and borders only as literals") {
    val colorReference = RcBackgroundModifier.COLOR_REFERENCE_FLAG
    val document =
      androidxDocument(
        RcNamedVariable(60, RcNamedVariable.FLOAT_TYPE, "USER:inset"),
        RcNamedVariable(61, RcNamedVariable.COLOR_TYPE, "USER:accent"),
        RcPaddingModifier(ref(60), RcFloatWord.literal(0f), ref(60), RcFloatWord.literal(0f)),
        background(colorReference, 61, 0f),
        border(colorReference, 61, ref(60)),
        padding(RcFloatWord.literal(4f)),
        background(0, 0, 1f),
      )

    val dynamic =
      document.validateFor(RcTargetProfiles.WIDGETS_V6).filter { it.kind == Kind.DYNAMIC_VALUE }

    assertEquals(
      listOf(
        "MODIFIER_PADDING.left",
        "MODIFIER_PADDING.right",
        "MODIFIER_BACKGROUND.colorId",
        "MODIFIER_BORDER.colorId",
        "MODIFIER_BORDER.borderWidth",
      ),
      dynamic.map { it.message.substringBefore(" must") },
    )
    assertTrue(document.validateFor(RcTargetProfiles.ANDROIDX).isEmpty())
  }

  test("adapting for baklava inlines constant paddings and colour references") {
    val colorReference = RcBackgroundModifier.COLOR_REFERENCE_FLAG
    val document =
      androidxDocument(
        RcFloatConstant(60, RcFloatWord.literal(8f)),
        RcColorConstant(61, 0x80ff0000.toInt()),
        RcPaddingModifier(ref(60), ref(60), ref(60), ref(60)),
        background(colorReference, 61, 0f),
        border(colorReference, 61, ref(60)),
      )

    // The header goes from pixels to dp: the 8px border is 4dp at density 2.
    val adaptation =
      document.adaptTo(RcTargetProfiles.WIDGETS_V6, emptySet(), RcDisplay(density = 2f))

    assertTrue(adaptation.isPlayable, adaptation.violations.toString())
    val adapted = assertRoundTrips(adaptation.document).operations
    assertEquals(padding(RcFloatWord.literal(8f)), adapted[2])
    val red = RcFloatWord.literal(1f)
    val none = RcFloatWord.literal(0f)
    val half = RcFloatWord.literal(0x80 / 255f)
    assertEquals(
      RcBackgroundModifier(0, 0, 0, 0, red, none, none, half, RcBackgroundModifier.SHAPE_RECTANGLE),
      adapted[3],
    )
    assertEquals(
      border(0, 0, RcFloatWord.literal(4f))
        .copy(red = red, green = none, blue = none, alpha = half),
      adapted[4],
    )
  }

  /**
   * A player that decodes level 8 but reads paddings only as literals: as Baklava, at any level.
   */
  test("a player without variable float fields gets literal paddings at its own level") {
    val target = RcTargetProfiles.ANDROIDX.without(RcPlayerFeature.VARIABLE_FLOAT_FIELDS)
    val variable =
      androidxDocument(
        RcNamedVariable(60, RcNamedVariable.FLOAT_TYPE, "USER:inset"),
        RcPaddingModifier(ref(60), ref(60), ref(60), ref(60)),
      )
    assertEquals(
      listOf("left", "top", "right", "bottom").map { "MODIFIER_PADDING.$it" },
      variable.validateFor(target).map { it.message.substringBefore(" must") },
    )
    assertTrue(variable.validateFor(RcTargetProfiles.ANDROIDX).isEmpty())

    val constant =
      androidxDocument(
        RcFloatConstant(60, RcFloatWord.literal(8f)),
        RcPaddingModifier(ref(60), ref(60), ref(60), ref(60)),
      )
    val adaptation = constant.adaptTo(target)
    assertTrue(adaptation.isPlayable, adaptation.violations.toString())
    assertEquals(
      padding(RcFloatWord.literal(8f)),
      assertRoundTrips(adaptation.document).operations[1],
    )
    // Level 8 keeps its own header and operations: only the field changed.
    assertEquals(constant.header, adaptation.document.header)
    // AndroidX itself reads the variable: nothing to rewrite.
    assertEquals(constant, constant.adaptTo(RcTargetProfiles.ANDROIDX).document)
  }

  /** Kobento's MCU player: colours by id are fine, a variable padding is not. Each on its own. */
  test("float fields and modifier colour references are separate features") {
    val colorReference = RcBackgroundModifier.COLOR_REFERENCE_FLAG
    val document =
      androidxDocument(
        RcNamedVariable(60, RcNamedVariable.FLOAT_TYPE, "USER:inset"),
        RcNamedVariable(61, RcNamedVariable.COLOR_TYPE, "USER:accent"),
        RcPaddingModifier(ref(60), ref(60), ref(60), ref(60)),
        background(colorReference, 61, 0f),
      )
    fun dynamicFields(target: RcTargetProfile) =
      document.validateFor(target).map { it.message.substringBefore(" must") }

    assertEquals(
      listOf("left", "top", "right", "bottom").map { "MODIFIER_PADDING.$it" },
      dynamicFields(RcTargetProfiles.ANDROIDX.without(RcPlayerFeature.VARIABLE_FLOAT_FIELDS)),
    )
    assertEquals(
      listOf("MODIFIER_BACKGROUND.colorId"),
      dynamicFields(RcTargetProfiles.ANDROIDX.without(RcPlayerFeature.MODIFIER_COLOR_REFERENCES)),
    )
    // Level 6 has neither, as before.
    assertEquals(5, dynamicFields(RcTargetProfiles.WIDGETS_V6).count { it.startsWith("MODIFIER_") })
  }

  test("a player without dynamic text color gets the colour") {
    val target = RcTargetProfiles.ANDROIDX.without(RcPlayerFeature.DYNAMIC_TEXT_COLOR)
    val constant =
      androidxDocument(
        RcColorConstant(61, 0xff1d1b20.toInt()),
        *text(color = 61, flags = RcTextLayout.FLAG_DYNAMIC_COLOR),
      )
    val adaptation = constant.adaptTo(target)
    assertTrue(adaptation.isPlayable, adaptation.violations.toString())
    assertEquals(
      textLayout(color = 0xff1d1b20.toInt(), flags = 0),
      assertRoundTrips(adaptation.document).operations[1],
    )
    assertEquals(constant, constant.adaptTo(RcTargetProfiles.ANDROIDX).document)

    // A colour the host can change stays a reference, and is reported.
    val bound =
      androidxDocument(
        RcNamedVariable(61, RcNamedVariable.COLOR_TYPE, "USER:accent"),
        *text(color = 61, flags = RcTextLayout.FLAG_DYNAMIC_COLOR),
      )
    assertEquals(
      listOf("LAYOUT_TEXT.color must be a literal on ${target.name}"),
      bound.adaptTo(target).violations.map { it.message },
    )
  }

  /** Android 16 draws a text colour id as an ARGB value: nothing. */
  test("android sixteen gets a text colour as the colour") {
    val target = RcTargetProfiles.WIDGETS_V6
    val constant =
      androidxDocument(
        RcColorConstant(61, 0xff1d1b20.toInt()),
        *text(color = 61, flags = RcTextLayout.FLAG_DYNAMIC_COLOR),
      )
    val message = "LAYOUT_TEXT.color must be a literal on ${target.name}"
    assertTrue(message in constant.validateFor(target).map { it.message })
    assertEquals(
      textLayout(color = 0xff1d1b20.toInt(), flags = 0),
      constant.adaptTo(target).document.operations[1],
    )
    val level7 = constant.adaptTo(RcTargetProfiles.WIDGETS_V7)
    assertEquals(
      textLayout(color = 61, flags = RcTextLayout.FLAG_DYNAMIC_COLOR),
      level7.document.operations[1],
    )
  }

  /** The platform's widget player fills the whole parent for a fraction given as a variable. */
  test("a launcher gets a fill fraction as a literal") {
    val share = RcFloatWord(0x7f800000 or 61)
    fun document(vararg definition: RcOperation) =
      androidxDocument(
        *definition,
        RcWidthModifier(RcDimensionType.FILL, share),
        RcHeightModifier(RcDimensionType.FILL, share),
        // A whole parent, with no fraction given, is not a variable.
        RcWidthModifier(RcDimensionType.FILL, RcFloatWord.literal(Float.NaN)),
      )
    val constant = document(RcFloatConstant(61, RcFloatWord.literal(0.25f)))
    val bound =
      document(
        RcFloatConstant(61, RcFloatWord.literal(0.25f)),
        RcNamedVariable(61, RcNamedVariable.FLOAT_TYPE, "USER:share"),
      )
    for (target in listOf(RcTargetProfiles.WIDGETS_V6, RcTargetProfiles.WIDGETS_V7)) {
      val adaptation = constant.adaptTo(target)
      assertEquals(emptyList(), adaptation.violations.filter { "fraction" in it.message })
      assertEquals(
        listOf(
          RcWidthModifier(RcDimensionType.FILL, RcFloatWord.literal(0.25f)),
          RcHeightModifier(RcDimensionType.FILL, RcFloatWord.literal(0.25f)),
          RcWidthModifier(RcDimensionType.FILL, RcFloatWord.literal(Float.NaN)),
        ),
        adaptation.document.operations.filter { it is RcWidthModifier || it is RcHeightModifier },
      )
      assertEquals(
        listOf("WIDTH", "HEIGHT").map {
          "MODIFIER_$it.fraction must be a literal on ${target.name}"
        },
        bound.adaptTo(target).violations.map { it.message }.filter { "fraction" in it },
      )
      // Android 16 fills the whole parent whatever the fraction.
      assertEquals(
        if (target == RcTargetProfiles.WIDGETS_V6) 2 else 0,
        adaptation.notices.count { "fraction is ignored" in it.message },
      )
    }
    assertEquals(constant, constant.adaptTo(RcTargetProfiles.ANDROIDX).document)
  }

  /** A fraction worked out from the display is right on one display only. */
  test("a fill fraction from the display needs the display") {
    val share = RcFloatWord(0x7f800000 or 61)
    fun document(definition: RcOperation) =
      androidxDocument(definition, RcWidthModifier(RcDimensionType.FILL, share))
    val constant = document(RcFloatConstant(61, RcFloatWord.literal(0.25f)))
    for (variable in listOf(RcSystemVariables.DENSITY, RcSystemVariables.FONT_SIZE)) {
      val scaled =
        document(RcFloatExpression(61, listOf(RcFloatWord(0x7f800000 or variable)), null))
      assertTrue(scaled.needsDisplay(RcTargetProfiles.WIDGETS_V7))
      assertFalse(scaled.needsDisplay(RcTargetProfiles.ANDROIDX))
    }
    assertFalse(constant.needsDisplay(RcTargetProfiles.WIDGETS_V7))
  }

  test("without keeps what each other call took off") {
    val target =
      RcTargetProfiles.ANDROIDX.without(RcOpcodes.CORE_TEXT)
        .without(RcPlayerFeature.VARIABLE_FLOAT_FIELDS)
        .without(RcPlayerFeature.DYNAMIC_TEXT_COLOR)
    assertFalse(RcOpcodes.CORE_TEXT in target.supportedOpcodes)
    assertEquals(
      setOf(RcPlayerFeature.VARIABLE_FLOAT_FIELDS, RcPlayerFeature.DYNAMIC_TEXT_COLOR),
      target.missingFeatures,
    )
    assertEquals(RcTargetProfiles.ANDROIDX.apiLevel, target.apiLevel)
    assertTrue(RcTargetProfiles.ANDROIDX.missingFeatures.isEmpty())
  }

  /**
   * A level 7 header with legacy density behaviour has borders and offsets in pixels; the level 6
   * form Android 16 reads has them in dp, so rewriting the header needs the client's density.
   */
  test(
    "rewriting the header for baklava converts pixel borders and offsets by the displays density",
  ) {
    val document =
      androidxDocument(
        border(0, 0, RcFloatWord.literal(3f)),
        RcOffsetModifier(RcFloatWord.literal(8f), RcFloatWord.literal(0f)),
      )

    // The conversion depends on the display: the server should ask the client for it.
    assertTrue(document.needsDisplay(RcTargetProfiles.WIDGETS_V6))
    assertFalse(document.needsDisplay(RcTargetProfiles.WIDGETS_V7))

    // Not asked, it assumes a typical phone.
    val assumed = document.adaptTo(RcTargetProfiles.WIDGETS_V6).document.operations
    assertEquals(
      border(0, 0, RcFloatWord.literal(3f / 2.625f)),
      assumed.filterIsInstance<RcBorderModifier>().single(),
    )

    val served = document.adaptTo(RcTargetProfiles.WIDGETS_V6, emptySet(), RcDisplay(density = 2f))
    assertTrue(served.isPlayable, served.violations.toString())
    assertFalse(served.document.header.modern)
    // Android 16's player reads an offset by id, so the converted lengths are constants.
    val operations = assertRoundTrips(served.document).operations
    val (across, down) = operations.filterIsInstance<RcFloatConstant>()
    assertEquals(4f to 0f, across.value.value to down.value.value)
    assertEquals(
      listOf(across, down, border(0, 0, RcFloatWord.literal(1.5f))),
      operations.dropLast(1),
    )
    assertEquals(RcOffsetModifier(ref(across.id), ref(down.id)), operations.last())
  }

  test("a variable border width cannot be converted even with the density") {
    val document =
      androidxDocument(
        RcFloatConstant(60, RcFloatWord.literal(3f)),
        RcNamedVariable(60, RcNamedVariable.FLOAT_TYPE, "USER:stroke"),
        border(0, 0, ref(60)),
      )
    val served = document.adaptTo(RcTargetProfiles.WIDGETS_V6, emptySet(), RcDisplay(density = 2f))
    assertTrue(Kind.DENSITY_SCALED in served.violations.map { it.kind })
    assertTrue(served.document.header.modern)
  }

  test("a level six header over level seven operations is upgraded to declare them") {
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 200, legacyHeight = 100, modern = false),
        listOf(coreText),
      )
    assertEquals(
      listOf(Kind.UNDECLARED_OPERATION),
      document.validateFor(RcTargetProfiles.ANDROIDX).map { it.kind },
    )

    val adapted = document.adaptTo(RcTargetProfiles.ANDROIDX)

    assertTrue(adapted.isPlayable, adapted.violations.toString())
    assertEquals(8, assertRoundTrips(adapted.document).header.apiLevel)
    assertEquals(RcProfiles.ANDROIDX, adapted.document.header.profiles)
  }

  test("macros are inlined for a player without them") {
    val body = RcWireWriter().also { RcDocumentCodec.encodeOperation(it, RcTextData(70, "hi")) }
    val document =
      androidxDocument(
        RcMacroDefine(500, emptyList(), body.toByteArray()),
        RcMacroCall(500, emptyList()),
        END,
      )
    assertTrue(
      document.validateFor(RcTargetProfiles.ANDROIDX).any { it.kind == Kind.UNSUPPORTED_OPERATION },
    )

    val adapted = document.adaptTo(RcTargetProfiles.ANDROIDX)

    assertTrue(adapted.isPlayable, adapted.violations.toString())
    // The call site becomes the body. The body's declared id is the fresh one the player's linker
    // gives each expansion, so it can never collide with an id outside the macro.
    val text = adapted.document.operations.single() as RcTextData
    assertEquals("hi", text.text)
  }

  test("a target decodes skip guards against its own level") {
    // A writer guarding level 7 content: skip it on any player below level 7.
    val guarded =
      RcWireWriter()
        .also { RcDocumentCodec.encodeOperation(it, RcTextData(71, "new")) }
        .toByteArray()
    val writer = RcWireWriter()
    RcDocumentCodec.encodeOperation(
      writer,
      RcHeader(RcVersion(1, 0, 0), legacyWidth = 10, legacyHeight = 10, modern = false),
    )
    RcDocumentCodec.encodeOperation(writer, RcSkip(RcSkip.IF_API_LESS_THAN, 7, guarded.size))
    writer.writeRawBytes(guarded)
    val bytes = writer.toByteArray()

    assertEquals(emptyList(), RcTargetProfiles.WIDGETS_V6.decode(bytes).operations)
    assertEquals(
      listOf<RcOperation>(RcTextData(71, "new")),
      RcTargetProfiles.ANDROIDX.decode(bytes).operations,
    )
  }

  test("a constant another producer also writes is not folded") {
    val document =
      androidxDocument(
        RcFloatConstant(60, RcFloatWord.literal(0.5f)),
        RcColorAttribute(60, 5, RcColorAttribute.COLOR_HUE),
        image(ref(60)),
        END,
      )
    assertEquals(listOf(Kind.DYNAMIC_VALUE), document.adaptTo(RcTargetProfiles.WIDGETS_V6).kinds())
  }

  test("text on a circle is decoded only by wear") {
    assertFalse(RcOpcodes.DRAW_TEXT_ON_CIRCLE in RcTargetProfiles.WIDGETS_V6.supportedOpcodes)
    assertFalse(RcOpcodes.DRAW_TEXT_ON_CIRCLE in RcTargetProfiles.ANDROIDX.supportedOpcodes)
    assertTrue(RcOpcodes.DRAW_TEXT_ON_CIRCLE in RcTargetProfiles.WEAR_WIDGETS.supportedOpcodes)
  }

  test("a constant written under a condition is not folded") {
    val document =
      androidxDocument(
        RcConditionalOperations(
          RcConditionalOperations.EQUAL,
          RcFloatWord.literal(0f),
          RcFloatWord.literal(1f),
        ),
        RcFloatConstant(60, RcFloatWord.literal(0.5f)),
        END,
        image(ref(60)),
        END,
      )
    assertEquals(listOf(Kind.DYNAMIC_VALUE), document.adaptTo(RcTargetProfiles.WIDGETS_V6).kinds())
  }

  test("a constant an integer action also writes is not folded") {
    val document =
      androidxDocument(
        RcFloatConstant(60, RcFloatWord.literal(0.5f)),
        RcClickModifier,
        RcValueIntegerChangeAction(60, 1),
        END,
        image(ref(60)),
        END,
      )
    assertEquals(listOf(Kind.DYNAMIC_VALUE), document.adaptTo(RcTargetProfiles.WIDGETS_V6).kinds())
  }
}

/**
 * A level 8 AndroidX header, as `RcPlatformProfiles.ANDROIDX` writes one, with the measure version
 * this repository's writer declares (which [adaptTo] would otherwise add).
 */
private fun androidxDocument(vararg operations: RcOperation) =
  RcDocument(
    RcHeader(
      RcVersion(1, 2, 0),
      properties =
        listOf(
          RcHeaderProperty(RcHeader.DOC_WIDTH, RcHeaderValue.IntValue(200)),
          RcHeaderProperty(RcHeader.DOC_HEIGHT, RcHeaderValue.IntValue(100)),
          RcHeaderProperty(DOC_PROFILES, RcHeaderValue.IntValue(RcProfiles.ANDROIDX)),
          RcHeaderProperty(
            RcHeader.FEATURE_MEASURE_VERSION,
            RcHeaderValue.IntValue(RcHeader.MEASURE_VERSION_COMPOSITIONAL),
          ),
        ),
    ),
    operations.toList(),
  )

private val coreText = RcCoreText(42, listOf(RcTextStyleProperty.IntValue(1, 7)))

private fun image(alpha: RcFloatWord) = RcImageLayout(7, -1, bitmapId = 50, scaleType = 1, alpha)

private fun ref(id: Int) = RcFloatWord(0x7fc00000 or id)

private fun RcProfileAdaptation.kinds() = violations.map { it.kind }

private fun padding(all: RcFloatWord) = RcPaddingModifier(all, all, all, all)

private fun background(flags: Int, colorId: Int, rgba: Float) =
  RcBackgroundModifier(
    flags,
    colorId,
    0,
    0,
    RcFloatWord.literal(rgba),
    RcFloatWord.literal(rgba),
    RcFloatWord.literal(rgba),
    RcFloatWord.literal(rgba),
    RcBackgroundModifier.SHAPE_RECTANGLE,
  )

private fun border(flags: Int, colorId: Int, width: RcFloatWord) =
  RcBorderModifier(
    flags,
    colorId,
    0,
    0,
    width,
    RcFloatWord.literal(0f),
    RcFloatWord.literal(1f),
    RcFloatWord.literal(0f),
    RcFloatWord.literal(0f),
    RcFloatWord.literal(1f),
    RcBackgroundModifier.SHAPE_RECTANGLE,
  )

/** A text component around nothing: the layout, its content wrapper, and both ends. */
private fun text(color: Int, flags: Int): Array<RcOperation> =
  arrayOf(textLayout(color, flags), RcLayoutContent(-3), END, END)

private fun textLayout(color: Int, flags: Int) =
  RcTextLayout(
    componentId = 7,
    animationId = -1,
    textId = 42,
    color = color,
    fontSize = RcFloatWord.literal(14f),
    fontStyle = 0,
    fontWeight = RcFloatWord.literal(400f),
    fontFamilyId = -1,
    textAlignAndFlags = RcTextLayout.ALIGN_LEFT or (flags shl 16),
    overflow = 1,
    maxLines = Int.MAX_VALUE,
  )
