package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.size
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertSame
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.jetbrains.skia.Bitmap

/**
 * [RcPreparation.Background] never prepares a document in composition: a document the cache already
 * holds plays on its first frame, and one it does not is prepared off the composition and drawn
 * when it is ready.
 */
val RcPreparationTest by testSuite {
  test("a document prepared ahead draws on the first frame without preparing again") {
    val cache = RcPreparedDocumentCache()
    val bytes = greenSquare()
    runBlocking { cache.prepare(bytes) }
    val scene =
      ImageComposeScene(width = 20, height = 20, density = Density(1f)) {
        CompositionLocalProvider(LocalRcPreparation provides RcPreparation.Background(cache)) {
          // Equal bytes, another array: the cache is keyed by content, not identity.
          RcComposePlayer(bytes.copyOf(), Modifier.size(20.dp))
        }
      }
    try {
      assertEquals(400, scene.render(0L).greenPixels())
      assertEquals(1, cache.prepared)
      assertEquals(0, cache.misses)
    } finally {
      scene.close()
    }
  }

  test("a document not yet prepared is prepared off the composition and then drawn") {
    val cache = RcPreparedDocumentCache()
    val bytes = greenSquare()
    // The background thread is held until the first frame has been checked, so the preparation
    // cannot finish inside that frame's render on a fast machine.
    val held = CountDownLatch(1)
    val executor = Executors.newSingleThreadExecutor()
    executor.execute { held.await() }
    val background = executor.asCoroutineDispatcher()
    val scene =
      ImageComposeScene(width = 20, height = 20, density = Density(1f)) {
        CompositionLocalProvider(
          LocalRcPreparation provides RcPreparation.Background(cache, background),
        ) {
          RcComposePlayer(bytes, Modifier.size(20.dp))
        }
      }
    try {
      assertEquals(0, scene.render(0L).greenPixels(), "drawn before it was prepared")
      assertEquals(1, cache.misses)
      held.countDown()
      var frame = 1L
      var green = 0
      while (green == 0 && frame < 200) {
        Thread.sleep(5)
        green = scene.render(frame++ * FRAME_NANOS).greenPixels()
      }
      assertEquals(400, green)
      assertEquals(1, cache.prepared)
    } finally {
      scene.close()
      executor.shutdown()
    }
  }

  test("the cache returns one prepared document per content") {
    val cache = RcPreparedDocumentCache()
    val bytes = greenSquare()
    val first = runBlocking { cache.prepare(bytes) }
    assertSame(first, runBlocking { cache.prepare(bytes.copyOf()) })
    assertSame(first, cache.peek(bytes.copyOf()))
    assertEquals(1, cache.prepared)
  }

  test("concurrent preparations of one document share one") {
    val cache = RcPreparedDocumentCache()
    val bytes = greenSquare()
    val all = runBlocking {
      List(8) { async(Dispatchers.Default) { cache.prepare(bytes.copyOf()) } }.awaitAll()
    }
    assertEquals(1, cache.prepared)
    all.forEach { assertSame(all.first(), it) }
  }

  test("a waiter outlives the caller that owned the preparation") {
    val started = CountDownLatch(1)
    val release = CountDownLatch(1)
    val cache =
      RcPreparedDocumentCache(
        preprocessor = { document, _ ->
          started.countDown()
          release.await()
          document
        },
      )
    val bytes = greenSquare()
    val display = RcDisplay(density = 1f)
    val prepared = runBlocking {
      val owner = launch(Dispatchers.Default) { cache.prepare(bytes, display) }
      started.await()
      val waiter = async(Dispatchers.Default) { cache.prepare(bytes, display) }
      // Let the waiter join the owner's preparation, then take the owner away.
      Thread.sleep(50)
      owner.cancel()
      release.countDown()
      waiter.await()
    }
    assertSame(prepared, cache.peek(bytes, display))
  }

  test("a preprocessor rewrites each document once per display") {
    val seen = mutableListOf<RcDisplay>()
    val cache =
      RcPreparedDocumentCache(
        preprocessor = { document, display ->
          synchronized(seen) { seen += display }
          document
        },
      )
    val bytes = greenSquare()
    val phone = RcDisplay(density = 2.625f)
    val tablet = RcDisplay(density = 2f, fontScale = 1.3f)
    runBlocking {
      assertSame(cache.prepare(bytes, phone), cache.prepare(bytes.copyOf(), phone))
      cache.prepare(bytes, tablet)
    }
    assertEquals(listOf(phone, tablet), seen)
    assertEquals(2, cache.prepared)
    assertSame(null, cache.peek(bytes, RcDisplay(density = 3f)))
  }

  test("a preprocessor that fails leaves the document as it was") {
    val cache = RcPreparedDocumentCache(preprocessor = { _, _ -> error("cannot rewrite this") })
    val prepared = cache.prepareNow(greenSquare(), RcDisplay(density = 2f))
    assertEquals(RcDocumentCodec.decode(greenSquare()), prepared.document)
  }

  test("trim to size drops oldest and clear empties the cache") {
    val cache = RcPreparedDocumentCache(preprocessor = { document, _ -> document })
    val bytes = greenSquare()
    val first = RcDisplay(density = 1f)
    val second = RcDisplay(density = 2f)
    val third = RcDisplay(density = 3f)
    cache.prepareNow(bytes, first)
    cache.prepareNow(bytes, second)
    cache.prepareNow(bytes, third)
    assertEquals(3, cache.size)

    cache.trimToSize(2)
    assertEquals(2, cache.size)
    assertSame(null, cache.peek(bytes, first))
    assertNotNull(cache.peek(bytes, second))
    assertNotNull(cache.peek(bytes, third))

    cache.clear()
    assertEquals(0, cache.size)
    assertSame(null, cache.peek(bytes, third))
  }
}

private const val GREEN = 0xff00ff00.toInt()

private const val FRAME_NANOS = 16_666_667L

private fun org.jetbrains.skia.Image.greenPixels(): Int {
  val image = this
  val bitmap = Bitmap().apply { allocN32Pixels(image.width, image.height) }
  check(image.readPixels(bitmap))
  var count = 0
  for (y in 0 until image.height) {
    for (x in 0 until image.width) if (bitmap.getColor(x, y) == GREEN) count++
  }
  return count
}

private fun greenSquare(): ByteArray =
  RcDocumentCodec.encode(
    RcDocument(
      RcHeader(RcVersion(1, 0, 0), legacyWidth = 20, legacyHeight = 20, modern = false),
      listOf(
        RcRootLayout(1),
        RcLayoutContent(2),
        RcBoxLayout(3, -1, 1, 4),
        RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(20f)),
        RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(20f)),
        RcBackgroundModifier(
          flags = 0,
          colorId = 0,
          reserved1 = 0,
          reserved2 = 0,
          red = RcFloatWord.literal(0f),
          green = RcFloatWord.literal(1f),
          blue = RcFloatWord.literal(0f),
          alpha = RcFloatWord.literal(1f),
          shapeType = RcBackgroundModifier.SHAPE_RECTANGLE,
        ),
        RcLayoutContent(4),
        RcNoArg(RcOpcodes.CONTAINER_END),
        RcNoArg(RcOpcodes.CONTAINER_END),
        RcNoArg(RcOpcodes.CONTAINER_END),
        RcNoArg(RcOpcodes.CONTAINER_END),
      ),
    ),
  )
