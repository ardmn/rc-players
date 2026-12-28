plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("org.jetbrains.kotlin.multiplatform")
  alias(libs.plugins.compose.multiplatform)
  id("org.jetbrains.kotlin.plugin.compose")
}

// `:rc-time-series-creation` — writes the time series operations through the creation library's
// hooks, and sends a streamed document's players each new reading. Experimental, not published.
// See docs/design/RC_TIME_SERIES.md.
kotlin {
  explicitApi()
  sourceSets.all {
    languageSettings.optIn("ee.schimke.composeai.rccreation.bridge.ExperimentalRcCreationApi")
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
      api(project(":rc-creation-bridge"))
      @Suppress("DEPRECATION") api(compose.runtime)
    }
  }
}
