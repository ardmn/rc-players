plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("org.jetbrains.kotlin.multiplatform")
  id("com.android.kotlin.multiplatform.library")
  id("composeai.maven-publishing")
}

// `:rc-player-edit-stream` — a document as edits from the one before it: the compact edit list's
// wire encoding, and its replay onto the previous document's bytes. Small and Compose-free, so the
// players can depend on it: it needs only `protocol`, to find each operation's span and id fields.
// Deriving the edits is server-side work and lives in `:rc-player-edit`
// (docs/design/RC_EDIT_STREAM.md).

kotlin {
  explicitApi()
  @OptIn(org.jetbrains.kotlin.gradle.dsl.abi.ExperimentalAbiValidation::class) abiValidation()

  jvm()
  // Arm64-only Apple targets, as the rest of the player stack (see `:rc-player-edit`).
  iosArm64()
  iosSimulatorArm64()
  macosArm64()

  android {
    namespace = "ee.schimke.composeai.rcplayer.editstream"
    compileSdk = libs.versions.rc.player.compileSdk.get().toInt()
    minSdk = libs.versions.rc.player.minSdk.get().toInt()
    withHostTest { isReturnDefaultValues = true }
  }

  @OptIn(org.jetbrains.kotlin.gradle.ExperimentalWasmDsl::class) wasmJs { browser() }

  sourceSets {
    commonMain.dependencies { api(project(":rc-player-protocol")) }
    commonTest.dependencies { implementation(kotlin("test")) }
  }
}

tasks.named("check") { dependsOn("checkKotlinAbi") }

composeAiMavenPublishing {
  coordinates(
    artifactId = "rc-player-edit-stream",
    displayName = "Remote Compose Player — Edit Stream",
    description =
      "Replay a compact list of edits onto the previous Remote Compose document to get the next one, byte for byte, without decoding what did not change. No Compose.",
  )
}
