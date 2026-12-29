plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("composeai.testballoon-conventions")
  id("org.jetbrains.kotlin.multiplatform")
}

// `:rc-extension-lowering` — rewrites a document's extension operations as built-in ones, for a
// player that has no such extension. Each extension brings its own rules in its `edit` module; what
// they share is here. No Compose. Not published. See docs/design/RC_EXTENSION_LOWERING.md.
kotlin {
  explicitApi()
  sourceSets.all {
    languageSettings.optIn("ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension")
  }

  jvm()
  iosArm64()
  iosSimulatorArm64()
  macosArm64()
  // For rc-tools, whose native program makes these edits.
  linuxX64()
  linuxArm64()

  @OptIn(org.jetbrains.kotlin.gradle.ExperimentalWasmDsl::class) wasmJs { browser() }

  sourceSets {
    commonMain.dependencies {
      api(project(":rc-player-protocol"))
      implementation(project(":rc-player-runtime"))
    }
    commonTest.dependencies { implementation(kotlin("test")) }
  }
}
