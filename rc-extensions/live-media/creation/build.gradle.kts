plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("org.jetbrains.kotlin.multiplatform")
  id("com.android.kotlin.multiplatform.library")
  id("composeai.maven-publishing")
  alias(libs.plugins.compose.multiplatform)
  id("org.jetbrains.kotlin.plugin.compose")
}

// `:rc-live-media-creation` — writes live media operations through the creation library's hooks for
// a vendor's operations. Experimental. See docs/design/RC_LIVE_MEDIA.md.
kotlin {
  explicitApi()
  sourceSets.all {
    languageSettings.optIn("ee.schimke.composeai.rcmedia.ExperimentalRcLiveMedia")
    languageSettings.optIn("ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension")
  }
  @OptIn(org.jetbrains.kotlin.gradle.dsl.abi.ExperimentalAbiValidation::class) abiValidation()

  jvm()
  iosArm64()
  iosSimulatorArm64()
  macosArm64()

  @OptIn(org.jetbrains.kotlin.gradle.ExperimentalWasmDsl::class) wasmJs { browser() }

  android {
    namespace = "ee.schimke.composeai.rcmedia.creation"
    compileSdk = libs.versions.rc.player.compileSdk.get().toInt()
    minSdk = libs.versions.rc.player.minSdk.get().toInt()
  }

  sourceSets {
    commonMain.dependencies {
      api(project(":rc-live-media"))
      api(project(":rc-creation-bridge"))
      @Suppress("DEPRECATION") api(compose.runtime)
    }
  }
}

tasks.named("check") { dependsOn("checkKotlinAbi") }

composeAiMavenPublishing {
  coordinates(
    artifactId = "rc-live-media-creation",
    displayName = "Remote Compose Live Media — Creation",
    description =
      "Put a camera or a video in a Remote Compose document, with controls the document draws itself. Experimental.",
  )
}
