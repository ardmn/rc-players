plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("composeai.testballoon-conventions")
  alias(libs.plugins.kotlin.jvm)
  id("composeai.maven-publishing")
}

// `:rc-conformance-testballoon` — `rcConformanceSuite`, which registers a conformance corpus as a
// TestBalloon suite with a named test for each check. See docs/design/RC_CONFORMANCE_SUITE.md.

kotlin {
  explicitApi()
  @OptIn(org.jetbrains.kotlin.gradle.dsl.abi.ExperimentalAbiValidation::class) abiValidation()
}

tasks.named("check") { dependsOn("checkKotlinAbi") }

dependencies {
  api(project(":rc-conformance-runner"))
  api(libs.testballoon.framework.core)
  // What JUnit Platform reports as skipped.
  implementation(libs.opentest4j)

  testImplementation(kotlin("test"))
}

composeAiMavenPublishing {
  coordinates(
    artifactId = "rc-conformance-testballoon",
    displayName = "Remote Compose Conformance — TestBalloon Suite",
    description =
      "The AndroidX Remote Compose conformance corpus as a TestBalloon suite, with a named test for each check, for any player with a rc-conformance-runner engine.",
  )
}
