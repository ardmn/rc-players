package ee.schimke.composeai.rcconformance

import ee.schimke.composeai.rcconformance.runner.GoldResult

/**
 * The checks a player is known to fail.
 *
 * This is what turns a score into a gate. A player fails some checks for years (gaps, accepted
 * platform differences, golds it disputes), so a suite that is red on any failure is always red.
 * With a record only a change is red: a new failure, or a recorded check that passes, which must be
 * taken off the record so it can't quietly come back.
 *
 * It is kept outside the corpus, which stays byte for byte what upstream published. The file names
 * a gold, then its failing checks by [checkId][ee.schimke.composeai.rcconformance.corpus.Check.id].
 * A reason after `#` covers every check of its gold, or one check, which then doesn't use the
 * gold's:
 * ```
 * lean_box  # accepted: layout is in whole pixels
 *   initial tree
 * expr_integer_bitwise_ops
 *   initial float 101  # disputed: the document has no expressions
 *   initial float 102
 * ```
 *
 * `accepted:` and `disputed:` say what [Kind] of failure it is. Anything else is a [Kind.Gap].
 */
public class KnownFailures(public val golds: Map<String, Entry>) {
  public data class Entry(
    public val checks: Set<String>,
    public val reason: String? = null,
    /** The checks with a reason of their own. */
    public val checkReasons: Map<String, String> = emptyMap(),
  )

  public enum class Kind(public val label: String, internal val prefix: String?) {
    /** The gold is right about AndroidX, and the player differs on purpose. */
    Accepted("accepted difference", "accepted:"),

    /** The player's author thinks the gold is wrong. */
    Disputed("disputed", "disputed:"),

    /** The player's to fix. */
    Gap("known failure", null),
  }

  /** Why a check is allowed to fail. [text] is null for a failure recorded without a reason. */
  public data class Reason(public val kind: Kind, public val text: String?) {
    override fun toString(): String = "${kind.label}: ${text ?: "no reason"}"
  }

  public operator fun contains(check: Pair<String, String>): Boolean =
    check.second in golds[check.first]?.checks.orEmpty()

  /** Why [checkId] of [gold] may fail, or null when it isn't recorded. */
  public fun reason(gold: String, checkId: String): Reason? {
    val entry = golds[gold]?.takeIf { checkId in it.checks } ?: return null
    val text = entry.checkReasons[checkId] ?: entry.reason
    val kind = Kind.entries.find { it.prefix != null && text?.startsWith(it.prefix) == true }
    return Reason(kind ?: Kind.Gap, text?.removePrefix(kind?.prefix.orEmpty())?.trim())
  }

  /**
   * This record brought up to date with [results]: reasons are kept, and so are golds that didn't
   * run, unless they are no longer among [names]. A new failure of a gold with a reason is marked
   * [UNEXPLAINED], because nobody has said that the reason covers it.
   */
  public fun updated(results: List<GoldResult>, names: Set<String>): KnownFailures {
    val ran = results.filter { it.rawStatus != "SKIP" }.associateBy { it.gold.name }
    val kept = golds.filterKeys { it !in ran && it in names }
    val failing =
      ran
        .mapValues { (name, result) ->
          val before = golds[name] ?: Entry(emptySet())
          val checks = result.failedChecks()
          val new = if (before.reason == null) emptySet() else checks - before.checks
          Entry(
            checks,
            before.reason,
            before.checkReasons.filterKeys { it in checks } + new.associateWith { UNEXPLAINED },
          )
        }
        .filterValues { it.checks.isNotEmpty() }
    return KnownFailures(kept + failing)
  }

  public fun render(): String = buildString {
    for ((name, entry) in golds.toSortedMap()) {
      appendLine(name + comment(entry.reason))
      entry.checks.sortedWith(NaturalOrder).forEach {
        appendLine("  $it" + comment(entry.checkReasons[it]))
      }
    }
  }

  private fun comment(reason: String?) = reason?.let { "  # $it" }.orEmpty()

  public companion object {
    public val None: KnownFailures = KnownFailures(emptyMap())

    /** The check every gold has besides upstream's: the document loads and its timeline runs. */
    public const val PLAYS: String = "plays"

    /** The reason a new failure is recorded with when its gold already has one. */
    public const val UNEXPLAINED: String = "unexplained"

    public fun parse(text: String): KnownFailures {
      val golds = linkedMapOf<String, Entry>()
      var current: String? = null
      text.lines().forEachIndexed { index, line ->
        val name = line.substringBefore('#').trim()
        val reason = line.substringAfter('#', "").trim().takeIf(String::isNotEmpty)
        when {
          line.isBlank() || line.startsWith("#") -> Unit
          line.first().isWhitespace() -> {
            val gold =
              requireNotNull(current) { "line ${index + 1}: a check without a gold: $line" }
            golds[gold] =
              golds.getValue(gold).let {
                it.copy(
                  checks = it.checks + name,
                  checkReasons =
                    if (reason == null) it.checkReasons else it.checkReasons + (name to reason),
                )
              }
          }
          else -> {
            require(name !in golds) { "line ${index + 1}: $name is recorded twice" }
            golds[name] = Entry(emptySet(), reason)
            current = name
          }
        }
      }
      return KnownFailures(golds)
    }

    // `frame_60` before `frame_120`, so a diff of the file reads in timeline order.
    private val NaturalOrder =
      compareBy<String> { id -> Regex("\\d+").replace(id) { it.value.padStart(12, '0') } }
  }
}
