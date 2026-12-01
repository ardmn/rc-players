import org.gradle.api.tasks.testing.logging.TestExceptionFormat
import org.jetbrains.kotlin.gradle.dsl.KotlinJvmProjectExtension

plugins { kotlin("jvm") version "2.4.21" apply false }

// -PandroidxDir=<an AndroidX checkout>; the fixtures were made at androidx-main eea249910d72.
val androidxDir: String by project
val remoteDir = "$androidxDir/compose/remote"

// Dependencies used by more than one project.
val jspecify = "org.jspecify:jspecify:1.0.0"
val androidxAnnotation = "androidx.annotation:annotation:1.9.1"
val junit = "junit:junit:4.13.2"
val json = "org.json:json:20231013"
val snakeyaml = "org.yaml:snakeyaml:2.4"
val truth = "com.google.truth:truth:1.4.5"

subprojects {
  apply(plugin = "java-library")
  apply(plugin = "org.jetbrains.kotlin.jvm")
  extensions.configure<JavaPluginExtension> {
    toolchain { languageVersion.set(JavaLanguageVersion.of(17)) }
  }
  tasks.withType<Test>().configureEach {
    useJUnit()
    testLogging { exceptionFormat = TestExceptionFormat.FULL }
  }
}

/** Compiles AndroidX module [module]'s main sources, and its tests when [withTests]. */
fun Project.androidxSources(module: String, withTests: Boolean) {
  val main = "$remoteDir/$module/src/main"
  val test = "$remoteDir/$module/src/test"
  extensions.configure<SourceSetContainer> {
    named("main") {
      java.setSrcDirs(listOf("$main/java"))
      resources.setSrcDirs(listOf("$main/resources"))
    }
    named("test") {
      java.setSrcDirs(if (withTests) listOf("$test/java") else emptyList())
      resources.setSrcDirs(if (withTests) listOf("$test/resources") else emptyList())
    }
  }
  extensions.configure<KotlinJvmProjectExtension> {
    sourceSets.named("main") { kotlin.setSrcDirs(listOf("$main/java")) }
    sourceSets.named("test") {
      kotlin.setSrcDirs(if (withTests) listOf("$test/java") else emptyList())
    }
  }
}

project(":core") {
  // remote-core with its tests: the generator uses their TestRemoteContext.
  androidxSources(module = "remote-core", withTests = true)
  extensions.configure<KotlinJvmProjectExtension> {
    sourceSets.named("test") { kotlin.srcDir(rootProject.file("src")) }
  }
  dependencies {
    "api"(jspecify)
    "api"(androidxAnnotation)
    "testImplementation"(junit)
    "testImplementation"("org.jetbrains.kotlin:kotlin-test")
    "testImplementation"("org.mockito:mockito-core:4.8.0")
    "testImplementation"("org.mockito.kotlin:mockito-kotlin:4.0.0")
    "testImplementation"(json)
    "testImplementation"(snakeyaml)
    "testImplementation"(truth)
    "testImplementation"(project(":creation"))
    "testImplementation"(project(":testutils"))
    "testImplementation"(project(":generator"))
    "testImplementation"(project(":kruth-shim"))
  }
  // -PoutputDir=<directory> receives the .rc documents and .tsv tables.
  val testSources = extensions.getByType<SourceSetContainer>().getByName("test")
  tasks.register<JavaExec>("generateSizeAnimationOracles") {
    classpath = testSources.runtimeClasspath
    mainClass.set("androidx.compose.remote.core.SizeAnimationOracleGeneratorKt")
    args(providers.gradleProperty("outputDir").get())
  }
}

project(":creation") {
  androidxSources(module = "remote-creation-core", withTests = false)
  dependencies {
    "api"(project(":core"))
    "api"(jspecify)
    "api"(androidxAnnotation)
    "compileOnly"(json)
  }
}

project(":testutils") {
  androidxSources(module = "remote-core-testutils", withTests = false)
  dependencies {
    "api"(jspecify)
    "api"(junit)
    "api"(truth)
    "implementation"(project(":core"))
    "implementation"(snakeyaml)
  }
}

project(":generator") {
  androidxSources(module = "remote-generator", withTests = false)
  dependencies {
    "api"(jspecify)
    "api"(androidxAnnotation)
    "implementation"(json)
    "implementation"("com.squareup:javapoet:1.13.0")
    "implementation"("com.squareup:kotlinpoet:2.1.0")
  }
}

project(":kruth-shim") { dependencies { "api"(truth) } }
