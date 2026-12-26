plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  alias(libs.plugins.android.library)
  alias(libs.plugins.compose.compiler)
  id("composeai.testballoon-conventions")
}

android {
  namespace = "ee.schimke.composeai.remote.apple"
  compileSdk = 37

  defaultConfig {
    minSdk = 29
    aarMetadata { minCompileSdk = 36 }
  }

  // The alpha authoring surface marks several composables as library-group restricted even though
  // third-party component libraries are their intended extension point.
  // TestBalloon's Robolectric integration is inline, and built for Java 17.
  compileOptions {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
  }

  lint { disable += "RestrictedApi" }
}

dependencies {
  api(libs.compose.remote.creation.compose)

  implementation(platform(libs.compose.bom.compat))
  implementation(libs.compose.runtime)
  implementation(libs.compose.ui)

  testImplementation(project(":rc-player-protocol"))
  testImplementation(libs.compose.remote.creation)
  testImplementation(libs.robolectric)
  testImplementation(kotlin("test"))
  testImplementation(libs.testballoon.integration.robolectric)
}

tasks.withType<Test>().configureEach {
  (project.findProperty("remote.apple.fixtureDir") as String?)?.let {
    systemProperty("remote.apple.fixtureDir", it)
  }
}
