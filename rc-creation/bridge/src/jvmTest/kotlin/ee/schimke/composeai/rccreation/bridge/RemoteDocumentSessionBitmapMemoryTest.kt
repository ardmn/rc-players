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
import ee.schimke.composeai.rccreation.compose.capture.ComposeUiCapturePlatform
import ee.schimke.composeai.rccreation.compose.capture.RemoteDocumentSession
import ee.schimke.composeai.rccreation.compose.capture.RemoteImageBitmap as remoteBitmapOfPng
import ee.schimke.composeai.rccreation.compose.capture.RemotePngImage
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteImage
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.LocalKeyedComponentIds
import ee.schimke.composeai.rccreation.compose.state.RemoteImageBitmap
import ee.schimke.composeai.rccreation.compose.state.rs
import kotlin.test.assertTrue

private const val TINY_PICTURE_BYTES = 100
private const val FEW_PARTS = 2
private const val MANY_PARTS = 100
private const val SHALLOW = 2
private const val DEEP = 20

/** Kept once and referred to, not copied into the part around it. */
private const val LARGE_TEXT_LENGTH = 11_000

/**
 * Showing a picture in more places, or deeper, does not copy its bytes again. Counted in bytes
 * allocated by this thread, which does all the work, so neither time nor garbage collection
 * matters.
 */
val RemoteDocumentSessionBitmapMemoryTest by
  testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    for (source in SharedPicture.entries) {
      for (kind in SessionKind.entries) {
        test(
          "${kind.title} copies ${source.title} no more often for $MANY_PARTS parts than for $FEW_PARTS",
        ) {
          // Loads the classes, which would count for whichever measurement came first.
          allocated(source, kind.copies, parts = FEW_PARTS, pictureBytes = TINY_PICTURE_BYTES)

          val few = allocatedForPicture(source, kind.copies, parts = FEW_PARTS)
          val many = allocatedForPicture(source, kind.copies, parts = MANY_PARTS)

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
        creationDisplayInfo = sessionDisplay,
        parent = composer.recomposer,
        platform = ComposeUiCapturePlatform { png },
      )
    session.reuseUnchangedComponents = copies
    fun render() {
      composer.settle()
      session.render(newDocumentWriter())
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
        creationDisplayInfo = sessionDisplay,
        parent = composer.recomposer,
      )
    session.reuseUnchangedComponents = true
    fun render() = session.render(newDocumentWriter())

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
