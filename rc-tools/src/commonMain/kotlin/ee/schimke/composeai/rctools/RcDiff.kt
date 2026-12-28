package ee.schimke.composeai.rctools

import ee.schimke.composeai.rcplayer.edit.structuralDiff
import ee.schimke.composeai.rcplayer.editstream.RcChangeset
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamRecording
import ee.schimke.composeai.rcplayer.editstream.RcWireIndex

internal val RCDIFF =
  Tool(
    "rcdiff",
    "diff",
    "compare two documents, or make the patch from one to the other",
    """
    usage: rcdiff [-q] OLD NEW
           rcdiff -b OLD NEW…

      -b  write the change as a patch for rcpatch; with several NEW, each is a version after the
          one before, and the patch takes OLD through them all
      -q  print nothing: the status says it

    A patch is a stream that starts after OLD: the changesets a live server would send, which
    rccat shows and a socket or a file carries like any other.

    A recording stands for its last version, and session.rcrec@2.5 for the one shown at 2.5 s. Of
    a recording of several documents, session.rcrec#2 is the second, and #2@2.5 that one then.

    Ids that only moved are not shown as changes. The status is 0 when the two are the same, 1 when
    they differ, as diff's is. For git:  git config diff.rc.textconv 'rccat -q'
    """,
  ) { args ->
    val options = Options.parse("bq", args)
    val names = options.operands
    if (names.size < 2 || (names.size > 2 && 'b' !in options)) fail("two documents to compare")
    val versions = names.map { version(it) }
    if ('b' in options) {
      val indexes = versions.map(RcWireIndex::of)
      val messages =
        indexes
          .zipWithNext()
          .filter { (from, to) -> from.contentHash64 != to.contentHash64 }
          .mapIndexed { i, (from, to) ->
            val changeset = RcChangeset.derive(from, to)
            RcStreamMessage.Changeset(i + 1L, from.contentHash64, to.contentHash64, changeset)
          }
      writeBinary(recordingOf(messages.map { it.encode() }))
      return@Tool if (messages.isEmpty()) 0 else 1
    }
    val (old, new) = names
    val diff = decode(old, versions[0]).structuralDiff(decode(new, versions[1]), old, new)
    if ('q' !in options && !diff.isIdentical) print(diff.toString())
    if (diff.isIdentical) 0 else 1
  }

private val AT = Regex("""(.+?)(?:#(\d+))?(?:@(\d+(?:\.\d+)?))?""")

/** The document that [name] is: a file, or a version of a recording. */
internal fun Io.version(name: String): ByteArray {
  val whole = if (name == "-") readAll() else readFile(name)
  val at = if (whole == null) AT.matchEntire(name) else null
  val (file, asked, moment) = at?.destructured?.toList() ?: listOf(name, "", "")
  val bytes = whole ?: input(file)
  if (!isRecording(bytes)) {
    if (asked.isNotEmpty() || moment.isNotEmpty()) fail("$file: a document, which has no versions")
    return bytes.also { decode(name, it) }
  }
  val recording =
    try {
      RcStreamRecording.read(bytes)
    } catch (e: IllegalArgumentException) {
      fail("$file: ${e.message}")
    }
  val track =
    if (asked.isEmpty()) {
      recording.tracks.singleOrNull()
        ?: fail("$file: a recording of ${recording.tracks.size} documents: $file#1 is the first")
    } else {
      recording.tracks.getOrNull(asked.toInt() - 1)
        ?: fail("$file: a recording of ${plural(recording.tracks.size, "document")}, not $asked")
    }
  val versions = track.versions()
  val time = if (moment.isEmpty()) Long.MAX_VALUE else micros(moment.toDouble())
  return versions.lastOrNull { it.micros <= time }?.value ?: fail("$name: nothing is shown then")
}

internal val RCPATCH =
  Tool(
    "rcpatch",
    "patch",
    "bring a document up to date with a patch, or a stream",
    """
    usage: rcpatch [-i] OLD [PATCH]

      -i  write the new document over OLD

    Writes the document that PATCH, or standard input, makes of OLD: what rcdiff -b made, or any
    stream or recording that OLD is a version of, of which it takes what came after. A patch that
    does not start from OLD is refused.
    """,
  ) { args ->
    val options = Options.parse("i", args)
    val operands = options.operands
    if (operands.size !in 1..2) fail("a document, and a patch")
    val name = operands[0]
    var held = version(name)
    var hash = RcWireIndex.of(held).contentHash64
    var applied = false
    var current = false
    var wanted: Long? = null
    for (message in changes(input(operands.getOrElse(1) { "-" }), hash)) {
      if (message is RcStreamMessage.Document) {
        // A stream may start over; that is the newest there is.
        if (message.to == hash) current = true
        else if (applied || current) {
          held = checked(message.bytes, message.to)
          hash = message.to
          applied = true
        }
        continue
      }
      if (message !is RcStreamMessage.Changeset) continue
      if (message.from == hash) {
        val patched =
          try {
            RcChangeset.apply(held, message.changeset)
          } catch (e: RuntimeException) {
            fail("does not apply to $name: ${e.message}")
          }
        held = checked(patched, message.to)
        hash = message.to
        applied = true
      } else if (applied) fail("the patch has a gap: nothing in it makes ${hex(message.from)}")
      else {
        wanted = wanted ?: message.from
        if (message.to == hash) current = true
      }
    }
    if (!applied && !current) {
      fail(
        if (wanted == null) "no patch, and no stream"
        else "the patch is for version ${hex(wanted)}, and $name is ${hex(hash)}",
      )
    }
    if (!applied) fail("$name already has this patch")
    writeBinary(options, name, held)
    0
  }

/** [document], unless it is damaged or is not the version [hash] that the patch says it is. */
private fun checked(document: ByteArray, hash: Long): ByteArray {
  val found =
    try {
      RcWireIndex.of(document).also { it.document() }.contentHash64
    } catch (e: RuntimeException) {
      fail("the patch is damaged: ${e.message}")
    }
  if (found != hash) fail("the patch is damaged: it makes ${hex(found)}, not ${hex(hash)}")
  return document
}

/**
 * The messages of a patch: of a recording's bytes, or the one a socket's frame holds. Of several
 * documents it is those of the one that has [version].
 */
private fun changes(patch: ByteArray, version: Long): List<RcStreamMessage?> {
  if (isRecording(patch)) {
    val tracks = RecordReader().take(patch).groupBy({ it.track }, { it.message }).values
    return tracks.firstOrNull { track -> track.any { version in it.versions() } }
      ?: tracks.firstOrNull { track -> track.any { it is RcStreamMessage.Downstream } }
      ?: emptyList()
  }
  return try {
    listOf(RcStreamMessage.decode(patch))
  } catch (_: IllegalArgumentException) {
    emptyList()
  }
}

private fun RcStreamMessage?.versions(): List<Long> =
  when (this) {
    is RcStreamMessage.Document -> listOf(to)
    is RcStreamMessage.Changeset -> listOf(from, to)
    else -> emptyList()
  }
