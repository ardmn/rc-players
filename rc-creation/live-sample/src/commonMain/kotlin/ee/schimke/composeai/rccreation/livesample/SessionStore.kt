package ee.schimke.composeai.rccreation.livesample

import kotlinx.coroutines.CoroutineScope

/** One session of the conference. */
data class Session(
  val id: UInt,
  val title: String,
  val room: String,
  val votes: UInt,
  val live: Boolean,
)

/** What the server needs of its database. */
interface SessionStore {
  /**
   * The live sessions of [room], or of every room when null. The subscription is a child of
   * [scope]: it ends with it, and fails it when the connection is lost.
   */
  fun sessions(scope: CoroutineScope, room: String?): LiveSessions
}

/** A subscription's rows, and the write its cards offer. */
class LiveSessions(val rows: LiveRows<UInt, Session>, val vote: (id: UInt) -> Unit)
