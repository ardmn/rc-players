plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("composeai.testballoon-conventions")
  id("org.jetbrains.kotlin.multiplatform")
  id("com.android.kotlin.multiplatform.library")
  id("composeai.maven-publishing")
  alias(libs.plugins.compose.multiplatform)
  id("org.jetbrains.kotlin.plugin.compose")
}

// `:rc-part-visibility-compose` — the player's half: tells the app which parts were seen, and for
// how
// long. See docs/design/RC_PART_VISIBILITY.md.
kotlin {
  explicitApi()
  sourceSets.all {
    languageSettings.optIn("ee.schimke.composeai.rcplayer.compose.ExperimentalRcPlayerApi")
    languageSettings.optIn("ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension")
    languageSettings.optIn("ee.schimke.composeai.rcvisibility.ExperimentalRcPartVisibility")
  }
  @OptIn(org.jetbrains.kotlin.gradle.dsl.abi.ExperimentalAbiValidation::class) abiValidation()

  jvm()
  iosArm64()
  iosSimulatorArm64()
  macosArm64()

  @OptIn(org.jetbrains.kotlin.gradle.ExperimentalWasmDsl::class) wasmJs { browser() }

  android {
    namespace = "ee.schimke.composeai.rcvisibility.compose"
    compileSdk = libs.versions.rc.player.compileSdk.get().toInt()
    minSdk = libs.versions.rc.player.minSdk.get().toInt()
  }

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

tasks.named("check") { dependsOn("checkKotlinAbi") }

composeAiMavenPublishing {
  coordinates(
    artifactId = "rc-part-visibility-compose",
    displayName = "Remote Compose Part Visibility — Player",
    description =
      "The Compose player's extension for part visibility: tells the app which parts of a document were seen, and for how long. Experimental.",
  )
}
