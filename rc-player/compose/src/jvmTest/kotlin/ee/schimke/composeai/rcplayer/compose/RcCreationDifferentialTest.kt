package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.snapshots.SnapshotStateMap
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import java.io.File
import java.util.Base64
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/**
 * Replays the Swift suite's `RcCreation` documents on the Kotlin player and checks each stage's
 * shown texts against its fixture; a text under INVISIBLE fails, under GONE is not shown.
 */
@OptIn(ExperimentalTestApi::class)
class RcCreationDifferentialTest {
  @Test
  fun theKotlinPlayerShowsTheSpecTextsAfterEveryStep() {
    val mismatches =
      fixtureCases().mapNotNull { creationCase ->
        play(creationCase)?.let { mismatch -> "${creationCase.name}: $mismatch" }
      }

    assertTrue(actual = mismatches.isEmpty(), message = mismatches.joinToString("\n"))
  }

  /** The first stage whose shown texts differ from the spec, or null when every stage matches. */
  private fun play(creationCase: CreationCase): String? {
    var mismatch: String? = null
    val document = RcDocumentCodec.decode(creationCase.document)
    val declared = declaredVariables(document)
    val canvasSize =
      Size(width = document.header.width.toFloat(), height = document.header.height.toFloat())
    runSkikoComposeUiTest(size = canvasSize, density = Density(1f)) {
      val prepared = RcPreparedDocument(document)
      lateinit var hostValues: SnapshotStateMap<String, RcNamedValue>
      setContent {
        hostValues = rememberRcNamedValues()
        CompositionLocalProvider(LocalRcInspection provides true) {
          RcComposePlayerResolved(
            prepared = prepared,
            modifier = Modifier,
            theme = RcPlayerTheme.System.resolve(),
            namedValues = hostValues,
            onEvent = {},
            typefaces = RcTypefaceLoader.Default,
            systemColors = { null },
            customComponents = RcCustomComponentRegistry.Empty,
          )
        }
      }
      for ((number, stage) in creationCase.stages.withIndex()) {
        for (write in stage.writes) {
          val hostValue = write.value()
          assertTrue(
            actual = declared.acceptedHostName(write.name, hostValue) != null,
            message =
              "${creationCase.name}: stage $number: the player refuses ${write.name}=$hostValue",
          )
          hostValues[write.name] = hostValue
        }
        waitForIdle()
        mainClock.advanceTimeByFrame()
        val shown = shownTexts()
        val failure =
          when {
            shown.underInvisible.isNotEmpty() ->
              "texts under an INVISIBLE component: ${shown.underInvisible}"
            shown.seen != stage.expectedTexts -> "Kotlin showed ${shown.seen}"
            else -> null
          }
        if (mismatch == null && failure != null) {
          mismatch = "stage $number: $failure, spec ${stage.expectedTexts}"
        }
      }
    }
    return mismatch
  }

  private class ShownTexts(val seen: List<String>, val underInvisible: List<String>)

  /** The placed texts in tree order, split by whether an INVISIBLE component is above them. */
  private fun SkikoComposeUiTest.shownTexts(): ShownTexts {
    val placed =
      onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsProperties.Text), useUnmergedTree = true)
        .fetchSemanticsNodes()
        .filter { node -> node.layoutInfo.isPlaced && !node.isUnder(visibility = GONE) }
    val (invisible, seen) = placed.partition { node -> node.isUnder(visibility = INVISIBLE) }
    return ShownTexts(seen = seen.texts(), underInvisible = invisible.texts())
  }

  private fun List<SemanticsNode>.texts(): List<String> = flatMap { node ->
    node.config.getOrNull(SemanticsProperties.Text).orEmpty().map { it.text }
  }

  /** Whether this node or an ancestor reports [visibility] (the AndroidX value, see the key). */
  private fun SemanticsNode.isUnder(visibility: Int): Boolean =
    generateSequence(this) { it.parent }
      .any { it.config.getOrNull(RcComponentVisibilityKey) == visibility }

  private enum class HostWriteKind(val fixtureName: String) {
    Integer("integer"),
    Float("float"),
    Text("string"),
  }

  private class HostWrite(val kind: HostWriteKind, val name: String, val text: String) {
    fun value(): RcNamedValue =
      when (kind) {
        HostWriteKind.Integer -> RcNamedValue.Integer(text.toInt())
        HostWriteKind.Float -> RcNamedValue.FloatValue(text.toFloat())
        HostWriteKind.Text -> RcNamedValue.Text(text)
      }
  }

  private class Stage(val writes: List<HostWrite>, val expectedTexts: List<String>)

  private class CreationCase(val name: String, val document: ByteArray, val stages: List<Stage>)

  private fun fixtureCases(): List<CreationCase> {
    val fixtureFile =
      File(
        requireNotNull(System.getProperty(FIXTURE_PROPERTY)) {
          "$FIXTURE_PROPERTY is unset; run this test through Gradle"
        },
      )
    val root = Json.parseToJsonElement(fixtureFile.readText()).jsonObject
    assertEquals(
      expected = FORMAT_VERSION,
      actual = root.getValue("formatVersion").jsonPrimitive.content.toInt(),
    )
    return root.getValue("cases").jsonArray.map { element ->
      val caseJson = element.jsonObject
      CreationCase(
        name = caseJson.string("name"),
        document = Base64.getDecoder().decode(caseJson.string("documentBase64")),
        stages =
          caseJson.getValue("stages").jsonArray.map { stageElement ->
            val stage = stageElement.jsonObject
            Stage(
              writes =
                stage.getValue("writes").jsonArray.map { writeElement ->
                  val write = writeElement.jsonObject
                  val kindName = write.string("kind")
                  HostWrite(
                    kind =
                      requireNotNull(
                        HostWriteKind.entries.firstOrNull { it.fixtureName == kindName },
                      ) {
                        "Unknown host write kind $kindName"
                      },
                    name = write.string("name"),
                    text = write.string("hostValueText"),
                  )
                },
              expectedTexts =
                stage.getValue("expectedTexts").jsonArray.map { it.jsonPrimitive.content },
            )
          },
      )
    }
  }

  private fun JsonObject.string(key: String): String = getValue(key).jsonPrimitive.content

  private companion object {
    /** Set by `rc-player/compose/build.gradle.kts`; the Swift suite writes the file. */
    const val FIXTURE_PROPERTY = "rc.creationDifferential.fixture"

    /** The `formatVersion` the Swift suite writes. */
    const val FORMAT_VERSION = 1

    /**
     * AndroidX visibility values: `RcComponentVisibilityKey` KDoc (`RcPlayerInspection.kt:135`);
     * `Component.java:768-770` at be1fd5a015b8.
     */
    const val GONE = 0
    const val INVISIBLE = 2
  }
}
