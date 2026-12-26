package ee.schimke.composeai.rcplayer.compose

import androidx.activity.ComponentActivity
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.JUnit4RulesContext
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testSuite
import de.infix.testBalloon.integration.robolectric.RobolectricTestSuiteContent
import de.infix.testBalloon.integration.robolectric.robolectric
import de.infix.testBalloon.integration.robolectric.robolectricTestSuite
import ee.schimke.composeai.rcplayer.compose.RcEmbeddedLayerFixture.AUTO
import ee.schimke.composeai.rcplayer.compose.RcEmbeddedLayerFixture.EMBEDDED_PROBE
import ee.schimke.composeai.rcplayer.compose.RcEmbeddedLayerFixture.HOST_PROBE
import ee.schimke.composeai.rcplayer.compose.RcEmbeddedLayerFixture.MODULATE_ALPHA
import ee.schimke.composeai.rcplayer.compose.RcEmbeddedLayerFixture.OFFSCREEN
import ee.schimke.composeai.rcplayer.compose.RcEmbeddedLayerFixture.OWN_PROBE
import ee.schimke.composeai.rcplayer.compose.RcEmbeddedLayerFixture.Probe
import ee.schimke.composeai.rcplayer.compose.RcEmbeddedLayerFixture.URL_NESTED
import ee.schimke.composeai.rcplayer.compose.RcEmbeddedLayerFixture.URL_OWN
import ee.schimke.composeai.rcplayer.compose.RcEmbeddedLayerFixture.host
import ee.schimke.composeai.rcplayer.compose.RcEmbeddedLayerFixture.nestedEmbedded
import ee.schimke.composeai.rcplayer.compose.RcEmbeddedLayerFixture.ownLayerEmbedded
import ee.schimke.composeai.rcplayer.compose.RcEmbeddedLayerFixture.probeEntry
import kotlin.test.assertEquals
import kotlin.test.assertNull

/**
 * Android's side of `RcEmbeddedModulateAlphaLayerTest`. AndroidX's child layers get a
 * `ModulateAlpha` parent's alpha, so the player never makes a `ModulateAlpha` layer holder here
 * (`rcChildLayersMissModulatedAlpha` is false) and every offset keeps its layer. This is a parity
 * guard, not a test of the embedded document's starting layer, which only matters on Skiko: it
 * passes with or without that. It pins that no holder ever appears, at any embedding level, and
 * that every subtree is kept through host strategy, alpha and blur changes.
 */
val RcAndroidEmbeddedModulateAlphaLayerTest by testSuite {
  robolectricTestSuite<RcAndroidEmbeddedModulateAlphaLayerTestContent>(
    "API 34",
    testConfig =
      TestConfig.robolectric {
        sdk = 34
        qualifiers = "w1000dp-h1000dp"
      },
  )
}

internal class RcAndroidEmbeddedModulateAlphaLayerTestContent :
  RobolectricTestSuiteContent({
    testFixture {
      object : JUnit4RulesContext() {
        val composeRule = rule(createAndroidComposeRule<ComponentActivity>())
      }
    } asContextForEach
      {
        test("host layer changes provide no layer and keep every subtree") {
          val host = Probe()
          val embedded = Probe()
          val embeddedOwn = Probe()
          val registry =
            RcCustomComponentRegistry(
              probeEntry(HOST_PROBE, host),
              probeEntry(EMBEDDED_PROBE, embedded),
              probeEntry(OWN_PROBE, embeddedOwn),
            )
          val documents =
            mapOf(
              URL_OWN to ownLayerEmbedded(painted = false),
              URL_NESTED to nestedEmbedded(painted = false),
            )
          val embeddedDocuments = RcEmbeddedDocuments(maxDepth = 3, resolver = { documents[it] })
          var document by mutableStateOf(host(strategy = MODULATE_ALPHA))
          composeRule.mainClock.autoAdvance = false
          composeRule.setContent {
            CompositionLocalProvider(
              LocalRcEmbeddedDocuments provides embeddedDocuments,
              LocalDensity provides Density(1f),
            ) {
              RcComposePlayer(document, customComponents = registry)
            }
          }
          composeRule.mainClock.advanceTimeByFrame()
          composeRule.waitForIdle()
          val steps =
            listOf<Triple<Int?, Float, Float>>(
              Triple(MODULATE_ALPHA, 0.5f, 0f),
              Triple(AUTO, 0.5f, 0f),
              Triple(OFFSCREEN, 0.5f, 0f),
              Triple(null, 0.5f, 0f),
              Triple(MODULATE_ALPHA, 1f, 0f),
              Triple(MODULATE_ALPHA, 0.5f, 4f),
              Triple(MODULATE_ALPHA, 0.5f, 0f),
            )
          for ((index, step) in steps.withIndex()) {
            val (strategy, alpha, blur) = step
            if (index > 0) {
              composeRule.runOnIdle { document = host(strategy, alpha, blur) }
              composeRule.mainClock.advanceTimeByFrame()
              composeRule.waitForIdle()
            }
            val name = "strategy $strategy, alpha $alpha, blur $blur"
            for ((probeName, probe) in
              listOf("host" to host, "embedded" to embedded, "embedded own" to embeddedOwn)) {
              assertNull(probe.layer, "$name: $probeName sees no layer holder")
              assertEquals(1, probe.remembers, "$name: $probeName created once")
              assertEquals(0, probe.forgets, "$name: $probeName never disposed")
            }
          }
        }
      }
  })
