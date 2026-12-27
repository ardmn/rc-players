package ee.schimke.composeai.rctools

import ee.schimke.composeai.rcplayer.edit.RcTargetProfile
import ee.schimke.composeai.rcplayer.edit.RcTargetProfiles
import ee.schimke.composeai.rcplayer.edit.toRemoteComposeKotlin
import ee.schimke.composeai.rcplayer.edit.validateFor
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcWireException

internal fun Options.files(): List<String> = operands.ifEmpty { listOf("-") }

internal fun Options.file(): String {
  if (operands.size > 1) fail("one file at a time: ${operands.joinToString(" ")}")
  return operands.firstOrNull() ?: "-"
}

/** Writes an edited document where [options] says: over the file it came from with `-i`. */
internal fun Io.writeEdited(options: Options, path: String, document: RcDocument) =
  writeBinary(options, path, encode(document))

internal fun Io.writeBinary(options: Options, path: String, bytes: ByteArray) {
  if ('i' !in options) return writeBinary(bytes)
  if (path == "-") fail("-i needs a file to write")
  writeFile(path, bytes)
}

internal fun encode(document: RcDocument): ByteArray =
  try {
    RcDocumentCodec.encode(document)
  } catch (e: RcWireException) {
    fail("the result is not a document: ${e.message}")
  } catch (e: IllegalArgumentException) {
    fail("the result is not a document: ${e.message}")
  }

internal fun plural(count: Int, what: String): String = "$count $what" + if (count == 1) "" else "s"

internal fun regex(pattern: String, ignoreCase: Boolean = false): Regex =
  try {
    if (ignoreCase) Regex(pattern, RegexOption.IGNORE_CASE) else Regex(pattern)
  } catch (e: IllegalArgumentException) {
    fail("bad pattern $pattern: ${e.message?.lineSequence()?.first()}")
  }

/** The text people may see: a name is for the app that binds it. */
internal val SHOWN = textFields - "NamedVariable"

/** Ids below this are the player's own: the time, the window's size, the density. */
private const val FIRST_DOCUMENT_ID = 42

internal class Symbol(
  val id: Int,
  val uses: Int,
  val definedBy: String?,
  val name: String?,
  val value: String?,
)

/** Every id [listing] mentions that is a value's: components are numbered apart. */
internal fun symbols(listing: Listing): List<Symbol> {
  val components = HashSet<Int>()
  for (json in listing.lines) {
    for (name in listOf("componentId", "animationId")) {
      json[name].orNull()?.let { components += it.int() }
    }
    // CoreText keeps its component and animation ids among its properties.
    if (json.op == "CoreText") {
      json["properties"]
        .list { it.fields() }
        .filter { it["id"].int() in 1..2 }
        .forEach { components += it["value"].int() }
    }
  }
  val uses = LinkedHashMap<Int, Int>()
  for (line in 2..listing.count) {
    if (listing.document.operations[line - 2] is RcNamedVariable) continue
    for (id in listing.ids(line)) {
      if (listing.definitions[id]?.contains(line) != true) uses[id] = (uses[id] ?: 0) + 1
    }
  }
  val undefined =
    uses.keys.filter {
      it >= FIRST_DOCUMENT_ID && it !in listing.definitions && it !in components
    }
  return (listing.definitions.keys + undefined).sorted().map { id ->
    val line = listing.definitions[id]?.last()
    Symbol(
      id,
      uses[id] ?: 0,
      line?.let { listing.lines[it - 1].op },
      listing.names[id]?.name,
      listing.value(id),
    )
  }
}

internal val RC2KT =
  Tool(
    "rc2kt",
    "decompiler",
    "convert a document to the Kotlin that would create it",
    """
    usage: rc2kt [FILE]

    The @RemoteComposable source, on standard output. What has no source form is listed on standard
    error, and the status is then 1.
    """,
  ) { args ->
    val source = document(Options.parse("", args).file()).toRemoteComposeKotlin()
    print(source.code)
    source.unsupported.forEach { error("rc2kt: no source for $it\n") }
    if (source.unsupported.isEmpty()) 0 else 1
  }

/** The players a document can be checked against, by the name every tool gives them. */
internal val PROFILES: Map<String, RcTargetProfile> =
  linkedMapOf(
    "androidx" to RcTargetProfiles.ANDROIDX,
    "androidx-view" to RcTargetProfiles.ANDROIDX_VIEW,
    "experimental" to RcTargetProfiles.ANDROIDX_EXPERIMENTAL,
    "appwidget36" to RcTargetProfiles.WIDGETS_V6,
    "appwidget37" to RcTargetProfiles.WIDGETS_V7,
    "wear" to RcTargetProfiles.WEAR_WIDGETS,
  )

internal val RCLINT =
  Tool(
    "rclint",
    "lint",
    "say what is wrong with files, or would keep a document from playing on a player",
    """
    usage: rclint [-p PLAYER] [FILE…]

      -p  the player: androidx (the default), androidx-view, experimental, wear, or an app widget
          on Android 16 or 17: appwidget36, appwidget37

    A file that is damaged, or is no document or recording at all, is reported like the rest.
    Prints FILE:LINE: KIND: MESSAGE, which editors open, and an id nothing defines as well. The
    status is 1 when there is anything to report.
    """,
  ) { args ->
    val options = Options.parse("p:", args)
    val asked = options['p'] ?: "androidx"
    val target =
      PROFILES[asked] ?: fail("no player is called $asked: ${PROFILES.keys.joinToString()}")
    val files = options.files()
    var found = false
    for (path in files) {
      val document =
        try {
          val bytes = input(path)
          if (isRecording(bytes)) {
            describe(path, bytes)
            continue
          }
          decode(path, bytes)
        } catch (e: ToolFailure) {
          found = true
          println("$path:1: unreadable: ${e.message?.removePrefix("$path: ")}")
          continue
        }
      val reports =
        document.validateFor(target).map {
          Triple(
            (it.operationIndex ?: -1) + 2,
            it.kind.name.lowercase().replace('_', '-'),
            it.message,
          )
        }
      val listing = Listing(document)
      val undefined = symbols(listing).filter { it.definedBy == null }
      val dangling = undefined.map { symbol ->
        val line = (2..listing.count).first { symbol.id in listing.ids(it) }
        Triple(
          line,
          "undefined-id",
          "${listing.lines[line - 1].op} reads ${symbol.id}, which nothing defines",
        )
      }
      for ((line, kind, message) in (reports + dangling).sortedBy { it.first }) {
        found = true
        println("$path:$line: $kind: $message")
      }
    }
    if (found) 1 else 0
  }
