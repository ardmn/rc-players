import java.io.ByteArrayOutputStream
import java.util.Properties

plugins {
  id("composeai.base-conventions")
  alias(libs.plugins.kotlin.jvm)
  id("composeai.maven-publishing")
}

// `:rc-conformance-corpus` — AndroidX's golds and their font as one jar, so another project can
// depend on a version of the corpus instead of checking a branch out beside its own.
//
// The corpus still isn't on this branch. `corpus.properties` names the commit of
// `vendor/androidx-rc-conformance` to pack, and the jar is read out of git at that commit, never
// from a working tree, so what a release publishes is what was reviewed. Changing that file is what
// makes the next release publish the corpus again.

val pinned =
  providers.fileContents(layout.projectDirectory.file("corpus.properties")).asText.map { text ->
    Properties().apply { load(text.reader()) }.getProperty("commit")
  }

abstract class ExtractCorpus : DefaultTask() {
  @get:Input abstract val commit: Property<String>

  @get:Internal abstract val repository: DirectoryProperty

  @get:OutputDirectory abstract val output: DirectoryProperty

  @get:Inject abstract val exec: ExecOperations

  @get:Inject abstract val files: FileSystemOperations

  @get:Inject abstract val archives: ArchiveOperations

  @TaskAction
  fun extract() {
    val sha = commit.get()
    val present =
      exec
        .exec {
          workingDir(repository)
          commandLine("git", "cat-file", "-e", "$sha^{commit}")
          isIgnoreExitValue = true
          errorOutput = ByteArrayOutputStream()
        }
        .exitValue == 0
    if (!present) {
      exec.exec {
        workingDir(repository)
        commandLine("git", "fetch", "--depth=1", "--no-tags", URL, sha)
      }
    }
    val tar = temporaryDir.resolve("corpus.tar")
    exec.exec {
      workingDir(repository)
      commandLine("git", "archive", "--format=tar", "-o", tar.path, "$sha:$SPEC", "gold", "fonts")
    }
    files.delete { delete(output) }
    val root = output.get().asFile.resolve("rc-conformance-corpus")
    files.sync {
      from(archives.tarTree(tar)) { include("gold/**/*.gold.json", "fonts/*.ttf") }
      into(root)
    }
    val golds =
      root
        .walkTopDown()
        .filter { it.name.endsWith(".gold.json") }
        .map { it.relativeTo(root).invariantSeparatorsPath }
        .sorted()
        .toList()
    check(golds.isNotEmpty()) { "no golds in $sha" }
    root.resolve("index.txt").writeText(golds.joinToString("\n", postfix = "\n"))
  }

  private companion object {
    const val URL = "https://github.com/yschimke/rc-players.git"
    const val SPEC = "third_party/rc-conformance-spec/compose/remote/specification/conformance"
  }
}

val extractCorpus =
  tasks.register<ExtractCorpus>("extractCorpus") {
    commit.set(pinned)
    repository.set(rootProject.layout.projectDirectory)
    output.set(layout.buildDirectory.dir("corpus"))
  }

sourceSets.main { resources.srcDir(extractCorpus) }

composeAiMavenPublishing {
  coordinates(
    artifactId = "rc-conformance-corpus",
    displayName = "Remote Compose Conformance — Corpus",
    description =
      "The AndroidX Remote Compose conformance golds and their font, byte for byte, as resources for rc-conformance-runner.",
  )
}
