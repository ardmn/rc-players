package ee.schimke.composeai.rctools

import ee.schimke.composeai.rcplayer.editstream.RcStreamRecorder
import ee.schimke.composeai.rcplayer.editstream.RcStreamRecording
import ee.schimke.composeai.rcplayer.editstream.RcStreamRecordingFormat
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec

private class Member(val name: String, val micros: Long, val bytes: ByteArray)

internal val RCTAR =
  Tool(
    "rctar",
    "tar",
    "list, take apart or put together a recording of versions",
    """
    usage: rctar -t [-f FILE]
           rctar -x [-vO] [-a SECONDS] [-C DIRECTORY] [-f FILE] [NAME…]
           rctar -c [-n SECONDS] [-f FILE] [DOCUMENT…]

      -t  list the versions in it        -x  write each version as a document
      -c  make one from documents, each a version after the one before; those of standard input
          when none are named, one after another
      -f  the recording; otherwise standard input or output
      -a  only what is shown at that time             -C  where to write (it has to exist)
      -O  write to standard output, for one version   -v  print names while writing
      -n  the time between versions with -c (1)

    A version's name is its track, its number and its time: 1-0003-2.500.rc. Every version is whole,
    though the recording holds only what changed.
    """,
  ) { given ->
    // As tar's: `rctar tf x.rcrec`.
    val bundled = given.firstOrNull()?.takeIf { it.matches(Regex("[txcvOf]+")) }
    val args = if (bundled != null) listOf("-$bundled") + given.drop(1) else given
    val options = Options.parse("txcvOf:C:a:n:", args)
    val path = options['f'] ?: "-"
    if (listOf('t', 'x', 'c').count { it in options } != 1) fail("one of -t, -x and -c")
    if ('c' in options) {
      val between = micros(options.number('n', 1.0).also { if (it < 0) fail("-n takes a time") })
      val chunks = ArrayList<ByteArray>()
      val recorder =
        RcStreamRecorder(chunks::add, mapOf(RcStreamRecordingFormat.META_SOURCE to "rctar"))
      val track = recorder.track(0)
      val documents = options.operands.ifEmpty { listOf("-") }.flatMap { documents(it) }
      documents.forEachIndexed { i, bytes -> track.version(i * between, bytes) }
      recorder.finish((documents.size - 1) * between)
      val whole = joined(chunks)
      if (path == "-") writeBinary(whole) else writeFile(path, whole)
      return@Tool 0
    }
    val recording =
      try {
        RcStreamRecording.read(input(path))
      } catch (e: IllegalArgumentException) {
        fail("$path: ${e.message}")
      }
    val at = options['a']?.let { micros(options.number('a', 0.0)) }
    val members =
      recording.tracks
        .flatMap { track ->
          val versions = track.versions()
          val now =
            at?.takeIf(track::shownAt)?.let { time -> versions.indexOfLast { it.micros <= time } }
          versions
            .mapIndexed { i, (micros, bytes) ->
              val number = (i + 1).toString().padStart(4, '0')
              Member("${track.id}-$number-${seconds(micros)}.rc", micros, bytes)
            }
            .filterIndexed { i, _ -> at == null || i == now }
        }
        .sortedBy { it.micros }
    val unknown = options.operands.filter { name -> members.none { it.name == name } }
    if (unknown.isNotEmpty()) fail("not in $path: ${unknown.joinToString(" ")}")
    val chosen = members.filter { options.operands.isEmpty() || it.name in options.operands }
    if ('t' in options) {
      for (m in chosen) {
        val operations = RcDocumentCodec.decode(m.bytes).operations.size
        println(
          "${m.bytes.size.toString().padStart(8)} ${operations.toString().padStart(6)} ops  ${m.name}",
        )
      }
      return@Tool 0
    }
    if ('O' in options) {
      val one =
        chosen.singleOrNull()
          ?: fail("-O writes one version, not ${chosen.size}: name it, or use -a")
      writeBinary(one.bytes)
      return@Tool 0
    }
    val directory = options['C'] ?: "."
    for (m in chosen) {
      writeFile("$directory/${m.name}", m.bytes)
      if ('v' in options) println(m.name)
    }
    if (chosen.isEmpty()) fail("nothing to write")
    0
  }

/** The documents of a file, which may hold several, one after another. */
private fun Io.documents(name: String): List<ByteArray> {
  val reader = DocumentReader()
  val all = reader.take(input(name)) + listOf(reader.rest())
  for (each in all) decode(name, each)
  return all
}
