package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.State
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.graphics.ImageBitmap
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.common.RcRenderJournal
import ee.schimke.composeai.rccreation.common.RemoteDocumentWriter
import ee.schimke.composeai.rccreation.compose.capture.ComposeUiCapturePlatform
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.RemoteDocumentSession
import ee.schimke.composeai.rccreation.compose.capture.RemoteImageBitmap as remoteBitmapOfPng
import ee.schimke.composeai.rccreation.compose.capture.RemotePngImage
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteImage
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.LocalKeyedComponentIds
import ee.schimke.composeai.rccreation.compose.state.RemoteImageBitmap
import ee.schimke.composeai.rccreation.compose.state.rs
import java.lang.management.ManagementFactory
import java.lang.ref.WeakReference
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.seconds
import kotlin.time.TimeSource

private const val DOCUMENT_WIDTH = 400
private const val DOCUMENT_HEIGHT = 800
private const val DENSITY_DPI = 160
private const val PICTURE_SIZE = 8
private const val PICTURE_BYTES = 1_000_000
private const val TINY_PICTURE_BYTES = 100

/** Fits where a picture's bytes are free, but not with an eighth of it to spare. */
private const val PART_THAT_FITS_BYTES = 900_000
private const val FEW_PARTS = 2
private const val MANY_PARTS = 100
private const val SHALLOW = 2
private const val DEEP = 20
private const val MANY_RENDERS = 1000

/** Kept once and referred to, not copied into the part around it. */
private const val LARGE_TEXT_LENGTH = 11_000

/** The least that one object takes on a 64-bit JVM. */
private const val OBJECT_BYTES = 16

/** Not one of the tables that the writer, the state and the canvas have. */
private const val OWN_TABLE = 1000

/** Far longer than a collection of this small heap, so only a held object reaches it. */
private val COLLECTION_DEADLINE = 10.seconds

/**
 * Showing a picture in more places, or deeper, does not copy its bytes again. Counted in bytes
 * allocated by this thread, which does all the work, so neither time nor garbage collection
 * matters.
 */
val RemoteDocumentSessionBitmapMemoryTest by
  testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    for (source in SharedPicture.entries) {
      for (copies in listOf(false, true)) {
        val session = if (copies) "a copying session" else "a session"
        test(
          "$session copies ${source.title} no more often for $MANY_PARTS parts than for $FEW_PARTS",
        ) {
          // Loads the classes, which would count for whichever measurement came first.
          allocated(source, copies, parts = FEW_PARTS, pictureBytes = TINY_PICTURE_BYTES)

          val few = allocatedForPicture(source, copies, parts = FEW_PARTS)
          val many = allocatedForPicture(source, copies, parts = MANY_PARTS)

          val moreInFirst = many.firstRender - few.firstRender
          val moreInLater = many.laterRender - few.laterRender
          assertTrue(moreInFirst < PICTURE_BYTES, "$moreInFirst more bytes in the first render")
          assertTrue(moreInLater < PICTURE_BYTES, "$moreInLater more bytes in a later render")
        }
      }
    }

    test("a copying session copies a picture no more often $DEEP levels deep than $SHALLOW") {
      fun allocatedAt(depth: Int) =
        allocatedForPicture(SharedPicture.Bitmap, copies = true, parts = 1, depth = depth)
      allocatedAt(SHALLOW)

      val shallow = allocatedAt(SHALLOW)
      val deep = allocatedAt(DEEP)

      val moreInFirst = deep.firstRender - shallow.firstRender
      val moreInLater = deep.laterRender - shallow.laterRender
      assertTrue(moreInFirst < PICTURE_BYTES, "$moreInFirst more bytes in the first render")
      assertTrue(moreInLater < PICTURE_BYTES, "$moreInLater more bytes in a later render")
    }

    test("a picture beside a changed text is copied no more often than it is rendered") {
      fun laterRender(copies: Boolean) =
        allocatedForPicture(SharedPicture.Bitmap, copies, parts = 1).laterRender
      laterRender(copies = true)

      val more = laterRender(copies = true) - laterRender(copies = false)

      // One more copy would be a whole picture.
      assertTrue(more < PICTURE_BYTES / 2, "$more more bytes")
    }

    test("copying a part made of $MANY_PARTS large parts makes room for all of it at once") {
      allocatedToCopy(texts = 1, textLength = 1)

      val allocated = allocatedToCopy(texts = MANY_PARTS, textLength = LARGE_TEXT_LENGTH)

      // A buffer that grows step by step allocates more than twice the bytes of the part.
      val partBytes = MANY_PARTS * LARGE_TEXT_LENGTH
      assertTrue(allocated < 2 * partBytes, "$allocated bytes for a part of $partBytes")
    }

    test("a part that fits in the room there is takes no more") {
      val nothing = ByteArray(0)
      val partThatFits = ByteArray(PART_THAT_FITS_BYTES)
      val partSize =
        with(RemoteDocumentWriter(DOCUMENT_WIDTH, DOCUMENT_HEIGHT)) {
          val start = partMark
          writePart(partThatFits, nothing)
          partMark - start
        }
      val writer = RemoteDocumentWriter(DOCUMENT_WIDTH, DOCUMENT_HEIGHT)
      writer.writePart(ByteArray(PICTURE_BYTES), nothing)
      // The one byte that does not fit doubles the room: almost a picture's bytes are free now.
      writer.writePart(ByteArray(1), nothing)

      val allocated = allocatedBytes {
        writer.reservePart(partSize)
        writer.writePart(partThatFits, nothing)
      }

      assertTrue(allocated < PICTURE_BYTES, "$allocated bytes")
    }

    test("room for less than nothing is refused") {
      val writer = RemoteDocumentWriter(DOCUMENT_WIDTH, DOCUMENT_HEIGHT)

      assertFailsWith<IllegalArgumentException> { writer.reservePart(-1) }
    }

    test("a session does not keep a document it has written") {
      ManualRecomposer().use { composer ->
        val session =
          RemoteDocumentSession(
            creationDisplayInfo =
              RemoteCreationDisplayInfo(DOCUMENT_WIDTH, DOCUMENT_HEIGHT, DENSITY_DPI),
            parent = composer.recomposer,
          )
        try {
          session.reuseUnchangedComponents = true
          session.setContent {
            CompositionLocalProvider(LocalKeyedComponentIds provides true) {
              RemoteText("text".rs)
            }
          }
          composer.settle()

          val document =
            WeakReference(session.render(RemoteDocumentWriter(DOCUMENT_WIDTH, DOCUMENT_HEIGHT)))

          assertTrue(document.isCollected(), "The document is still held")
        } finally {
          session.dispose()
        }
      }
    }

    test("a render that fails before it starts keeps nothing of its document") {
      ManualRecomposer().use { composer ->
        val session =
          RemoteDocumentSession(
            creationDisplayInfo =
              RemoteCreationDisplayInfo(DOCUMENT_WIDTH, DOCUMENT_HEIGHT, DENSITY_DPI),
            parent = composer.recomposer,
          )
        val readOnly = Snapshot.takeSnapshot()
        fun failedDocument(): WeakReference<RemoteDocumentWriter> {
          val writer = RemoteDocumentWriter(DOCUMENT_WIDTH, DOCUMENT_HEIGHT)
          // A render needs a snapshot that it can write to, which a read-only one does not give.
          assertFailsWith<IllegalStateException> { readOnly.enter { session.render(writer) } }
          return WeakReference(writer)
        }
        try {
          session.reuseUnchangedComponents = true
          session.setContent { RemoteText("text".rs) }
          composer.settle()

          val document = failedDocument()

          assertTrue(document.isCollected(), "The document is still held")
        } finally {
          readOnly.dispose()
          session.dispose()
        }
      }
    }

    test("a journal answers for a table of any number, also after it released its owners") {
      val journal = RcRenderJournal()
      val idInTable = 42

      for (render in 1..2) {
        journal.register(OwnerOf(idInTable), OWN_TABLE)
        assertEquals(idInTable, journal.currentValue(OWN_TABLE, key = null), "render $render")

        journal.releaseOwners()
        assertFailsWith<IllegalStateException> { journal.currentValue(OWN_TABLE, key = null) }
      }
    }

    test("a journal kept for the next render makes no object for each table again") {
      val owner = OwnerOf(heldValue = null)
      val tables =
        (RcRenderJournal.WRITER_NEXT_DATA_ID..RcRenderJournal.CANVAS_PAINT_FLAGS)
          .toList()
          .toIntArray()
      val journal = RcRenderJournal()
      journal.register(owner, *tables)

      val allocated = allocatedBytes {
        repeat(MANY_RENDERS) {
          journal.releaseOwners()
          journal.register(owner, *tables)
        }
      }

      assertTrue(allocated < MANY_RENDERS * tables.size * OBJECT_BYTES, "$allocated bytes")
    }

    test("a writer copies a picture once, into the document") {
      val png = ByteArray(PICTURE_BYTES)
      val writer = RemoteDocumentWriter(DOCUMENT_WIDTH, DOCUMENT_HEIGHT)

      val allocated = allocatedBytes { writer.addBitmapPng(png, PICTURE_SIZE, PICTURE_SIZE) }

      assertTrue(allocated < 2 * PICTURE_BYTES, "$allocated bytes")
    }

    test("a writer does not copy a picture it has already written") {
      val png = ByteArray(PICTURE_BYTES)
      val writer = RemoteDocumentWriter(DOCUMENT_WIDTH, DOCUMENT_HEIGHT)
      writer.addBitmapPng(png, PICTURE_SIZE, PICTURE_SIZE)

      val allocated = allocatedBytes {
        repeat(MANY_PARTS) { writer.addBitmapPng(png, PICTURE_SIZE, PICTURE_SIZE) }
      }

      assertTrue(allocated < PICTURE_BYTES, "$allocated bytes")
    }
  }

/** Whether garbage collection clears this reference: it gets [COLLECTION_DEADLINE] to do so. */
private fun WeakReference<*>.isCollected(): Boolean {
  val collectors = ManagementFactory.getGarbageCollectorMXBeans()
  val collectionsBefore = collectors.sumOf { it.collectionCount }
  val start = TimeSource.Monotonic.markNow()
  while (get() != null && start.elapsedNow() < COLLECTION_DEADLINE) System.gc()
  check(get() == null || collectors.sumOf { it.collectionCount } > collectionsBefore) {
    "This JVM collected no garbage"
  }
  return get() == null
}

private class OwnerOf(private val heldValue: Any?) : RcRenderJournal.Owner {
  override fun current(table: Int, key: Any?): Any? = heldValue

  override fun apply(table: Int, key: Any?, value: Any?) = Unit
}

private enum class SharedPicture(val title: String) {
  Bitmap("an ImageBitmap"),
  OnePng("one RemotePngImage"),
  PngOfEachPart("a RemotePngImage made in each part");

  /** What a part shows, given the picture's file. To be called once for all parts. */
  fun remoteBitmaps(png: ByteArray): @Composable () -> RemoteImageBitmap {
    val bitmap = ImageBitmap(PICTURE_SIZE, PICTURE_SIZE)
    val sharedPng = RemotePngImage(png, PICTURE_SIZE, PICTURE_SIZE)
    return {
      when (this) {
        Bitmap -> RemoteImageBitmap(bitmap)
        OnePng -> remoteBitmapOfPng(sharedPng)
        PngOfEachPart -> remoteBitmapOfPng(RemotePngImage(png, PICTURE_SIZE, PICTURE_SIZE))
      }
    }
  }
}

private class Allocated(val firstRender: Long, val laterRender: Long)

/** What the picture's bytes cost: the same document with a tiny picture is subtracted. */
private fun allocatedForPicture(
  source: SharedPicture,
  copies: Boolean,
  parts: Int,
  depth: Int = 1,
): Allocated {
  val withPicture = allocated(source, copies, parts, PICTURE_BYTES, depth)
  val withTinyPicture = allocated(source, copies, parts, TINY_PICTURE_BYTES, depth)
  return Allocated(
    firstRender = withPicture.firstRender - withTinyPicture.firstRender,
    laterRender = withPicture.laterRender - withTinyPicture.laterRender,
  )
}

/** [content] in [levels] more components, one in another, each with the [label]. */
@Composable
private fun Nested(levels: Int, label: State<String>, content: @Composable () -> Unit) {
  if (levels == 0) return content()

  RemoteColumn {
    RemoteText(label.value.rs)
    Nested(levels - 1, label, content)
  }
}

/**
 * Composes and renders [parts] components that show one picture, [depth] levels deep, then changes
 * and renders all.
 */
private fun allocated(
  source: SharedPicture,
  copies: Boolean,
  parts: Int,
  pictureBytes: Int,
  depth: Int = 1,
): Allocated =
  ManualRecomposer().use { composer ->
    val png = ByteArray(pictureBytes)
    val remoteBitmap = source.remoteBitmaps(png)
    val label = mutableStateOf("one")
    val session =
      RemoteDocumentSession(
        creationDisplayInfo =
          RemoteCreationDisplayInfo(DOCUMENT_WIDTH, DOCUMENT_HEIGHT, DENSITY_DPI),
        parent = composer.recomposer,
        platform = ComposeUiCapturePlatform { png },
      )
    session.reuseUnchangedComponents = copies
    fun render() {
      composer.settle()
      session.render(RemoteDocumentWriter(DOCUMENT_WIDTH, DOCUMENT_HEIGHT))
    }

    try {
      val firstRender = allocatedBytes {
        session.setContent {
          CompositionLocalProvider(LocalKeyedComponentIds provides true) {
            RemoteColumn {
              repeat(parts) { part ->
                key(part) {
                  RemoteColumn {
                    RemoteText(label.value.rs)
                    Nested(depth - 1, label) {
                      RemoteImage(bitmap = remoteBitmap(), contentDescription = null)
                    }
                  }
                }
              }
            }
          }
        }
        render()
      }
      val laterRender = allocatedBytes {
        Snapshot.withMutableSnapshot { label.value = "two" }
        render()
      }
      Allocated(firstRender, laterRender)
    } finally {
      session.dispose()
    }
  }

/**
 * What a render allocates to copy a part with [texts], when only a text beside the part changed.
 */
private fun allocatedToCopy(texts: Int, textLength: Int): Long =
  ManualRecomposer().use { composer ->
    val label = mutableStateOf("one")
    val largeText = "x".repeat(textLength)
    val session =
      RemoteDocumentSession(
        creationDisplayInfo =
          RemoteCreationDisplayInfo(DOCUMENT_WIDTH, DOCUMENT_HEIGHT, DENSITY_DPI),
        parent = composer.recomposer,
      )
    session.reuseUnchangedComponents = true
    fun render() = session.render(RemoteDocumentWriter(DOCUMENT_WIDTH, DOCUMENT_HEIGHT))

    try {
      session.setContent {
        CompositionLocalProvider(LocalKeyedComponentIds provides true) {
          RemoteColumn {
            RemoteText(label.value.rs)
            key("part") {
              RemoteColumn { repeat(texts) { key(it) { RemoteText("$it$largeText".rs) } } }
            }
          }
        }
      }
      composer.settle()
      render()
      Snapshot.withMutableSnapshot { label.value = "two" }
      composer.settle()

      allocatedBytes { render() }
    } finally {
      session.dispose()
    }
  }

private fun allocatedBytes(work: () -> Unit): Long {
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
