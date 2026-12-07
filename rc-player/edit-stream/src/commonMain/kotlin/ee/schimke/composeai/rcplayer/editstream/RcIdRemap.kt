package ee.schimke.composeai.rcplayer.editstream

/**
 * How a document's ids moved from one version to the next, as a step function: an id at or above
 * `starts[k]` (and below the next start) moves by `deltas[k]`; an id below every start stays.
 *
 * Remote Compose allocates ids in the order a writer declares things, so one value declared early
 * renumbers every id after it. That is one step here, a few bytes on the wire, where it would
 * otherwise be a change to every operation naming a later id. Only document ids move: the player's
 * system variables (below [FIRST_ID]) and the expression operators NaN-boxed from [FIRST_OPERATOR]
 * up mean the same in every document.
 */
public class RcIdRemap
internal constructor(
  internal val starts: IntArray,
  internal val deltas: IntArray,
) {
  /** Whether no id moves. */
  public val isIdentity: Boolean
    get() = deltas.all { it == 0 }

  /** How many steps the function has. */
  public val size: Int
    get() = starts.size

  /** Where [id] moves to. */
  public fun map(id: Int): Int {
    if (id < FIRST_ID || id >= FIRST_OPERATOR || starts.isEmpty()) return id
    // The last start at or below `id`.
    var lo = 0
    var hi = starts.size - 1
    if (id < starts[0]) return id
    while (lo < hi) {
      val mid = (lo + hi + 1) ushr 1
      if (starts[mid] <= id) lo = mid else hi = mid - 1
    }
    return id + deltas[lo]
  }

  override fun toString(): String =
    starts.indices.joinToString(prefix = "RcIdRemap(", postfix = ")") {
      "${starts[it]}+${deltas[it]}"
    }

  public companion object {
    /** The first id a document allocates; below it are the player's system variables. */
    public const val FIRST_ID: Int = 42

    /** NaN-boxed words from here up are expression operators, not ids. */
    public const val FIRST_OPERATOR: Int = 0x300000

    /** No id moves. */
    public val Identity: RcIdRemap = RcIdRemap(IntArray(0), IntArray(0))

    /**
     * The step function for ids sorted ascending in [from], moving each to the same position of
     * [to]: one step wherever the move changes. An id between two of [from] moves as the one below
     * it does.
     */
    public fun of(from: IntArray, to: IntArray): RcIdRemap {
      require(from.size == to.size)
      val starts = ArrayList<Int>()
      val deltas = ArrayList<Int>()
      var current = 0
      for (i in from.indices) {
        val delta = to[i] - from[i]
        if (delta != current) {
          starts += from[i]
          deltas += delta
          current = delta
        }
      }
      return RcIdRemap(starts.toIntArray(), deltas.toIntArray())
    }
  }
}
