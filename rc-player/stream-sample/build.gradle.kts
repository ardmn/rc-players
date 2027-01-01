// An Android app that plays an RC stream across a process boundary: its creator, a `Service` in
// its own process (`:creator`), composes a document with `rcDocumentHost` and serves it over the
// binder (`RcStreamBinderServer`); its player, the launcher activity in the default process,
// follows
// it (`rcStreamBinderChannel`, `RcStreamPlayer`), and its taps go back to the creator as events.
// Build-only; it is never published. See docs/design/RC_STREAM.md, "Over gRPC and Android's
// binder".
plugins {
  id("composeai.base-conventions")
  id("composeai.android-conventions")
  id("com.android.application")
  id("org.jetbrains.kotlin.plugin.compose")
  id("composeai.testballoon-conventions")
}

android {
  namespace = "ee.schimke.composeai.rcplayer.streamsample"
  defaultConfig {
    applicationId = "ee.schimke.composeai.rcplayer.streamsample"
    // Application.getProcessName, to show each side's process; the library itself needs 24.
    minSdk = 28
    targetSdk = 37
    versionCode = 1
    versionName = "1.0"
  }
  kotlin { jvmToolchain(17) }
  // `CreatorServiceTest` binds to the real `CreatorService` under Robolectric.
  testOptions { unitTests { isIncludeAndroidResources = true } }
}

dependencies {
  implementation(project(":rc-creation-bridge"))
  implementation(project(":rc-player-compose"))
  implementation(project(":rc-player-edit-stream-grpc"))
  implementation(libs.androidx.activity.compose)
  implementation(libs.androidx.compose.foundation.cmp)
  testImplementation(kotlin("test"))
  testImplementation(libs.robolectric)
  testImplementation(libs.testballoon.integration.robolectric)
}

apply(from = rootProject.file("gradle/robolectric-platforms.gradle.kts"))

kotlin {
  compilerOptions {
    optIn.addAll(
      "ee.schimke.composeai.rccreation.bridge.ExperimentalRcCreationApi",
      "ee.schimke.composeai.rcplayer.compose.ExperimentalRcPlayerApi",
    )
  }
}
