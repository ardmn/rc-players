plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("composeai.testballoon-conventions")
  id("org.jetbrains.kotlin.multiplatform")
  alias(libs.plugins.compose.multiplatform)
  id("org.jetbrains.kotlin.plugin.compose")
}

// `:rc-part-visibility-compose` — the player's half: tells the app which parts were seen, and for
// how
// long. Not published. See docs/design/RC_PART_VISIBILITY.md.
kotlin {
  explicitApi()
  sourceSets.all {
    languageSettings.optIn("ee.schimke.composeai.rcplayer.compose.ExperimentalRcPlayerApi")
    languageSettings.optIn("ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension")
  }

  jvm()
  iosArm64()
  iosSimulatorArm64()
  macosArm64()

  @OptIn(org.jetbrains.kotlin.gradle.ExperimentalWasmDsl::class) wasmJs { browser() }

  sourceSets {
    commonMain.dependencies {
      api(project(":rc-part-visibility"))
      api(project(":rc-player-compose"))
      implementation(libs.kotlinx.coroutines.core)
    }
    jvmTest.dependencies {
      implementation(kotlin("test"))
      implementation(project(":rc-creation-bridge"))
      implementation(project(":rc-part-visibility-creation"))
      @Suppress("DEPRECATION") implementation(compose.desktop.currentOs)
      @Suppress("DEPRECATION") implementation(compose.desktop.uiTestJUnit4)
    }
  }
}
