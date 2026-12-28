package ee.schimke.composeai.rcreactive.sample

import androidx.compose.runtime.Composable
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.performTouchInput
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rccreation.compose.state.ri
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcdata.RcJson
import ee.schimke.composeai.rcdata.compose.RcDataExtension
import ee.schimke.composeai.rcdata.compose.RcDataSources
import ee.schimke.composeai.rcdata.creation.RemoteData
import ee.schimke.composeai.rcdata.creation.RemoteForEach
import ee.schimke.composeai.rcdata.creation.get
import ee.schimke.composeai.rcdata.creation.getValue
import ee.schimke.composeai.rcdata.creation.rememberDataSource
import ee.schimke.composeai.rcdata.creation.set
import ee.schimke.composeai.rcdata.creation.setValue
import ee.schimke.composeai.rcdata.creation.value
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtensions
import ee.schimke.composeai.rcreactive.compose.RcReactivePlayer
import ee.schimke.composeai.rcreactive.creation.optimisticUpdate
import kotlin.test.assertContains
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel

/** The document says what a vote shows meanwhile: the player is told nothing of votes. */
@OptIn(ExperimentalTestApi::class)
val OptimisticUpdateTest by testSuite {
  test("all it changes shows at once, and gives way to the outcome in one step") {
    talks { db ->
      val player = player(db)
      play(player) {
        shows("A", "2", "B", "1")
        db.answers = false
        tap(row = 1)
        shows("A", "2", "Saving", "2")
        assertEquals(1, player.live.status.pending)
        // Somebody else's vote for the same row does not take it away.
        db.vote("B")
        waitUntil(timeoutMillis = 10_000) {
          player.live.sources.revisions.values.first().revision > 1
        }
        shows("A", "2", "Saving", "2")
        val seen = linkedSetOf(texts())
        db.answerOne()
        waitUntil(timeoutMillis = 10_000) {
          seen += texts()
          player.live.status.pending == 0 && texts().first() == "B"
        }
        shows("B", "3", "A", "2")
        assertEquals(
          listOf(listOf("A", "2", "Saving", "2"), listOf("B", "3", "A", "2")),
          seen.toList(),
        )
        assertEquals(1, db.made.size)
      }
    }
  }

  test("all it changed is undone when the host refuses it, and the reason is told") {
    talks { db ->
      db.edit { rows -> rows.map { it.copy(open = it.title != "B") } }
      db.answers = false
      val player = player(db)
      play(player) {
        shows("A", "2", "B", "1")
        tap(row = 1)
        shows("A", "2", "Saving", "2")
        db.answerOne()
        shows("A", "2", "B", "1")
        waitUntil(timeoutMillis = 10_000) { player.live.status.refused == "Voting is closed" }
        assertEquals(0, db.made.size)
      }
    }
  }

  test("a refused one leaves what another still shows") {
    talks { db ->
      db.edit { rows -> rows.map { it.copy(open = it.title != "B") } }
      db.answers = false
      play(player(db)) {
        shows("A", "2", "B", "1")
        tap(row = 1)
        shows("A", "2", "Saving", "2")
        tap(row = 0)
        shows("Saving", "3", "Saving", "2")
        db.answerOne()
        shows("Saving", "3", "B", "1")
        db.answerOne()
        shows("A", "3", "B", "1")
      }
    }
  }

  test("one made while there is no connection shows, and is asked for with the next") {
    talks { db ->
      val player = player(db)
      play(player) {
        shows("A", "2", "B", "1")
        waitUntil(timeoutMillis = 10_000) { player.live.status.connected }
        runOnIdle { player.disconnect() }
        waitUntil(timeoutMillis = 10_000) { !player.live.status.connected }
        tap(row = 1)
        shows("A", "2", "Saving", "2")
        assertEquals(0, db.made.size)
        runOnIdle { player.connect() }
        shows("A", "2", "B", "2")
        assertEquals(1, db.made.size)
      }
    }
  }

  test("what is assigned twice counts from the first") {
    val twice: @Composable () -> Unit = {
      Talks { talk ->
        talk.votes += 1.ri
        talk[Session::votes] = talk[Session::votes].value + 1.ri
      }
    }
    talks(twice) { db ->
      db.answers = false
      play(player(db)) {
        shows("A", "2", "B", "1")
        tap(row = 1)
        shows("A", "2", "B", "3")
        db.answerOne()
        shows("A", "2", "B", "2")
      }
    }
  }

  test("data can't be assigned outside such an action") {
    val failure =
      assertFailsWith<IllegalStateException> {
        captureCommonRemoteDocument(
          RemoteCreationDisplayInfo(360, 260, 160),
          profile = RcPlatformProfiles.ANDROIDX.withVendorExtensions(),
        ) {
          val session = rememberDataSource<Session>(SESSIONS, RcJson)
          session.votes = 1.ri
          RemoteText(session.title)
        }
      }
    assertContains(failure.message.orEmpty(), "optimisticUpdate")
  }

  val lacking =
    mapOf(
      "either extension" to RcPlayerExtensions.None,
      "the reactive one" to RcPlayerExtensions(RcDataExtension(RcDataSources())),
    )
  for ((name, extensions) in lacking) {
    test("a player without $name calls the host, and shows the outcome") {
      talks { db ->
        play(Player(db.host, extensions = extensions)) {
          shows("A", "2", "B", "1")
          tap(row = 1)
          shows("A", "2", "B", "2")
          assertEquals(1, db.made.size)
        }
      }
    }
  }
}

private fun player(db: Database) = Player(db.host, live = RcReactivePlayer())

private fun Database.vote(title: String) = edit { rows ->
  rows.map { if (it.title == title) it.copy(votes = it.votes + 1) else it }
}

@OptIn(ExperimentalTestApi::class)
private fun ComposeUiTest.tap(row: Int) {
  onAllNodes(hasClickAction())[row].performTouchInput { click() }
}

private val RemoteData<Sessions>.rows by Sessions::rows
private var RemoteData<Session>.title by Session::title
private var RemoteData<Session>.votes by Session::votes

private fun saving(talk: RemoteData<Session>) {
  talk.votes = talk.votes + 1.ri
  talk.title = "Saving".rs
}

@Composable
private fun Talks(meanwhile: (RemoteData<Session>) -> Unit = ::saving) {
  val sessions = rememberDataSource<Sessions>(SESSIONS, RcJson)
  RemoteColumn {
    RemoteForEach(sessions.rows, key = Session::id) { talk ->
      RemoteText(talk.title)
      RemoteText(
        talk.votes.toRemoteString(),
        RemoteModifier.clickable(
          optimisticUpdate(VOTE, talk) { meanwhile(talk) },
        ),
      )
    }
  }
}

private fun talks(content: @Composable () -> Unit = { Talks() }, block: (Database) -> Unit) {
  val scope = CoroutineScope(Dispatchers.Default)
  try {
    block(Database(scope, delays = null, content))
  } finally {
    scope.cancel()
  }
}
