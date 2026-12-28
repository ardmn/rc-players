package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.neverEqualPolicy
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.graphics.ImageBitmap
import ee.schimke.composeai.rccreation.compose.capture.ComposeUiCapturePlatform
import ee.schimke.composeai.rccreation.compose.capture.RemoteCapturePlatform
import java.lang.management.ManagementFactory
import java.lang.ref.WeakReference
import kotlin.test.assertEquals
import kotlin.time.Duration.Companion.seconds
import kotlin.time.TimeSource

/** Far longer than a collection of this small heap, so only a held object reaches it. */
private val COLLECTION_DEADLINE = 10.seconds

private const val PNG_SIZE = 4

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

/**
 * Collects and renders until [references] are cleared. The JVM clears a weak reference before it
 * queues it, so one render after a collection can come too early.
 */
internal fun renderUntilCollected(references: Collection<WeakReference<*>>, render: () -> Unit) {
  val start = TimeSource.Monotonic.markNow()
  while (references.any { it.get() != null } && start.elapsedNow() < COLLECTION_DEADLINE) {
    System.gc()
    render()
    System.gc()
  }
  assertEquals(0, references.count { it.get() != null }, "still held")
}

/** Returns after a collection, which has cleared every weak reference to an unused object. */
internal fun collectGarbage() {
  check(WeakReference(Any()).isCollected()) { "A new object was not collected" }
}

internal data class ImageSize(val width: Int, val height: Int)

internal val photoSize = ImageSize(photo.width, photo.height)

/** An encoder that holds no image: a picture's file and its count of calls go by its size. */
internal class SizeEncoder(private val returnsNull: Boolean = false) {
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
    ByteArray(PNG_SIZE) { index -> (size.width + size.height + index).toByte() }
}

/** The app's image on screen. A plain field holds it, because a state keeps earlier values. */
internal class ShownImage {
  /** Tells the composition that [image] changed. */
  private val imageChanged = mutableStateOf(Unit, neverEqualPolicy())
  private var image: ImageBitmap? = null

  val onScreen: ImageBitmap?
    get() {
      imageChanged.value
      return image
    }

  fun show(image: ImageBitmap) = change(image)

  /** Shows a new image of [size], which only this holder keeps. */
  fun showNew(size: ImageSize = photoSize): WeakReference<ImageBitmap> {
    val image = ImageBitmap(size.width, size.height)
    show(image)
    return WeakReference(image)
  }

  fun hide() = change(null)

  private fun change(next: ImageBitmap?) = Snapshot.withMutableSnapshot {
    image = next
    imageChanged.value = Unit
  }
}

/** An image of a host's own platform, which compares images by what they show. */
internal class EqualBySizeImage(pixels: ImageBitmap) : ImageBitmap by pixels {
  override fun equals(other: Any?) =
    other is EqualBySizeImage && other.width == width && other.height == height

  override fun hashCode() = (width to height).hashCode()
}

internal fun newEqualBySize(size: ImageSize = photoSize) =
  EqualBySizeImage(ImageBitmap(size.width, size.height))

/** Shows a new [EqualBySizeImage], which only the app's holder keeps. */
internal fun ShownImage.showNewEqualBySize(size: ImageSize = photoSize) = show(newEqualBySize(size))
