plugins {
  `kotlin-dsl`
  // test-only: begin
  id("de.infix.testBalloon") version libs.versions.testballoon.get()
  // test-only: end
}

kotlin { jvmToolchain(17) }

dependencies {
  implementation("com.android.tools.build:gradle:${libs.versions.agp.get()}")
  implementation("com.gradleup.tapmoc:tapmoc-gradle-plugin:${libs.versions.tapmoc.get()}")
  implementation("org.jetbrains.kotlin:kotlin-gradle-plugin:${libs.versions.kotlin.get()}")
  implementation(
    "com.vanniktech:gradle-maven-publish-plugin:${libs.versions.maven.publish.get()}"
  )
  // ktfmt is applied + configured (googleStyle) on every project by `ComposeAiBaseConventionsPlugin`
  // — its plugin marker puts `KtfmtExtension` on this convention-plugin classpath (alongside the
  // Kotlin Gradle plugin above, which ktfmt links against), so the style is configured with the
  // real type rather than reflectively from settings.gradle.kts.
  implementation(
    "com.ncorti.ktfmt.gradle:com.ncorti.ktfmt.gradle.gradle.plugin:${libs.versions.ktfmt.get()}"
  )
  // test-only: begin
  implementation(
    "de.infix.testBalloon:de.infix.testBalloon.gradle.plugin:${libs.versions.testballoon.get()}"
  )
  // test-only: end
}

gradlePlugin {
  plugins {
    register("composeAiBaseConventions") {
      id = "composeai.base-conventions"
      implementationClass = "ee.schimke.composeai.buildlogic.ComposeAiBaseConventionsPlugin"
    }
    register("composeAiAndroidConventions") {
      id = "composeai.android-conventions"
      implementationClass = "ee.schimke.composeai.buildlogic.ComposeAiAndroidConventionsPlugin"
    }
    register("composeAiJvmConventions") {
      id = "composeai.jvm-conventions"
      implementationClass = "ee.schimke.composeai.buildlogic.ComposeAiJvmConventionsPlugin"
    }
    register("composeAiKotlinConventions") {
      id = "composeai.kotlin-conventions"
      implementationClass = "ee.schimke.composeai.buildlogic.ComposeAiKotlinConventionsPlugin"
    }
    // test-only: begin
    register("composeAiTestBalloonConventions") {
      id = "composeai.testballoon-conventions"
      implementationClass = "ee.schimke.composeai.buildlogic.ComposeAiTestBalloonConventionsPlugin"
    }
    // test-only: end
    register("composeAiMavenPublishing") {
      id = "composeai.maven-publishing"
      implementationClass = "ee.schimke.composeai.buildlogic.ComposeAiMavenPublishingPlugin"
    }
    register("composeAiPlatformPublishing") {
      id = "composeai.maven-publishing-platform"
      implementationClass = "ee.schimke.composeai.buildlogic.ComposeAiPlatformPublishingPlugin"
    }
  }
}

// build-logic's own tests. `kotlin-dsl` gives this project a `test` task but no test framework, so
// nothing here compiled until this was declared.
dependencies {
  testImplementation(kotlin("test"))
  testImplementation(libs.testballoon.framework.core)
}

tasks.test { useJUnitPlatform() }
