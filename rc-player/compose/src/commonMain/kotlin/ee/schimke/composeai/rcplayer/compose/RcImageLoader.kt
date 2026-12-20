package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.graphics.ImageBitmap
import coil3.Image
import coil3.ImageLoader
import coil3.PlatformContext
import coil3.SingletonImageLoader
import coil3.Uri
import coil3.compose.LocalPlatformContext
import coil3.fetch.Fetcher
import coil3.network.ktor3.KtorNetworkFetcherFactory
import coil3.request.ImageRequest
import coil3.request.SuccessResult
import coil3.size.Precision
import coil3.size.Size
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.runtime.RcLinkedDocument
import ee.schimke.composeai.rcplayer.runtime.RcLinkedNode
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import io.ktor.client.HttpClient
import kotlinx.coroutines.launch

/**
 * Host image loading for URL and file [RcBitmapData] payloads. The player supplies the original
 * operation, including its id, dimensions, encoding and bytes. Coil loads images by default;
 * overrides own fetching, decoding, caching and access policy. [load] must not block the Compose
 * dispatcher. Return null for an unavailable image, and handle recoverable loading errors in the
 * host.
 *
 * Requests run once per bitmap and loader instance. Replacing the document or loader, or removing
 * the player, cancels outstanding requests. An image the host already holds ([cached]) is drawn on
 * the player's first frame; any other is blank until loaded, and completion updates layout and
 * canvas drawing. A replaced document keeps drawing the previous document's image for the same id
 * until the new one loads, so a changed picture swaps rather than blinking; one that loads as null
 * is cleared. Inline images continue to use the player's decoder.
 */
public fun interface RcImageLoader {
  public suspend fun load(bitmap: RcBitmapData): ImageBitmap?

  /**
   * [bitmap]'s image when the host holds it already (a memory cache hit), else null. Called during
   * composition, so it must not suspend, block or do I/O. A non-null result is drawn on the first
   * frame and [load] is not called for that bitmap.
   */
  public fun cached(bitmap: RcBitmapData): ImageBitmap? = null

  public companion object {
    /** Use the app's Coil singleton loader, resolved in the player's composition. */
    public val Default: RcImageLoader = CoilDefault

    /** Disable external image loading. Inline images still use the player's decoder. */
    public val Empty: RcImageLoader = RcImageLoader { null }
  }
}

/**
 * Image loader inherited by players in this composition; may also be passed to [RcComposePlayer].
 */
public val LocalRcImageLoader: androidx.compose.runtime.ProvidableCompositionLocal<RcImageLoader> =
  compositionLocalOf {
    RcImageLoader.Default
  }

private object CoilDefault : RcImageLoader {
  override suspend fun load(bitmap: RcBitmapData): ImageBitmap? = null
}

/** Uses Coil's singleton, including the app's cache, fetchers and request configuration. */
@Composable
public fun rememberCoilRcImageLoader(): RcImageLoader {
  val context = LocalPlatformContext.current
  return remember(context) { coilRcImageLoader(context, SingletonImageLoader.get(context)) }
}

/**
 * Uses [imageLoader] instead of Coil's singleton: an app that keeps a separate loader for remote
 * documents (its own cache, interceptors or access policy) passes it here or through
 * [LocalRcImageLoader].
 */
@Composable
public fun rememberCoilRcImageLoader(imageLoader: ImageLoader): RcImageLoader {
  val context = LocalPlatformContext.current
  return remember(context, imageLoader) { coilRcImageLoader(context, imageLoader) }
}

/**
 * Coil's singleton (its cache, decoders and interceptors) with a document's remote images fetched
 * through [httpClient], the app's own Ktor client: its OkHttp, proxy, certificate pinning, timeouts
 * or headers. Without it, coil-network-ktor3 uses the engine the player declares for the platform
 * (OkHttp on Android and the JVM, Darwin on Apple, fetch on Wasm).
 */
@Composable
public fun rememberCoilRcImageLoader(httpClient: HttpClient): RcImageLoader {
  val context = LocalPlatformContext.current
  return remember(context, httpClient) {
    // The singleton exactly as the app built it (cache, interceptors, decoders); only the player's
    // own requests are fetched by the injected client, set per request.
    coilRcImageLoader(
      context,
      SingletonImageLoader.get(context),
      KtorNetworkFetcherFactory(httpClient),
    )
  }
}

private fun coilRcImageLoader(
  context: PlatformContext,
  coil: ImageLoader,
  fetcher: Fetcher.Factory<Uri>? = null,
): RcImageLoader = RcImageLoader { bitmap ->
  val source = bitmap.data.decodeToString()
  if (source.isBlank()) return@RcImageLoader null
  val isPlaceholder =
    bitmap.width <= 0 ||
      bitmap.height <= 0 ||
      (bitmap.width == 1 &&
        bitmap.height == 1 &&
        (bitmap.encoding == RcBitmapData.ENCODING_URL ||
          bitmap.encoding == RcBitmapData.ENCODING_FILE))
  val request =
    ImageRequest.Builder(context)
      .data(source)
      .apply {
        if (!isPlaceholder) {
          size(bitmap.width, bitmap.height)
          precision(Precision.INEXACT)
        } else {
          size(Size.ORIGINAL)
        }
        if (fetcher != null) fetcherFactory(fetcher, Uri::class)
      }
      .build()
  (coil.execute(request) as? SuccessResult)?.image?.toRcImageBitmap()
}

internal expect fun Image.toRcImageBitmap(): ImageBitmap

@Composable
internal fun rememberRcImages(
  document: RcDocument,
  linked: RcLinkedDocument,
  inlineImages: Map<Int, ImageBitmap>,
  /** [rcExternalBitmaps] of the document, when the caller has it already. */
  externalBitmaps: List<RcBitmapData>? = null,
  onLoaded: () -> Unit,
): MutableMap<Int, ImageBitmap> {
  val configured = LocalRcImageLoader.current
  val loader = if (configured === RcImageLoader.Default) rememberCoilRcImageLoader() else configured
  val notifyLoaded by rememberUpdatedState(onLoaded)
  val external =
    remember(document, linked, externalBitmaps) {
      externalBitmaps ?: rcExternalBitmaps(document, linked)
    }
  // The images the last document drew, kept as placeholders while a replacement loads.
  val previous = remember { arrayOf<Map<Int, ImageBitmap>>(emptyMap()) }
  // Images this loader actually supplied, by declaration without its id: an image the next
  // document names by the same URL is taken over loaded whatever id it now has (ids follow write
  // order, so one bitmap added early renumbers the rest). Only completed loads go in, never a
  // carried-over placeholder, and a new loader starts empty.
  val completed = remember(loader) { HashMap<RcBitmapData, ImageBitmap>() }
  val seeded =
    remember(document, loader) {
      val images = inlineImages.toMutableMap()
      val fromHost = HashSet<Int>()
      for (bitmap in external) {
        val key = bitmap.copy(imageId = 0)
        val cached = loader.cached(bitmap)?.also { completed[key] = it }
        val same = if (cached == null) completed[key] else null
        // Loaded already, by the host or for the last document: drawn now and not loaded again.
        if (cached != null || same != null) fromHost += bitmap.imageId
        (cached ?: same ?: previous[0][bitmap.imageId])?.let { images[bitmap.imageId] = it }
      }
      // Forget what this document no longer names.
      val named = external.mapTo(HashSet()) { it.copy(imageId = 0) }
      completed.keys.retainAll(named)
      SeededImages(images, fromHost)
    }
  val images = seeded.images
  SideEffect { previous[0] = images }
  LaunchedEffect(document, loader) {
    external
      .filter { it.imageId !in seeded.fromHost }
      .forEach { bitmap ->
        launch {
          val loaded = loader.load(bitmap)
          if (loaded != null) {
            completed[bitmap.copy(imageId = 0)] = loaded
            images[bitmap.imageId] = loaded
            notifyLoaded()
          } else if (images.remove(bitmap.imageId) != null) {
            // A carried-over image whose replacement is unavailable: don't keep drawing it.
            notifyLoaded()
          }
        }
      }
  }
  return images
}

/**
 * [loaded], with the bitmaps a host set by name ([RcNamedValue.Image]) in place of the document's.
 * Every draw reads an image id through [get], so whatever draws a bitmap draws the host's. Each
 * override is decoded once, again only when the host hands over new bytes; bytes that do not decode
 * leave the document's bitmap drawn.
 */
internal class RcHostImages(
  private val loaded: MutableMap<Int, ImageBitmap>,
  private val state: RcPlayerState,
) : MutableMap<Int, ImageBitmap> by loaded {
  private val decoded = HashMap<Int, Pair<ByteArray, ImageBitmap?>>()

  override fun get(key: Int): ImageBitmap? = hostImage(key) ?: loaded[key]

  override fun containsKey(key: Int): Boolean = hostImage(key) != null || loaded.containsKey(key)

  private fun hostImage(id: Int): ImageBitmap? {
    val bytes = state.imageOverride(id) ?: return null
    decoded[id]?.let { (from, image) -> if (from === bytes) return image }
    val image = runCatching { decodeRcEncodedImage(bytes) }.getOrNull()
    decoded[id] = bytes to image
    return image
  }
}

/** A document's first images, and the ids among them [RcImageLoader.cached] supplied. */
private class SeededImages(val images: MutableMap<Int, ImageBitmap>, val fromHost: Set<Int>)

/**
 * The URL and file bitmaps [document] declares, one per image id: its wire declarations, including
 * referenced definitions, and expanded macro bodies. Linked operations carry the remapped ids the
 * renderer uses.
 */
internal fun rcExternalBitmaps(document: RcDocument, linked: RcLinkedDocument): List<RcBitmapData> {
  val bitmaps = document.operations.filterIsInstance<RcBitmapData>().toMutableList()
  fun visit(node: RcLinkedNode) {
    when (node) {
      is RcLinkedNode.Operation -> (node.operation as? RcBitmapData)?.let(bitmaps::add)
      is RcLinkedNode.Container -> node.children.forEach(::visit)
    }
  }
  linked.operations.forEach(::visit)
  return bitmaps
    .filter {
      it.encoding == RcBitmapData.ENCODING_URL || it.encoding == RcBitmapData.ENCODING_FILE
    }
    .associateBy { it.imageId }
    .values
    .toList()
}
