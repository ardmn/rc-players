plugins {
  id("composeai.base-conventions")
  id("composeai.jvm-conventions")
  id("org.jetbrains.kotlin.multiplatform")
  id("com.android.kotlin.multiplatform.library")
  id("composeai.maven-publishing")
  id("org.jetbrains.kotlin.plugin.compose")
}

// `:rc-creation-androidx` — what `:rc-creation-compose` adds to AndroidX's creation library
// (particles and impulses, texture atlases, 2D meshes, runtime shaders), for AndroidX's own library
// (`androidx.compose.remote.creation.compose`), in the package
// `ee.schimke.composeai.rccreation.androidx`. Content written with AndroidX's composables, and
// captured by AndroidX, can use it. Android only, as that library is.
//
// One source, two bindings: the files in `sharedSources` are copied from `:rc-creation-compose` at
// build time with their packages rewritten (`generateAndroidxBinding`); nothing generated is
// committed. They reach the library's internals through `BindingSeam.kt` alone, which each binding
// has its own version of. This one is under `src/androidMain`, with what it needs: a Java class for
// what AndroidX's library declares `internal`. See docs/design/RC_CREATION_BINDINGS.md.

/** Copies Kotlin sources against AndroidX's creation library, in this module's package. */
@CacheableTask
abstract class GenerateAndroidxBinding : DefaultTask() {
  /** The directories whose files are looked for; a file keeps its path below its own. */
  @get:Internal abstract val sourceRoots: ConfigurableFileCollection

  @get:InputFiles
  @get:PathSensitive(PathSensitivity.RELATIVE)
  abstract val sources: ConfigurableFileCollection

  /** Names this module has itself, generated or written by hand, below [FROM]. */
  @get:Input abstract val ownNames: SetProperty<String>

  /** Other names, or their prefixes, and what each becomes. */
  @get:Input abstract val packages: MapProperty<String, String>

  @get:OutputDirectory abstract val outputDirectory: DirectoryProperty

  @TaskAction
  fun generate() {
    val out = outputDirectory.get().asFile
    out.deleteRecursively()
    fun rule(from: String, to: String) =
      Regex("(?<![A-Za-z0-9_.])" + Regex.escape(from) + "(?![A-Za-z0-9_])") to to
    val rules =
      ownNames.get().map { rule("$FROM.$it", "$TO.$it") } +
        packages.get().map { (from, to) -> rule(from, to) } +
        rule(FROM, ANDROIDX)
    sources.files.sorted().forEach { file ->
      val root = sourceRoots.files.single { file.startsWith(it) }
      val relative = file.relativeTo(root).invariantSeparatorsPath
      val directory = FROM.replace('.', '/')
      check(relative.startsWith("$directory/")) { "$relative is outside the package" }
      val target = out.resolve(TO.replace('.', '/') + relative.removePrefix(directory))
      target.parentFile.mkdirs()
      val text = file.readText()
      val declaration = checkNotNull(PACKAGE.find(text)) { "$relative has no package" }
      val subpackage = declaration.groupValues[1]
      val body =
        rules.fold(text.substring(declaration.range.last + 1)) { body, (from, to) ->
          from.replace(body, to)
        }
      target.writeText(
        "// Generated from $relative by :rc-creation-androidx:generateAndroidxBinding. Do not edit.\n" +
          text.substring(0, declaration.range.first) +
          "package $TO$subpackage\n\n" +
          // What was in the file's own package is now in AndroidX's.
          "import $ANDROIDX$subpackage.*" +
          body,
      )
    }
  }

  private companion object {
    const val FROM = "ee.schimke.composeai.rccreation.compose"
    const val TO = "ee.schimke.composeai.rccreation.androidx"
    const val ANDROIDX = "androidx.compose.remote.creation.compose"
    val PACKAGE =
      Regex(
        """^package ee\.schimke\.composeai\.rccreation\.compose([a-z0-9.]*)$""",
        RegexOption.MULTILINE,
      )
  }
}

// Relative paths, which `.github/scripts/maven-publish-plan.sh` reads as this module's inputs.
val composeSources =
  layout.projectDirectory.dir(
    "../../third_party/remote-creation-compose/compose/src/commonMain/kotlin",
  )
val composeUiSources =
  layout.projectDirectory.dir(
    "../../third_party/remote-creation-compose/compose-ui/src/commonMain/kotlin",
  )

/** The source both bindings are made from. */
val sharedSources =
  files(
    listOf(
        "layout/RemoteMesh2D.kt",
        "layout/RemoteParticles.kt",
        "layout/RemoteParticlesState.kt",
        "layout/RemoteTextureAtlas.kt",
        "shaders/RemoteRuntimeShader.kt",
      )
      .map { composeSources.file("ee/schimke/composeai/rccreation/compose/$it") },
    composeUiSources.file("ee/schimke/composeai/rccreation/compose/layout/RemoteMeshColor.kt"),
  )

val generateAndroidxBinding by
  tasks.registering(GenerateAndroidxBinding::class) {
    description = "Writes the shared creation sources against AndroidX's creation library."
    sourceRoots.from(composeSources, composeUiSources)
    sources.from(sharedSources)
    ownNames.set(
      setOf(
        "capture.recordBody",
        "capture.recordDrawing",
        "capture.recordOperation",
        "capture.writeMesh2D",
        "capture.writeParticles",
        "capture.writeRunAction",
        "state.MeshExpressionLowering",
        "state.seededRandom",
      ),
    )
    packages.set(
      mapOf(
        "ee.schimke.composeai.rccreation.common.AnimatedFloatExpression" to
          "androidx.compose.remote.core.operations.utilities.AnimatedFloatExpression",
        "ee.schimke.composeai.rccreation.common.Utils" to
          "androidx.compose.remote.core.operations.Utils",
        "ee.schimke.composeai.rccreation.common.Mesh2D" to
          "ee.schimke.composeai.rccreation.androidx.common.Mesh2D",
        // Its constructor is `internal` in AndroidX's.
        "RemoteShaderBrush()" to
          "ee.schimke.composeai.rccreation.androidx.AndroidxInternals.ShaderBrush()",
        "ee.schimke.composeai.rccreation.document" to "androidx.compose.remote.document",
      ),
    )
    outputDirectory.set(layout.buildDirectory.dir("generated/androidxBinding/kotlin"))
  }

kotlin {
  explicitApi()
  @OptIn(org.jetbrains.kotlin.gradle.dsl.abi.ExperimentalAbiValidation::class) abiValidation()

  android {
    namespace = "ee.schimke.composeai.rccreation.androidx"
    compileSdk = libs.versions.rc.player.compileSdk.get().toInt()
    minSdk = libs.versions.rc.player.minSdk.get().toInt()
    // `AndroidxInternals.java`.
    withJava()
  }

  sourceSets {
    androidMain {
      kotlin.srcDir(generateAndroidxBinding.flatMap { it.outputDirectory })
      dependencies {
        api(libs.compose.remote.creation.compose)
        api(libs.compose.remote.creation.expression)
        api(libs.compose.runtime)
        api(libs.compose.ui)
        implementation(libs.androidx.collection)
        implementation(libs.compose.remote.core)
        implementation(libs.compose.remote.creation.core)
      }
    }
  }
}

tasks.named("check") { dependsOn("checkKotlinAbi") }

composeAiMavenPublishing {
  coordinates(
    artifactId = "rc-creation-androidx",
    displayName = "Remote Compose Creation Extras (AndroidX binding)",
    description =
      "What rc-creation-compose adds to Remote Compose creation (particles, impulses, texture atlases, 2D meshes, runtime shaders), for AndroidX's own remote-creation-compose on Android. Generated from the same source, in the package ee.schimke.composeai.rccreation.androidx.",
  )
}
