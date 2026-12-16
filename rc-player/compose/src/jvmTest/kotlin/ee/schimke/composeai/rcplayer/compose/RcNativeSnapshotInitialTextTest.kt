package ee.schimke.composeai.rcplayer.compose

import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * A click before a session's first snapshot runs on the values the document opens with, as AndroidX
 * computes every value when it loads a document (`CoreDocument.java:1631-1633, 1660-1666`).
 */
class RcNativeSnapshotInitialTextTest {
  @Test
  fun aClickBeforeTheFirstSnapshotOfAReopenedDocumentRunsItsSetter() {
    val accepted = SETTER_FIXTURES.associateWith { fixture ->
      val bytes = fixtureBytes(fixture)
      val painted = RcNativeSnapshotSession(bytes)
      val buttonId = clickableIds(painted.snapshot(timeSeconds = 0f).root).single()
      painted.click(componentId = buttonId, timeSeconds = 0f)
      val reopened = RcNativeSnapshotSession(bytes)

      reopened.click(componentId = buttonId, timeSeconds = 0f).accepted
    }

    assertEquals(SETTER_FIXTURES.associateWith { true }, accepted)
  }

  private fun fixtureBytes(fixture: String): ByteArray =
    checkNotNull(javaClass.getResourceAsStream("/rc-fixtures/copied-text/$fixture")) {
        "missing fixture /rc-fixtures/copied-text/$fixture"
      }
      .use { it.readBytes() }

  private fun clickableIds(node: RcNativeNodeSnapshot): List<Int> =
    listOfNotNull(node.componentId.takeIf { node.clickable }) +
      node.children.flatMap(::clickableIds)
}

/**
 * Setter documents written by the Swift `RcCreation` setter tests, whose computed text AndroidX
 * copies on a freshly loaded document (Codex r9 probe moreax.out); each threw "Missing action text"
 * here before the initial data pass.
 */
private val SETTER_FIXTURES =
  listOf("no-frame.rc", "arithmetic-false.rc", "mixed-false.rc", "select-no-frame.rc", "simple.rc")
