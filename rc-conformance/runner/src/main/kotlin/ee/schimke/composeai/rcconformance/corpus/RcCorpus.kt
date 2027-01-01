package ee.schimke.composeai.rcconformance.corpus

import java.io.File
import java.security.MessageDigest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject

/**
 * A set of golds, listed without being parsed.
 *
 * Listing is separate from reading because a test framework needs every name before it runs
 * anything: the corpus is megabytes of JSON, and parsing it to list tests would cost that on every
 * run that selects one of them.
 */
public class RcCorpus
private constructor(
  /** Where the golds came from, for the results file. */
  public val location: String,
  public val golds: List<Entry>,
  /** Every gold's name, including the ones [matching] left out. */
  public val allNames: Set<String>,
  private val read: (String) -> ByteArray?,
) {
  /** One gold: its [name] and [category] are its file name and directory. */
  public class Entry
  internal constructor(
    public val category: String,
    public val name: String,
    private val path: String,
    private val read: (String) -> ByteArray?,
  ) {
    /**
     * A hash of the gold's bytes, for telling a gold upstream changed from a player that changed.
     */
    public val sha: String by lazy {
      MessageDigest.getInstance("SHA-256").digest(bytes()).toHexString().take(SHA_LENGTH)
    }

    private fun bytes() = checkNotNull(read(path)) { "$path is listed but missing from the corpus" }

    /** Reads and parses the gold. Throws when it is missing, malformed or named something else. */
    public fun load(): Gold {
      val gold = parseGold(json.parseToJsonElement(bytes().decodeToString()).jsonObject)
      check(gold.name == name) { "$path names itself ${gold.name}" }
      return gold
    }
  }

  /** The font every text run must be drawn with. See `PLAYER_IMPLEMENTATION_GUIDE.md` §9. */
  public fun font(): ByteArray =
    checkNotNull(FONTS.firstNotNullOfOrNull(read)) {
      "no corpus font in $location: looked for $FONTS"
    }

  /** The golds whose name contains [filter] or whose category is [filter]; all of them for null. */
  public fun matching(filter: String?): RcCorpus =
    if (filter == null) this
    else {
      val matches = golds.filter { filter in it.name || filter == it.category }
      check(matches.isNotEmpty()) { "no golds match $filter" }
      RcCorpus(location, matches, allNames, read)
    }

  /**
   * This corpus with [other]'s golds added, for a project's own cases beside upstream's. They stay
   * two sets of files: a refresh replaces upstream's without touching the others. A name in both is
   * an error.
   */
  public operator fun plus(other: RcCorpus): RcCorpus {
    val both = allNames intersect other.allNames
    check(both.isEmpty()) { "$both are in both $location and ${other.location}" }
    return RcCorpus(
      "$location + ${other.location}",
      golds + other.golds,
      allNames + other.allNames,
    ) {
      read(it) ?: other.read(it)
    }
  }

  public companion object {
    /** Where the corpus sits in a jar. */
    public const val RESOURCE_ROOT: String = "rc-conformance-corpus"

    /** The index a corpus jar carries, one `gold/<category>/<name>.gold.json` a line. */
    public const val INDEX: String = "index.txt"

    private const val SHA_LENGTH = 12
    private const val SUFFIX = ".gold.json"
    private val FONTS = listOf("fonts/RcTestBlock.ttf", "fonts/Ahem.ttf")
    private val json = Json { ignoreUnknownKeys = true }

    /** A specification checkout: the directory that holds `gold/` and `fonts/`. */
    public fun directory(specDir: File): RcCorpus {
      val gold = File(specDir, "gold")
      // An absent corpus and a player that draws nothing look the same in a score, so say which.
      check(gold.isDirectory) { "no conformance corpus at ${gold.absolutePath}" }
      val paths =
        gold
          .walkTopDown()
          .filter { it.isFile }
          .map { it.relativeTo(specDir).invariantSeparatorsPath }
      return of(gold.absolutePath, paths.toList()) { path ->
        File(specDir, path).takeIf(File::isFile)?.readBytes()
      }
    }

    /** The corpus jar on [loader]'s classpath, or null when there isn't one. */
    public fun classpath(
      loader: ClassLoader = RcCorpus::class.java.classLoader,
      root: String = RESOURCE_ROOT,
    ): RcCorpus? {
      fun read(path: String) = loader.getResourceAsStream("$root/$path")?.use { it.readBytes() }
      val index = read(INDEX) ?: return null
      return of("classpath:$root", index.decodeToString().lines(), ::read)
    }

    private fun of(location: String, paths: List<String>, read: (String) -> ByteArray?): RcCorpus {
      val listed = paths.filter { it.endsWith(SUFFIX) }.sorted()
      check(listed.isNotEmpty()) { "the conformance corpus at $location has no golds" }
      val golds = listed.map {
        val category = it.substringBeforeLast('/').substringAfterLast('/')
        Entry(category, it.substringAfterLast('/').removeSuffix(SUFFIX), it, read)
      }
      return RcCorpus(location, golds, golds.mapTo(mutableSetOf()) { it.name }, read)
    }
  }
}
