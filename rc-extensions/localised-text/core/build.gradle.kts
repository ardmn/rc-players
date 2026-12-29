plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("composeai.testballoon-conventions")
  id("org.jetbrains.kotlin.multiplatform")
  id("com.android.kotlin.multiplatform.library")
  id("composeai.maven-publishing")
}

// `:rc-localised-text` — operations that become text on the player, in the reader's language:
// times,
// durations, numbers with units and plurals. No Compose and no formatter: the operations, and what
// is
// the same in every language. See docs/design/RC_LOCALISED_TEXT.md.
kotlin {
  explicitApi()
  sourceSets.all {
    languageSettings.optIn("ee.schimke.composeai.rclocalised.ExperimentalRcLocalisedText")
    languageSettings.optIn("ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension")
  }
  @OptIn(org.jetbrains.kotlin.gradle.dsl.abi.ExperimentalAbiValidation::class) abiValidation()

  jvm()
  iosArm64()
  iosSimulatorArm64()
  macosArm64()
  // Creation runs in a native server too.
  linuxX64()
  linuxArm64()

  @OptIn(org.jetbrains.kotlin.gradle.ExperimentalWasmDsl::class) wasmJs { browser() }

  android {
    namespace = "ee.schimke.composeai.rclocalised"
    compileSdk = libs.versions.rc.player.compileSdk.get().toInt()
    minSdk = libs.versions.rc.player.minSdk.get().toInt()
  }

  sourceSets {
    commonMain.dependencies { api(project(":rc-player-protocol")) }
    commonTest.dependencies { implementation(kotlin("test")) }
    // ICU's plural rules, which `RcPluralRules` has to agree with.
    jvmTest.dependencies { implementation(libs.icu4j) }
  }
}

tasks.named("check") { dependsOn("checkKotlinAbi") }

composeAiMavenPublishing {
  coordinates(
    artifactId = "rc-localised-text",
    displayName = "Remote Compose Localised Text",
    description =
      "Experimental operations that become text on the player, in its reader's language: times, durations, numbers with units and plurals. No Compose and no formatter.",
  )
}
