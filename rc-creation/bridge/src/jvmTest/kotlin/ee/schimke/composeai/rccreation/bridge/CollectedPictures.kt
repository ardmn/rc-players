package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.MutableState
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.neverEqualPolicy
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.graphics.ImageBitmap
import ee.schimke.composeai.rccreation.compose.capture.ComposeUiCapturePlatform
import ee.schimke.composeai.rccreation.compose.capture.RemoteCapturePlatform
import java.lang.management.ManagementFactory
import java.lang.ref.WeakReference
import kotlin.time.Duration.Companion.seconds
import kotlin.time.TimeSource

/** Far longer than a collection of this small heap, so only a held object reaches it. */
private val COLLECTION_DEADLINE = 10.seconds

/** More writes than a state has older records, which keep earlier values. */
private const val WRITES_OVER_OLD_RECORDS = 3

private const val SMALL_PNG_BYTES = 4

/** Whether garbage collection clears this reference: it gets [COLLECTION_DEADLINE] to do so. */
internal fun WeakReference<*>.isCollected(): Boolean {
  val collectors = ManagementFactory.getGarbageCollectorMXBeans()
  val collectionsBefore = collectors.sumOf { it.collectionCount }
  val start = TimeSource.Monotonic.markNow()
  while (get() != null && start.elapsedNow() < COLLECTION_DEADLINE) System.gc()
  check(get() == null || collectors.sumOf { it.collectionCount } > collectionsBefore) {
    "This JVM collected no garbage"
  }
  return get() == null
}

/** Returns after a collection, which has cleared every weak reference to an unused object. */
internal fun collectGarbage() {
  check(WeakReference(Any()).isCollected()) { "A new object was not collected" }
}

internal data class ImageSize(val width: Int, val height: Int)

internal val photoSize = ImageSize(photo.width, photo.height)

/** An encoder that holds no image: a picture's file and its count of calls go by its size. */
internal class SizeEncoder(
  private val pngBytes: Int = SMALL_PNG_BYTES,
  private val returnsNull: Boolean = false,
) {
  val calls = mutableMapOf<ImageSize, Int>()
  var broken = false

  val platform: RemoteCapturePlatform =
    ComposeUiCapturePlatform(
      encodePng = { bitmap ->
        val size = ImageSize(bitmap.width, bitmap.height)
        calls[size] = (calls[size] ?: 0) + 1
        if (broken) throw EncoderFailure()
        if (returnsNull) null else pngOf(size)
      },
    )

  /** The picture a document holds for an image of [size]. */
  fun pictureOf(size: ImageSize) = EmbeddedPicture(size.width, size.height, pngOf(size).toList())

  private fun pngOf(size: ImageSize) =
    ByteArray(pngBytes) { index -> (size.width + size.height + index).toByte() }
}

/** The app's state of the image on screen. */
internal fun shownImage(): MutableState<ImageBitmap?> = mutableStateOf(null, neverEqualPolicy())

internal fun MutableState<ImageBitmap?>.show(image: ImageBitmap) = Snapshot.withMutableSnapshot {
  value = image
}

/** Shows a new image of [size], which only this state holds. */
internal fun MutableState<ImageBitmap?>.showNew(
  size: ImageSize = photoSize,
): WeakReference<ImageBitmap> {
  val image = ImageBitmap(size.width, size.height)
  show(image)
  return WeakReference(image)
}

internal fun MutableState<ImageBitmap?>.hide() =
  repeat(WRITES_OVER_OLD_RECORDS) { Snapshot.withMutableSnapshot { value = null } }
