// Standalone build: the AndroidX View player compiled from a pinned AndroidX revision (see
// ../generate_goldens.py), not the rc-players build.
pluginManagement {
  repositories {
    // Google Maven first, scoped to its own groups, as in the root settings.gradle.kts.
    google {
      mavenContent {
        includeGroupAndSubgroups("androidx")
        includeGroupAndSubgroups("com.android")
        includeGroupAndSubgroups("com.google")
      }
    }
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

rootProject.name = "modifier-chain-view-player"
