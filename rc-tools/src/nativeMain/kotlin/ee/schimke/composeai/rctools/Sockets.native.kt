@file:OptIn(ExperimentalForeignApi::class)

package ee.schimke.composeai.rctools

import io.ktor.util.logging.LogLevel
import io.ktor.util.logging.Logger
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.alloc
import kotlinx.cinterop.convert
import kotlinx.cinterop.memScoped
import kotlinx.cinterop.ptr
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.IO
import platform.posix.SIGINT
import platform.posix.SIGTERM
import platform.posix.SIG_DFL
import platform.posix.S_IFMT
import platform.posix.S_IFSOCK
import platform.posix.signal
import platform.posix.stat
import platform.posix.unlink

internal actual val blocking: CoroutineDispatcher = Dispatchers.IO

internal actual val quiet: Logger = Quiet

private object Quiet : Logger {
  override val level: LogLevel = LogLevel.ERROR

  override fun error(message: String) {}

  override fun error(message: String, cause: Throwable) {}

  override fun warn(message: String) {}

  override fun warn(message: String, cause: Throwable) {}

  override fun info(message: String) {}

  override fun info(message: String, cause: Throwable) {}

  override fun debug(message: String) {}

  override fun debug(message: String, cause: Throwable) {}

  override fun trace(message: String) {}

  override fun trace(message: String, cause: Throwable) {}
}

internal actual fun letSignalsStop() {
  signal(SIGINT, SIG_DFL)
  signal(SIGTERM, SIG_DFL)
}

internal actual fun removeSocket(path: String): Unit = memScoped {
  val status = alloc<stat>()
  if (
    stat(path, status.ptr) == 0 &&
      status.st_mode.toInt() and S_IFMT.convert<Int>() == S_IFSOCK.convert<Int>()
  ) {
    unlink(path)
  }
}
