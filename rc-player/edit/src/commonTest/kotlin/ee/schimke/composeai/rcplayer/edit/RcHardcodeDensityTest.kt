package ee.schimke.composeai.rcplayer.edit

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.edit.RcProfileViolation.Kind
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcSystemVariables
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.runtime.RcFloatExpressionEvaluator
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

val RcHardcodeDensityTest by testSuite {
  test("a density expression does not play on baklava until the density is baked") {
    val kinds = dpPadding.validateFor(RcTargetProfiles.WIDGETS_V6).map { it.kind }
    assertEquals(List(4) { Kind.DYNAMIC_VALUE }, kinds)

    val baked = dpPadding.hardcodeDensity(2.75f)
    assertEquals(
      RcFloatExpression(
        42,
        listOf(RcFloatWord.literal(2.75f), RcFloatWord.literal(12f), multiply),
        null,
      ),
      baked.operations[0],
    )
    val adaptation = baked.adaptTo(RcTargetProfiles.WIDGETS_V6)
    assertTrue(adaptation.isPlayable, adaptation.violations.toString())
    val literal = RcFloatWord.literal(33f)
    assertEquals(
      RcPaddingModifier(literal, literal, literal, literal),
      adaptation.document.operations[1],
    )
  }

  test("adapting for the clients display bakes the density only where the target needs it") {
    val display = RcDisplay(density = 2.75f)
    val served = dpPadding.adaptTo(RcTargetProfiles.WIDGETS_V6, emptySet(), display)
    assertTrue(served.isPlayable, served.violations.toString())

    assertTrue(dpPadding.needsDisplay(RcTargetProfiles.WIDGETS_V6))
    assertFalse(dpPadding.needsDisplay(RcTargetProfiles.WIDGETS_V7))

    // A level 7 player reads the padding as a variable: nothing needs baking.
    val modern = dpPadding.adaptTo(RcTargetProfiles.WIDGETS_V7, emptySet(), display).document
    assertEquals(dpPadding.operations, modern.operations)
  }

  test("a modern player without variable float fields gets the density baked") {
    val target = RcTargetProfiles.ANDROIDX.without(RcPlayerFeature.VARIABLE_FLOAT_FIELDS)
    assertTrue(dpPadding.needsDisplay(target))
    assertFalse(dpPadding.needsDisplay(RcTargetProfiles.ANDROIDX))

    val served = dpPadding.adaptTo(target, emptySet(), RcDisplay(density = 2.75f))
    assertTrue(served.isPlayable, served.violations.toString())
    val literal = RcFloatWord.literal(33f)
    assertEquals(
      RcPaddingModifier(literal, literal, literal, literal),
      served.document.operations.filterIsInstance<RcPaddingModifier>().single(),
    )
  }

  test("a layouts spacing is a literal on every core document player") {
    // AndroidX's CoreDocument layout managers (platform widgets at levels 6 and 7, Wear widgets,
    // and the AndroidX View player) read `mSpacedBy` only as a literal float; the Compose embedded
    // player (`ANDROIDX`) resolves it.
    val literalSpacingTargets =
      listOf(
        RcTargetProfiles.WIDGETS_V6,
        RcTargetProfiles.WIDGETS_V7,
        RcTargetProfiles.WEAR_WIDGETS,
        RcTargetProfiles.ANDROIDX_VIEW,
        RcTargetProfiles.ANDROIDX.without(RcPlayerFeature.VARIABLE_LAYOUT_SPACING),
      )
    for (target in literalSpacingTargets) {
      val violations = dpSpacing.validateFor(target).filter { it.kind == Kind.DYNAMIC_VALUE }
      assertEquals(listOf(1), violations.map { it.operationIndex }, target.name)
      assertTrue(dpSpacing.needsDisplay(target), target.name)

      val served = dpSpacing.adaptTo(target, emptySet(), RcDisplay(2.75f))
      assertTrue(
        served.violations.none { it.kind == Kind.DYNAMIC_VALUE },
        "${target.name}: ${served.violations}",
      )
      assertEquals(
        RcColumnLayout(-3, -1, 1, 4, spacedBy = RcFloatWord.literal(27.5f)),
        served.document.operations.filterIsInstance<RcColumnLayout>().single(),
        target.name,
      )
    }
    // Only the spacing: a level 7+ player reads the document's other density expressions itself.
    assertEquals(
      dpSpacing.operations[0],
      dpSpacing
        .adaptTo(RcTargetProfiles.WIDGETS_V7, emptySet(), RcDisplay(2.75f))
        .document
        .operations[0],
    )
    assertEquals(
      dpSpacing.operations[0],
      dpSpacing
        .adaptTo(RcTargetProfiles.ANDROIDX_VIEW, emptySet(), RcDisplay(2.75f))
        .document
        .operations[0],
    )

    // The Compose embedded player (`ANDROIDX`) resolves variable spacing itself.
    assertFalse(dpSpacing.needsDisplay(RcTargetProfiles.ANDROIDX))
    val untouched = dpSpacing.adaptTo(RcTargetProfiles.ANDROIDX, emptySet(), RcDisplay(2.75f))
    assertEquals(dpSpacing.operations, untouched.document.operations)
  }

  test("a spacing no display fixes stays a variable and is reported") {
    // A spacing that follows a named host value: no density makes it a number.
    val hostSpacing =
      dpSpacing.copy(
        operations =
          listOf(
            RcFloatExpression(42, listOf(ref(99), RcFloatWord.literal(10f), multiply), null),
            RcColumnLayout(-3, -1, 1, 4, spacedBy = ref(42)),
            RcNoArg(RcOpcodes.CONTAINER_END),
          ),
      )
    assertFalse(hostSpacing.needsDisplay(RcTargetProfiles.WIDGETS_V7))
    val served = hostSpacing.adaptTo(RcTargetProfiles.WIDGETS_V7, emptySet(), RcDisplay(2f))
    assertEquals(hostSpacing.operations[1], served.document.operations[1])
    assertTrue(served.violations.any { it.kind == Kind.DYNAMIC_VALUE })
  }

  test("a named variable whose name length matches a spacing id does not block baking") {
    // A 53-byte name encodes 0x0035 (= 53) in its wire length prefix; that must not make id 53
    // look host-writable in RcValueAnalysis when baking layout spacing for Wear widgets.
    val nameOf53Bytes = "USER:cover.garage_door_garage_door_2.current_position"
    assertEquals(53, nameOf53Bytes.length)
    val doc =
      dpSpacing.copy(
        operations =
          listOf(
            ee.schimke.composeai.rcplayer.protocol.RcNamedVariable(80, 1, nameOf53Bytes),
            RcFloatExpression(
              53,
              listOf(ref(RcSystemVariables.DENSITY), RcFloatWord.literal(10f), multiply),
              null,
            ),
            RcColumnLayout(-3, -1, 1, 4, spacedBy = ref(53)),
            RcNoArg(RcOpcodes.CONTAINER_END),
          ),
      )
    val served = doc.adaptTo(RcTargetProfiles.WEAR_WIDGETS, emptySet(), RcDisplay(2f))
    assertTrue(
      served.violations.none { it.kind == Kind.DYNAMIC_VALUE },
      "expected spacing id 53 to fold despite 53-byte named variable: ${served.violations}",
    )
    assertEquals(
      RcColumnLayout(-3, -1, 1, 4, spacedBy = RcFloatWord.literal(20f)),
      served.document.operations.filterIsInstance<RcColumnLayout>().single(),
    )
  }

  test("the host text size follows the font scale") {
    val text =
      document(RcFloatExpression(43, listOf(ref(RcSystemVariables.FONT_SIZE)), null))
        .hardcodeDensity(2f, fontScale = 1.5f)
    assertEquals(
      listOf(RcFloatWord.literal(42f)),
      (text.operations[0] as RcFloatExpression).expression,
    )
  }
}

private fun ref(id: Int) = RcFloatWord(0x7fc00000 or id)

/** The legacy level 6 header every launcher catalog widget carries. */
private fun widget(vararg operations: RcOperation) =
  RcDocument(
    RcHeader(RcVersion(1, 0, 0), legacyWidth = 200, legacyHeight = 100, legacyCapabilities = 0),
    operations.toList(),
  )

private val multiply =
  RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + 3)

/** A `RemoteDensity.Host` widget's 12dp padding, as the launcher catalog writes it. */
private val dpPadding =
  widget(
    RcFloatExpression(
      42,
      listOf(ref(RcSystemVariables.DENSITY), RcFloatWord.literal(12f), multiply),
      null,
    ),
    RcPaddingModifier(ref(42), ref(42), ref(42), ref(42)),
  )

/** A `RemoteDensity.Host` column's `Arrangement.spacedBy(10.dp)`, at document level 7. */
private val dpSpacing =
  RcDocument(
    RcHeader(RcVersion(1, 1, 0), legacyWidth = 200, legacyHeight = 100, legacyCapabilities = 0),
    listOf(
      RcFloatExpression(
        42,
        listOf(ref(RcSystemVariables.DENSITY), RcFloatWord.literal(10f), multiply),
        null,
      ),
      RcColumnLayout(-3, -1, 1, 4, spacedBy = ref(42)),
      RcNoArg(RcOpcodes.CONTAINER_END),
    ),
  )
