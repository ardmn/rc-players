plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("composeai.testballoon-conventions")
  id("org.jetbrains.kotlin.multiplatform")
}

// `:rc-localised-text` — operations that become text on the player, in the reader's language:
// times,
// durations, numbers with units and plurals. No Compose and no formatter: the operations, and what
// is
// the same in every language. Not published. See docs/design/RC_LOCALISED_TEXT.md.
kotlin {
  explicitApi()
  sourceSets.all {
    languageSettings.optIn("ee.schimke.composeai.rclocalised.ExperimentalRcLocalisedText")
    languageSettings.optIn("ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension")
  }

  jvm()
  iosArm64()
  iosSimulatorArm64()
  macosArm64()
  // Creation runs in a native server too.
  linuxX64()
  linuxArm64()

  @OptIn(org.jetbrains.kotlin.gradle.ExperimentalWasmDsl::class) wasmJs { browser() }

  sourceSets {
    commonMain.dependencies { api(project(":rc-player-protocol")) }
    commonTest.dependencies { implementation(kotlin("test")) }
    // ICU's plural rules, which `RcPluralRules` has to agree with.
    jvmTest.dependencies { implementation(libs.icu4j) }
  }
}
