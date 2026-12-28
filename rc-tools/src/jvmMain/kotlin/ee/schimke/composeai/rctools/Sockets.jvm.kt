package ee.schimke.composeai.rctools

import java.nio.file.Files
import java.nio.file.LinkOption
import java.nio.file.Path
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import org.slf4j.Logger
import org.slf4j.helpers.NOPLogger

internal actual val blocking: CoroutineDispatcher = Dispatchers.IO

internal actual val quiet: Logger = NOPLogger.NOP_LOGGER

internal actual fun letSignalsStop() {}

internal actual fun removeSocket(path: String) {
  val file = Path.of(path)
  if (!Files.exists(file, LinkOption.NOFOLLOW_LINKS)) return
  // Java's own attributes say only "other", which a named pipe and a device are too.
  val mode = Files.getAttribute(file, "unix:mode", LinkOption.NOFOLLOW_LINKS) as Int
  if (mode and FILE_TYPE == SOCKET) Files.delete(file)
}

private const val FILE_TYPE = 0xF000
private const val SOCKET = 0xC000
