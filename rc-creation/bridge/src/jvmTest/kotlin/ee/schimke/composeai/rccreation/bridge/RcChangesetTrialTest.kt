package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.key
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.layout.RemoteRow
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.LocalKeyedComponentIds
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.editstream.RcChangeset
import ee.schimke.composeai.rcplayer.editstream.RcSlotTable
import ee.schimke.composeai.rcplayer.editstream.rcComponentIdOfKey
import kotlin.test.assertContentEquals
import kotlinx.coroutines.runBlocking

/**
 * Changesets (docs/design/RC_CHANGESETS.md) on documents a creator makes with keyed component ids:
 * each changeset makes the next document byte for byte, on one table edited in place, and names the
 * groups it changed. Prints each step's size.
 */
val RcChangesetTrialTest by testSuite {
  test("each changeset makes the next document on one table") {
    val documents = steps.map { (name, items) -> name to capture(items) }
    val table = RcSlotTable.of(documents.first().second)
    for (k in 1 until documents.size) {
      val (name, next) = documents[k]
      val previous = documents[k - 1].second
      val changeset = RcChangeset.derive(previous, next)
      val result = table.apply(changeset)
      assertContentEquals(next, table.bytes(), name)
      assertContentEquals(next, RcChangeset.apply(previous, changeset), name)
      val summary = RcChangeset.summarize(changeset)
      println(
        "%-18s doc %5d  changeset %4d: %s; groups %s, top %s"
          .format(
            name,
            next.size,
            changeset.size,
            summary,
            result.changedGroups.map { rcComponentIdOfKey(it) ?: "#" },
            result.topLevelChanged,
          ),
      )
    }
  }
}

private data class ChangesetItem(val id: String, val title: String, val detail: String)

private val base =
  listOf(
    ChangesetItem("a", "Apples", "6"),
    ChangesetItem("b", "Bread", "1 loaf"),
    ChangesetItem("c", "Cheese", "200 g"),
    ChangesetItem("d", "Dates", "a box"),
    ChangesetItem("e", "Eggs", "12"),
  )

private val steps: List<Pair<String, List<ChangesetItem>>> =
  listOf(
    "start" to base,
    "edit a detail" to base.map { if (it.id == "c") it.copy(detail = "250 g") else it },
    "insert at top" to listOf(ChangesetItem("z", "Zucchini", "2")) + base,
    "remove middle" to (listOf(ChangesetItem("z", "Zucchini", "2")) + base).filter { it.id != "c" },
    "move last to top" to
      (listOf(ChangesetItem("e", "Eggs", "12"), ChangesetItem("z", "Zucchini", "2")) +
        base.filter { it.id != "c" && it.id != "e" }),
    "reverse" to base.reversed(),
  )

@Composable
@RemoteComposable
private fun Screen(items: List<ChangesetItem>) {
  RemoteColumn {
    RemoteText("Shopping".rs)
    for (item in items) {
      key(item.id) {
        RemoteRow {
          RemoteBox { RemoteText(item.title.rs) }
          RemoteText(item.detail.rs)
        }
      }
    }
  }
}

private fun capture(items: List<ChangesetItem>): ByteArray = runBlocking {
  captureCommonRemoteDocument(RemoteCreationDisplayInfo(400, 600, 160)) {
    CompositionLocalProvider(LocalKeyedComponentIds provides true) { Screen(items) }
  }
}
