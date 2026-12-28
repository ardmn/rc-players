plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("composeai.testballoon-conventions")
  id("org.jetbrains.kotlin.multiplatform")
  alias(libs.plugins.compose.multiplatform)
  id("org.jetbrains.kotlin.plugin.compose")
}

// `:rc-time-series-compose` — the player extension that draws time series, and the readings the
// host has of each. Experimental, not published. See docs/design/RC_TIME_SERIES.md.
kotlin {
  explicitApi()
  sourceSets.all {
    languageSettings.optIn("ee.schimke.composeai.rcplayer.compose.ExperimentalRcPlayerApi")
    languageSettings.optIn("ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension")
    languageSettings.optIn("ee.schimke.composeai.rctimeseries.ExperimentalRcTimeSeries")
  }

  jvm()
  iosArm64()
  iosSimulatorArm64()
  macosArm64()

  @OptIn(org.jetbrains.kotlin.gradle.ExperimentalWasmDsl::class) wasmJs { browser() }

  sourceSets {
    commonMain.dependencies {
      api(project(":rc-time-series"))
      api(project(":rc-player-compose"))
      @Suppress("DEPRECATION") api(compose.runtime)
    }
    commonTest.dependencies { implementation(kotlin("test")) }
  }
}
