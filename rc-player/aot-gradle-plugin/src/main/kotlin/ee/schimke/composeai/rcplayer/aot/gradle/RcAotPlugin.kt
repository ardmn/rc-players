package ee.schimke.composeai.rcplayer.aot.gradle

import java.util.Properties
import org.gradle.api.GradleException
import org.gradle.api.Plugin
import org.gradle.api.Project
import org.gradle.api.artifacts.Configuration
import org.gradle.api.attributes.Bundling
import org.gradle.api.attributes.Category
import org.gradle.api.attributes.LibraryElements
import org.gradle.api.attributes.Usage
import org.gradle.api.attributes.java.TargetJvmEnvironment
import org.gradle.api.tasks.TaskProvider
import org.jetbrains.kotlin.gradle.dsl.KotlinProjectExtension

/**
 * `ee.schimke.composeai.rc-player-aot`: compiles `.rc` documents to Kotlin as part of the build.
 *
 * Each [RcAotDocumentSet] gets a `generate<Name>RcAot` task whose output is a source directory of
 * the project's Kotlin main source set — `commonMain` for Kotlin Multiplatform, `main` for Kotlin
 * JVM, each variant's Kotlin sources for Android — so the generated players compile, ship and
 * publish with the rest of the project. A library that applies it publishes the players like any
 * other API: its consumers need neither this plugin nor the `.rc` files.
 */
public class RcAotPlugin : Plugin<Project> {
  override fun apply(project: Project) {
    val versions = releasedVersions()
    val extension = project.extensions.create("rcAot", RcAotExtension::class.java)
    extension.compilerVersion.convention(versions.getValue("rc-player-aot"))
    extension.playerVersion.convention(versions.getValue("rc-player-compose"))
    extension.addPlayerDependency.convention(true)

    val compiler = compilerConfiguration(project, extension)
    val tasks = LinkedHashMap<String, TaskProvider<RcAotGenerateTask>>()
    extension.documentSets.all { set ->
      set.mode.convention(RcAotDocumentSet.MODE_PLAYER)
      set.visibility.convention("public")
      set.sourceDirectory.convention(project.layout.projectDirectory.dir("src/rc/${set.name}"))
      tasks[set.name] =
        project.tasks.register(
          "generate${set.name.replaceFirstChar(Char::uppercaseChar)}RcAot",
          RcAotGenerateTask::class.java,
        ) { task ->
          configureGenerate(project, task, set, compiler)
          task.outputDirectory.convention(
            project.layout.buildDirectory.dir("generated/rcAot/${set.name}"),
          )
        }
    }

    var wired = false
    for ((pluginId, sourceSet) in KOTLIN_PLUGINS) {
      project.pluginManager.withPlugin(pluginId) {
        if (!wired) {
          wired = true
          wire(project, sourceSet, extension, tasks)
        }
      }
    }
    // An Android library or app without Kotlin Multiplatform: AGP 9 compiles Kotlin itself, with
    // no Kotlin plugin applied, so the players join each variant's Kotlin sources instead. Under
    // KMP the `commonMain` wiring above already reaches the Android target, and this stands down.
    var android = false
    for (pluginId in ANDROID_PLUGINS) {
      project.pluginManager.withPlugin(pluginId) {
        if (!android) {
          android = true
          RcAotAndroid.wire(project, extension, kotlinWired = { wired }) { set, name ->
            project.tasks.register(name, RcAotGenerateTask::class.java) { task ->
              configureGenerate(project, task, set, compiler)
            }
          }
        }
      }
    }
    project.afterEvaluate {
      if (extension.documentSets.isEmpty()) return@afterEvaluate
      if (!wired && !android) {
        throw GradleException(
          "${project.path} applies ee.schimke.composeai.rc-player-aot but nothing that compiles " +
            "Kotlin: apply org.jetbrains.kotlin.multiplatform, org.jetbrains.kotlin.jvm, " +
            "com.android.library or com.android.application.",
        )
      }
      if (!project.pluginManager.hasPlugin(COMPOSE_COMPILER)) {
        throw GradleException(
          "${project.path} applies ee.schimke.composeai.rc-player-aot without $COMPOSE_COMPILER: " +
            "the generated players are @Composable functions.",
        )
      }
      validate(project, extension)
    }
  }

  private fun wire(
    project: Project,
    sourceSetName: String,
    extension: RcAotExtension,
    tasks: Map<String, TaskProvider<RcAotGenerateTask>>,
  ) {
    val kotlin = project.extensions.getByType(KotlinProjectExtension::class.java)
    val sourceSet = kotlin.sourceSets.getByName(sourceSetName)
    extension.documentSets.all { set ->
      sourceSet.kotlin.srcDir(tasks.getValue(set.name).flatMap { it.outputDirectory })
    }
    project.afterEvaluate {
      val playsWithPlayer =
        extension.documentSets.any { it.mode.get() == RcAotDocumentSet.MODE_PLAYER }
      if (playsWithPlayer && extension.addPlayerDependency.get()) {
        project.dependencies.add(
          sourceSet.apiConfigurationName,
          "ee.schimke.composeai:rc-player-compose:${extension.playerVersion.get()}",
        )
      }
    }
  }

  private fun configureGenerate(
    project: Project,
    task: RcAotGenerateTask,
    set: RcAotDocumentSet,
    compiler: Configuration,
  ) {
    task.group = "rc-player-aot"
    task.description = "Compiles the `${set.name}` .rc documents to Kotlin."
    task.documents.from(
      set.sourceDirectory.map { dir -> dir.asFileTree.matching { it.include("**/*.rc") } },
    )
    task.compilerClasspath.from(compiler)
    task.packageName.set(set.packageName)
    task.mode.set(set.mode)
    task.visibility.set(set.visibility)
  }

  private fun validate(project: Project, extension: RcAotExtension) {
    val packages = HashMap<String, String>()
    for (set in extension.documentSets) {
      val where = "${project.path} rcAot.documentSets.${set.name}"
      val packageName =
        set.packageName.orNull
          ?: throw GradleException("$where: packageName is required, e.g. \"com.example.rc\".")
      packages.put(packageName, set.name)?.let { other ->
        throw GradleException(
          "$where: package $packageName is also set ${other}'s. Each set generates an index object " +
            "and its own support code, so each needs a package of its own.",
        )
      }
      val mode = set.mode.get()
      if (mode != RcAotDocumentSet.MODE_PLAYER && mode != RcAotDocumentSet.MODE_COMPOSE) {
        throw GradleException("$where: mode must be \"player\" or \"compose\", not \"$mode\".")
      }
      val visibility = set.visibility.get()
      if (visibility != "public" && visibility != "internal") {
        throw GradleException(
          "$where: visibility must be \"public\" or \"internal\", not \"$visibility\".",
        )
      }
    }
  }

  /**
   * `rcAotCompiler`: the classpath the compiler runs on, `rc-player-aot` and its dependencies,
   * resolved as a standard JVM runtime so the player stack's Android variants are not candidates.
   */
  private fun compilerConfiguration(project: Project, extension: RcAotExtension): Configuration {
    val objects = project.objects
    return project.configurations.create("rcAotCompiler") { configuration ->
      configuration.isCanBeConsumed = false
      configuration.isCanBeResolved = true
      configuration.description = "The rc-player-aot compiler the rcAot tasks run."
      configuration.attributes { attributes ->
        attributes.attribute(
          Usage.USAGE_ATTRIBUTE,
          objects.named(Usage::class.java, Usage.JAVA_RUNTIME),
        )
        attributes.attribute(
          Category.CATEGORY_ATTRIBUTE,
          objects.named(Category::class.java, Category.LIBRARY),
        )
        attributes.attribute(
          LibraryElements.LIBRARY_ELEMENTS_ATTRIBUTE,
          objects.named(LibraryElements::class.java, LibraryElements.JAR),
        )
        attributes.attribute(
          Bundling.BUNDLING_ATTRIBUTE,
          objects.named(Bundling::class.java, Bundling.EXTERNAL),
        )
        attributes.attribute(
          TargetJvmEnvironment.TARGET_JVM_ENVIRONMENT_ATTRIBUTE,
          objects.named(TargetJvmEnvironment::class.java, TargetJvmEnvironment.STANDARD_JVM),
        )
      }
      configuration.defaultDependencies { dependencies ->
        dependencies.add(
          project.dependencies.create(
            "ee.schimke.composeai:rc-player-aot:${extension.compilerVersion.get()}",
          ),
        )
      }
    }
  }

  /** The versions released alongside this plugin, which its build writes into its jar. */
  private fun releasedVersions(): Map<String, String> {
    val properties = Properties()
    val stream =
      RcAotPlugin::class.java.getResourceAsStream(VERSIONS_RESOURCE)
        ?: error("$VERSIONS_RESOURCE is missing from the rc-player-aot Gradle plugin's jar")
    stream.use(properties::load)
    return properties.stringPropertyNames().associateWith(properties::getProperty)
  }

  private companion object {
    const val VERSIONS_RESOURCE = "/ee/schimke/composeai/rcplayer/aot/gradle/versions.properties"
    const val COMPOSE_COMPILER = "org.jetbrains.kotlin.plugin.compose"

    /** The Kotlin plugins whose main source set takes the generated code, and its name. */
    val KOTLIN_PLUGINS =
      listOf(
        "org.jetbrains.kotlin.multiplatform" to "commonMain",
        "org.jetbrains.kotlin.jvm" to "main",
      )

    /**
     * Android without KMP, wired per variant. `org.jetbrains.kotlin.android` is not in
     * [KOTLIN_PLUGINS]: where a build still applies it, AGP's variant sources are what reach the
     * compilation, and wiring `kotlin.sourceSets.main` as well would compile every player twice.
     */
    val ANDROID_PLUGINS = listOf("com.android.library", "com.android.application")
  }
}
