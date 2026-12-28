package ee.schimke.composeai.rcreactive.sample

import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.room3.Entity
import androidx.room3.PrimaryKey
import ee.schimke.composeai.rccreation.compose.action.valueChangeAction
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteInt
import ee.schimke.composeai.rccreation.compose.state.ri
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcdata.RcDataChange
import ee.schimke.composeai.rcdata.RcDataEvent
import ee.schimke.composeai.rcdata.RcDataFeed
import ee.schimke.composeai.rcdata.RcDataScalar
import ee.schimke.composeai.rcdata.RcDataStep
import ee.schimke.composeai.rcdata.RcDataType
import ee.schimke.composeai.rcdata.RcJson
import ee.schimke.composeai.rcdata.creation.RemoteForEach
import ee.schimke.composeai.rcdata.creation.get
import ee.schimke.composeai.rcdata.creation.hostAction
import ee.schimke.composeai.rcdata.creation.rememberDataSource
import ee.schimke.composeai.rcdata.creation.value
import ee.schimke.composeai.rcdata.rcDataPath
import ee.schimke.composeai.rcdata.read
import ee.schimke.composeai.rcreactive.RcRow
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** A row of the database's table. */
@Entity
data class Session(
  @PrimaryKey val id: Int,
  val title: String,
  val votes: Int,
  val open: Boolean = true,
)

/** What the document reads. */
class Sessions(val rows: List<Session>)

const val SESSIONS = "sessions"
const val VOTE = "vote"

val ROWS: List<RcDataStep> = rcDataPath(".rows")
val ID: RcDataStep = RcDataStep.Field("id")
private val VOTES = RcDataStep.Field("votes")
private val OPEN = RcDataStep.Field("open")

fun sessionFeed(): RcDataFeed = RcDataFeed(SESSIONS, RcJson, RcJson.parse("""{"rows":[]}"""))

/** This row as the document's data has it; votes and whether it is open are sent on their own. */
fun Session.row(): RcRow =
  RcRow(
    "$id",
    buildJsonObject {
      put("id", id)
      put("title", title)
      put("votes", votes)
      put("open", open)
    }
      .toString()
      .encodeToByteArray(),
    mapOf(
      RcDataStep.Field("title") to RcDataScalar.Text(title),
      VOTES to RcDataScalar.Integer(votes),
      OPEN to RcDataScalar.Boolean(open),
    ),
  )

/** The session a vote is for. */
fun RcDataEvent.sessionId(): Int? = (path.lastOrNull() as? RcDataStep.Key)?.value?.toIntOrNull()

/** What a player shows a vote as until it is answered: one more. */
fun expectVote(event: RcDataEvent.Action): List<RcDataChange.Set> {
  val votes = event.data?.read(listOf(VOTES), RcDataType.Integer) as? RcDataScalar.Integer
  if (event.name != VOTE || votes == null) return emptyList()
  return listOf(RcDataChange.Set(event.path + VOTES, RcDataScalar.Integer(votes.value + 1)))
}

/** The list: a tap on a title selects it, for this player only, and one on its votes adds one. */
@Composable
fun SessionList(title: String) {
  val sessions = rememberDataSource<Sessions>(SESSIONS, RcJson)
  RemoteColumn {
    RemoteText(title.rs)
    RemoteForEach(sessions[Sessions::rows], key = Session::id) { session, _ ->
      val selected = remember { MutableRemoteInt(0) }
      RemoteText(
        session[Session::title].value,
        RemoteModifier.clickable(valueChangeAction(selected, 1.ri)),
      )
      RemoteText(
        session[Session::votes].value.toRemoteString(),
        RemoteModifier.clickable(hostAction(VOTE, session)),
      )
      RemoteText(selected.toRemoteString())
    }
  }
}
