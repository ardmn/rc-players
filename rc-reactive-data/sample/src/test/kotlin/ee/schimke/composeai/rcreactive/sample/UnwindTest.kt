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
import ee.schimke.composeai.rccreation.compose.state.rb
import ee.schimke.composeai.rccreation.compose.state.ri
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcdata.RcDataFeed
import ee.schimke.composeai.rcdata.RcDataStep
import ee.schimke.composeai.rcdata.RcJson
import ee.schimke.composeai.rcdata.creation.RemoteData
import ee.schimke.composeai.rcdata.creation.RemoteForEach
import ee.schimke.composeai.rcdata.creation.getValue
import ee.schimke.composeai.rcdata.creation.rememberDataSource
import ee.schimke.composeai.rcdata.creation.setValue
import ee.schimke.composeai.rcdata.rcDataPath
import ee.schimke.composeai.rcreactive.RcRow
import ee.schimke.composeai.rcreactive.compose.RcReactivePlayer
import ee.schimke.composeai.rcreactive.creation.OptimisticUnwind
import ee.schimke.composeai.rcreactive.creation.RcMutationRefused
import ee.schimke.composeai.rcreactive.creation.RcReactiveFeeds
import ee.schimke.composeai.rcreactive.creation.optimisticUpdate
import kotlin.test.assertContains
import kotlin.test.assertFailsWith
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.channels.Channel

private class Seat(val id: String, val left: Int, val failed: Boolean, val problem: String?)

private class Hall(val seats: List<Seat>)

private val RemoteData<Hall>.seats by Hall::seats
private var RemoteData<Seat>.left by Seat::left
private var RemoteData<Seat>.failed by Seat::failed
private var RemoteData<Seat>.problem by Seat::problem

/** What an update leaves behind when it is undone. */
@OptIn(ExperimentalTestApi::class)
val UnwindTest by testSuite {
  test("a refused update is undone, and then unwinds with the reason") {
    hall { hall ->
      take(0)
      shows("1 left", "", "5 left", "")
      hall.answers.trySend(RcMutationRefused("Somebody else took it"))
      shows("2 left", "Somebody else took it", "5 left", "")
    }
  }

  test("one that fails unwinds without a reason") {
    hall { hall ->
      take(0)
      shows("1 left", "", "5 left", "")
      hall.answers.trySend(IllegalStateException("A secret of the host's"))
      shows("2 left", "failed", "5 left", "")
    }
  }

  test("one that is made does not unwind") {
    hall { hall ->
      take(0)
      shows("1 left", "", "5 left", "")
      hall.answers.trySend(null)
      // The host sells two at once.
      shows("0 left", "", "5 left", "")
    }
  }

  test("what it left stays over other rows' changes, and moves with its row") {
    hall { hall ->
      take(0)
      hall.answers.trySend(RcMutationRefused("No"))
      shows("2 left", "No", "5 left", "")
      hall.show("b" to 4, "a" to 2)
      shows("4 left", "", "2 left", "No")
    }
  }

  test("the row may have moved before the answer") {
    hall { hall ->
      take(0)
      shows("1 left", "", "5 left", "")
      hall.show("b" to 5, "a" to 2)
      shows("5 left", "", "1 left", "")
      hall.answers.trySend(RcMutationRefused("No"))
      shows("5 left", "", "2 left", "No")
    }
  }

  test("the next update takes back what the last one left") {
    hall { hall ->
      take(0)
      hall.answers.trySend(RcMutationRefused("No"))
      shows("2 left", "No", "5 left", "")
      take(0)
      shows("1 left", "", "5 left", "")
      hall.answers.trySend(null)
      shows("0 left", "", "5 left", "")
    }
  }

  test("the reason can't be part of another text") {
    val failure =
      assertFailsWith<IllegalStateException> {
        captureCommonRemoteDocument(
          RemoteCreationDisplayInfo(360, 260, 160),
          profile = RcPlatformProfiles.ANDROIDX.withVendorExtensions(),
        ) {
          Seats { seat -> seat.problem = "Sorry: ".rs + reason }
        }
      }
    assertContains(failure.message.orEmpty(), "only be assigned as it is")
  }
}

@Composable
private fun Seats(unwind: OptimisticUnwind.(seat: RemoteData<Seat>) -> Unit) {
  val hall = rememberDataSource<Hall>("hall", RcJson)
  RemoteColumn {
    RemoteForEach(hall.seats, key = Seat::id) { seat ->
      RemoteText(
        seat.left.toRemoteString() + " left".rs,
        RemoteModifier.clickable(
          optimisticUpdate("take", seat, unwind = { unwind(seat) }) {
            seat.left = seat.left - 1.ri
            seat.problem = "".rs
            seat.failed = false.rb
          },
        ),
      )
      RemoteText(
        seat.failed.select(
          seat.problem.isEmpty.select("failed".rs, seat.problem),
          "".rs,
        ),
      )
    }
  }
}

/** Seats to take, each answered with what [answers] has next: a failure, or none. */
private class SeatFeed(scope: CoroutineScope) {
  val answers = Channel<Exception?>(Channel.UNLIMITED)
  private val feeds: RcReactiveFeeds =
    RcReactiveFeeds(listOf(RcDataFeed("hall", RcJson, RcJson.parse("""{"seats":[]}"""))), scope) {
      answers.receive()?.let { throw it }
      show("a" to 0, "b" to 5)
    }
  private val list = feeds.list("hall", rcDataPath(".seats"), by = RcDataStep.Field("id"))

  init {
    show("a" to 2, "b" to 5)
  }

  fun show(vararg seats: Pair<String, Int>) =
    list.show(
      seats.map { (id, left) -> RcRow(id, """{"id":"$id","left":$left}""".encodeToByteArray()) },
    )

  val host =
    scope.sessionHost(feeds) {
      Seats { seat ->
        seat.failed = true.rb
        seat.problem = reason
      }
    }
}

@OptIn(ExperimentalTestApi::class)
private fun hall(block: ComposeUiTest.(SeatFeed) -> Unit) {
  val scope = CoroutineScope(Dispatchers.Default)
  try {
    val hall = SeatFeed(scope)
    play(Player(hall.host, live = RcReactivePlayer())) {
      shows("2 left", "", "5 left", "")
      block(hall)
    }
  } finally {
    scope.cancel()
  }
}

@OptIn(ExperimentalTestApi::class)
private fun ComposeUiTest.take(row: Int) {
  onAllNodes(hasClickAction())[row].performTouchInput { click() }
}

/** As the other one, with a blank text for a row that says nothing. */
@OptIn(ExperimentalTestApi::class)
private fun ComposeUiTest.shows(first: String, one: String, second: String, two: String) =
  shows(*listOf(first, one, second, two).filter { it.isNotEmpty() }.toTypedArray())
