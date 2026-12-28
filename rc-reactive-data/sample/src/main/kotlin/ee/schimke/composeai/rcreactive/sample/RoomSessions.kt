package ee.schimke.composeai.rcreactive.sample

import androidx.room3.Dao
import androidx.room3.Database
import androidx.room3.Insert
import androidx.room3.Query
import androidx.room3.RoomDatabase
import ee.schimke.composeai.rcreactive.RcRow
import ee.schimke.composeai.rcreactive.creation.RcMutation
import ee.schimke.composeai.rcreactive.creation.RcMutationRefused
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

@Dao
interface SessionDao {
  @Query("SELECT * FROM Session ORDER BY votes DESC, id") suspend fun mostVotes(): List<Session>

  /** Adds a vote to a session that is open, and returns how many there were: one or none. */
  @Query("UPDATE Session SET votes = votes + 1 WHERE id = :id AND open")
  suspend fun vote(
    id: Int,
  ): Int

  @Query("UPDATE Session SET open = :open WHERE id = :id")
  suspend fun setOpen(
    id: Int,
    open: Boolean,
  )

  @Insert suspend fun add(vararg sessions: Session)

  @Query("DELETE FROM Session WHERE id = :id") suspend fun remove(id: Int)
}

@Database(entities = [Session::class], version = 1, exportSchema = false)
abstract class SessionDatabase : RoomDatabase() {
  abstract fun sessions(): SessionDao
}

/**
 * The sessions of [database], those with the most votes first. [show] is given the whole result,
 * whose rows are the same instances while they have not changed.
 *
 * A query that returns a `Flow` is enough for a list nobody votes on. A vote has to be in what is
 * shown by the time it is answered, and a `Flow` does not say which of its results is the first to
 * have it. So Room says only that the table changed, and one place reads it, after a vote too.
 */
class RoomSessions(
  private val database: SessionDatabase,
  private val show: (List<RcRow>) -> Unit,
) {
  private val sessions = database.sessions()
  private val reading = Mutex()
  private var rows = emptyMap<Session, RcRow>()

  /** Follows the table until cancelled, whoever changes it through [database]. */
  suspend fun follow() {
    database.invalidationTracker.createFlow("Session").collect { read() }
  }

  /** Makes the vote [mutation] asks for, and returns once [show] has been given it. */
  suspend fun vote(mutation: RcMutation) {
    val id = mutation.event.sessionId()
    if (id == null || sessions.vote(id) == 0) throw RcMutationRefused("Voting is closed")
    read()
  }

  /** One at a time, so an older result is never shown after a newer one. */
  private suspend fun read() = reading.withLock {
    val before = rows
    rows = sessions.mostVotes().associateWith { before[it] ?: it.row() }
    show(rows.values.toList())
  }
}
