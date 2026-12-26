package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.text.font.FontFamily
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatList
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHostNames
import ee.schimke.composeai.rcplayer.protocol.RcLongConstant
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextStyle
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertSame
import kotlin.test.assertTrue

val RcComposeViewControllerTest by
  testSuite(testConfig = TestConfig.onMainThread()) {
    test("malformed document reports a host error and returns a fallback controller") {
      val errors = mutableListOf<String>()

      val controller = RcComposeViewController(byteArrayOf(1, 2, 3), onError = errors::add)

      assertNotNull(controller)
      assertEquals(1, errors.size)
    }

    test("unavailable external font reports a resource error") {
      val document =
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(
            RcTextData(42, "google:Missing Face"),
            RcTextStyle(
              listOf(RcTextStyleProperty.IntValue(1, 100), RcTextStyleProperty.IntValue(8, 42)),
            ),
          ),
        )
      val errors = mutableListOf<String>()

      RcComposeViewController(RcDocumentCodec.encode(document), onError = errors::add)

      assertTrue(errors.single().contains("Missing Face"), errors.single())
    }

    test("default apple controller accepts apple system font") {
      val document =
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(
            RcTextData(42, "apple:system"),
            RcTextStyle(
              listOf(RcTextStyleProperty.IntValue(1, 100), RcTextStyleProperty.IntValue(8, 42)),
            ),
          ),
        )
      val errors = mutableListOf<String>()

      RcComposeViewController(RcDocumentCodec.encode(document), onError = errors::add)

      assertTrue(errors.isEmpty(), errors.joinToString())
      assertTrue("apple:system" in RcAppleTypefaceLoader.families)
    }

    test("apple loader maps built in typeface ids to system designs and allows overrides") {
      assertSame(FontFamily.Default, RcAppleTypefaceLoader.typeface("default"))
      assertSame(FontFamily.Default, RcAppleTypefaceLoader.typeface("sans-serif"))
      assertSame(FontFamily.Serif, RcAppleTypefaceLoader.typeface("serif"))
      assertSame(FontFamily.Monospace, RcAppleTypefaceLoader.typeface("monospace"))

      val overriding =
        object : RcTypefaceLoader {
          override val families: Set<String> = setOf("serif")

          override fun typeface(
            family: String,
            variations: RcFontVariations?,
          ): FontFamily? = if (family == "serif") FontFamily.Cursive else null
        }
      assertSame(FontFamily.Cursive, rcAppleTypefaceLoader(overriding).typeface("serif"))
    }

    test("apple loader advertises and resolves installed families by name") {
      val semanticFamilies =
        setOf(
          "apple:system",
          "apple:sf pro",
          "apple:sf pro text",
          "apple:sf pro display",
          "apple:serif",
          "apple:new york",
          "apple:monospaced",
          "apple:sf mono",
          "apple:*",
        )
      val installed =
        RcAppleTypefaceLoader.families.first { it.startsWith("apple:") && it !in semanticFamilies }

      assertNotNull(RcAppleTypefaceLoader.typeface(installed))
      assertSame(
        FontFamily.Default,
        RcAppleTypefaceLoader.typeface("apple:not an installed font"),
      )
    }

    test("downloadable font bridge finds google families and builds loader") {
      val document =
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(
            RcTextData(42, "google:Orbitron"),
            RcTextData(43, "Not a font: google:Unused"),
            RcTextStyle(
              listOf(RcTextStyleProperty.IntValue(1, 100), RcTextStyleProperty.IntValue(8, 42)),
            ),
          ),
        )

      val requests = rcDownloadableFontRequests(RcDocumentCodec.encode(document))
      assertEquals(listOf("Orbitron"), requests.map { it.family })

      val loader =
        rcDownloadedTypefaceLoader(
          listOf(RcDownloadedFont("Orbitron", "test-orbitron", byteArrayOf(1, 2, 3))),
        )
      assertEquals(setOf("orbitron"), loader.families)
    }

    test("player events reach the ios host callback") {
      val events = mutableListOf<RcPlayerEvent>()
      val event = RcPlayerEvent.HostAction(17)

      forwardIosPlayerEvent(events::add, event)

      assertEquals(event, events.single())
    }

    test("transparent fallback controller preserves alpha") {
      val controller =
        RcComposeViewController(
          byteArrayOf(1, 2, 3),
          RcPlayerTheme.System,
          {},
          RcTypefaceLoader.Default,
          {},
          lenient = false,
          opaque = false,
        )

      assertFalse(controller.view.opaque)
    }

    test("apple controller publishes names and type checks live values") {
      val controller = RcComposePlayerController()
      controller.attach(
        declaring(
          RcNamedVariable(id = 1, type = RcNamedVariable.FLOAT_TYPE, name = "USER:progress"),
          RcNamedVariable(id = 2, type = RcNamedVariable.STRING_TYPE, name = "USER:title"),
          RcNamedVariable(id = 3, type = RcNamedVariable.COLOR_TYPE, name = "theme:accent"),
        ),
      )

      assertEquals(listOf("USER:progress", "USER:title", "theme:accent"), controller.names)
      assertTrue(controller.setFloat("progress", 0.5f))
      assertTrue(controller.setString("title", "Ready"))
      assertTrue(controller.setColor("theme:accent", 0xff336699.toInt()))
      assertFalse(controller.setString("progress", "wrong type"))
      assertFalse(controller.setFloat("missing", 1f))
      assertEquals(RcNamedValue.FloatValue(0.5f), controller.values["USER:progress"])
      assertEquals(RcNamedValue.Text("Ready"), controller.values["USER:title"])
      assertEquals(RcNamedValue.Color(0xff336699.toInt()), controller.values["theme:accent"])

      controller.attach(
        declaring(
          RcNamedVariable(id = 1, type = RcNamedVariable.STRING_TYPE, name = "USER:progress"),
          RcNamedVariable(id = 2, type = RcNamedVariable.STRING_TYPE, name = "USER:title"),
        ),
      )

      assertEquals(listOf("USER:progress", "USER:title"), controller.names)
      assertFalse("USER:progress" in controller.values)
      assertEquals(RcNamedValue.Text("Ready"), controller.values["USER:title"])
    }

    test("apple controller keeps what is typed with the hosts values") {
      val controller = RcComposePlayerController()
      controller.attach(
        declaring(
          RcNamedVariable(id = 1, type = RcNamedVariable.STRING_TYPE, name = "input:first"),
          RcNamedVariable(id = 2, type = RcNamedVariable.STRING_TYPE, name = "input:second"),
        ),
      )
      val reported = mutableListOf<Pair<String, String>>()
      controller.configureTextInput { name, value -> reported += name to value }
      val host = assertNotNull(controller.textInputHost)

      host.onTextChanged("input:first", "the document's", edited = false)
      host.onTextChanged("input:second", "typed", edited = true)
      assertEquals(
        mapOf<String, RcNamedValue>("input:second" to RcNamedValue.Text("typed")),
        controller.values.toMap(),
      )

      // An action of the document that clears a field clears what is kept of it too.
      host.onTextChanged("input:second", "", edited = false)
      assertEquals(RcNamedValue.Text(""), controller.values["input:second"])
      assertEquals(
        listOf(
          "input:first" to "the document's",
          "input:second" to "typed",
          "input:second" to "",
        ),
        reported,
      )
    }

    test("apple controller drives integer and boolean variables into the document") {
      val document =
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(
            RcNamedVariable(50, RcNamedVariable.INT_TYPE, "USER:count"),
            RcNamedVariable(51, RcNamedVariable.INT_TYPE, "USER:enabled"),
            RcNamedVariable(52, RcNamedVariable.LONG_TYPE, "USER:epoch"),
            RcNamedVariable(53, RcNamedVariable.FLOAT_TYPE, "USER:progress"),
            RcNamedVariable(54, RcNamedVariable.INT_TYPE, "light.is_on"),
          ),
        )
      val controller = RcComposePlayerController()
      controller.attach(document)

      assertTrue(controller.setInteger("count", 7))
      assertTrue(controller.setBoolean("USER:enabled", true))
      assertFalse(controller.setInteger("progress", 1))
      assertFalse(controller.setBoolean("progress", true))
      assertFalse(controller.setInteger("epoch", 1))
      assertFalse(controller.setInteger("missing", 1))
      assertFalse(controller.setBoolean("missing", true))
      assertFalse(controller.setFloat("count", 1f))
      assertEquals(RcNamedValue.Integer(7), controller.values["USER:count"])
      assertEquals(RcNamedValue.BooleanValue(true), controller.values["USER:enabled"])
      assertFalse("USER:progress" in controller.values)

      // A name declared without a namespace is addressed bare, as RcPlayerState resolves it.
      assertTrue(controller.setBoolean("light.is_on", true))
      assertEquals(RcNamedValue.BooleanValue(true), controller.values["light.is_on"])

      val state = RcPlayerState(document, namedValues = controller.values)
      assertEquals(7, state.integer(50))
      assertEquals(1, state.integer(51))
      assertEquals(1, state.integer(54))

      assertTrue(controller.setBoolean("enabled", false))
      assertEquals(0, RcPlayerState(document, namedValues = controller.values).integer(51))

      controller.attach(
        declaring(
          RcNamedVariable(id = 50, type = RcNamedVariable.FLOAT_TYPE, name = "USER:count"),
          RcNamedVariable(id = 51, type = RcNamedVariable.INT_TYPE, name = "USER:enabled"),
        ),
      )

      assertFalse("USER:count" in controller.values)
      assertEquals(RcNamedValue.BooleanValue(false), controller.values["USER:enabled"])
    }

    test("apple controller drives long and float array variables into the document") {
      val document =
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(
            RcFloatList(51, listOf(RcFloatWord.literal(1f), RcFloatWord.literal(2f))),
            RcNamedVariable(51, RcNamedVariable.FLOAT_ARRAY_TYPE, "USER:series"),
            RcLongConstant(52, 5L),
            RcNamedVariable(52, RcNamedVariable.LONG_TYPE, "USER:epoch"),
            RcFloatConstant(53, RcFloatWord.literal(4f)),
            RcNamedVariable(53, RcNamedVariable.FLOAT_TYPE, "USER:progress"),
          ),
        )
      val controller = RcComposePlayerController()
      assertFalse(controller.setLong("epoch", 9L), "before a document is attached")
      controller.attach(document)

      assertTrue(controller.setLong("epoch", 1_700_000_000_000L))
      assertTrue(controller.setFloatArray("USER:series", floatArrayOf(5f, 6f, 7f)))
      assertFalse(controller.setLong("progress", 1L))
      assertFalse(controller.setLong("series", 1L))
      assertFalse(controller.setFloatArray("epoch", floatArrayOf(1f)))
      assertFalse(controller.setFloatArray("progress", floatArrayOf(1f)))
      assertFalse(controller.setFloatArray("missing", floatArrayOf(1f)))
      assertFalse(controller.setInteger("epoch", 1))
      assertFalse(controller.setFloat("series", 1f))
      assertEquals(RcNamedValue.LongValue(1_700_000_000_000L), controller.values["USER:epoch"])
      assertEquals(
        RcNamedValue.FloatArrayValue(listOf(5f, 6f, 7f)),
        controller.values["USER:series"],
      )

      // An array longer than a float list holds is refused before it is copied, as the native
      // Swift player refuses it, and leaves the stored one in place.
      assertFalse(controller.setFloatArray("series", FloatArray(RcFloatList.MAX_VALUES + 1)))
      assertEquals(
        RcNamedValue.FloatArrayValue(listOf(5f, 6f, 7f)),
        controller.values["USER:series"],
        "a refused array replaced the stored one",
      )
      assertTrue(controller.setFloatArray("series", FloatArray(RcFloatList.MAX_VALUES)))
      assertTrue(controller.setFloatArray("series", floatArrayOf(5f, 6f, 7f)))

      val state = RcPlayerState(document, namedValues = controller.values)
      assertEquals(1_700_000_000_000L, state.long(52))
      assertEquals(listOf(5f, 6f, 7f), state.floatValues(51)?.toList())
    }

    /**
     * AndroidX writes any float into a list, so a full array takes NaN and the infinities anywhere.
     */
    test("a float array takes non finite values at any index") {
      val controller = attachedHostValueController()
      // The first, second, middle and last index: every element is taken, not only the first.
      val positions = listOf(0, 1, RcFloatList.MAX_VALUES / 2, RcFloatList.MAX_VALUES - 1)

      val refused =
        NON_FINITE_FLOATS.flatMap { edge -> positions.map { index -> edge to index } }
          .filterNot { (edge, index) ->
            controller.setFloatArray(SERIES_NAME, fullFloatListWith(edge, at = index))
          }

      assertEquals(emptyList(), refused, "(value, index) pairs refused")
    }

    /** A float is taken whatever its value, as AndroidX's `setNamedFloatOverride` takes it. */
    test("a float takes non finite values") {
      val controller = attachedHostValueController()

      val refused = NON_FINITE_FLOATS.filterNot { controller.setFloat(PROGRESS_NAME, it) }

      assertEquals(emptyList(), refused)
    }

    /**
     * `clear` removes the stored value, which `RcComposePlayer` hands to `RcPlayerState`'s
     * `clearNamedValue` (`RcNamedValueRenderTest` drives that removal through a live player); the
     * state built from the controller's values then holds the document's own.
     */
    test("apple controller clear removes the value so the documents own is shown") {
      val document =
        RcDocument(
          RcHeader(RcVersion(1, 0, 0)),
          listOf(
            RcFloatConstant(53, RcFloatWord.literal(4f)),
            RcNamedVariable(53, RcNamedVariable.FLOAT_TYPE, "USER:progress"),
            RcFloatList(51, listOf(RcFloatWord.literal(1f), RcFloatWord.literal(2f))),
            RcNamedVariable(51, RcNamedVariable.FLOAT_ARRAY_TYPE, "USER:series"),
            RcNamedVariable(54, RcNamedVariable.INT_TYPE, "light.is_on"),
          ),
        )
      val controller = RcComposePlayerController()
      assertFalse(controller.clear("progress"), "before a document is attached")
      controller.attach(document)
      assertTrue(controller.setFloat("progress", 0.5f))
      assertTrue(controller.setFloatArray("series", floatArrayOf(9f)))
      assertTrue(controller.setBoolean("light.is_on", true))

      assertTrue(controller.clear("progress"))
      assertTrue(controller.clear("USER:series"))
      assertTrue(controller.clear("light.is_on"))
      assertTrue(controller.values.isEmpty(), "${controller.values}")
      val state = RcPlayerState(document, namedValues = controller.values)
      assertEquals(4f, state.float(53))
      assertEquals(listOf(1f, 2f), state.floatValues(51)?.toList())

      // Clearing twice, or a name nobody set, is harmless; an undeclared name is refused.
      assertTrue(controller.clear("progress"))
      assertFalse(controller.clear("missing"))
      assertFalse(controller.clear("theme:missing"))

      // The value written before the clear is stored again: the clear forgot it.
      assertTrue(controller.setFloat("progress", 0.5f))
      assertEquals(RcNamedValue.FloatValue(0.5f), controller.values["USER:progress"])

      // Another document that no longer declares the name refuses the clear.
      controller.attach(null)
      assertFalse(controller.clear("progress"))
    }

    /**
     * The controller must address the variable RcPlayerState itself would for the same host name,
     * so this compares against the runtime rather than a table of expectations: each name is
     * written once through the controller and once straight into an RcPlayerState, and both must
     * land on the same variable — or, for a name the document does not declare, on none.
     */
    for (name in
      listOf(
        "both",
        "USER:both",
        "light.is_on",
        "USER:light.is_on",
        "count",
        "USER:count",
        "missing",
        "theme:missing",
      )) test("apple controller resolves '$name' as the runtime does") {
      val document = ambiguouslyNamed()
      val runtime = RcPlayerState(document)
      runtime.setNamedValue(name, RcNamedValue.Integer(SENTINEL))
      val expected = document.landedOn(runtime)

      val controller = RcComposePlayerController()
      controller.attach(document)
      val accepted = controller.setInteger(name, SENTINEL)
      val actual = document.landedOn(RcPlayerState(document, namedValues = controller.values))

      assertEquals(expected != null, accepted, "accepted '$name'")
      assertEquals(expected, actual, "variable '$name' addresses")
      // The key itself, not only where RcPlayerState applies it: the runtime resolves a key again,
      // which would hide a controller that stored a bare name the runtime then re-routes.
      assertEquals(
        setOfNotNull(expected?.let(document.declaredNames()::getValue)),
        controller.values.keys.toSet(),
        "key '$name' is stored under",
      )
    }

    /** The cases the comparison above relies on, spelled out. */
    test("the runtime prefers a USER name and falls back to a bare one") {
      val document = ambiguouslyNamed()
      assertEquals(
        60,
        document.landedOn(
          RcPlayerState(document).apply { setNamedValue("both", RcNamedValue.Integer(SENTINEL)) },
        ),
      )
      assertEquals(
        62,
        document.landedOn(
          RcPlayerState(document).apply {
            setNamedValue("light.is_on", RcNamedValue.Integer(SENTINEL))
          },
        ),
      )
    }

    /**
     * A bare key stored for one document is re-resolved against the next, as `RcPlayerState` will
     * resolve it. Checking the key as written kept `count` (INT in the old document), which the new
     * document's `USER:count` (FLOAT) then rejected by throwing.
     */
    test("apple controller re resolves stored names when the document changes") {
      fun document(vararg variables: RcNamedVariable) =
        RcDocument(RcHeader(RcVersion(1, 0, 0)), variables.toList())

      val controller = RcComposePlayerController()
      controller.attach(document(RcNamedVariable(1, RcNamedVariable.INT_TYPE, "count")))
      assertTrue(controller.setInteger("count", 1))
      assertEquals(setOf("count"), controller.values.keys.toSet())

      val conflicting =
        document(
          RcNamedVariable(1, RcNamedVariable.INT_TYPE, "count"),
          RcNamedVariable(2, RcNamedVariable.FLOAT_TYPE, "USER:count"),
        )
      controller.attach(conflicting)
      assertEquals(emptySet(), controller.values.keys.toSet())
      // Built exactly as the player builds its state; this threw before the fix.
      RcPlayerState(conflicting, namedValues = controller.values)

      // The value is carried over, under the resolved name, when the types agree.
      controller.attach(document(RcNamedVariable(1, RcNamedVariable.INT_TYPE, "count")))
      assertTrue(controller.setInteger("count", 2))
      val retyped = document(RcNamedVariable(3, RcNamedVariable.INT_TYPE, "USER:count"))
      controller.attach(retyped)
      assertEquals(setOf("USER:count"), controller.values.keys.toSet())
      assertEquals(2, RcPlayerState(retyped, namedValues = controller.values).integer(3))
    }

    /** A declared host value is accepted independently of AndroidX's array-backed state limit. */
    test("apple controller accepts a value past the androidx state data bound") {
      val controller = RcComposePlayerController()
      controller.attach(
        declaring(
          RcNamedVariable(
            id = PAST_ANDROIDX_STATE_DATA,
            type = RcNamedVariable.FLOAT_TYPE,
            name = "USER:pastTheBound",
          ),
          RcNamedVariable(
            id = PAST_ANDROIDX_STATE_DATA + 1,
            type = RcNamedVariable.COLOR_TYPE,
            name = "USER:accent",
          ),
        ),
      )

      val floatAccepted = controller.setFloat("pastTheBound", 1f)
      val colorAccepted = controller.setColor("accent", OPAQUE_BLACK)

      assertTrue(floatAccepted)
      assertTrue(controller.clear("pastTheBound"))
      assertTrue(colorAccepted)
      assertEquals(setOf("USER:accent"), controller.values.keys.toSet())
    }
  }

private const val OPAQUE_BLACK = 0xff000000.toInt()

private const val SERIES_NAME = "series"

private const val SERIES_ID = 51

private const val PROGRESS_NAME = "progress"

private const val PROGRESS_ID = 53

private const val PAST_ANDROIDX_STATE_DATA = 10_000

/** NaN and the infinities, which AndroidX writes into a float and a list as given. */
private val NON_FINITE_FLOATS = listOf(Float.NaN, Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY)

/**
 * A controller attached to a document with a float list [SERIES_NAME] and a float [PROGRESS_NAME].
 */
private fun attachedHostValueController(): RcComposePlayerController {
  val document =
    RcDocument(
      RcHeader(RcVersion(1, 0, 0)),
      listOf(
        RcFloatList(SERIES_ID, listOf(RcFloatWord.literal(1f))),
        RcNamedVariable(
          SERIES_ID,
          RcNamedVariable.FLOAT_ARRAY_TYPE,
          RcHostNames.userName(SERIES_NAME),
        ),
        RcFloatConstant(PROGRESS_ID, RcFloatWord.literal(0f)),
        RcNamedVariable(
          PROGRESS_ID,
          RcNamedVariable.FLOAT_TYPE,
          RcHostNames.userName(PROGRESS_NAME),
        ),
      ),
    )
  return RcComposePlayerController().apply { attach(document) }
}

/** A float list as long as one holds, its values their indices, with [edge] at index [at]. */
private fun fullFloatListWith(edge: Float, at: Int): FloatArray =
  FloatArray(RcFloatList.MAX_VALUES) { index -> if (index == at) edge else index.toFloat() }

/** A document with no operations but [variables]. */
private fun declaring(vararg variables: RcNamedVariable): RcDocument =
  RcDocument(header = RcHeader(version = RcVersion(1, 0, 0)), operations = variables.toList())

private const val SENTINEL = 42

/** A document that declares names in `USER:`, bare, and both. */
private fun ambiguouslyNamed(): RcDocument =
  RcDocument(
    RcHeader(RcVersion(1, 0, 0)),
    listOf(
      // Declared both in USER: and bare: a bare host name means the USER: one.
      RcNamedVariable(60, RcNamedVariable.INT_TYPE, "USER:both"),
      RcNamedVariable(61, RcNamedVariable.INT_TYPE, "both"),
      // Declared bare only: reachable bare, not through a USER: spelling.
      RcNamedVariable(62, RcNamedVariable.INT_TYPE, "light.is_on"),
      RcNamedVariable(63, RcNamedVariable.INT_TYPE, "USER:count"),
    ),
  )

private fun RcDocument.declaredNames(): Map<Int, String> =
  operations.filterIsInstance<RcNamedVariable>().associate { it.id to it.name }

/** The variable of this document that holds [SENTINEL] in [state]. */
private fun RcDocument.landedOn(state: RcPlayerState): Int? =
  declaredNames().keys.singleOrNull { state.integer(it) == SENTINEL }
