plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("composeai.testballoon-conventions")
  id("org.jetbrains.kotlin.multiplatform")
}

// `:rc-time-series-edit` — draws graphs with built-in operations, of the readings there are, for a
// player without the extension. Not published. See docs/design/RC_EXTENSION_LOWERING.md.
kotlin {
  explicitApi()
  sourceSets.all {
    languageSettings.optIn("ee.schimke.composeai.rctimeseries.ExperimentalRcTimeSeries")
    languageSettings.optIn("ee.schimke.composeai.rcplayer.compose.ExperimentalRcPlayerApi")
    languageSettings.optIn("ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension")
  }

  jvm()
  iosArm64()
  iosSimulatorArm64()
  macosArm64()
  linuxX64()
  linuxArm64()

  @OptIn(org.jetbrains.kotlin.gradle.ExperimentalWasmDsl::class) wasmJs { browser() }

  sourceSets {
    commonMain.dependencies {
      api(project(":rc-time-series"))
      api(project(":rc-extension-lowering"))
      api(libs.kotlinx.datetime)
    }
    commonTest.dependencies {
      implementation(kotlin("test"))
      implementation(project(":rc-player-runtime"))
    }
  }
}
