import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins { id("com.android.library") }

// The rc-players release this package belongs to. An `rcPlayersVersion` Gradle property picks
// another.
val rcPlayersVersion =
  providers.gradleProperty("rcPlayersVersion").orNull
    ?: file("../pubspec.yaml")
      .readLines()
      .first { it.startsWith("version:") }
      .substringAfter(':')
      .substringBefore('#')
      .trim()

android {
  namespace = "ee.schimke.composeai.rcplayer.flutter"
  // What the Compose libraries under the player ask for. The app needs it too (README.md).
  compileSdk { version = release(37) { minorApiLevel = 1 } }
  defaultConfig { minSdk = 24 }
  compileOptions {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
  }
  sourceSets { getByName("main") { java.srcDirs("src/main/kotlin") } }
}

kotlin { compilerOptions { jvmTarget = JvmTarget.JVM_17 } }

dependencies {
  // A release publishes only the modules that changed, and its BOM names each one's version.
  implementation(platform("ee.schimke.composeai:rc-players-bom:$rcPlayersVersion"))
  implementation("ee.schimke.composeai:rc-player-compose")
}
