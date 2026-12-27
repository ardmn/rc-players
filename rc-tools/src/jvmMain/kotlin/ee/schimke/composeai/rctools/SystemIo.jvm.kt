package ee.schimke.composeai.rctools

import java.io.File
import java.io.IOException
import java.math.BigDecimal
import java.math.MathContext
import java.math.RoundingMode
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import kotlin.system.exitProcess

internal actual object SystemIo : Io {
  override val terminal: Boolean
    get() = System.console() != null

  override fun read(): ByteArray? {
    val buffer = ByteArray(1 shl 16)
    val count = System.`in`.read(buffer)
    return if (count < 0) null else buffer.copyOf(count)
  }

  override fun write(bytes: ByteArray) {
    System.out.write(bytes)
    System.out.flush()
  }

  override fun error(text: String) = System.err.print(text)

  override fun readFile(path: String): ByteArray? =
    try {
      File(path).readBytes()
    } catch (e: IOException) {
      null
    }

  override fun writeFile(path: String, bytes: ByteArray) =
    writing(path) {
      if (path.startsWith("/dev/")) return@writing File(path).writeBytes(bytes)
      val part = File("$path.part")
      part.writeBytes(bytes)
      Files.move(part.toPath(), File(path).toPath(), StandardCopyOption.REPLACE_EXISTING)
    }

  override fun appendFile(path: String, bytes: ByteArray) =
    writing(path) { File(path).appendBytes(bytes) }

  private fun writing(path: String, block: () -> Unit) {
    try {
      block()
    } catch (e: IOException) {
      fail("$path: ${e.message}")
    }
  }

  override fun start(command: String): Running {
    val process =
      ProcessBuilder("sh", "-c", command)
        .redirectInput(ProcessBuilder.Redirect.INHERIT)
        .redirectError(ProcessBuilder.Redirect.INHERIT)
        .start()
    return object : Running {
      override fun read(): ByteArray? {
        val buffer = ByteArray(1 shl 16)
        val count = process.inputStream.read(buffer)
        return if (count < 0) null else buffer.copyOf(count)
      }

      override fun stop(): Int {
        process.inputStream.close()
        return process.waitFor()
      }
    }
  }

  override fun feed(command: String): Fed {
    val process =
      ProcessBuilder("sh", "-c", command)
        .redirectOutput(ProcessBuilder.Redirect.INHERIT)
        .redirectError(ProcessBuilder.Redirect.INHERIT)
        .start()
    return object : Fed {
      override fun write(bytes: ByteArray) {
        // A command that does not read all of it closes its end first.
        runCatching {
          process.outputStream.write(bytes)
          process.outputStream.flush()
        }
      }

      override fun stop(): Int {
        runCatching { process.outputStream.close() }
        return process.waitFor()
      }
    }
  }

  override fun shell(command: String): Pair<ByteArray, Int> {
    val process =
      ProcessBuilder("sh", "-c", command).redirectError(ProcessBuilder.Redirect.INHERIT).start()
    process.outputStream.close()
    val output = process.inputStream.readBytes()
    return output to process.waitFor()
  }

  override val environment: Map<String, String>
    get() = System.getenv()
}

internal actual fun decimals(value: Double, conversion: Char, places: Int): String {
  val negative = value < 0 || 1 / value < 0
  val exact = BigDecimal(value).abs()
  val text =
    if (conversion == 'f') exact.setScale(places, RoundingMode.HALF_EVEN).toPlainString()
    else {
      val rounded = exact.round(MathContext(places + 1, RoundingMode.HALF_EVEN))
      val digits = rounded.unscaledValue().toString().padEnd(places + 1, '0')
      val exponent = if (rounded.signum() == 0) 0 else rounded.precision() - rounded.scale() - 1
      val point = if (places == 0) "" else "." + digits.substring(1, places + 1)
      val sign = if (exponent < 0) "-" else "+"
      "${digits[0]}${point}e$sign${kotlin.math.abs(exponent).toString().padStart(2, '0')}"
    }
  return if (negative) "-$text" else text
}

/** The tools on the JVM, called by name: `java -cp … SystemIo_jvmKt rccat card.rc`. */
fun main(args: Array<String>): Unit = exitProcess(run("rctools", args.toList(), SystemIo))
