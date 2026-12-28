package ee.schimke.composeai.rcreactive.sample

import androidx.room3.Dao
import androidx.room3.Database
import androidx.room3.Embedded
import androidx.room3.Entity
import androidx.room3.Index
import androidx.room3.Insert
import androidx.room3.PrimaryKey
import androidx.room3.Query
import androidx.room3.RoomDatabase
import androidx.room3.Transaction
import ee.schimke.composeai.rcreactive.RcRow
import ee.schimke.composeai.rcreactive.creation.RcMutation
import ee.schimke.composeai.rcreactive.creation.RcMutationRefused
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.first

/**
 * A vote that was made, the [made]th. [client] and [number] are [RcMutation]'s, so one that a
 * player sends again is known, also by a server that started again since.
 */
@Entity(indices = [Index("client", "number", unique = true)])
data class Vote(
  val client: Long?,
  val number: Long?,
  @PrimaryKey(autoGenerate = true) val made: Long = 0,
)

/** A row of a result that has every vote up to the [made]th in it; no session if there is none. */
data class SessionResult(@Embedded val session: Session?, val made: Long)

@Dao
interface SessionDao {
  /** The sessions, and the last vote made, as they are at one time. There is always a row. */
  @Query(
    """
    SELECT * FROM (SELECT IFNULL(MAX(made), 0) AS made FROM Vote) LEFT JOIN Session
    ORDER BY votes DESC, id
    """,
  )
  fun mostVotes(): Flow<List<SessionResult>>

  /**
   * Adds a vote to a session that is open, once for each [client] and [number], and returns which
   * vote it is; null when it is not made.
   */
  @Transaction
  suspend fun vote(session: Int, client: Long? = null, number: Long? = null): Long? =
    made(client, number) ?: if (addVote(session) == 0) null else addMade(Vote(client, number))

  @Query("SELECT made FROM Vote WHERE client = :client AND number = :number")
  suspend fun made(client: Long?, number: Long?): Long?

  @Query("UPDATE Session SET votes = votes + 1 WHERE id = :id AND open")
  suspend fun addVote(id: Int): Int

  @Insert suspend fun addMade(vote: Vote): Long

  @Query("UPDATE Session SET open = :open WHERE id = :id")
  suspend fun setOpen(id: Int, open: Boolean)

  @Insert suspend fun add(vararg sessions: Session)

  @Query("DELETE FROM Session WHERE id = :id") suspend fun remove(id: Int)
}

@Database(entities = [Session::class, Vote::class], version = 1, exportSchema = false)
abstract class SessionDatabase : RoomDatabase() {
  abstract fun sessions(): SessionDao
}

/**
 * The sessions of [database], those with the most votes first. [show] is given the whole result,
 * whose rows are the same instances while they have not changed.
 *
 * A vote has to be in what is shown by the time it is answered. The rows alone don't say which
 * votes they have, so each vote is numbered in its own transaction, and a result has the last
 * number with it.
 */
class RoomSessions(database: SessionDatabase, private val show: (List<RcRow>) -> Unit) {
  private val sessions = database.sessions()

  /** The last vote that [show] has been given. */
  private val shown = MutableStateFlow(0L)

  /** Follows the query until cancelled, whoever changes its tables through the database. */
  suspend fun follow() {
    var rows = emptyMap<Session, RcRow>()
    sessions.mostVotes().collect { result ->
      val before = rows
      rows = result.mapNotNull { it.session }.associateWith { before[it] ?: it.row() }
      show(rows.values.toList())
      shown.value = result.first().made
    }
  }

  /** Makes the vote [mutation] asks for, and returns once [show] has been given it, by [follow]. */
  suspend fun vote(mutation: RcMutation) {
    val made =
      mutation.event.sessionId()?.let { sessions.vote(it, mutation.client, mutation.number) }
        ?: throw RcMutationRefused("Voting is closed")
    shown.first { it >= made }
  }
}
