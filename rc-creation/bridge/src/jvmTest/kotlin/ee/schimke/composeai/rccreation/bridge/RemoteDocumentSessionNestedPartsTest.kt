package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.snapshots.Snapshot
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.common.CreationDisplayInfo
import ee.schimke.composeai.rccreation.common.Profile
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rccreation.common.RemoteDocumentWriter
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.RemoteDocumentSession
import ee.schimke.composeai.rccreation.compose.layout.RemoteCanvas
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteLayoutDirection
import ee.schimke.composeai.rccreation.compose.layout.RemoteRow
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.LocalKeyedComponentIds
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.state.rememberNamedRemoteString
import ee.schimke.composeai.rccreation.compose.state.rs
import kotlin.random.Random
import kotlin.test.assertContentEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

private const val DOCUMENT_WIDTH = 400
private const val DOCUMENT_HEIGHT = 800
private const val DOCUMENT_DPI = 160

/** Enough to make each kind of edit, and most pairs of kinds one after the other. */
private const val EDITS = 400

/** Rare enough for parts to be copied in between; both fall on edit 351 too. */
private const val EDITS_PER_PAUSE = 50
private const val EDITS_PER_FORMAT_CHANGE = 35

/** Each after another edit, so that other parts are written before and after the failure. */
private const val FAILURES = 20

/** A text of this length makes the part that writes it a large one, whose bytes are shared. */
private const val LONG_TEXT_LENGTH = 1500

/**
 * A session that copies what did not change, with components in components in components: whatever
 * changes, and wherever, it writes the bytes of a session that renders everything.
 */
val RemoteDocumentSessionNestedPartsTest by
  testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    for (direction in RemoteLayoutDirection.entries) {
      for (seed in 1..3) {
        test("nested parts are copied as they render, $direction, seed $seed") {
          val outline = Outline(Random(seed))
          var copied = 0

          twoSessions(direction, content = { outline.Content() }) {
            assertSameDocument(RcPlatformProfiles.ANDROIDX8)
            repeat(EDITS) { edit ->
              Snapshot.withMutableSnapshot { outline.edit() }
              // Now and then the session is asked to stop copying, or for another format.
              copying.reuseUnchangedComponents = edit % EDITS_PER_PAUSE != 1
              val profile =
                if (edit % EDITS_PER_FORMAT_CHANGE == 1) RcPlatformProfiles.ANDROIDX7
                else RcPlatformProfiles.ANDROIDX8
              assertSameDocument(profile)
              copied += copying.reusedComponentCount
            }
          }

          assertTrue(copied > EDITS, "$copied components copied")
        }
      }
    }

    test("a render that fails between two parts leaves the next one right") {
      val outline = Outline(Random(seed = 1))
      val fails = mutableStateOf(false)

      twoSessions(
        RemoteLayoutDirection.Ltr,
        content = {
          RemoteColumn {
            key("before") { outline.Content() }
            RemoteCanvas(modifier = RemoteModifier) { if (fails.value) throw RequestedFailure() }
            key("after") { outline.Content() }
          }
        },
      ) {
        assertSameDocument(RcPlatformProfiles.ANDROIDX8)
        repeat(FAILURES) {
          Snapshot.withMutableSnapshot {
            outline.edit()
            fails.value = true
          }
          assertBothFail(RcPlatformProfiles.ANDROIDX8)
          Snapshot.withMutableSnapshot { fails.value = false }
          assertSameDocument(RcPlatformProfiles.ANDROIDX8)
        }
      }
    }
  }

private class RequestedFailure : RuntimeException()

/** Sections of rows, with a text before, between and after the components in each. */
private class Outline(private val random: Random) {
  private class Row(val rowKey: Int, text: String) {
    val text = mutableStateOf(text)
  }

  private class Section(val sectionKey: Int, title: String, rows: List<Row>) {
    val title = mutableStateOf(title)
    val footer = mutableStateOf(title)
    val rows = mutableStateListOf<Row>().also { it += rows }
  }

  private var nextKey = 0
  private val heading = mutableStateOf("Heading")
  private val sections = mutableStateListOf<Section>().also { it += List(3) { newSection() } }

  private fun newText(): String {
    val shortText = "text ${random.nextInt(1000)} "
    return if (random.nextBoolean()) shortText
    else shortText.repeat(LONG_TEXT_LENGTH / shortText.length)
  }

  private fun newRow() = Row(nextKey++, newText())

  private fun newSection() = Section(nextKey++, newText(), List(3) { newRow() })

  /** Changes one thing. */
  fun edit() {
    val section = sections.random(random)
    when (random.nextInt(9)) {
      0 -> heading.value = newText()
      1 -> section.title.value = newText()
      2 -> section.footer.value = newText()
      3 -> section.rows.randomOrNull(random)?.text?.value = newText()
      4 -> section.rows.add(random.nextInt(section.rows.size + 1), newRow())
      5 -> if (section.rows.isNotEmpty()) section.rows.removeAt(section.rows.indices.random(random))
      6 -> section.rows.shuffle(random)
      7 -> sections.shuffle(random)
      8 -> sections[sections.indices.random(random)] = newSection()
    }
  }

  @Composable
  fun Content() {
    // A named value is declared once, in the global section, by the first row that shows it.
    val named = rememberNamedRemoteString("named", "Named")
    RemoteColumn {
      RemoteText(heading.value.rs)
      for (section in sections) {
        key(section.sectionKey) {
          RemoteColumn {
            RemoteText(section.title.value.rs)
            for (row in section.rows) {
              key(row.rowKey) {
                RemoteRow {
                  RemoteText(row.text.value.rs)
                  RemoteText(named)
                }
              }
            }
            RemoteText(section.footer.value.rs)
          }
        }
      }
    }
  }
}

/** Two sessions of one content: one is [copying] what did not change, the other renders it all. */
private class TwoSessions(
  private val composer: ManualRecomposer,
  val copying: RemoteDocumentSession,
  private val whole: RemoteDocumentSession,
) {
  fun assertSameDocument(profile: Profile) {
    composer.settle()
    assertContentEquals(document(whole, profile), document(copying, profile))
  }

  fun assertBothFail(profile: Profile) {
    composer.settle()
    assertFailsWith<RequestedFailure> { document(whole, profile) }
    assertFailsWith<RequestedFailure> { document(copying, profile) }
  }

  private fun document(session: RemoteDocumentSession, profile: Profile): ByteArray {
    val info = CreationDisplayInfo(DOCUMENT_WIDTH, DOCUMENT_HEIGHT, DOCUMENT_DPI)
    return session.render(RemoteDocumentWriter(info, null, profile)).encodeToByteArray()
  }
}

private fun twoSessions(
  direction: RemoteLayoutDirection,
  content: @Composable () -> Unit,
  block: TwoSessions.() -> Unit,
) =
  ManualRecomposer().use { composer ->
    fun newSession() =
      RemoteDocumentSession(
          creationDisplayInfo =
            RemoteCreationDisplayInfo(DOCUMENT_WIDTH, DOCUMENT_HEIGHT, DOCUMENT_DPI),
          parent = composer.recomposer,
          layoutDirection = direction,
        )
        .also {
          it.setContent {
            CompositionLocalProvider(LocalKeyedComponentIds provides true, content = content)
          }
        }
    val copying = newSession()
    val whole = newSession()
    copying.reuseUnchangedComponents = true
    try {
      TwoSessions(composer, copying, whole).block()
    } finally {
      copying.dispose()
      whole.dispose()
    }
  }
