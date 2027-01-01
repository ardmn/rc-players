plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("composeai.testballoon-conventions")
  id("org.jetbrains.kotlin.multiplatform")
  id("com.android.kotlin.multiplatform.library")
  id("composeai.maven-publishing")
  id("org.jetbrains.kotlin.plugin.compose")
}

// `:rc-widget-wear-live` — Wear OS widgets whose content is a long-lived composition: one retained
// `RemoteDocumentSession` per widget instance, parked between wakes, so `LaunchedEffect`,
// `produceState` and `collectAsStateWithLifecycle` (over a `DataStore`, say) work in widget
// content.
// The host gets a first frame at once (a short, bounded wait for content that says it is loading),
// and code outside the service wakes the widget and pushes an update within its own execution
// window. Content is written against rc-players' creation API (`:rc-widget-creation`), the only one
// with a retained session; Glance Wear brings AndroidX's along regardless, so this module holds
// both
// (they coexist, `:rc-creation-coexistence-check`). Phase 1 of
// docs/design/RC_WEAR_WIDGET_SESSIONS.md: the current Glance Wear AIDL, unchanged.

kotlin {
  explicitApi()
  @OptIn(org.jetbrains.kotlin.gradle.dsl.abi.ExperimentalAbiValidation::class) abiValidation()

  android {
    namespace = "ee.schimke.composeai.rcwidget.wear.live"
    compileSdk = libs.versions.rc.player.compileSdk.get().toInt()
    minSdk = libs.versions.rc.player.minSdk.get().toInt()
    withHostTest { isIncludeAndroidResources = true }
  }

  sourceSets {
    androidMain.dependencies {
      api(project(":rc-widget-wear"))
      api(project(":rc-widget-creation"))
      api(project(":rc-player-edit-stream"))
      api(libs.glance.wear)
      api(libs.glance.wear.core)
      api(libs.androidx.lifecycle.runtime.compose)
      implementation(project(":rc-creation-bridge"))
      implementation(libs.compose.runtime)
      implementation(libs.compose.ui)
      implementation(libs.kotlinx.coroutines.core)
    }
    getByName("androidHostTest").dependencies {
      implementation(kotlin("test"))
      implementation(libs.robolectric)
      implementation(libs.testballoon.integration.robolectric)
      implementation(libs.kotlinx.coroutines.test)
    }
  }
}

tasks.named("check") { dependsOn("checkKotlinAbi") }

composeAiMavenPublishing {
  coordinates(
    artifactId = "rc-widget-wear-live",
    displayName = "Remote Compose Widgets — Live Wear OS widgets",
    description =
      "Wear OS widgets whose Remote Compose content is a retained composition, parked between wakes: effects and lifecycle-aware collection in widget content, an immediate first frame with a bounded wait for loads, and coalesced updates woken from outside the widget service, over Glance Wear's current contract.",
  )
}
