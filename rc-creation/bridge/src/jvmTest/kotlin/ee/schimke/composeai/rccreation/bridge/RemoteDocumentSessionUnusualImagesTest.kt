package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.ImageBitmap
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.layout.RemoteCanvas
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.state.RemoteImageBitmap
import ee.schimke.composeai.rccreation.compose.state.rs
import java.lang.ref.WeakReference
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

/** Images of a host's own classes, whose methods a session must not trust blindly. */
val RemoteDocumentSessionUnusualImagesTest by
  testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    for (kind in SessionKind.entries) {
      for (encoderAfterHiding in EncoderAfterHiding.entries) {
        val title = "${kind.title} asks once for an image and its copy equal by identity hash"
        test("$title, ${encoderAfterHiding.title}") {
          val encoder = SizeEncoder()
          val originalShown = ShownImage()
          val copyShown = ShownImage()
          val copy = originalShown.showNewNumbered()
          val content: @Composable () -> Unit = {
            // Of equal images in one canvas, the one drawn last is the one encoded.
            val images = listOfNotNull(copyShown.onScreen, originalShown.onScreen)
            RemoteCanvas(modifier = RemoteModifier.fillMaxSize()) {
              images.forEach { drawImage(RemoteImageBitmap(it)) }
            }
          }
          var document = ByteArray(0)

          withSession(encoder.platform, kind.copies, content) { live ->
            copyShown.show(copy)
            val both = live.render()
            assertPictures(both, listOf(encoder.pictureOf(photoSize)), drawings = 2)
            originalShown.hide()
            copyShown.hide()
            encoder.broken = encoderAfterHiding == EncoderAfterHiding.Throws
            live.render()
            collectGarbage()
            live.render()
            copyShown.show(copy)
            document = live.render()
          }

          assertEquals(mapOf(photoSize to 1), encoder.calls)
          assertShowsAsOneShot(content, document)
        }
      }

      // The first render asks several times, before and after the session has the image.
      for (failingCall in 1..2) {
        test(
          "${kind.title} lets a picture whose hashCode threw on call $failingCall be collected",
        ) {
          val encoder = SizeEncoder()
          val shown = ShownImage()

          withSession(
            platform = encoder.platform,
            copies = kind.copies,
            content = {
              RemoteColumn {
                RemoteText("caption".rs)
                shown.onScreen?.let { ShowPicture(RemoteImageBitmap(it), PictureUse.Image) }
              }
            },
          ) { live ->
            val image = shown.showNewHashThrowsOnce(failingCall)
            assertFailsWith<HashFailure> { live.render() }
            shown.hide()
            assertPictures(live.render(), emptyList())

            assertTrue(image.isCollected(), "The image is still held")
          }
        }
      }

      for (hasFile in listOf(true, false)) {
        val file = if (hasFile) "a file" else "no file"
        test("${kind.title} hashes an unchanged equal image with $file no more than before") {
          val image = HashCountingImage(ImageBitmap(photo.width, photo.height))

          withSession(
            platform = SizeEncoder(returnsNull = !hasFile).platform,
            copies = kind.copies,
            content = { ShowPicture(RemoteImageBitmap(image), PictureUse.Image) },
          ) { live ->
            live.render()
            val before = image.hashCalls
            live.render()

            val calls = image.hashCalls - before
            assertTrue(calls <= kind.hashCallsOfAnUnchangedRender, "$calls hashCode calls")
          }
        }
      }

      test("${kind.title} asks once for an image with a method that names a missing type") {
        val encoder = SizeEncoder()
        val image = LoaderWithoutAbsentType().newImage(ImageBitmap(photo.width, photo.height))
        assertFailsWith<NoClassDefFoundError> { image.javaClass.methods }
        var document = ByteArray(0)

        withSession(
          platform = encoder.platform,
          copies = kind.copies,
          content = { ShowPicture(RemoteImageBitmap(image), PictureUse.Image) },
        ) { live ->
          live.render()
          document = live.render()
        }

        assertPictures(document, listOf(encoder.pictureOf(photoSize)))
        assertEquals(mapOf(photoSize to 1), encoder.calls)
      }
    }
  }

/** Shows a new [NumberedImage], which only the app's holder keeps, and returns an equal copy. */
private fun ShownImage.showNewNumbered(): ImageBitmap {
  val original = NumberedImage(ImageBitmap(photo.width, photo.height))
  show(original)
  return original.copy()
}

/** Takes its number from its identity and hands it to its copies, which are equal to it. */
private class NumberedImage(private val pixels: ImageBitmap, copied: Int? = null) :
  ImageBitmap by pixels {
  private val number: Int = copied ?: System.identityHashCode(this)

  fun copy() = NumberedImage(pixels, number)

  override fun equals(other: Any?) = other is NumberedImage && other.number == number

  override fun hashCode() = number
}

/** One lookup and its answer in a plain `HashMap`; a copied component is not asked at all. */
private val SessionKind.hashCallsOfAnUnchangedRender
  get() = if (copies) 0 else 2

/** Equal by value to every other one. */
private class HashCountingImage(pixels: ImageBitmap) : ImageBitmap by pixels {
  var hashCalls = 0

  override fun equals(other: Any?) = other is HashCountingImage

  override fun hashCode(): Int {
    hashCalls++
    return 1
  }
}

private class HashFailure : RuntimeException("hashCode is broken")

private class HashThrowsOnceImage(pixels: ImageBitmap, private val failingCall: Int) :
  ImageBitmap by pixels {
  private var hashCalls = 0

  override fun hashCode(): Int {
    if (++hashCalls != failingCall) return System.identityHashCode(this)
    throw HashFailure()
  }
}

private fun ShownImage.showNewHashThrowsOnce(failingCall: Int): WeakReference<ImageBitmap> {
  val image = HashThrowsOnceImage(ImageBitmap(photo.width, photo.height), failingCall)
  show(image)
  return WeakReference(image)
}

/** A type of an optional library that the app does not ship. */
internal class AbsentType

internal class ImageWithAbsentType(pixels: ImageBitmap) : ImageBitmap by pixels {
  fun accept(value: AbsentType) = Unit
}

/** Defines [ImageWithAbsentType] itself and finds no [AbsentType] for it. */
private class LoaderWithoutAbsentType : ClassLoader(ImageWithAbsentType::class.java.classLoader) {
  fun newImage(pixels: ImageBitmap): ImageBitmap =
    loadClass(ImageWithAbsentType::class.java.name)
      .getConstructor(ImageBitmap::class.java)
      .newInstance(pixels) as ImageBitmap

  override fun loadClass(name: String, resolve: Boolean): Class<*> =
    when (name) {
      AbsentType::class.java.name -> throw ClassNotFoundException(name)
      ImageWithAbsentType::class.java.name -> findLoadedClass(name) ?: define(name)
      else -> super.loadClass(name, resolve)
    }

  private fun define(name: String): Class<*> {
    val file = name.replace(oldChar = '.', newChar = '/') + ".class"
    val bytes = checkNotNull(getResourceAsStream(file)).use { it.readBytes() }
    return defineClass(name, bytes, 0, bytes.size)
  }
}
