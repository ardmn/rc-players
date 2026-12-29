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

// `:rc-localised-text-compose` — the player extension that shows localised text, with each
// platform's
// own formatter. Experimental. See docs/design/RC_LOCALISED_TEXT.md.

// ICU4J on the desktop, and Android's copy of it in `android.icu`, are the same API in two
// packages:
// `src/icuMain` is written against the first, and compiled for Android with the package changed.
val androidIcuSources =
  tasks.register<Sync>("androidIcuSources") {
    description = "The ICU formatter, over Android's own ICU."
    from("src/icuMain/kotlin")
    into(layout.buildDirectory.dir("generated/androidIcu/kotlin"))
    filter { it.replace("com.ibm.icu.", "android.icu.") }
  }

kotlin {
  explicitApi()
  sourceSets.all {
    // Published modules are built for Kotlin 2.2, where `Instant` is still experimental.
    languageSettings.optIn("kotlin.time.ExperimentalTime")
    languageSettings.optIn("ee.schimke.composeai.rclocalised.ExperimentalRcLocalisedText")
    languageSettings.optIn("ee.schimke.composeai.rcplayer.compose.ExperimentalRcPlayerApi")
    languageSettings.optIn("ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension")
  }
  @OptIn(org.jetbrains.kotlin.gradle.dsl.abi.ExperimentalAbiValidation::class) abiValidation()

  jvm()
  iosArm64()
  iosSimulatorArm64()
  macosArm64()

  @OptIn(org.jetbrains.kotlin.gradle.ExperimentalWasmDsl::class)
  wasmJs {
    browser()
    // Compose UI needs webpack to load Skiko in a browser test, which takes an executable.
    binaries.executable()
  }

  android {
    namespace = "ee.schimke.composeai.rclocalised.compose"
    compileSdk = libs.versions.rc.player.compileSdk.get().toInt()
    // `android.icu`'s formatters are API 24's.
    minSdk = 24
  }

  sourceSets {
    commonMain.dependencies {
      api(project(":rc-localised-text"))
      api(project(":rc-player-compose"))
      @Suppress("DEPRECATION") api(compose.runtime)
      implementation(libs.kotlinx.datetime)
    }
    commonTest.dependencies { implementation(kotlin("test")) }
    jvmMain {
      kotlin.srcDir("src/icuMain/kotlin")
      dependencies { implementation(libs.icu4j) }
    }
    jvmTest.dependencies {
      implementation(project(":rc-localised-text-creation"))
      implementation(project(":rc-localised-text-edit"))
      @Suppress("DEPRECATION") implementation(compose.desktop.currentOs)
      implementation(libs.jetbrains.compose.ui.test)
    }
    androidMain { kotlin.srcDir(androidIcuSources) }
  }
}

// Where `LocalisedTextPlayerTest` keeps its pictures: `-Prc.localised.renders=<dir>`.
tasks.withType<Test>().configureEach {
  providers.gradleProperty("rc.localised.renders").orNull?.let {
    systemProperty("rc.localised.renders", rootProject.file(it).path)
  }
}

tasks.named("check") { dependsOn("checkKotlinAbi") }

composeAiMavenPublishing {
  coordinates(
    artifactId = "rc-localised-text-compose",
    displayName = "Remote Compose Localised Text — Player",
    description =
      "The Compose player's extension for localised text: writes a document's times and numbers with each platform's own formatter. Experimental.",
  )
}
