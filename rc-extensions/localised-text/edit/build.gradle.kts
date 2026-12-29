plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("composeai.testballoon-conventions")
  id("org.jetbrains.kotlin.multiplatform")
}

// `:rc-localised-text-edit` — writes localised text with built-in operations, in one language, for
// a player without the extension. Not published. See docs/design/RC_EXTENSION_LOWERING.md.
kotlin {
  explicitApi()
  sourceSets.all {
    languageSettings.optIn("ee.schimke.composeai.rclocalised.ExperimentalRcLocalisedText")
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
      api(project(":rc-localised-text"))
      api(project(":rc-extension-lowering"))
      implementation(libs.kotlinx.datetime)
    }
    jvmMain.dependencies { implementation(libs.icu4j) }
    commonTest.dependencies {
      implementation(kotlin("test"))
      implementation(project(":rc-player-runtime"))
    }
    jvmTest.dependencies { implementation(project(":rc-localised-text-compose")) }
  }
}
