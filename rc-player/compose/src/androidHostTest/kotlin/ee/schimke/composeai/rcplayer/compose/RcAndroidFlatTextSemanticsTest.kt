package ee.schimke.composeai.rcplayer.compose

import de.infix.testBalloon.framework.core.JUnit4RulesContext
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testSuite
import de.infix.testBalloon.integration.robolectric.RobolectricTestSuiteContent
import de.infix.testBalloon.integration.robolectric.robolectric
import de.infix.testBalloon.integration.robolectric.robolectricTestSuite
import android.view.View
import android.view.ViewGroup
import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isRoot
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.unit.dp
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHostAction
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.protocol.RcZIndexModifier
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue

/**
 * Every text the flat layout draws reaches accessibility services, as it does on the per-component
 * path. Android gives an accessibility node one text, the first of its semantics' texts: a session
 * card whose clickable held its title, time and room on one node was read, and found by UI
 * automation, as its title alone; one whose texts were the container's run said only the first.
 */
val RcAndroidFlatTextSemanticsTest by testSuite {
robolectricTestSuite<RcAndroidFlatTextSemanticsTestContent>("API 35", testConfig = TestConfig.robolectric { sdk = 35; qualifiers = "w400dp-h800dp-xxhdpi" })
}

internal class RcAndroidFlatTextSemanticsTestContent : RobolectricTestSuiteContent({
testFixture { object : JUnit4RulesContext() {
val rule = rule(createAndroidComposeRule<ComponentActivity>())

  /** The text of every accessibility node that is visible to the user, as Android reports it. */
  fun accessibilityTexts(): List<String> {
    val provider = composeView().accessibilityNodeProvider!!
    return rule
      .onAllNodes(isRoot().not().or(isRoot()), useUnmergedTree = true)
      .fetchSemanticsNodes()
      .mapNotNull { node ->
        provider.createAccessibilityNodeInfo(node.id)?.takeIf { it.isVisibleToUser }?.text?.toString()
      }
  }


  fun composeView(): View =
    generateSequence(listOf<View>(rule.activity.window.decorView)) { level ->
        level
          .flatMap { view ->
            (view as? ViewGroup)?.let { group -> (0 until group.childCount).map(group::getChildAt) }
              .orEmpty()
          }
          .takeIf { it.isNotEmpty() }
      }
      .flatten()
      .first { it.javaClass.simpleName == "AndroidComposeView" }


} } asContextForEach {
test("a flattened cards texts are each an accessibility node") {
    val flatten = mutableStateOf(false)
    rule.setContent {
      CompositionLocalProvider(
        LocalRcDeferLayoutAnimations provides true,
        LocalRcFlattenLayout provides flatten.value,
      ) {
        Box { RcComposePlayer(RcPreparedDocument(card()), Modifier.width(400.dp), systemColors = { null }) }
      }
    }
    rule.waitForIdle()
    val components = accessibilityTexts()
    assertEquals(TEXTS.toSet(), components.toSet())
    flatten.value = true
    rule.waitForIdle()
    assertTrue(
      "the fixture's card is not flattened",
      rule.onAllNodes(hasText(TITLE), useUnmergedTree = true).fetchSemanticsNodes().none {
        it.config.contains(androidx.compose.ui.semantics.SemanticsActions.GetTextLayoutResult)
      },
    )
    assertEquals(components.sorted(), accessibilityTexts().sorted())
    // The card is still one clickable, whose merged semantics read its title, time and room.
    val card =
      rule.onAllNodes(hasClickAction()).fetchSemanticsNodes().single {
        it.config.getOrNull(SemanticsProperties.Text).orEmpty().any { text -> text.text == TITLE }
      }
    assertEquals(
      listOf(TITLE, TIME, ROOM),
      card.config.getOrNull(SemanticsProperties.Text)!!.map { it.text },
    )
  }
}
})

    private val END by lazy { RcNoArg(RcOpcodes.CONTAINER_END) }


    private const val TITLE = "Building AI Agents in Kotlin with Koog. Part 1."


    private const val TIME = "10:30"


    private const val ROOM = "Hall A"


    private val TEXTS by lazy { listOf(TITLE, TIME, ROOM, "Ada Lovelace", "Grace Hopper", "Bookmark") }


  /**
   * A session card: a clickable column holding a title, a row of a time and a room, two clickable
   * speakers, and a bookmark the flat layout leaves composed (it has a z-index), which keeps the
   * card a component of its own whose content is flattened.
   */
  private fun card(): RcDocument {
    fun text(id: Int, textId: Int, size: Float, extra: List<RcOperation> = emptyList()) =
      listOf<RcOperation>(
        RcCoreText(
          textId = textId,
          properties =
            listOf(
              RcTextStyleProperty.IntValue(1, id),
              RcTextStyleProperty.IntValue(2, id + 1),
              RcTextStyleProperty.IntValue(3, 0xff000000.toInt()),
              RcTextStyleProperty.FloatValue(5, RcFloatWord.literal(size)),
            ),
        ),
      ) + extra + listOf(END)
    fun click(action: Int) = listOf(RcClickModifier, RcHostAction(action), END)
    fun row(id: Int) = listOf(RcRowLayout(id, -1, 1, 1, RcFloatWord.literal(24f)), RcLayoutContent(id + 1))
    val padding = RcFloatWord.literal(48f)
    return RcDocument(
      RcHeader(RcVersion(1, 1, 0), legacyWidth = 1200, legacyHeight = 600, modern = false),
      TEXTS.mapIndexed { index, text -> RcTextData(100 + index, text) } +
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcColumnLayout(3, -1, 1, 1, RcFloatWord.literal(24f)),
          RcWidthModifier(RcDimensionType.FILL, RcFloatWord.literal(1f)),
        ) +
        click(1) +
        listOf(RcPaddingModifier(padding, padding, padding, padding), RcLayoutContent(4)) +
        text(10, 100, 48f) +
        row(20) +
        text(22, 101, 36f) +
        text(24, 102, 36f) +
        listOf(END, END) +
        row(26) +
        text(30, 103, 36f, click(2)) +
        text(32, 104, 36f, click(3)) +
        listOf(END, END) +
        listOf(RcBoxLayout(40, -1, 1, 1), RcZIndexModifier(RcFloatWord.literal(0f))) +
        click(4) +
        listOf(RcLayoutContent(41)) +
        text(42, 105, 48f) +
        listOf(END, END) +
        listOf(END, END, END, END),
    )
  }



