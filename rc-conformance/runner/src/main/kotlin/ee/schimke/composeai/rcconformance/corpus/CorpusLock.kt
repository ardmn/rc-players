package ee.schimke.composeai.rcconformance.corpus

/**
 * The hash of each gold a record was made against.
 *
 * Upstream revises golds, so a check that starts failing after a refresh is either the player's
 * change or upstream's. The lock tells them apart without keeping a copy of the old corpus.
 */
public class CorpusLock(public val shas: Map<String, String>) {
  public enum class Change {
    New,
    Changed,
    Unchanged,
  }

  /** How [gold] differs from the lock, or null when nothing is locked. */
  public fun compare(gold: RcCorpus.Entry): Change? =
    when (shas[gold.name]) {
      null -> if (shas.isEmpty()) null else Change.New
      gold.sha -> Change.Unchanged
      else -> Change.Changed
    }

  /** This lock with [ran]'s hashes, without the golds no longer among [names]. */
  public fun updated(ran: List<RcCorpus.Entry>, names: Set<String>): CorpusLock =
    CorpusLock(shas.filterKeys { it in names } + ran.associate { it.name to it.sha })

  public fun render(): String =
    shas.toSortedMap().entries.joinToString("") { (name, sha) -> "$sha  $name\n" }

  public companion object {
    public fun parse(text: String): CorpusLock =
      CorpusLock(
        text.lines().filter(String::isNotBlank).associate {
          it.substringAfter("  ") to it.substringBefore("  ")
        },
      )
  }
}
