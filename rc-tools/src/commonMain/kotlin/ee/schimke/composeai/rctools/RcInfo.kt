package ee.schimke.composeai.rctools

import ee.schimke.composeai.rcplayer.edit.RcProfiles
import ee.schimke.composeai.rcplayer.edit.RcTargetProfile
import ee.schimke.composeai.rcplayer.edit.apiLevel
import ee.schimke.composeai.rcplayer.edit.bitmapUrls
import ee.schimke.composeai.rcplayer.edit.fontFamilies
import ee.schimke.composeai.rcplayer.edit.namedVariables
import ee.schimke.composeai.rcplayer.edit.profiles
import ee.schimke.composeai.rcplayer.edit.validateFor
import ee.schimke.composeai.rcplayer.editstream.RcStreamRecording
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHostAction
import ee.schimke.composeai.rcplayer.protocol.RcHostMetadataAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedActionValue
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcOperation

internal val RCINFO =
  Tool(
    "rcinfo",
    "file, readelf",
    "say what a document is, what it needs, and what a host can set and hear",
    """
    usage: rcinfo [-s] [FILE…]

      -s  only the first line for each file, which says a recording from a document

    A fact is a line, the first word its kind, so grep and awk can pick from them:

      header NAME VALUE              what the header says
      needs LEVEL                    the API level its operations take
      player NAME yes|no PROBLEMS    where it plays: rclint -p NAME says what the problems are
      operation NAME COUNT LEVEL     the operations used, and the API level that brought each
      variable NAME TYPE VALUE       what a host can set, and the value until it does
      action NAME TYPE VALUE         what the host is told of a tap; an action may be only an id
      image URL                      what the host has to load, or the path of a file
      font FAMILY                    what the host has to have or load: google:Lobster
    """,
  ) { args ->
    val options = Options.parse("s", args)
    for (path in options.files()) {
      val bytes = input(path)
      println("$path: ${describe(path, bytes)}")
      if ('s' in options || isRecording(bytes)) continue
      facts(Listing(decode(path, bytes), bytes)).forEach { println(it) }
    }
    0
  }

private fun facts(listing: Listing): List<String> = buildList {
  val document = listing.document
  for ((name, value) in listing.lines[0]) {
    if (name == "op") continue
    val api = document.header.apiLevel
    add("header $name $value" + if (name == "version" && api != null) " (API level $api)" else "")
  }
  val levels =
    document.operations
      .groupBy { listing.name(it) }
      .map { (name, all) ->
        Triple(name, all.size, level(all[0], document.header.profiles))
      }
  levels.mapNotNull { it.third }.maxOrNull()?.let { add("needs $it") }
  for ((name, target) in PROFILES) {
    val problems = document.validateFor(target).size
    add("player $name " + if (problems == 0) "yes" else "no ${plural(problems, "problem")}")
  }
  for ((name, count, level) in levels.sortedWith(compareBy({ -it.second }, { it.first }))) {
    add("operation $name $count ${level ?: "experimental"}")
  }
  for (variable in document.namedVariables.distinctBy { it.name }) {
    add("variable ${variable.name} ${typeName(variable.type)} ${listing.shown(variable.id)}")
  }
  document.operations.mapNotNull { listing.action(it) }.distinct().forEach { add("action $it") }
  document.bitmapUrls.forEach { add("image $it") }
  document.fileImages.forEach { add("image $it") }
  document.fontFamilies.forEach { add("font $it") }
}

/** The paths of the files that the document's images are in. */
internal val RcDocument.fileImages: List<String>
  get() =
    operations
      .filterIsInstance<RcBitmapData>()
      .filter { it.encoding == RcBitmapData.ENCODING_FILE }
      .map { it.data.decodeToString() }
      .distinct()

private fun Listing.name(operation: RcOperation): String = operation.json.op

private fun Listing.shown(id: Int): String = value(id) ?: "(computed)"

/** The first API level whose players have [operation], or null when it is only experimental. */
private fun level(operation: RcOperation, profiles: Int): Int? =
  (6..8).firstOrNull { level ->
    val declared =
      if (level == 6) RcProfiles.BASELINE else profiles and RcProfiles.EXPERIMENTAL.inv()
    operation.opcode in RcTargetProfile.of(level, declared).supportedOpcodes
  }

private fun Listing.action(operation: RcOperation): String? =
  when (operation) {
    is RcHostAction -> "${operation.actionId} id"
    is RcHostMetadataAction -> "${operation.actionId} id ${shown(operation.metadataTextId)}"
    is RcHostNamedAction -> {
      val name = shown(operation.nameTextId)
      val value = operation.value
      if (value == RcHostNamedActionValue.None) name
      else
        "$name ${value::class.simpleName?.removeSuffix("Value")?.lowercase()} ${shown(value.valueId)}"
    }
    else -> null
  }

private fun typeName(type: Int): String =
  when (type) {
    RcNamedVariable.STRING_TYPE -> "text"
    RcNamedVariable.FLOAT_TYPE -> "float"
    RcNamedVariable.COLOR_TYPE -> "color"
    RcNamedVariable.IMAGE_TYPE -> "image"
    RcNamedVariable.INT_TYPE -> "int"
    RcNamedVariable.LONG_TYPE -> "long"
    RcNamedVariable.FLOAT_ARRAY_TYPE -> "float[]"
    else -> "type$type"
  }

/** What [bytes] are, or a failure that says why they are nothing a tool can read. */
internal fun describe(path: String, bytes: ByteArray): String =
  if (isRecording(bytes)) describeRecording(bytes)
  else describeDocument(decode(path, bytes), bytes.size)

private fun describeRecording(bytes: ByteArray): String =
  try {
    val recording = RcStreamRecording.read(bytes)
    val tracks = recording.tracks.size
    val versions = recording.tracks.sumOf { it.versions().size }
    "Remote Compose stream recording, ${plural(tracks, "document")}, " +
      "${plural(versions, "version")}, ${seconds(recording.durationMicros)} s" +
      (if (recording.complete) "" else ", unfinished")
  } catch (e: IllegalArgumentException) {
    fail("damaged stream recording: ${e.message}")
  }

private fun describeDocument(document: RcDocument, size: Int): String {
  val header = document.header
  val v = header.version
  return listOfNotNull(
      "Remote Compose document ${v.major}.${v.minor}.${v.patch}",
      "${header.width}x${header.height}" +
        if (header.density != 1f) " at density ${floatJson(header.density).content}" else "",
      plural(document.operations.size, "operation"),
      document.namedVariables.size.takeIf { it > 0 }?.let { plural(it, "named value") },
      header.properties
        .firstOrNull { it.key == RcHeader.DOC_PROFILES }
        ?.let { "profiles ${writeHeader(header)["profiles"]}" },
      "$size bytes",
    )
    .joinToString(", ")
}
