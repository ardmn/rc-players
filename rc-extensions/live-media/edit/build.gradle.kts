plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("composeai.testballoon-conventions")
  id("org.jetbrains.kotlin.multiplatform")
}

// `:rc-live-media-edit` — writes live media with built-in operations: named values, pictures and
// actions that the app sets and handles itself. Not published. See
// docs/design/RC_EXTENSION_LOWERING.md.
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
  linuxX64()
  linuxArm64()

  @OptIn(org.jetbrains.kotlin.gradle.ExperimentalWasmDsl::class) wasmJs { browser() }

  sourceSets {
    commonMain.dependencies {
      api(project(":rc-live-media"))
      api(project(":rc-extension-lowering"))
    }
    commonTest.dependencies { implementation(kotlin("test")) }
  }
}
