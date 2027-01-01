package ee.schimke.composeai.rccreation.livesample

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import kotlinx.coroutines.channels.Channel

/**
 * A reactive source's rows as snapshot state, for `@RemoteComposable` content to read: a live
 * query, a table, a collection. The source's adapter writes it, on any thread, with [replace] or
 * [update], and content that read [rows] composes again.
 *
 * Each write is one snapshot, so content never sees half of it. For a transaction over several
 * tables, wrap their writes in one `Snapshot.withMutableSnapshot { … }`. One writer at a time: two
 * that overlap conflict, as any two snapshots do.
 */
class LiveRows<K : Any, V : Any> {
  private val state = mutableStateMapOf<K, V>()

  /** The rows by key, in no order: sort them, and give each its `key(…)`, in the content. */
  val rows: Map<K, V>
    get() = state

  /** Whether the source has said what its rows are, so that no rows means none. */
  var loaded: Boolean by mutableStateOf(false)
    private set

  /** Waits until the first write, so that a document's first version is not an empty one. */
  suspend fun awaitLoaded() {
    // Not `snapshotFlow`, which can miss a write applied while it reads for the first time: it
    // filters what was applied by what it has read.
    val applied = Channel<Unit>(Channel.CONFLATED)
    val observer = Snapshot.registerApplyObserver { _, _ -> applied.trySend(Unit) }
    try {
      while (!loaded) applied.receive()
    } finally {
      observer.dispose()
    }
  }

  /**
   * The rows are now [rows] and no others: a query's first result, one after a reconnection, or
   * every result of a source that sends them whole. A row equal to the one held is left as it is.
   */
  fun replace(rows: Map<K, V>) {
    write {
      state.keys.filter { it !in rows }.forEach { state.remove(it) }
      put(rows)
    }
  }

  /** One transaction: [removed] rows go, then [changed] ones are added or take their new value. */
  fun update(changed: Map<K, V>, removed: Collection<K> = emptyList()) {
    write {
      removed.forEach { state.remove(it) }
      put(changed)
    }
  }

  private fun put(rows: Map<K, V>) {
    for ((key, row) in rows) if (state[key] != row) state[key] = row
  }

  private inline fun write(block: () -> Unit) {
    Snapshot.withMutableSnapshot {
      block()
      if (!loaded) loaded = true
    }
  }
}
