package ee.schimke.composeai.rcplayer.aot

import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcCustomLayout
import ee.schimke.composeai.rcplayer.protocol.RcCustomProperty
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import java.io.File
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

/**
 * Custom components in both modes. [document] is also the fixture `:rc-player-aot-sample` compiles
 * and draws with a host renderer in each mode; regenerate it with `-Drc.aot.writeFixtures=true`.
 */
class RcAotCustomComponentTest {
  private val bytes = RcDocumentCodec.encode(document())

  @Test
  fun theSampleFixtureIsThisDocument() {
    val fixture = File("../aot-sample/fixtures/custom-component.rc")
    if (System.getProperty("rc.aot.writeFixtures") == "true") fixture.writeBytes(bytes)
    assertContentEquals(bytes, fixture.readBytes(), "regenerate with -Drc.aot.writeFixtures=true")
  }

  @Test
  fun playerModePassesTheRegistryThroughAndNamesTheConfigs() {
    val output =
      RcAotCompiler.compile("custom.rc", bytes, RcAotOptions("p", RcAotMode.BYTES, optimize = true))
    assertTrue(
      "customComponents: RcCustomComponentRegistry = RcCustomComponentRegistry.Empty" in
        output.source,
    )
    assertTrue("customComponents = customComponents" in output.source)
    assertTrue("public object Components {" in output.source)
    assertTrue("const val SAMPLE_CARD: String = \"sample:card\"" in output.source)
    assertTrue("const val SAMPLE_BADGE: String = \"sample:badge\"" in output.source)
  }

  @Test
  fun directModeTakesARendererPerConfig() {
    val source = RcAotDirectCompiler.compile("custom.rc", bytes, "p").source
    assertTrue(
      "card: @Composable (RcAotCustomComponent, Modifier) -> Unit = { _, _ -> }" in source,
      source,
    )
    assertTrue(
      "badge: @Composable (RcAotCustomComponent, Modifier) -> Unit = { _, _ -> }" in source,
    )
    assertTrue("RcAotCustomComponent(\"sample:card\", 3, setOf(1, 2, 3, 4)" in source, source)
    assertTrue("card(RcAotCustomComponent(" in source)
    assertTrue("\"Remote child\"" in source)
  }

  @Test
  fun aNamedValueAndARendererNeverShareAParameterName() {
    // The config `sample:card` and a named text `card` both normalise to `card`; the renderer is
    // allocated first, so the named value has to step around it.
    val document = document()
    val named =
      document.copy(
        operations =
          listOf(RcNamedVariable(TITLE_ID, RcNamedVariable.STRING_TYPE, "card")) +
            document.operations,
      )
    val source = RcAotDirectCompiler.compile("n.rc", RcDocumentCodec.encode(named), "p").source
    val declared =
      Regex("^  (\\w+): ", RegexOption.MULTILINE).findAll(source).map { it.groupValues[1] }.toList()
    assertEquals(declared.distinct(), declared, source)
    assertTrue("card: @Composable (RcAotCustomComponent, Modifier)" in source)
    assertTrue("card_: String" in source, source)
  }

  @Test
  fun aNamedValueNeverTakesAGeneratedName() {
    // The remote child's lambda argument is `rcChild0`; a named text of that name read by that
    // child would otherwise be shadowed by a Modifier.
    val document = document()
    val named =
      document.copy(
        operations =
          listOf(RcNamedVariable(CHILD_ID, RcNamedVariable.STRING_TYPE, "rcChild0")) +
            document.operations,
      )
    val source = RcAotDirectCompiler.compile("g.rc", RcDocumentCodec.encode(named), "p").source
    assertTrue("rcChild0_: String = \"Remote child\"" in source, source)
    assertTrue("text = rcChild0_" in source, source)
  }

  @Test
  fun aRendererNeverTakesAnExpressionLocalName() {
    // `sample:f45` normalises to `f45`, the name the body gives float expression 45's local.
    val document = document()
    val renamed =
      document.copy(
        operations =
          document.operations.map {
            if (it is RcTextData && it.id == CARD_ID) RcTextData(CARD_ID, "sample:f45") else it
          },
      )
    val source = RcAotDirectCompiler.compile("f.rc", RcDocumentCodec.encode(renamed), "p").source
    assertTrue("f45_: @Composable (RcAotCustomComponent, Modifier)" in source, source)
    assertTrue("f45_(RcAotCustomComponent(" in source, source)
  }

  @Test
  fun nestedCustomComponentsAreBuiltOncePerNode() {
    // A chain of nested custom components: each child is built once and shared by its content
    // lambda and its customChild, so the source grows with the chain, not with 2^depth.
    val depth = 15
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val chain =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 200, legacyHeight = 80, modern = false),
        listOf(RcTextData(CARD_ID, "sample:card"), RcRootLayout(1)) +
          (0 until depth).map {
            RcCustomLayout(
              componentId = 100 + it,
              animationId = 0,
              configId = CARD_ID,
              properties = emptyList(),
            )
          } +
          List(depth + 1) { end },
      )
    val source = RcAotDirectCompiler.compile("c.rc", RcDocumentCodec.encode(chain), "p").source
    assertEquals(
      depth,
      Regex("RcAotCustomComponent\\(\"sample:card\"").findAll(source).count(),
      source,
    )
  }

  @Test
  fun directModeRefusesReturnChannels() {
    val document = document()
    val withReturn =
      document.copy(
        operations =
          document.operations.map {
            if (it is RcCustomLayout && it.componentId == 3)
              it.copy(properties = it.properties + RcCustomProperty.textReturn(9, TITLE_ID))
            else it
          },
      )
    val refusal =
      assertFailsWith<RcAotUnsupportedValue> {
        RcAotDirectCompiler.compile("r.rc", RcDocumentCodec.encode(withReturn), "p")
      }
    assertEquals("custom component property data type 4", refusal.message)
  }

  companion object {
    const val TITLE = 1
    const val VALUE = 2
    const val COLOR = 3
    const val COUNT = 4
    private const val CARD_ID = 40
    private const val BADGE_ID = 41
    private const val TITLE_ID = 42
    private const val CHILD_ID = 43
    private const val BADGE_TEXT_ID = 44
    private const val COUNT_ID = 45

    fun document(): RcDocument {
      val end = RcNoArg(RcOpcodes.CONTAINER_END)
      return RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 200, legacyHeight = 80, modern = false),
        listOf(
          RcTextData(CARD_ID, "sample:card"),
          RcTextData(BADGE_ID, "sample:badge"),
          RcTextData(TITLE_ID, "Steps"),
          RcTextData(CHILD_ID, "Remote child"),
          RcTextData(BADGE_TEXT_ID, "new"),
          RcIntegerConstant(COUNT_ID, 42),
          RcRootLayout(1),
          RcCustomLayout(
            componentId = 3,
            animationId = 0,
            configId = CARD_ID,
            properties =
              listOf(
                RcCustomProperty.string(TITLE, TITLE_ID),
                RcCustomProperty.float(VALUE, RcFloatWord.literal(0.75f)),
                RcCustomProperty.color(COLOR, 0xff1a73e8.toInt()),
                RcCustomProperty.intId(COUNT, COUNT_ID),
              ),
          ),
          RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(200f)),
          RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(80f)),
          RcCoreText(
            CHILD_ID,
            listOf(
              RcTextStyleProperty.IntValue(1, 5),
              RcTextStyleProperty.IntValue(3, 0xff000000.toInt()),
              RcTextStyleProperty.FloatValue(5, RcFloatWord.literal(14f)),
            ),
          ),
          end,
          RcCustomLayout(
            componentId = 6,
            animationId = 0,
            configId = BADGE_ID,
            properties = listOf(RcCustomProperty.string(TITLE, BADGE_TEXT_ID)),
          ),
          RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(40f)),
          RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(16f)),
          end,
          end,
          end,
        ),
      )
    }
  }
}
