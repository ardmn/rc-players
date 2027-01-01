@file:Suppress("RestrictedApi", "RestrictedApiAndroidX")

package ee.schimke.composeai.rcwidget.wear

import android.app.PendingIntent
import android.content.Intent
import androidx.compose.remote.creation.compose.action.hostAction
import androidx.compose.remote.creation.compose.layout.RemoteText
import androidx.compose.remote.creation.compose.modifier.RemoteModifier
import androidx.compose.remote.creation.compose.modifier.clickable
import androidx.compose.remote.creation.compose.modifier.fillMaxSize
import androidx.compose.remote.creation.compose.state.rs
import androidx.compose.ui.graphics.Color
import androidx.glance.wear.WearWidgetBrush
import androidx.glance.wear.core.ContainerInfo
import androidx.glance.wear.core.WearWidgetParams
import androidx.glance.wear.core.WearWidgetRawContent
import androidx.glance.wear.core.WidgetInstanceId
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testSuite
import de.infix.testBalloon.integration.robolectric.RobolectricTestSuiteContent
import de.infix.testBalloon.integration.robolectric.robolectric
import de.infix.testBalloon.integration.robolectric.robolectricTestSuite
import ee.schimke.composeai.rcplayer.edit.RcTargetProfiles
import ee.schimke.composeai.rcplayer.edit.namedVariables
import ee.schimke.composeai.rcplayer.edit.validateFor
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcWireLimits
import ee.schimke.composeai.rcwidget.RcWearContainer
import ee.schimke.composeai.rcwidget.RcWearContainerType
import ee.schimke.composeai.rcwidget.RcWearFrame
import ee.schimke.composeai.rcwidget.RcWearHost
import ee.schimke.composeai.rcwidget.creation.androidx.RcBreakpointAxis
import ee.schimke.composeai.rcwidget.creation.androidx.RcMinSizeGate
import ee.schimke.composeai.rcwidget.creation.androidx.RcSizeBreakpoint
import ee.schimke.composeai.rcwidget.creation.androidx.RcWearBackground
import ee.schimke.composeai.rcwidget.creation.androidx.RcWearEdge
import ee.schimke.composeai.rcwidget.creation.androidx.RcWearGlow
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking
import org.robolectric.RuntimeEnvironment

val RcWearWidgetTemplateTest by testSuite {
  robolectricTestSuite<RcWearWidgetTemplateTestContent>(
    "API 35",
    testConfig = TestConfig.robolectric { sdk = 35 },
  )
}

internal class RcWearWidgetTemplateTestContent :
  RobolectricTestSuiteContent({
    test("container types are glance wears") {
      assertEquals(ContainerInfo.CONTAINER_TYPE_SMALL, RcWearContainerType.SMALL.glanceType)
      assertEquals(ContainerInfo.CONTAINER_TYPE_LARGE, RcWearContainerType.LARGE.glanceType)
      val frame = RcWearHost.Galaxy.large
      assertEquals(frame, params(frame).toRcWearFrame())
    }

    for ((name, frame) in WearFrames.all) test("one local capture is a playable widget on $name") {
      runBlocking {
        // A custom container: a glow and a two-colour edge, drawn to the host's own corner radius.
        val background =
          RcWearBackground(
            base = Color(0xFF101820),
            layers =
              listOf(RcWearGlow(listOf(Color(0x664FC3F7), Color.Transparent), 0.5f, 0f, 0.8f)),
            edge = RcWearEdge(listOf(Color(0xFF4FC3F7), Color(0xFFFFB74D)), widthDp = 2f),
          )
        val template =
          RcWearWidgetTemplate.capture(context, background = background) {
            RemoteText("Kitchen".rs)
          }
        assertTrue(RcWearContainer.namesFrame(decode(template)))
        val widget =
          assertNotNull(RcWearWidgetTemplate.instantiate(context, template, params(frame)))
        val document = decode(widget.rcDocument)
        assertEquals(emptyList(), document.validateFor(RcTargetProfiles.WEAR_WIDGETS))
        // Every frame value is written in; none is left for a host that can't bind it.
        assertTrue(
          document.namedVariables.none {
            it.name.removePrefix("USER:") in RcWearContainer.FRAME_NAMES
          },
        )
      }
    }

    /**
     * A template that switches layout by its container's size reads that size unnamed: the only
     * named values it leaves are the watch's frame, which each host writes in, so nothing else is
     * left for a host (or a catalog reading the template) to take for data.
     */
    for ((name, frame) in WearFrames.all) test(
      "a size breakpoint leaves no named value but the frame on $name",
    ) {
      runBlocking {
        val template =
          RcWearWidgetTemplate.capture(context) {
            RcSizeBreakpoint(intArrayOf(150), RemoteModifier.fillMaxSize()) { wide ->
              RcSizeBreakpoint(
                intArrayOf(90),
                RemoteModifier.fillMaxSize(),
                RcBreakpointAxis.Height,
              ) { tall ->
                RemoteText("w$wide h$tall".rs)
              }
            }
            RcMinSizeGate(150, 90) { roomy -> RemoteText(if (roomy) "roomy".rs else "tight".rs) }
          }
        val names = decode(template).namedVariables.map { it.name.removePrefix("USER:") }.toSet()
        assertEquals(RcWearContainer.FRAME_NAMES + RcWearContainer.COLOR, names)
        val widget =
          assertNotNull(RcWearWidgetTemplate.instantiate(context, template, params(frame)))
        val document = decode(widget.rcDocument)
        assertEquals(emptyList(), document.validateFor(RcTargetProfiles.WEAR_WIDGETS))
        assertEquals(emptyList(), document.namedVariables.map { it.name })
      }
    }

    test("a host framed document leaves its frame to the watch") {
      runBlocking {
        val document =
          RcHostFramedWearWidgetDocument(WearWidgetBrush.Companion) { RemoteText("Hi".rs) }
            .captureRawContent(context, params(RcWearHost.Pixel.large), false)
        assertTrue(RcWearContainer.namesFrame(decode(document.rcDocument)))
      }
    }

    test("taps send the widgets pending intent and keep the contents own") {
      runBlocking {
        val template =
          RcWearWidgetTemplate.capture(context) {
            RemoteText(
              "Hi".rs,
              RemoteModifier.clickable(hostAction("open".rs, "{}".rs)),
            )
          }
        val raw =
          assertNotNull(
            RcWearWidgetTemplate.instantiate(context, template, params(RcWearHost.Pixel.large)),
          )
        val own = PendingIntent.getActivity(context, 1, Intent("own"), PendingIntent.FLAG_IMMUTABLE)
        val withOwn =
          WearWidgetRawContent(
            raw.rcDocument,
            android.os.Bundle(raw.extras).apply {
              putBundle(
                RcWearWidgetTaps.PENDING_INTENTS,
                android.os.Bundle().apply { putParcelable("0", own) },
              )
            },
            raw.widgetTitle,
          )
        val intent =
          PendingIntent.getActivity(context, 0, Intent("open"), PendingIntent.FLAG_IMMUTABLE)
        val sent = RcWearWidgetTaps.sending(withOwn, setOf("open"), intent)
        val intents = assertNotNull(sent.extras.getBundle(RcWearWidgetTaps.PENDING_INTENTS))
        assertEquals(setOf("0", "1"), intents.keySet())
        assertTrue(
          decode(sent.rcDocument).operations.any {
            it is ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant && it.value == 1
          },
        )
        // No named tap: nothing changes.
        assertTrue(RcWearWidgetTaps.sending(withOwn, setOf("none"), intent) === withOwn)
      }
    }

    test("frames are remembered per container") {
      val store = RcWearFrameStore(context)
      assertEquals(RcWearHost.Default.small, store.frameFor(RcWearContainerType.SMALL))
      store.remember(params(RcWearHost.Galaxy.large))
      assertEquals(RcWearHost.Galaxy.large, store.frameFor(RcWearContainerType.LARGE))
      assertEquals(RcWearHost.Default.small, store.frameFor(RcWearContainerType.SMALL))
    }

    test("a configuration request names its widget") {
      val intent =
        Intent().putExtra(androidx.glance.wear.WearWidgetConfigExtras.EXTRA_CONFIG_WIDGET_ID, 5)
      assertEquals(5, RcWearWidgetConfiguration.requestOf(intent)?.instanceId)
      assertEquals(null, RcWearWidgetConfiguration.requestOf(Intent()))
    }
  })

/** In an object, as the suite reads it while its tests are registered. */
private object WearFrames {
  val all =
    (RcWearHost.All + RcWearHost.Default)
      .distinct()
      .flatMap { listOf("${it.name} small" to it.small, "${it.name} large" to it.large) }
      .toMap()
}

private val context
  get() = RuntimeEnvironment.getApplication()

private fun params(frame: RcWearFrame): WearWidgetParams =
  WearWidgetParams(
    WidgetInstanceId("widgets", 1),
    frame.type.glanceType,
    frame.widthDp,
    frame.heightDp,
    frame.horizontalPaddingDp,
    frame.verticalPaddingDp,
    frame.cornerRadiusDp,
  )

private fun decode(bytes: ByteArray) = RcDocumentCodec.decode(bytes, RcWireLimits())
