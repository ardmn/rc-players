import org.jetbrains.kotlin.gradle.plugin.mpp.KotlinNativeTarget

// A sample, never published: one vendor's operations, from creation content to the player. See
// docs/design/RC_OEM_EXTENSIONS.md.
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
    languageSettings.optIn("ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension")
  }

  jvm()
  linuxX64()
  linuxArm64()
  targets.withType<KotlinNativeTarget>().configureEach {
    binaries.executable { entryPoint = "ee.schimke.composeai.rccreation.extensionsample.main" }
  }

  sourceSets {
    commonMain.dependencies {
      implementation(project(":rc-creation-bridge"))
      implementation(libs.kotlinx.coroutines.core)
    }
    commonTest.dependencies {
      implementation(kotlin("test"))
      implementation(project(":rc-player-edit"))
      implementation(project(":rc-player-runtime"))
    }
    // The player's half: Compose UI, which is not published for Linux.
    jvmMain.dependencies { implementation(project(":rc-player-compose")) }
    jvmTest.dependencies {
      implementation(project(":rc-extension-expansion"))
      implementation(project(":rc-player-embedded"))
      @Suppress("DEPRECATION") implementation(compose.desktop.currentOs)
      @Suppress("DEPRECATION") implementation(compose.desktop.uiTestJUnit4)
    }
  }
}
