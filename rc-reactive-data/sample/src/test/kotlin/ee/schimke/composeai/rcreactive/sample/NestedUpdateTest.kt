package ee.schimke.composeai.rcreactive.sample

import androidx.compose.runtime.Composable
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.performTouchInput
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rccreation.compose.state.rb
import ee.schimke.composeai.rccreation.compose.state.ri
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcdata.RcDataEvent
import ee.schimke.composeai.rcdata.RcDataFeed
import ee.schimke.composeai.rcdata.RcDataStep
import ee.schimke.composeai.rcdata.RcJson
import ee.schimke.composeai.rcdata.asText
import ee.schimke.composeai.rcdata.creation.RemoteData
import ee.schimke.composeai.rcdata.creation.RemoteForEach
import ee.schimke.composeai.rcdata.creation.get
import ee.schimke.composeai.rcdata.creation.getValue
import ee.schimke.composeai.rcdata.creation.rememberDataSource
import ee.schimke.composeai.rcdata.creation.setValue
import ee.schimke.composeai.rcdata.rcDataPath
import ee.schimke.composeai.rcreactive.RcRow
import ee.schimke.composeai.rcreactive.compose.RcReactivePlayer
import ee.schimke.composeai.rcreactive.creation.RcMutationRefused
import ee.schimke.composeai.rcreactive.creation.RcReactiveFeeds
import ee.schimke.composeai.rcreactive.creation.optimisticUpdate
import kotlin.test.assertEquals
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel

private class Agenda(val talks: List<Talk>)

private class Talk(val id: String, val poll: Poll, val options: List<Option>)

private class Poll(val votes: Int, val mine: Boolean)

private class Option(val id: String, val label: String, val count: Int)

private var RemoteData<Agenda>.talks by Agenda::talks
private var RemoteData<Talk>.poll by Talk::poll
private val RemoteData<Talk>.options by Talk::options
private var RemoteData<Poll>.votes by Poll::votes
private var RemoteData<Poll>.mine by Poll::mine
private val RemoteData<Option>.label by Option::label
private var RemoteData<Option>.count by Option::count

/** Assigning what is inside a row: an object's fields, and an element of the row's own list. */
@OptIn(ExperimentalTestApi::class)
val NestedUpdateTest by testSuite {
  for (refuses in listOf(false, true)) {
    val outcome = if (refuses) "is undone when refused" else "gives way to the outcome"

    test("a field of an object in a row changes at once, and $outcome") {
      polls(refuses) { polls ->
        tap(0)
        shows("3 with yours", "Yes 1", "No 1", "0 votes", "Yes 0", "No 0")
        polls.answer.complete(Unit)
        if (refuses) shows("2 votes", "Yes 1", "No 1", "0 votes", "Yes 0", "No 0")
        else shows("9 with yours", "Yes 1", "No 1", "0 votes", "Yes 0", "No 0")
        assertEquals(listOf("join .talks[id=a].poll"), polls.asked)
      }
    }

    test("a whole object is taken from another part, and $outcome") {
      polls(refuses, { talk, first -> talk.poll = first }) { polls ->
        tap(3)
        shows("2 votes", "Yes 1", "No 1", "2 votes", "Yes 0", "No 0")
        polls.answer.complete(Unit)
        if (refuses) shows("2 votes", "Yes 1", "No 1", "0 votes", "Yes 0", "No 0")
        else shows("2 votes", "Yes 1", "No 1", "9 with yours", "Yes 0", "No 0")
      }
    }

    test("an element of a row's list changes with the row around it, and $outcome") {
      polls(refuses) { polls ->
        tap(5)
        shows("2 votes", "Yes 1", "No 1", "1 with yours", "Yes 0", "No 1")
        polls.answer.complete(Unit)
        if (refuses) shows("2 votes", "Yes 1", "No 1", "0 votes", "Yes 0", "No 0")
        else shows("2 votes", "Yes 1", "No 1", "9 with yours", "Yes 0", "No 9")
        assertEquals(listOf("choose .talks[id=b].options[id=n]"), polls.asked)
      }
    }
  }
}

/** What a tap on the second talk's poll shows, when its update assigns more than one thing. */
@OptIn(ExperimentalTestApi::class)
val WholeObjectTest by testSuite {
  val cases =
    mapOf<String, Pair<String, Join>>(
      "a field of it that is assigned later" to
        ("2 with yours" to
          { talk, first ->
            talk.poll = first
            talk.poll.mine = true.rb
          }),
      "a value that is read from it later" to
        ("5 votes" to
          { talk, first ->
            talk.poll = first
            talk.poll.votes = talk.poll.votes + 3.ri
          }),
      "what was assigned in the object it is taken from" to
        ("7 votes" to
          { talk, first ->
            first.votes = 7.ri
            talk.poll = first
          }),
      "nothing of what was assigned to it before" to
        ("2 votes" to
          { talk, first ->
            talk.poll.votes = 8.ri
            talk.poll.mine = true.rb
            talk.poll = first
          }),
    )
  for ((name, case) in cases) {
    test("an assigned object has $name") {
      val (shown, change) = case
      polls(refuses = true, change) { polls ->
        tap(3)
        waitUntil(timeoutMillis = 10_000) { texts()[3] == shown }
        polls.answer.complete(Unit)
        shows("2 votes", "Yes 1", "No 1", "0 votes", "Yes 0", "No 0")
      }
    }
  }

  test("an object can be one the document brings itself") {
    polls(refuses = true, { talk, _ -> talk.poll = full }) { polls ->
      tap(3)
      shows("2 votes", "Yes 1", "No 1", "100 with yours", "Yes 0", "No 0")
      polls.answer.complete(Unit)
      shows("2 votes", "Yes 1", "No 1", "0 votes", "Yes 0", "No 0")
    }
  }
}

/** The action and what it assigns are about the row that was there, wherever that is put. */
@OptIn(ExperimentalTestApi::class)
val MovedRowTest by testSuite {
  for (refuses in listOf(false, true)) {
    val outcome = if (refuses) "refused" else "made"

    test("an update that turns the list around is about the row it had, and is $outcome") {
      val join: Join = { _, first ->
        agenda.talks = turned.talks
        first.votes = 5.ri
      }
      polls(refuses, join, about = { agenda.talks[0].poll }) { polls ->
        tap(0)
        shows("0 votes", "5 votes")
        polls.answer.complete(Unit)
        if (refuses) shows("2 votes", "Yes 1", "No 1", "0 votes", "Yes 0", "No 0")
        else shows("9 with yours", "Yes 1", "No 1", "0 votes", "Yes 0", "No 0")
        assertEquals(listOf("join .talks[id=a].poll"), polls.asked)
      }
    }
  }
}

private fun join(talk: RemoteData<Talk>) {
  talk.poll.votes = talk.poll.votes + 1.ri
  talk.poll.mine = true.rb
}

/** The host's agenda, and what the document brings itself: a poll, and an agenda turned around. */
private class Sources(
  val agenda: RemoteData<Agenda>,
  val full: RemoteData<Poll>,
  val turned: RemoteData<Agenda>,
)

/** What joining a talk's poll shows, given the first talk's. */
private typealias Join = Sources.(talk: RemoteData<Talk>, first: RemoteData<Poll>) -> Unit

/** The poll that joining a talk's is about. */
private typealias About = Sources.(talk: RemoteData<Talk>) -> RemoteData<Poll>

@Composable
private fun PollList(join: Join, about: About) {
  val full =
    rememberDataSource<Poll>(
      "full",
      RcJson,
      initial = """{"votes":100,"mine":true}""".encodeToByteArray(),
    )
  val turned =
    rememberDataSource<Agenda>(
      "turned",
      RcJson,
      initial =
        """{"talks":[{"id":"b","poll":{"votes":0,"mine":false},"options":[]},
          {"id":"a","poll":{"votes":2,"mine":false},"options":[]}]}"""
          .encodeToByteArray(),
    )
  val agenda = rememberDataSource<Agenda>("agenda", RcJson)
  val sources = Sources(agenda, full, turned)
  RemoteColumn {
    RemoteForEach(agenda.talks, key = Talk::id) { talk ->
      RemoteText(
        talk.poll.votes.toRemoteString() + talk.poll.mine.select(" with yours".rs, " votes".rs),
        RemoteModifier.clickable(
          optimisticUpdate("join", sources.about(talk)) {
            sources.join(talk, agenda.talks[0].poll)
          },
        ),
      )
      RemoteForEach(talk.options, key = Option::id) { option ->
        RemoteText(
          option.label + " ".rs + option.count.toRemoteString(),
          RemoteModifier.clickable(
            optimisticUpdate("choose", option) {
              option.count = option.count + 1.ri
              talk.poll.votes = talk.poll.votes + 1.ri
              talk.poll.mine = true.rb
            },
          ),
        )
      }
    }
  }
}

/**
 * Two polls, whose outcome of a vote is a count of 9, so that it isn't what was shown meanwhile.
 */
private class Polls(scope: CoroutineScope, refuses: Boolean, join: Join, about: About) {
  val asked = ArrayList<String>()
  val answer = CompletableDeferred<Unit>()

  private val feeds: RcReactiveFeeds =
    RcReactiveFeeds(
      listOf(RcDataFeed("agenda", RcJson, RcJson.parse("""{"talks":[]}"""))),
      scope,
    ) { mutation ->
      val path = mutation.event.path
      asked += "${(mutation.event as RcDataEvent.Action).name} ${path.asText()}"
      answer.await()
      if (refuses) throw RcMutationRefused("Closed")
      show(
        voted = (path[1] as RcDataStep.Key).value,
        option = (path.last() as? RcDataStep.Key)?.value,
      )
    }
  private val list = feeds.list("agenda", rcDataPath(".talks"), by = RcDataStep.Field("id"))

  init {
    show(voted = null, option = null)
  }

  private fun show(voted: String?, option: String?) =
    list.show(
      listOf("a" to 1, "b" to 0).map { (id, votes) ->
        fun count(name: String) = if (id == voted && name == option) 9 else votes
        val total = if (id == voted) 9 else votes * 2
        RcRow(
          id,
          """{"id":"$id","poll":{"votes":$total,"mine":${id == voted}},"options":[
            {"id":"y","label":"Yes","count":${count("y")}},
            {"id":"n","label":"No","count":${count("n")}}]}"""
            .encodeToByteArray(),
        )
      },
    )

  val host = scope.sessionHost(feeds) { PollList(join, about) }
}

@OptIn(ExperimentalTestApi::class)
private fun polls(
  refuses: Boolean,
  join: Join = { talk, _ -> join(talk) },
  about: About = { talk -> talk.poll },
  block: ComposeUiTest.(Polls) -> Unit,
) {
  val scope = CoroutineScope(Dispatchers.Default)
  try {
    val polls = Polls(scope, refuses, join, about)
    play(Player(polls.host, live = RcReactivePlayer())) {
      shows("2 votes", "Yes 1", "No 1", "0 votes", "Yes 0", "No 0")
      block(polls)
    }
  } finally {
    scope.cancel()
  }
}

@OptIn(ExperimentalTestApi::class)
private fun ComposeUiTest.tap(index: Int) {
  onAllNodes(hasClickAction())[index].performTouchInput { click() }
}
