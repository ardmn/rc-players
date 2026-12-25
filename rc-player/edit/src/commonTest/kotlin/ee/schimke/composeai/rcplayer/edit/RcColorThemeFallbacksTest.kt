package ee.schimke.composeai.rcplayer.edit

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcColorAttribute
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcColorExpression
import ee.schimke.composeai.rcplayer.protocol.RcColorTheme
import ee.schimke.composeai.rcplayer.protocol.RcConditionalOperations
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcLoopOperation
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTheme
import ee.schimke.composeai.rcplayer.runtime.RcDocumentLinker
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import kotlin.test.assertEquals
import kotlin.test.assertSame
import kotlin.test.assertTrue

val RcColorThemeFallbacksTest by testSuite {
  test("a top level themed color becomes theme sections in place") {
    val source =
      themedDocument(
        group,
        themed,
        *rootLayout(*box(20).toTypedArray()).toTypedArray(),
      )

    val result = assertRoundTrips(source.colorThemesAsFallbacks())

    assertEquals(
      listOf(group) + sections + rootLayout(*box(20).toTypedArray()),
      result.operations,
    )
  }

  test("a themed color inside a layout moves to the top level") {
    // AndroidX gates theme sections only among the document's top-level operations.
    val source =
      themedDocument(
        group,
        *rootLayout(themed, *box(20).toTypedArray()).toTypedArray(),
      )

    val result = assertRoundTrips(source.colorThemesAsFallbacks())

    assertEquals(listOf(group) + sections + rootLayout(*box(20).toTypedArray()), result.operations)
  }

  testSuite("the sections give each theme its fallback") {
    val result = themedDocument(group, *rootLayout(themed).toTypedArray()).colorThemesAsFallbacks()
    for ((theme, expected) in listOf(RcTheme.DARK to DARK, RcTheme.LIGHT to LIGHT)) {
      test("theme $theme") {
        val state = RcPlayerState(result)
        state.applyLayoutContentStateOperations(RcDocumentLinker.link(result).operations, theme)
        assertEquals(expected, state.color(COLOR), "theme $theme")
      }
    }
  }

  test("a fixed theme is that themes fallback in place") {
    val source = themedDocument(group, *rootLayout(themed).toTypedArray())

    assertEquals(
      listOf(group) + rootLayout(RcColorConstant(COLOR, DARK)),
      source.colorThemesAsFallbacks(fixedTheme = RcTheme.DARK).operations,
    )
    assertEquals(
      listOf(group) + rootLayout(RcColorConstant(COLOR, LIGHT)),
      source.colorThemesAsFallbacks(fixedTheme = RcTheme.LIGHT).operations,
    )
  }

  test("a themed color under a theme marker or sharing its id stays") {
    val sources =
      listOf(
        themedDocument(
          group,
          RcTheme(RcTheme.DARK),
          themed,
          RcTheme(RcTheme.UNSPECIFIED),
        ),
        themedDocument(group, RcColorConstant(COLOR, 0), themed),
        // Under a condition: the sections would set it whether or not the condition holds.
        themedDocument(
          group,
          *rootLayout(
              RcConditionalOperations(
                RcConditionalOperations.EQUAL,
                RcFloatWord.literal(0f),
                RcFloatWord.literal(1f),
              ),
              themed,
              END,
            )
            .toTypedArray(),
        ),
      )
    sources.forEach { assertSame(it, it.colorThemesAsFallbacks()) }
    // Neither replacement may make a conditional colour unconditional.
    assertSame(sources.last(), sources.last().colorThemesAsFallbacks(fixedTheme = RcTheme.DARK))
  }

  test("a themed color read before it runs stays") {
    val source =
      themedDocument(
        group,
        *rootLayout(RcColorAttribute(60, COLOR, RcColorAttribute.COLOR_ALPHA), themed)
          .toTypedArray(),
      )
    assertSame(source, source.colorThemesAsFallbacks())
    assertSame(source, source.colorThemesAsFallbacks(fixedTheme = RcTheme.DARK))
  }

  test("adapting approximates colors only when asked") {
    val source = themedDocument(group, *rootLayout(themed).toTypedArray())

    val exact = source.adaptTo(RcTargetProfiles.WIDGETS_V6)
    assertTrue(exact.violations.any { it.opcode == RcOpcodes.COLOR_THEME })

    val sectioned = source.adaptTo(RcTargetProfiles.WIDGETS_V6, setOf(RcApproximation.THEME_COLORS))
    assertTrue(sectioned.violations.none { it.opcode == RcOpcodes.COLOR_THEME })
    assertTrue(sectioned.document.operations.any { it is RcTheme })

    // Wear has no theme sections, and draws dark.
    val wear = source.adaptTo(RcTargetProfiles.WEAR_WIDGETS, setOf(RcApproximation.THEME_COLORS))
    assertTrue(wear.violations.none { it.opcode == RcOpcodes.COLOR_THEME })
    assertTrue(RcColorConstant(COLOR, DARK) in wear.document.operations)
    assertTrue(wear.document.operations.none { it is RcTheme })

    // A target with ColorTheme keeps the system palette.
    val androidx = source.adaptTo(RcTargetProfiles.ANDROIDX, setOf(RcApproximation.THEME_COLORS))
    assertTrue(themed in androidx.document.operations)
    assertTrue(androidx.document.operations.first() !is RcRootLayout)
  }
}

private const val COLOR = 42

private const val GROUP = 43

private const val LIGHT = 0xFFECE6F0.toInt()

private const val DARK = 0xFF2B2930.toInt()

private val themed =
  RcColorTheme(
    outId = COLOR,
    colorGroupId = GROUP,
    lightModeIndex = 153,
    darkModeIndex = 150,
    lightModeFallback = LIGHT,
    darkModeFallback = DARK,
  )

/** AndroidX `addThemedColor`'s shape, with the fallbacks inline. */
private val sections: List<RcOperation> =
  listOf(
    RcTheme(RcTheme.DARK),
    RcLoopOperation(0, RcFloatWord.literal(0f), RcFloatWord.literal(1f), RcFloatWord.literal(1f)),
    RcColorExpression(
      COLOR,
      RcColorExpression.COLOR_COLOR_INTERPOLATE,
      DARK,
      LIGHT,
      0f.toRawBits(),
    ),
    END,
    RcTheme(RcTheme.LIGHT),
    RcLoopOperation(0, RcFloatWord.literal(0f), RcFloatWord.literal(1f), RcFloatWord.literal(1f)),
    RcColorExpression(
      COLOR,
      RcColorExpression.COLOR_COLOR_INTERPOLATE,
      DARK,
      LIGHT,
      1f.toRawBits(),
    ),
    END,
    RcTheme(RcTheme.UNSPECIFIED),
  )

private val group = RcTextData(GROUP, "android")

private fun themedDocument(vararg operations: RcOperation): RcDocument =
  ee.schimke.composeai.rcplayer.edit.document(*operations)
