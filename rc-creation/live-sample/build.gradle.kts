import org.jetbrains.kotlin.gradle.plugin.mpp.KotlinNativeTarget

// A sample, never published: a server, on the JVM or native Linux, whose documents are composed
// from a SpacetimeDB database. See README.md here.
plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("composeai.testballoon-conventions")
  id("org.jetbrains.kotlin.multiplatform")
  alias(libs.plugins.compose.multiplatform)
  id("org.jetbrains.kotlin.plugin.compose")
}

kotlin {
  sourceSets.all {
    languageSettings.optIn("ee.schimke.composeai.rccreation.bridge.ExperimentalRcCreationApi")
  }

  jvm()
  linuxX64()
  linuxArm64()
  targets.withType<KotlinNativeTarget>().configureEach {
    binaries.executable { entryPoint = "ee.schimke.composeai.rccreation.livesample.main" }
  }

  sourceSets {
    commonMain.dependencies {
      implementation(project(":rc-creation-bridge"))
      implementation(libs.kotlinx.coroutines.core)
      implementation(libs.kotlinx.serialization.json)
      implementation(libs.ktor.client.cio)
      implementation(libs.ktor.server.cio)
      implementation(libs.ktor.server.websockets)
    }
    commonTest.dependencies { implementation(kotlin("test")) }
  }
}
