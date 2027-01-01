package ee.schimke.composeai.rctools

import ee.schimke.composeai.rcplayer.editstream.RcStreamRecordingFormat
import ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcWireException
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions

/** What ends a tool with a message on stderr and [status]. */
internal class ToolFailure(message: String, val status: Int = 2) : RuntimeException(message)

internal fun fail(message: String): Nothing = throw ToolFailure(message)

/** Everything a tool reads and writes, so that a test can run one without a process. */
internal interface Io {
  /** The next bytes of standard input, waiting for them; null at its end. */
  fun read(): ByteArray?

  fun write(bytes: ByteArray)

  fun error(text: String)

  /** A file's bytes, or null when it cannot be read. */
  fun readFile(path: String): ByteArray?

  /** Replaces a file whole: a reader sees the old bytes or the new ones. */
  fun writeFile(path: String, bytes: ByteArray)

  fun appendFile(path: String, bytes: ByteArray)

  /** Starts [command] with the shell, to read what it prints as it does. */
  fun start(command: String): Running

  /** Starts [command] with the shell, to write what it reads; it prints where this process does. */
  fun feed(command: String): Fed

  /** Runs [command] with the shell: what it printed, and its status. */
  fun shell(command: String): Pair<ByteArray, Int>

  /** The environment's variables, which takes a moment to list. */
  val environment: Map<String, String>

  /** Whether standard output is a terminal, which binary output would upset. */
  val terminal: Boolean
}

/** A command that runs, or anything else that is read a part at a time. */
internal interface Running {
  /** The next of what it prints, waiting for it; null when there is no more. */
  fun read(): ByteArray?

  /** Reads no more, which ends a command that still prints, and waits for its exit status. */
  fun stop(): Int
}

/** A command that runs, and reads what it is given. */
internal interface Fed {
  /** Gives it [bytes], now. One that has stopped reading, as `head` does, misses them. */
  fun write(bytes: ByteArray)

  /** Ends its input, and waits for its exit status. */
  fun stop(): Int
}

/** The process's own input, output and files. */
internal expect object SystemIo : Io

internal fun Io.print(text: String) = write(text.encodeToByteArray())

internal fun Io.println(text: String) = print(text + "\n")

internal fun Io.readAll(): ByteArray {
  val chunks = ArrayList<ByteArray>()
  while (true) chunks += read() ?: break
  val out = ByteArray(chunks.sumOf { it.size })
  var at = 0
  for (chunk in chunks) {
    chunk.copyInto(out, at)
    at += chunk.size
  }
  return out
}

/** The bytes of [path], where `-` is standard input. */
internal fun Io.input(path: String): ByteArray =
  if (path == "-") readAll() else readFile(path) ?: fail("$path: cannot be read")

/** Writes a document or a stream, unless that would fill a terminal with it. */
internal fun Io.writeBinary(bytes: ByteArray) {
  if (terminal) fail("not writing binary to a terminal: redirect it, or pipe it into rccat")
  write(bytes)
}

internal fun isRecording(bytes: ByteArray): Boolean {
  val magic = RcStreamRecordingFormat.MAGIC
  return bytes.size >= magic.size && magic.indices.all { bytes[it] == magic[it] }
}

@OptIn(ExperimentalRcWireExtension::class)
internal fun decode(
  name: String,
  bytes: ByteArray,
  extensions: RcWireExtensions = RcWireExtensions.None,
): RcDocument {
  val label = if (name == "-") "standard input" else name
  if (bytes.isEmpty()) fail("$label: empty")
  if (isRecording(bytes)) {
    fail("$label: a stream recording, not a document; take a version from it with rctar -x")
  }
  try {
    return RcDocumentCodec.decode(bytes, extensions)
  } catch (e: RcWireException) {
    fail("$label: ${e.message}")
  } catch (e: IllegalArgumentException) {
    fail("$label: ${e.message}")
  }
}

internal fun Io.document(path: String): RcDocument = decode(path, input(path))
