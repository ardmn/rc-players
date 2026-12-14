// The AndroidX View player (remote-core, remote-player-core, remote-player-view main sources from
// the AndroidX checkout ../generate_goldens.py exports) and the androidTest that paints every chain
// document with it.
plugins { id("com.android.library") version "9.5.3" }

/** The exported AndroidX tree and the documents directory, both passed by generate_goldens.py. */
val androidxSources = file(providers.gradleProperty("chain.androidxSources").get())
val chainDocuments = file(providers.gradleProperty("chain.documents").get())

android {
  namespace = "rcplayers.chaingoldens"
  // AndroidX remote-player-view's build.gradle at the pinned revision: compileSdk 35, minSdk 26.
  compileSdk = 35
  defaultConfig {
    minSdk = 26
    testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner" // lint-ok: R13 per module
  }
  sourceSets {
    getByName("main") {
      java.srcDirs( // lint-ok: R22 the source set's java property, not a package
        listOf("remote-core", "remote-player-core", "remote-player-view").map {
          androidxSources.resolve("compose/remote/$it/src/main/java")
        }
      )
    }
    getByName("androidTest") { assets.srcDir(chainDocuments) }
  }
}

dependencies {
  // remote-player-view's main dependencies at the pinned revision; core 1.16.0, as
  // 1.19 needs compileSdk 37 (AndroidX itself builds core from source).
  implementation("androidx.annotation:annotation:1.9.1")
  implementation("org.jspecify:jspecify:1.0.0")
  implementation("androidx.core:core:1.16.0")
  implementation("androidx.customview:customview:1.2.0")
  androidTestImplementation("androidx.test.ext:junit:1.3.0")
  androidTestImplementation("androidx.test:runner:1.7.0")
  androidTestImplementation("junit:junit:4.13.2")
}
