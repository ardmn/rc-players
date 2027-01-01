plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("org.jetbrains.kotlin.multiplatform")
  id("com.android.kotlin.multiplatform.library")
  id("composeai.maven-publishing")
}

// `:rc-reactive-data-creation` — the creator's half: follows a database's queries and runs what the
// players ask of it. Experimental. See docs/design/RC_REACTIVE_DATA.md.
kotlin {
  explicitApi()
  sourceSets.all {
    languageSettings.optIn("ee.schimke.composeai.rcreactive.ExperimentalRcReactiveData")
    languageSettings.optIn("ee.schimke.composeai.rcdata.ExperimentalRcStructuredData")
    languageSettings.optIn("ee.schimke.composeai.rccreation.bridge.ExperimentalRcCreationApi")
    languageSettings.optIn("ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension")
  }
  @OptIn(org.jetbrains.kotlin.gradle.dsl.abi.ExperimentalAbiValidation::class) abiValidation()

  jvm()
  iosArm64()
  iosSimulatorArm64()
  macosArm64()

  @OptIn(org.jetbrains.kotlin.gradle.ExperimentalWasmDsl::class) wasmJs { browser() }

  android {
    namespace = "ee.schimke.composeai.rcreactive.creation"
    compileSdk = libs.versions.rc.player.compileSdk.get().toInt()
    minSdk = libs.versions.rc.player.minSdk.get().toInt()
  }

  sourceSets {
    commonMain.dependencies {
      api(project(":rc-reactive-data"))
      api(project(":rc-structured-data-creation"))
      implementation(libs.kotlinx.coroutines.core)
    }
  }
}

tasks.named("check") { dependsOn("checkKotlinAbi") }

composeAiMavenPublishing {
  coordinates(
    artifactId = "rc-reactive-data-creation",
    displayName = "Remote Compose Reactive Data — Creation",
    description =
      "The creator's half of reactive data: follows a database's queries and runs the mutations that players ask for. Experimental.",
  )
}
