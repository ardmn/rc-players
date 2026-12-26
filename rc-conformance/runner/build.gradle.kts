plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("composeai.testballoon-conventions")
  alias(libs.plugins.kotlin.jvm)
  alias(libs.plugins.kotlin.serialization)
  id("composeai.maven-publishing")
}

// `:rc-conformance-runner` — what every conformance lane shares: the gold and result formats, the
// timeline loop, the comparators, the raster metric and the reports. It knows no player and no test
// framework, and must stay that way: another project's player is measured with this same code.
//
//   * `corpus/`  — the gold model and the result model. Knows the format.
//   * `runner/`  — the timeline loop and check evaluation. Talks to a player only through
//                  `ConformanceEngine`.

kotlin {
  explicitApi()
  @OptIn(org.jetbrains.kotlin.gradle.dsl.abi.ExperimentalAbiValidation::class) abiValidation()
}

tasks.named("check") { dependsOn("checkKotlinAbi") }

dependencies {
  api(libs.kotlinx.serialization.json)

  testImplementation(kotlin("test"))
}

composeAiMavenPublishing {
  coordinates(
    artifactId = "rc-conformance-runner",
    displayName = "Remote Compose Conformance — Runner",
    description =
      "Scores a Remote Compose player against the AndroidX conformance corpus: the gold format, the timeline loop, the comparators, the known-failures record and the reports. Knows no player and no test framework.",
  )
}
