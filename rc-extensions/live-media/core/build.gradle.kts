plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("composeai.testballoon-conventions")
  id("org.jetbrains.kotlin.multiplatform")
}

// `:rc-live-media` — experimental operations that name a camera or a video and draw its pictures,
// as an AndroidX OEM extension: the operations alone, with no Compose. Not published. See
// docs/design/RC_LIVE_MEDIA.md.
kotlin {
  explicitApi()
  sourceSets.all {
    languageSettings.optIn("ee.schimke.composeai.rcmedia.ExperimentalRcLiveMedia")
    languageSettings.optIn("ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension")
  }

  jvm()
  iosArm64()
  iosSimulatorArm64()
  macosArm64()

  @OptIn(org.jetbrains.kotlin.gradle.ExperimentalWasmDsl::class) wasmJs { browser() }

  sourceSets {
    commonMain.dependencies { api(project(":rc-player-protocol")) }
    commonTest.dependencies { implementation(kotlin("test")) }
  }
}
