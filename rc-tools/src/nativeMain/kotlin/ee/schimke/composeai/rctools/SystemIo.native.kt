@file:OptIn(ExperimentalForeignApi::class)

package ee.schimke.composeai.rctools

import kotlin.experimental.ExperimentalNativeApi
import kotlin.system.exitProcess
import kotlinx.cinterop.ByteVar
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.addressOf
import kotlinx.cinterop.allocArray
import kotlinx.cinterop.convert
import kotlinx.cinterop.memScoped
import kotlinx.cinterop.toKString
import kotlinx.cinterop.usePinned
import platform.posix.EINTR
import platform.posix.FILE
import platform.posix.STDERR_FILENO
import platform.posix.STDIN_FILENO
import platform.posix.STDOUT_FILENO
import platform.posix.close
import platform.posix.errno
import platform.posix.fclose
import platform.posix.fileno
import platform.posix.fopen
import platform.posix.fread
import platform.posix.fwrite
import platform.posix.isatty
import platform.posix.mkstemp
import platform.posix.pclose
import platform.posix.popen
import platform.posix.rename
import platform.posix.snprintf
import platform.posix.strerror
import platform.posix.unlink

internal actual object SystemIo : Io {
  private val buffer = ByteArray(1 shl 16)

  override val terminal: Boolean
    get() = isatty(STDOUT_FILENO) == 1

  override fun read(): ByteArray? = read(STDIN_FILENO, "standard input")

  private fun read(descriptor: Int, name: String): ByteArray? {
    while (true) {
      val count = buffer.usePinned {
        platform.posix.read(descriptor, it.addressOf(0), buffer.size.convert())
      }
      if (count > 0) return buffer.copyOf(count.toInt())
      if (count.toInt() == 0) return null
      if (errno != EINTR) fail("$name: ${problem()}")
    }
  }

  override fun write(bytes: ByteArray) = write(STDOUT_FILENO, bytes)

  override fun error(text: String) = write(STDERR_FILENO, text.encodeToByteArray())

  private fun write(descriptor: Int, bytes: ByteArray) {
    if (bytes.isEmpty()) return
    bytes.usePinned {
      var at = 0
      while (at < bytes.size) {
        val count = platform.posix.write(descriptor, it.addressOf(at), (bytes.size - at).convert())
        if (count > 0) at += count.toInt()
        // The reader went away (`| head`): there is nobody left to tell.
        else if (errno != EINTR) exitProcess(1)
      }
    }
  }

  override fun readFile(path: String): ByteArray? {
    val file = fopen(path, "rb") ?: return null
    return try {
      file.readToEnd()
    } finally {
      fclose(file)
    }
  }

  private fun kotlinx.cinterop.CPointer<FILE>.readToEnd(): ByteArray {
    val chunks = ArrayList<ByteArray>()
    val chunk = ByteArray(1 shl 16)
    while (true) {
      val count = chunk.usePinned {
        fread(it.addressOf(0), 1.convert(), chunk.size.convert(), this)
      }
      if (count.toInt() == 0) break
      chunks += chunk.copyOf(count.toInt())
    }
    val all = ByteArray(chunks.sumOf { it.size })
    var at = 0
    for (part in chunks) {
      part.copyInto(all, at)
      at += part.size
    }
    return all
  }

  override fun writeFile(path: String, bytes: ByteArray) {
    if (path.startsWith("/dev/")) return put(path, "wb", bytes)
    val part = "$path.part"
    put(part, "wb", bytes)
    if (rename(part, path) != 0) fail("$path: ${problem()}")
  }

  override fun appendFile(path: String, bytes: ByteArray) = put(path, "ab", bytes)

  private fun put(path: String, mode: String, bytes: ByteArray) {
    val file = fopen(path, mode) ?: fail("$path: ${problem()}")
    val written =
      if (bytes.isEmpty()) 0
      else
        bytes.usePinned { fwrite(it.addressOf(0), 1.convert(), bytes.size.convert(), file) }.toInt()
    if (fclose(file) != 0 || written != bytes.size) fail("$path: ${problem()}")
  }

  private fun problem(): String = strerror(errno)?.toKString() ?: "error $errno"

  override fun shell(command: String, input: ByteArray?): Pair<ByteArray, Int> {
    if (input == null) return run(command)
    // popen goes one way only, so what the command reads waits in a file.
    val template = "/tmp/rctools.XXXXXX".encodeToByteArray() + 0
    val descriptor = template.usePinned { mkstemp(it.addressOf(0)) }
    if (descriptor < 0) fail("a temporary file: ${problem()}")
    val path = template.toKString()
    try {
      write(descriptor, input)
      close(descriptor)
      return run("{ $command\n} < $path")
    } finally {
      unlink(path)
    }
  }

  private fun run(command: String): Pair<ByteArray, Int> {
    val pipe = popen(command, "r") ?: fail("cannot run $command")
    val output = pipe.readToEnd()
    return output to exitStatus(pclose(pipe))
  }

  /** Of a wait status: the exit status in the second byte, or the signal in the first. */
  private fun exitStatus(status: Int): Int =
    if (status and 0x7f != 0) 128 + (status and 0x7f) else (status shr 8) and 0xff

  override fun start(command: String): Running {
    val pipe = popen(command, "r") ?: fail("cannot run $command")
    return object : Running {
      override fun read() = read(fileno(pipe), command)

      override fun stop() = exitStatus(pclose(pipe))
    }
  }

  override val environment: Map<String, String>
    // The targets have no list of it in common but the command that prints it.
    get() =
      run("env -0")
        .first
        .decodeToString()
        .split('\u0000')
        .filter { '=' in it }
        .associate {
          it.substringBefore('=') to it.substringAfter('=')
        }
}

internal actual fun decimals(value: Double, conversion: Char, places: Int): String = memScoped {
  val size = 340 + places
  val buffer = allocArray<ByteVar>(size)
  snprintf(buffer, size.convert(), "%.$places$conversion", value)
  buffer.toKString()
}

@OptIn(ExperimentalNativeApi::class)
fun main(args: Array<String>): Unit =
  exitProcess(run(Platform.programName ?: "rctools", args.toList(), SystemIo))
