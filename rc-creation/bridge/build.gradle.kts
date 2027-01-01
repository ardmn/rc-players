// rc-players' own creation API, layered over the creation fork in its own package. Everything
// rc-players adds to creation lives here; the fork carries only the seams this needs. See
// docs/design/RC_CREATION_BRIDGE.md.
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

kotlin {
  explicitApi()
  // The module's own experimental API is used freely inside it; callers opt in.
  sourceSets.all {
    languageSettings.optIn("ee.schimke.composeai.rccreation.bridge.ExperimentalRcCreationApi")
  }
  @OptIn(org.jetbrains.kotlin.gradle.dsl.abi.ExperimentalAbiValidation::class) abiValidation()

  jvm()
  iosArm64()
  iosSimulatorArm64()
  macosArm64()
  linuxX64()
  linuxArm64()

  @OptIn(org.jetbrains.kotlin.gradle.ExperimentalWasmDsl::class) wasmJs { browser() }

  android {
    namespace = "ee.schimke.composeai.rccreation.bridge"
    compileSdk = libs.versions.rc.player.compileSdk.get().toInt()
    minSdk = libs.versions.rc.player.minSdk.get().toInt()
  }

  sourceSets {
    commonTest.dependencies {
      implementation(kotlin("test"))
      // `RcCreateAndEditTest`: a document made and then edited, on every target.
      implementation(project(":rc-player-edit"))
    }
    getByName("jvmTest").dependencies {
      implementation(libs.kotlinx.coroutines.core)
      // `RcDocumentHostEffectsTest`: a host under a ViewModel, and `collectAsStateWithLifecycle`
      // with a Main dispatcher installed.
      implementation(libs.kotlinx.coroutines.test)
      implementation(libs.androidx.lifecycle.viewmodel)
      implementation(libs.androidx.lifecycle.runtime.compose)
      // AndroidX at the fork's baseline (see below): its writer for byte-equality tests of what
      // the fork writes, and its reader (remote-core) for read-back tests.
      implementation(libs.compose.remote.creation.core)
      // The `toRemoteComposeKotlin` round trip: its generated sources are creation-API code, so
      // they compile here, against the fork, beside the samples they were generated from.
      implementation(project(":rc-player-edit"))
      // Compose UI's conversions and capture platform, which the module itself does without.
      implementation(project(":rc-creation-compose-ui"))
      // Skia, to encode and decode the round trip's embedded image.
      @Suppress("DEPRECATION") implementation(compose.desktop.currentOs)
      // `RcStreamInteractionTest` runs its player against the creator over a real WebSocket.
      implementation(libs.ktor.server.cio)
      implementation(libs.ktor.server.websockets)
      implementation(libs.ktor.client.cio)
      // `RcStreamInteractionTest` over gRPC (HTTP/2).
      implementation(project(":rc-player-edit-stream-grpc"))
      implementation(libs.grpc.netty.shaded)
    }
    commonMain.dependencies {
      api(project(":rc-creation-compose"))
      api(project(":rc-player-protocol"))
      // `rcDocumentStream`: the stream session and the edit derivation (docs/design/RC_STREAM.md).
      api(project(":rc-player-edit-stream"))
      @Suppress("DEPRECATION") api(compose.runtime)
    }
  }
}

// The ABI gate, as the player modules have it: a change to the published surface shows up as a
// diff to `api/` in review. Regenerate with `./gradlew updateKotlinAbi`.
tasks.named("check") { dependsOn("checkKotlinAbi") }

// `-Prc.toKotlin.update=true` rewrites the round trip's committed generated sources.
tasks.named<Test>("jvmTest") {
  systemProperty(
    "rc.toKotlin.update",
    providers.gradleProperty("rc.toKotlin.update").getOrElse("false"),
  )
}

composeAiMavenPublishing {
  coordinates(
    artifactId = "rc-creation-bridge",
    displayName = "Remote Compose Creation — Host Bridge",
    description =
      "RcHostBridge: one creation-side contract for host-owned values, actions and Compose content, written into a document or fed straight to an in-process player. Experimental.",
  )
}

// The byte-equality tests compare the fork with the AndroidX release it was synced to, which can
// trail the release the published modules build against (`compose-remote` in the catalog). Only
// jvmTest resolves AndroidX here; pin it to the fork's baseline.
configurations
  .matching { it.name.startsWith("jvmTest") }
  .configureEach {
    resolutionStrategy.eachDependency {
      if (requested.group == "androidx.compose.remote") {
        useVersion(libs.versions.rc.creation.fork.remote.compose.get())
        because("the fork is synced to this AndroidX release (third_party/remote-creation-compose)")
      }
    }
  }
