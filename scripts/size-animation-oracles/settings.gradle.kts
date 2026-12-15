// A standalone build: compiles AndroidX compose/remote sources from a checkout, then runs
// SizeAnimationOracleGenerator.kt. See Tests/RcNativePlayerUIKitTests/Fixtures/size-animation.
pluginManagement {
  repositories {
    gradlePluginPortal()
    mavenCentral()
  }
}

dependencyResolutionManagement {
  repositories {
    google {
      mavenContent {
        includeGroupAndSubgroups("androidx")
        includeGroupAndSubgroups("com.android")
        includeGroupAndSubgroups("com.google")
      }
    }
    mavenCentral()
  }
}

rootProject.name = "size-animation-oracles"

include(":core", ":creation", ":testutils", ":generator", ":kruth-shim")

// These projects only point at AndroidX sources, so they live under build/ instead of in git.
for (name in listOf("core", "creation", "testutils", "generator")) {
  val dir = file("build/projects/$name").apply { mkdirs() }
  project(":$name").projectDir = dir
}
