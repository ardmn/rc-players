// Standalone build: the AndroidX View player compiled from a pinned AndroidX revision (see
// ../generate_goldens.py), not the rc-players build.
pluginManagement {
  repositories {
    // Google Maven first, scoped to its own groups, as in the root settings.gradle.kts.
    google {
      mavenContent {
        includeGroupAndSubgroups("androidx") // lint-ok: R13 pluginManagement cannot read a settings val
        includeGroupAndSubgroups("com.android") // lint-ok: R13 pluginManagement cannot read a settings val
        includeGroupAndSubgroups("com.google") // lint-ok: R13 pluginManagement cannot read a settings val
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
