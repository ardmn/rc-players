package ee.schimke.composeai.rctools

import de.infix.testBalloon.framework.core.testSuite
import java.net.StandardProtocolFamily
import java.net.UnixDomainSocketAddress
import java.nio.channels.ServerSocketChannel
import java.nio.file.Files
import java.nio.file.LinkOption
import java.nio.file.Path
import kotlin.io.path.createTempDirectory
import kotlin.test.assertEquals

/** Whether what [make] puts at a path is still there after [removeSocket]. */
private fun survives(make: (Path) -> Unit): Boolean {
  val directory = createTempDirectory("rctools")
  val path = directory.resolve("s")
  try {
    make(path)
    removeSocket(path.toString())
    return Files.exists(path, LinkOption.NOFOLLOW_LINKS)
  } finally {
    Files.deleteIfExists(path)
    Files.delete(directory)
  }
}

val SocketsTest by testSuite {
  test("a socket that was left behind is removed") {
    val kept = survives { path ->
      ServerSocketChannel.open(StandardProtocolFamily.UNIX).use {
        it.bind(UnixDomainSocketAddress.of(path))
      }
    }
    assertEquals(false, kept)
  }

  test("a named pipe is not a socket") {
    val kept = survives { assertEquals(0, ProcessBuilder("mkfifo", "$it").start().waitFor()) }
    assertEquals(true, kept)
  }

  test("a file is not a socket") { assertEquals(true, survives { Files.createFile(it) }) }
}
