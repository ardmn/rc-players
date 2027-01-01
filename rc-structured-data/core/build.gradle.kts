plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("composeai.testballoon-conventions")
  id("org.jetbrains.kotlin.multiplatform")
  id("com.android.kotlin.multiplatform.library")
  id("composeai.maven-publishing")
}

// `:rc-structured-data` — experimental operations that read JSON, protobuf and XML inside a
// document, as an AndroidX OEM extension. No Compose: the operations, the paths, the formats and
// what the player's extension hooks need to follow the data. Experimental. See
// docs/design/RC_STRUCTURED_DATA.md.
kotlin {
  explicitApi()
  sourceSets.all {
    languageSettings.optIn("ee.schimke.composeai.rcdata.ExperimentalRcStructuredData")
    languageSettings.optIn("ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension")
  }
  @OptIn(org.jetbrains.kotlin.gradle.dsl.abi.ExperimentalAbiValidation::class) abiValidation()

  jvm()
  iosArm64()
  iosSimulatorArm64()
  macosArm64()
  // For rc-tools, whose native program flattens a document with structured data.
  linuxX64()
  linuxArm64()

  @OptIn(org.jetbrains.kotlin.gradle.ExperimentalWasmDsl::class) wasmJs { browser() }

  android {
    namespace = "ee.schimke.composeai.rcdata"
    compileSdk = libs.versions.rc.player.compileSdk.get().toInt()
    minSdk = libs.versions.rc.player.minSdk.get().toInt()
  }

  sourceSets {
    commonMain.dependencies {
      api(project(":rc-extension-expansion"))
      implementation(libs.kotlinx.serialization.json)
    }
    commonTest.dependencies { implementation(kotlin("test")) }
  }
}

tasks.named("check") { dependsOn("checkKotlinAbi") }

composeAiMavenPublishing {
  coordinates(
    artifactId = "rc-structured-data",
    displayName = "Remote Compose Structured Data",
    description =
      "Experimental operations that read, repeat over and write back into JSON, protobuf and XML in a Remote Compose document. The operations alone: no Compose.",
  )
}
