@file:Suppress("RestrictedApi")

package ee.schimke.composeai.rccreation.coexistence

import android.graphics.Bitmap
import android.graphics.Canvas
import android.view.MotionEvent
import android.view.View
import androidx.compose.remote.core.SystemClock as RemoteSystemClock
import androidx.compose.remote.core.RcProfiles
import androidx.compose.remote.creation.profile.Profile
import androidx.compose.remote.creation.profile.RcPlatformProfiles
import androidx.compose.remote.player.core.RemoteDocument
import androidx.compose.remote.player.view.RemoteComposePlayer
import androidx.compose.runtime.Composable
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testSuite
import de.infix.testBalloon.integration.robolectric.RobolectricTestSuiteContent
import de.infix.testBalloon.integration.robolectric.robolectric
import de.infix.testBalloon.integration.robolectric.robolectricTestSuite
import ee.schimke.composeai.rccreation.common.Profile as RcProfile
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles as RcRcPlatformProfiles
import ee.schimke.composeai.rcplayer.protocol.RcShaderData
import java.io.ByteArrayInputStream
import java.time.Clock
import java.time.Instant
import java.time.ZoneId
import java.time.ZoneOffset
import kotlin.math.abs
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue
import org.robolectric.RuntimeEnvironment

/**
 * What rc-players adds to creation, by its two bindings: `:rc-creation-androidx` in AndroidX's own
 * capture against `:rc-creation-compose` in rc-players', both played by AndroidX's View player and
 * compared pixel by pixel as the same time passes.
 */
val ExtrasParityTest by testSuite {
  robolectricTestSuite<ExtrasParityTestContent>(
    "API 35",
    testConfig =
      TestConfig.robolectric {
        sdk = 35
        qualifiers = "w600dp-h800dp-mdpi"
      },
  )
}

internal class ExtrasParityTestContent :
  RobolectricTestSuiteContent({
    test("bursts are drawn as rc-players' binding draws them, whichever is tapped") {
      val both = Both({ AndroidxExtras.Bursts() }, { RcExtras.Bursts() })
      both.play(3)
      assertEquals(0, both.drawnPixels(), "before a tap")
      // The second alone: nothing it reads may be left to the first to work out.
      both.tap(225f, 80f)
      both.play(6)
      val second = both.sparkPixels()
      assertTrue(second > 300, "$second pixels of sparks")
      val accent = both.accentPixels()
      assertTrue(accent > 50, "$accent pixels of the named color")
      assertEquals(0, both.sparkPixels(0 until Width / 2), "the first has not been tapped")
      both.tap(75f, 80f)
      both.play(6)
      assertTrue(both.sparkPixels(0 until Width / 2) > 300, "the first")
      both.play(120)
      assertEquals(0, both.drawnPixels(), "all are gone")
      both.tap(225f, 80f)
      both.play(6)
      assertTrue(both.sparkPixels() > 300, "a second burst")
    }

    test("an emitter and what is drawn after it are as rc-players' binding draws them") {
      val both = Both({ AndroidxExtras.Rain() }, { RcExtras.Rain() })
      both.play(60)
      assertTrue(both.drawnPixels(rows = 10 until Height - 10) > 200)
      val after = both.drawnPixels(rows = Height - 6 until Height, color = RedPixel)
      assertEquals(Width * 6, after, "the bar after the rain")
    }

    test("meshes are drawn as rc-players' binding draws them") {
      val both = Both({ AndroidxExtras.Meshes() }, { RcExtras.Meshes() })
      both.play(10)
      assertTrue(both.drawnPixels(color = RedPixel) > 3_000, "the red mesh")
    }

    test("a runtime shader is the one rc-players' binding writes") {
      fun shader(bytes: ByteArray) = wireOperations(bytes).filterIsInstance<RcShaderData>().single()
      val androidx = androidx { AndroidxExtras.Shader() }
      val rc = rc { RcExtras.Shader() }
      // AndroidX's writer writes the uniforms in the order of a `HashMap`.
      assertEquals(shader(rc), shader(androidx))
      assertEquals(setOf("time", "size"), shader(androidx).floatUniforms.keys)
      val without = setOf("RcShaderData")
      assertEquals(wireText(rc, without), wireText(androidx, without))
    }

    test("an equation can be as long as the operation allows") {
      androidx { AndroidxExtras.LongEquation() }
    }

    for ((name, content) in
      mapOf<String, Pair<String, @Composable () -> Unit>>(
        "a particle's value through an integer" to
          ("can't be worked out for each particle" to { AndroidxExtras.ThroughAnInteger() }),
        "an equation too long for the operation" to
          ("particle operations allow 46" to { AndroidxExtras.TooLong() }),
      )) test("$name is refused") {
      val failure = assertFailsWith<IllegalArgumentException> { androidx(content.second) }
      assertTrue(content.first in failure.message.orEmpty(), failure.message)
    }
  })

private const val RedPixel = 0xFFFF0000.toInt()

private val context
  get() = RuntimeEnvironment.getApplication()

/** Meshes are experimental operations: AndroidX's profile, with those added. */
private val Experimental =
  RcPlatformProfiles.ANDROIDX.let {
    Profile(
      it.apiLevel,
      it.operationsProfiles or RcProfiles.PROFILE_EXPERIMENTAL,
      it.platform,
      it.profileFactory::create,
    )
  }

private val RcExperimental =
  RcRcPlatformProfiles.ANDROIDX.let {
    RcProfile(
      it.apiLevel,
      it.operationsProfiles or RcProfiles.PROFILE_EXPERIMENTAL,
      it.profileFactory,
    )
  }

private fun androidx(content: @Composable () -> Unit): ByteArray =
  androidxDocument(context, Experimental, content)

private fun rc(content: @Composable () -> Unit): ByteArray = rcDocument(RcExperimental, content)

/** One content by both bindings, played side by side by AndroidX's player at 60 frames a second. */
private class Both(androidx: @Composable () -> Unit, rc: @Composable () -> Unit) {
  private val clock = FrameClock()
  private val players = listOf(player(androidx(androidx)), player(rc(rc)))
  private var frame = players.map(::draw).first()

  private fun player(bytes: ByteArray) =
    RemoteComposePlayer(context).apply {
      setDocument(RemoteDocument(ByteArrayInputStream(bytes), clock))
    }

  private fun draw(player: RemoteComposePlayer): IntArray {
    player.measure(
      View.MeasureSpec.makeMeasureSpec(Width, View.MeasureSpec.EXACTLY),
      View.MeasureSpec.makeMeasureSpec(Height, View.MeasureSpec.EXACTLY),
    )
    player.layout(0, 0, Width, Height)
    val image = Bitmap.createBitmap(Width, Height, Bitmap.Config.ARGB_8888)
    player.draw(Canvas(image))
    return IntArray(Width * Height).also { image.getPixels(it, 0, Width, 0, 0, Width, Height) }
  }

  fun play(frames: Int) = repeat(frames) { index ->
    clock.nanos += 16_666_667
    val (androidx, rc) = players.map(::draw)
    val different = androidx.indices.count { !close(androidx[it], rc[it]) }
    assertTrue(different <= MaxDifferent, "frame $index: $different pixels differ")
    frame = androidx
  }

  fun tap(x: Float, y: Float) = players.forEach { player ->
    for (action in listOf(MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP)) {
      player.dispatchTouchEvent(MotionEvent.obtain(0, 0, action, x, y, 0))
    }
  }

  fun drawnPixels(
    columns: IntRange = 0 until Width,
    rows: IntRange = 0 until Height,
    color: Int? = null,
  ) = rows.sumOf { y ->
    columns.count { x -> frame[y * Width + x].let { if (color == null) it != 0 else it == color } }
  }

  /** Pixels with a hue, which the sparks have and the ripple of a tap has not. */
  fun sparkPixels(columns: IntRange = 0 until Width) =
    countPixels(columns) { r, g, b -> maxOf(r, g, b) - minOf(r, g, b) > 40 }

  /** Pixels of about the hue of [AndroidxExtras.Bursts]'s named color, #0044CC. */
  fun accentPixels() = countPixels { r, g, b -> b > 180 && r < 40 && g in 50..95 }

  private fun countPixels(
    columns: IntRange = 0 until Width,
    matches: (r: Int, g: Int, b: Int) -> Boolean,
  ) = (0 until Height).sumOf { y ->
    columns.count { x ->
      val pixel = frame[y * Width + x]
      matches(pixel ushr 16 and 0xff, pixel ushr 8 and 0xff, pixel and 0xff)
    }
  }

  private fun close(a: Int, b: Int) =
    listOf(0, 8, 16, 24).all { abs((a ushr it and 0xff) - (b ushr it and 0xff)) <= 3 }

  private companion object {
    /** Two forms of one equation may round a particle's edge to another pixel. */
    const val MaxDifferent = 8
  }
}

/** A clock that only [nanos] moves. */
private class FrameClock : RemoteSystemClock() {
  var nanos = 1_000_000_000L

  private val clock =
    object : Clock() {
      override fun getZone(): ZoneId = ZoneOffset.UTC

      override fun withZone(zone: ZoneId) = this

      override fun instant(): Instant = Instant.ofEpochMilli(this@FrameClock.millis())
    }

  private val system = RemoteSystemClock(clock)

  override fun nanoTime() = nanos

  override fun millis() = 1_700_000_000_000 + nanos / 1_000_000

  override fun snapshot(epochMillis: Long?) = system.snapshot(epochMillis)
}
