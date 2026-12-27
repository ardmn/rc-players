package ee.schimke.composeai.rctools

import ee.schimke.composeai.rcplayer.edit.structuralDiff
import ee.schimke.composeai.rcplayer.editstream.RcChangeset
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamReceiver
import ee.schimke.composeai.rcplayer.editstream.RcStreamRecordingFormat
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec

internal val RCCAT =
  Tool(
    "rccat",
    "cat",
    "print what is in a document, or passing in a stream",
    """
    usage: rccat [-nxqav] [FILE…]
           rccat -r [FILE]

    Of a document it prints each operation on a line, with what is in a container indented. @42 is
    a reference to the value 42.

      -n  number the lines, counted as rclint counts them (1 is the header)
      -x  start each line with the operation's offset and size in bytes, as objdump does
      -q  leave out the notes saying what the ids on a line hold
      -a  print images and other bytes in full, not only how many there are
      -r  the reverse: make the document that such text says, so any editor can edit one

      rccat -qa card.rc > card.txt; ${'$'}EDITOR card.txt; rccat -r card.txt > card.rc

    Of a stream or a recording it prints each message as it comes: the time in seconds, the
    document's track, the message, and its bytes on the wire. The last line counts what sending
    only the changes saved.

      -v  after each version, what changed in it, as rcdiff says it
      -x  after each changeset, its instructions
    """,
  ) { args ->
    val options = Options.parse("nxqarv", args)
    if ('r' in options) {
      writeBinary(encode(documentIn(input(options.file()).decodeToString().lines())))
      return@Tool 0
    }
    for (path in options.files()) {
      if (options.operands.size > 1) println("==> $path <==")
      if (path != "-") {
        val bytes = input(path)
        if (isRecording(bytes)) printStream(options, bytes) { null }
        else printDocument(options, Listing(decode(path, bytes), bytes))
        continue
      }
      // A live stream is printed as it passes, so it is read only as far as says which this is.
      var first = ByteArray(0)
      while (first.size < RcStreamRecordingFormat.MAGIC.size) first += read() ?: break
      if (isRecording(first)) printStream(options, first) { read() }
      else {
        val bytes = first + readAll()
        printDocument(options, Listing(decode(path, bytes), bytes))
      }
    }
    0
  }

private fun Io.printDocument(options: Options, listing: Listing) {
  for (line in 1..listing.count) {
    val notes = if ('q' in options) "" else listing.notes(line)
    println(
      buildString {
        if ('n' in options) append(line.toString().padStart(5)).append("  ")
        if ('x' in options) {
          append(listing.offset(line).toString(16).padStart(8, '0'))
          append(listing.size(line).toString().padStart(7)).append("  ")
        }
        repeat(listing.depths[line - 1]) { append("  ") }
        append(describe(listing.lines[line - 1], whole = 'a' in options))
        if (notes.isNotEmpty()) append("  ; ").append(notes)
      },
    )
  }
}

private fun Io.printStream(options: Options, first: ByteArray, more: () -> ByteArray?) {
  val dump = Dump(options) { println(it) }
  val reader = RecordReader()
  var bytes: ByteArray? = first
  while (bytes != null) {
    reader.take(bytes).forEach(dump::record)
    bytes = more()
  }
  if (reader.left > 0)
    error("rccat: the stream was cut off ${plural(reader.left, "byte")} into a record\n")
  dump.summary()
}

private class Dump(private val options: Options, private val println: (String) -> Unit) {
  private val receivers = HashMap<Int, RcStreamReceiver>()
  private val started = HashSet<Int>()
  private val shown = HashMap<Int, RcDocument>()
  private var versions = 0
  private var carried = 0L
  private var whole = 0L

  fun record(record: Record) {
    val message = record.message
    println(
      "${seconds(record.micros, 6).padStart(12)} ${record.track.toString().padStart(2)} " +
        describe(record, message),
    )
    if (message !is RcStreamMessage.Downstream) return
    if ('x' in options && message is RcStreamMessage.Changeset)
      indent(RcChangeset.describe(message.changeset))
    val receiver = receivers.getOrPut(record.track) { RcStreamReceiver() }
    val version = receiver.receive(message).version
    if (version == null) {
      if (message is RcStreamMessage.Changeset)
        println(
          if (record.track in started) "$INDENT! it does not apply to the version before it"
          else "$INDENT  for a version the stream does not have: rcpatch applies it",
        )
      return
    }
    started += record.track
    versions++
    carried += record.payload.size
    whole += version.bytes.size
    if ('v' in options) {
      val document = RcDocumentCodec.decode(version.bytes)
      shown.put(record.track, document)?.let { before ->
        val diff = before.structuralDiff(document)
        if (!diff.isIdentical) indent(diff.summary.joinToString("\n").ifEmpty { diff.unified })
      }
    }
  }

  fun summary() {
    if (versions == 0) return
    val saved = if (whole == 0L) 0 else 100 - carried * 100 / whole
    println(
      "${plural(versions, "version")}, $carried bytes for $whole of documents ($saved% saved)",
    )
  }

  private fun indent(text: String) = text.trimEnd().lines().forEach { println(INDENT + it) }

  private fun describe(record: Record, message: RcStreamMessage?): String {
    val size = "${record.payload.size} bytes"
    return when (message) {
      is RcStreamMessage.Start ->
        "Start      stream ${hex(message.stream)}" + if (message.oneWay) ", one way" else ""
      is RcStreamMessage.Document -> "Document   #${message.seq} $size, version ${hex(message.to)}"
      is RcStreamMessage.Changeset ->
        "Changeset  #${message.seq} $size, version ${hex(message.from)} to ${hex(message.to)}"
      is RcStreamMessage.End -> "End        reason ${message.reason}"
      is RcStreamMessage.Event -> "Event      ${message.event}"
      null ->
        when (record.type) {
          RcStreamRecordingFormat.META -> "Meta       $size"
          RcStreamRecordingFormat.ASSET -> "Asset      $size"
          RcStreamRecordingFormat.MARKER -> "Marker     $size"
          RcStreamRecordingFormat.INPUT -> "Input      $size"
          RcStreamRecordingFormat.ANNOTATION -> "Annotation $size"
          else -> "type 0x${record.type.toString(16)}  $size"
        }
      else -> message.toString()
    }
  }

  private companion object {
    const val INDENT = "                "
  }
}

/** The start of a version's hash: enough to follow it by eye. */
internal fun hex(version: Long): String = version.toULong().toString(16).padStart(16, '0').take(8)
