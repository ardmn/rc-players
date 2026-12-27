package ee.schimke.composeai.rccreation.bridge

import java.lang.management.ManagementFactory

internal const val PICTURE_SIZE = 8
internal const val PICTURE_BYTES = 1_000_000

/** What [work] allocates, all of it on the calling thread. */
internal fun allocatedBytes(work: () -> Unit): Long {
  val threads = ManagementFactory.getThreadMXBean() as com.sun.management.ThreadMXBean
  val thread = @Suppress("DEPRECATION") Thread.currentThread().id
  fun allocated() =
    threads.getThreadAllocatedBytes(thread).also {
      check(it >= 0) { "This JVM does not count allocated bytes" }
    }
  val before = allocated()
  work()
  return allocated() - before
}
