pluginManagement {
  includeBuild("build-logic")
  repositories {
    // Google Maven first, scoped to its own groups, so AGP and androidx never reach the plugin
    // portal or Central: under load those answer a miss with HTTP 429, which fails the build,
    // instead of the 404 that would have moved on to Google.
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

// Which line the Remote Compose group (`androidx.compose.remote`) resolves from:
//
//   * `release`  (default) — the alpha coordinates pinned in `gradle/libs.versions.toml`,
//     resolved from google(). This is the normal build: reproducible, never ages out, and
//     the only mode CI and published consumers see.
//   * `snapshot` — `1.0.0-SNAPSHOT` from the androidx-main post-submit build pinned by
//     `androidxSnapshotBuildId` below. Use it to try an API that has landed on androidx-main
//     but has not been released yet: `-Pcomposeai.remoteCompose=snapshot`.
//
// The vendored player in `third_party/rc-embedded-player` is compiled against whichever line is
// selected, which is the point of the lane: it is how a Remote Compose API change is exercised
// here before it reaches a release.
val remoteComposeLine =
  providers.gradleProperty("composeai.remoteCompose").orElse("release").get().trim().lowercase()

require(remoteComposeLine == "release" || remoteComposeLine == "snapshot") {
  "composeai.remoteCompose must be 'release' or 'snapshot', was '$remoteComposeLine'"
}

val useRemoteComposeSnapshot = remoteComposeLine == "snapshot"

// androidx-main post-submit build the Remote Compose artifacts resolve from when
// `composeai.remoteCompose=snapshot`. Bump this one line to move the group to a newer snapshot.
// Build ids age out of androidx.dev after a few weeks — if the artifacts 404, pick a fresh one
// from https://androidx.dev/snapshots/builds.
val androidxSnapshotBuildId = "16942710"

dependencyResolutionManagement {
  // Kotlin's wasmJs toolchain resolves Node.js from an Ivy repository that the Kotlin Gradle
  // plugin adds to the root project while kotlinWasmNodeJsSetup is realized. Rejecting or ignoring
  // that project repository makes the aggregate `check` task fail before any tests run because
  // org.nodejs:node is not published to our Maven repositories. The build scripts themselves keep
  // dependency repositories centralized here; project preference exists solely so the plugin-owned
  // Node.js distribution repository remains usable.
  repositoriesMode.set(RepositoriesMode.PREFER_PROJECT)
  repositories {
    google {
      mavenContent {
        includeGroupAndSubgroups("androidx")
        includeGroupAndSubgroups("com.android")
        includeGroupAndSubgroups("com.google")
      }
    }
    mavenCentral()
    // Pinned to a build id rather than `snapshots/latest` so even the snapshot lane stays
    // reproducible: a new snapshot lands only when `androidxSnapshotBuildId` changes. Scoped to the
    // Remote Compose set (the group regex also picks up `androidx.compose.remote.foundation`, and
    // Wear's `remote-material3` and Glance Wear are built against the same `remote-creation*`) and
    // `snapshotsOnly()`, so nothing else can drift onto an unreviewed snapshot and every release
    // coordinate keeps resolving from google() even here.
    if (useRemoteComposeSnapshot) {
      maven("https://androidx.dev/snapshots/builds/$androidxSnapshotBuildId/artifacts/repository") {
        name = "androidxSnapshots"
        content {
          includeGroupByRegex("androidx\\.compose\\.remote.*")
          includeGroup("androidx.wear.compose.remote")
          includeGroup("androidx.glance.wear")
        }
        mavenContent { snapshotsOnly() }
      }
    }
  }

  // Snapshot mode rewrites the Remote Compose version refs in place, so the catalog file keeps
  // exactly one set of coordinates — the released ones — and `-Pcomposeai.remoteCompose=snapshot`
  // is the only thing that can move them.
  if (useRemoteComposeSnapshot) {
    versionCatalogs {
      // `create`, not `named`: `named` fails here with "VersionCatalogBuilder with name 'libs' not
      // found" — the default catalog is registered after settings are evaluated. `create("libs")`
      // returns that same builder with `gradle/libs.versions.toml` ALREADY imported (calling
      // `from(...)` on it fails with "Multiple 'from' invocations"), so these lines override
      // the versions they name and leave every other entry as the TOML has it.
      create("libs") {
        // The whole set `gradle/libs.versions.toml` says moves together: a released
        // `remote-material3` or Glance Wear against snapshot `remote-creation*` is the mismatch
        // that comment warns about.
        version("compose-remote", "1.0.0-SNAPSHOT")
        version("compose-remote-foundation", "1.0.0-SNAPSHOT")
        version("wear-compose-remote", "1.0.0-SNAPSHOT")
        version("glance-wear", "1.0.0-SNAPSHOT")
      }
    }
  }
}

rootProject.name = "rc-players"

// BuildFetch remote Gradle build cache, beside the local one (`org.gradle.caching=true`).
// Off until `rcPlayers.buildFetchCacheUrl` in gradle.properties names this repository's BuildFetch
// project AND a token resolves, so a checkout without either builds exactly as before.
// Writes only from trusted CI (`ON_CI=true`, which `.github/actions/buildfetch-cache` sets on
// pushes to main); PRs and developer machines read. The token is the first non-blank of the
// project-specific `BUILDFETCH_RC_PLAYERS_GRADLE_REMOTE_CACHE_TOKEN` and the general
// `BUILDFETCH_GRADLE_REMOTE_CACHE_TOKEN` (CI exports the general one), each as an env var first
// and a Gradle property second, so one ~/.gradle/gradle.properties can hold a token per project.
// Same scheme as compose-ai-tools: docs/build-scripts/SETTINGS.md#build-cache there.
val nonBlank = { source: Provider<String> -> source.map { it.trim() }.filter { it.isNotEmpty() } }
val buildFetchCacheUrl = nonBlank(providers.gradleProperty("rcPlayers.buildFetchCacheUrl")).orNull
val buildFetchCacheToken =
  nonBlank(providers.environmentVariable("BUILDFETCH_RC_PLAYERS_GRADLE_REMOTE_CACHE_TOKEN"))
    .orElse(nonBlank(providers.gradleProperty("BUILDFETCH_RC_PLAYERS_GRADLE_REMOTE_CACHE_TOKEN")))
    .orElse(nonBlank(providers.environmentVariable("BUILDFETCH_GRADLE_REMOTE_CACHE_TOKEN")))
    .orElse(nonBlank(providers.gradleProperty("BUILDFETCH_GRADLE_REMOTE_CACHE_TOKEN")))
    .orNull
val onCi = providers.environmentVariable("ON_CI").orElse("false").get().toBoolean()

// On GitHub Actions, BuildFetch is the cache of record whenever a token reaches the job. The local
// cache there is setup-gradle's restored snapshot of an earlier main build: it answered the
// cheap hits before the remote was asked, so a task it satisfied was never pushed (leaving the
// remote sparse for every other machine) and the remote saw only the lookups most likely to
// miss. With it off, every lookup and every push goes to the remote, as setup-gradle's own docs
// recommend for a build with a remote cache. Off CI, the local cache stays on in front of it.
val remoteIsCacheOfRecord =
  buildFetchCacheUrl != null &&
    buildFetchCacheToken != null &&
    providers.environmentVariable("GITHUB_ACTIONS").orNull == "true"

buildCache {
  local { isEnabled = !remoteIsCacheOfRecord }
  if (buildFetchCacheUrl != null) {
    remote<HttpBuildCache> {
      url = uri(buildFetchCacheUrl)
      credentials {
        username = "token-auth"
        password = buildFetchCacheToken
      }
      isPush = onCi
      isEnabled = buildFetchCacheToken != null
    }
  }
}

// The Compose Multiplatform player stack, bottom-up:
//
//     trace <- protocol <- runtime <- compose <- wasm
//
// The first four are published to Maven Central (`composeai.maven-publishing`); `wasm` is the
// browser host, published as an npm package instead. `compat-tests`, `profile`, `metrics` and the
// two `baselineprofile` modules are build-only tools and publish nothing.
//
// Directory names are short (`rc-player/protocol`) while project names are qualified
// (`:rc-player-protocol`) — the project name is what becomes the published artifact id, and
// `:protocol` would be a poor coordinate.

// The BOM: one coordinate a consumer imports to pin the whole published set at one version. Listed
// first because it is the index of the release rather than a member of it — it publishes at every
// release, whichever players changed.
include(":bom")

include(":rc-player-trace")

project(":rc-player-trace").projectDir = file("rc-player/trace")

include(":rc-player-protocol")

project(":rc-player-protocol").projectDir = file("rc-player/protocol")

include(":rc-player-runtime")

project(":rc-player-runtime").projectDir = file("rc-player/runtime")

include(":rc-player-compose")

project(":rc-player-compose").projectDir = file("rc-player/compose")

// The draft 3D operations (AndroidX ag/4108133, opcodes 110-120) as an opt-in player extension. Not
// part of the default stack: a host passes `Rc3DExtension` to the player.
include(":rc-player-3d")

project(":rc-player-3d").projectDir = file("rc-player/three-d")

// An Android XR app that plays a 3D document and hands its meshes to SceneCore. Never published.
include(":rc-player-xr-sample")

project(":rc-player-xr-sample").projectDir = file("rc-player/xr-sample")

include(":rc-player-stream-sample")

project(":rc-player-stream-sample").projectDir = file("rc-player/stream-sample")

// Creation: rc-players' own API over the creation modules (`:rc-creation-compose` and its
// siblings, further down), in `ee.schimke.composeai.rccreation.bridge`, and the module that joins
// creation to the player. Published,
// experimental; see docs/design/RC_CREATION_BRIDGE.md.
include(":rc-creation-bridge")

project(":rc-creation-bridge").projectDir = file("rc-creation/bridge")

// What `:rc-creation-compose` adds to AndroidX's creation library, for AndroidX's own library:
// generated from the same source (docs/design/RC_CREATION_BINDINGS.md).
include(":rc-creation-androidx")

project(":rc-creation-androidx").projectDir = file("rc-creation/androidx")

// Build-only: compiles one source set against `:rc-creation-compose` and AndroidX's own
// `remote-creation-compose` together, on Android and on the JVM, and checks the two share no class.
include(":rc-creation-coexistence-check")

project(":rc-creation-coexistence-check").projectDir = file("rc-creation/coexistence")

include(":rc-player-embedded")

project(":rc-player-embedded").projectDir = file("rc-player/embedded")

// Rewrites over a decoded document — embed, hardcode, collapse — for code that changes a document
// rather than plays it. Published, but beside the stack rather than in it: it depends on `protocol`
// and `runtime`, and no player module depends on it.
include(":rc-player-edit")

project(":rc-player-edit").projectDir = file("rc-player/edit")

// A document as a changeset from the one before it, and the stream session. Published; small enough
// for the players to depend on (`:rc-player-compose` does), it needs only `protocol`. See
// docs/design/RC_CHANGESETS.md.
include(":rc-player-edit-stream")

project(":rc-player-edit-stream").projectDir = file("rc-player/edit-stream")

// The stream session over gRPC: any gRPC transport, Android's binder included (`grpc-binder`), so a
// player in one app follows a document another app creates. See docs/design/RC_STREAM.md.
include(":rc-player-edit-stream-grpc")

project(":rc-player-edit-stream-grpc").projectDir = file("rc-player/edit-stream-grpc")

// The edit stream's replay as a browser Wasm module, for pages that play with the TypeScript
// player. Not a Maven library: `:remote-compose-edits-js-dist` publishes its files.
include(":rc-player-edit-stream-js")

project(":rc-player-edit-stream-js").projectDir = file("rc-player/edit-stream-js")

include(":rc-player-edit-stream-js-dist")

project(":rc-player-edit-stream-js-dist").projectDir = file("rc-player/edit-stream-js-dist")

// What an extension can be built on beside the player's hooks, itself built on nothing but them:
// containers that repeat over what the host holds. Experimental. See docs/design/RC_OEM_EXTENSIONS.md.
include(":rc-extension-expansion")

project(":rc-extension-expansion").projectDir = file("rc-extensions/expansion")

// An extension's operations written as built-in ones, for a player without the extension: what the
// extensions' `edit` modules share. Not published. See docs/design/RC_EXTENSION_LOWERING.md.
include(":rc-extension-lowering")

project(":rc-extension-lowering").projectDir = file("rc-extensions/lowering")

// Which parts of a document were on the screen, and for how long, as an extension: its operation, a
// modifier that writes it, and the player's half. Published. See docs/design/RC_PART_VISIBILITY.md.
include(":rc-part-visibility")

project(":rc-part-visibility").projectDir = file("rc-extensions/part-visibility/core")

include(":rc-part-visibility-edit")

project(":rc-part-visibility-edit").projectDir = file("rc-extensions/part-visibility/edit")

include(":rc-part-visibility-creation")

project(":rc-part-visibility-creation").projectDir = file("rc-extensions/part-visibility/creation")

include(":rc-part-visibility-compose")

project(":rc-part-visibility-compose").projectDir = file("rc-extensions/part-visibility/compose")

// Graphs of readings over time, as an AndroidX OEM extension: the operations, a recorder over the
// creation library, a player, and a sample. Published, except the sample. See
// docs/design/RC_TIME_SERIES.md.
include(":rc-time-series")

project(":rc-time-series").projectDir = file("rc-extensions/time-series/core")

include(":rc-time-series-edit")

project(":rc-time-series-edit").projectDir = file("rc-extensions/time-series/edit")

include(":rc-time-series-creation")

project(":rc-time-series-creation").projectDir = file("rc-extensions/time-series/creation")

include(":rc-time-series-compose")

project(":rc-time-series-compose").projectDir = file("rc-extensions/time-series/compose")

include(":rc-time-series-sample")

project(":rc-time-series-sample").projectDir = file("rc-extensions/time-series/sample")

// Cameras and videos in a document, as an AndroidX OEM extension: the operations, creation and the
// player's half. An experiment, published. See docs/design/RC_LIVE_MEDIA.md.
include(":rc-live-media")

project(":rc-live-media").projectDir = file("rc-extensions/live-media/core")

include(":rc-live-media-edit")

project(":rc-live-media-edit").projectDir = file("rc-extensions/live-media/edit")

include(":rc-live-media-creation")

project(":rc-live-media-creation").projectDir = file("rc-extensions/live-media/creation")

include(":rc-live-media-compose")

project(":rc-live-media-compose").projectDir = file("rc-extensions/live-media/compose")

// Text in the reader's language, made on the player: times, durations, numbers with units, plurals.
// Published. See docs/design/RC_LOCALISED_TEXT.md.
include(":rc-localised-text")

project(":rc-localised-text").projectDir = file("rc-extensions/localised-text/core")

include(":rc-localised-text-edit")

project(":rc-localised-text-edit").projectDir = file("rc-extensions/localised-text/edit")

include(":rc-localised-text-creation")

project(":rc-localised-text-creation").projectDir = file("rc-extensions/localised-text/creation")

include(":rc-localised-text-compose")

project(":rc-localised-text-compose").projectDir = file("rc-extensions/localised-text/compose")

// Experimental operations that read JSON, protobuf and XML inside a document, as an AndroidX OEM
// extension: the operations and the binder, a recorder over the creation library, a player, and a
// sample. All but the sample is published. See docs/design/RC_STRUCTURED_DATA.md.
include(":rc-structured-data")

project(":rc-structured-data").projectDir = file("rc-structured-data/core")

include(":rc-structured-data-creation")

project(":rc-structured-data-creation").projectDir = file("rc-structured-data/creation")

include(":rc-structured-data-compose")

project(":rc-structured-data-compose").projectDir = file("rc-structured-data/compose")

include(":rc-structured-data-sample")

project(":rc-structured-data-sample").projectDir = file("rc-structured-data/sample")

// A database's live queries in a document, over structured data: rows as keyed changes, mutations
// that are pending, answered or refused, and whether it is all connected. It has no operations of its
// own. All but the sample is published. See docs/design/RC_REACTIVE_DATA.md.
include(":rc-reactive-data")

project(":rc-reactive-data").projectDir = file("rc-reactive-data/core")

include(":rc-reactive-data-creation")

project(":rc-reactive-data-creation").projectDir = file("rc-reactive-data/creation")

include(":rc-reactive-data-compose")

project(":rc-reactive-data-compose").projectDir = file("rc-reactive-data/compose")

include(":rc-reactive-data-sample")

project(":rc-reactive-data-sample").projectDir = file("rc-reactive-data/sample")

include(":rc-widget-core")

project(":rc-widget-core").projectDir = file("rc-widget/core")

include(":rc-widget-creation")

project(":rc-widget-creation").projectDir = file("rc-widget/creation")

// `:rc-widget-creation` against AndroidX's own creation API, generated from the same source, for
// the Android modules below that compose with AndroidX-only libraries.
include(":rc-widget-creation-androidx")

project(":rc-widget-creation-androidx").projectDir = file("rc-widget/creation-androidx")

include(":rc-widget-launcher-core")

project(":rc-widget-launcher-core").projectDir = file("rc-widget/launcher-core")

include(":rc-widget-launcher-cmp")

project(":rc-widget-launcher-cmp").projectDir = file("rc-widget/launcher-cmp")

include(":rc-widget-launcher")

project(":rc-widget-launcher").projectDir = file("rc-widget/launcher")

include(":rc-widget-wear")

project(":rc-widget-wear").projectDir = file("rc-widget/wear")

include(":rc-widget-wear-live")

project(":rc-widget-wear-live").projectDir = file("rc-widget/wear-live")

include(":rc-player-wasm")

project(":rc-player-wasm").projectDir = file("rc-player/wasm")

include(":rc-player-compat-tests")

project(":rc-player-compat-tests").projectDir = file("rc-player/compat-tests")

include(":rc-player-profile")

project(":rc-player-profile").projectDir = file("rc-player/profile")

include(":rc-player-metrics")

project(":rc-player-metrics").projectDir = file("rc-player/metrics")

// Baseline profiles for the published Android players: an app that plays the catalog corpus, and the
// test module that drives it to collect the profile `trace`, `protocol`, `runtime` and `compose`
// ship in their AARs. Neither is published. See rc-player/baselineprofile/README.md.
include(":rc-player-baselineprofile-host")

project(":rc-player-baselineprofile-host").projectDir = file("rc-player/baselineprofile/host")

include(":rc-player-baselineprofile")

project(":rc-player-baselineprofile").projectDir = file("rc-player/baselineprofile/generator")

// On-device comparison of the runtime player and both ahead-of-time modes: an app that plays the
// same documents each way, and the macrobenchmarks (and baseline profile generator) that drive it.
// Neither is published. See rc-player/aot-benchmark/README.md.
include(":rc-player-aot-benchmark-app")

project(":rc-player-aot-benchmark-app").projectDir = file("rc-player/aot-benchmark/app")

include(":rc-player-aot-benchmark")

project(":rc-player-aot-benchmark").projectDir = file("rc-player/aot-benchmark/macrobenchmark")

// The conformance lane: scores a player against the AndroidX RemoteCompose conformance corpus and
// writes the scorecard. Root-level rather than under `rc-player/` because it measures every lane in
// the repository, the vendored comparison players included, and belongs to none of them.
//
// The corpus itself is NOT in this repository's main line. It lives on the long-lived
// `vendor/androidx-rc-conformance` branch, and this module resolves it as configuration
// (`-Prc.specDir`, or `RC_SPEC_DIR`) — see `third_party/rc-conformance-spec/PROVENANCE.md` there.
include(":rc-conformance")

project(":rc-conformance").projectDir = file("rc-conformance")

// The player-agnostic half, which another project can measure its own player with: the runner, the
// corpus packed as a jar, and the TestBalloon suite over both. See
// docs/design/RC_CONFORMANCE_SUITE.md.
include(":rc-conformance-runner")

project(":rc-conformance-runner").projectDir = file("rc-conformance/runner")

include(":rc-conformance-testballoon")

project(":rc-conformance-testballoon").projectDir = file("rc-conformance/testballoon")

include(":rc-conformance-corpus")

project(":rc-conformance-corpus").projectDir = file("rc-conformance/corpus")

// Runnable examples of the host half of a custom component — see `rc-player/demos/build.gradle.kts`.
include(":rc-player-demos")

project(":rc-player-demos").projectDir = file("rc-player/demos")

// The Linux desktop viewer, attached to each GitHub Release — see `rc-player/desktop/build.gradle.kts`.
include(":rc-player-desktop")

project(":rc-player-desktop").projectDir = file("rc-player/desktop")

// Incubating Apple-styled authoring components built on AndroidX's Remote Compose creation API.
// This intentionally lives outside the published player stack while its API and ownership settle.
include(":prototype-remote-apple-components")

project(":prototype-remote-apple-components").projectDir =
  file("prototypes/remote-apple-components")

// Compose Multiplatform Remote Compose creation: a fork of AndroidX's creation modules in
// rc-players' own package (`ee.schimke.composeai.rccreation`), one module for each of upstream's,
// over the common write core:
//
//     writer <- expression <- compose <- foundation
//
// The sources stay under `third_party/`, because they are AndroidX's with marked local patches;
// see third_party/remote-creation-compose/PROVENANCE.md.
include(":rc-creation-writer")

project(":rc-creation-writer").projectDir = file("third_party/remote-creation-writer")

include(":rc-creation-expression")

project(":rc-creation-expression").projectDir =
  file("third_party/remote-creation-compose/expression")

include(":rc-creation-compose")

project(":rc-creation-compose").projectDir = file("third_party/remote-creation-compose/compose")

// Compose UI's conversions and captures; the four above have no Compose UI.
include(":rc-creation-compose-ui")

project(":rc-creation-compose-ui").projectDir =
  file("third_party/remote-creation-compose/compose-ui")

include(":rc-creation-foundation")

project(":rc-creation-foundation").projectDir =
  file("third_party/remote-creation-compose/foundation")

// Wear Material 3 over the creation fork (AndroidX `wear/compose/remote/remote-material3`).
include(":rc-creation-wear-material3")

project(":rc-creation-wear-material3").projectDir =
  file("third_party/remote-creation-compose/material3")

// The vendored, locally patched AndroidX embedded player — the Android comparison lane the CMP
// player above is measured against. Provenance and the patch log are in
// `third_party/rc-embedded-player/PROVENANCE.md`.
include(":third-party-rc-embedded-player")

project(":third-party-rc-embedded-player").projectDir = file("third_party/rc-embedded-player")

// The vendored TypeScript player's committed browser bundle, wrapped as one publishable zip so a
// Gradle consumer in another repository can resolve it. See
// `third_party/remote-compose-player/PROVENANCE.md`.
include(":third-party-remote-compose-player-dist")

project(":third-party-remote-compose-player-dist").projectDir =
  file("third_party/remote-compose-player-dist")

// Horologist's Lottie → Remote Compose compiler, vendored because Horologist publishes no artifact
// for it. It is what the UI builder's Wear `LottiePlayer` export compiles against. See

// AndroidX's `remote-generator`: the Remote Compose schema (`operations.json`) and its multi-language
// code generators, forked with marked local patches so rc-players can add its own targets
// (`:rc-codegen`). Build-only; nothing publishes. See `third_party/remote-generator/PROVENANCE.md`.
include(":third-party-remote-generator")

project(":third-party-remote-generator").projectDir = file("third_party/remote-generator")

// rc-players' own code generation targets over the forked schema: see `rc-codegen/build.gradle.kts`.
include(":rc-codegen")

project(":rc-codegen").projectDir = file("rc-codegen")

// Ahead-of-time `.rc` documents: the build-time compiler that turns a document into a Kotlin player
// function, the Gradle plugin that runs it in another project's build (both published), and the
// sample that compiles corpus documents with it and measures the options (not published). See
// docs/design/RC_AOT_PLAYER.md.
include(":rc-player-aot")

project(":rc-player-aot").projectDir = file("rc-player/aot")

include(":rc-player-aot-gradle-plugin")

project(":rc-player-aot-gradle-plugin").projectDir = file("rc-player/aot-gradle-plugin")

include(":rc-player-aot-sample")

project(":rc-player-aot-sample").projectDir = file("rc-player/aot-sample")

// A sample, never published: a server, on the JVM or native Linux, whose documents are composed from
// a SpacetimeDB database.
include(":rc-creation-live-sample")

project(":rc-creation-live-sample").projectDir = file("rc-creation/live-sample")

// A sample, never published: a vendor's own operations, written by creation content on the JVM or
// native Linux, and played by the Compose player (docs/design/RC_OEM_EXTENSIONS.md).
include(":rc-creation-extension-sample")

project(":rc-creation-extension-sample").projectDir = file("rc-creation/extension-sample")

// Samples, never published: one file for each new feature, to read on its own and run in a window.
include(":rc-feature-samples")

project(":rc-feature-samples").projectDir = file("samples/features")

// Unix-style command-line tools for documents and streams, as one native program. Not on Maven.
include(":rc-tools")

project(":rc-tools").projectDir = file("rc-tools")

// Snapshot the project paths that carry ktfmt (every project except the root, which applies no
// convention plugin) for the root build's `ktfmtCheckAll` / `ktfmtFormatAll` aggregate tasks. We
// gather the paths here in settings — where every project is already known — and hand them to the
// root build through a system property, read back via a configuration-cache-tracked
// `providers.systemProperty(...)`.
val ktfmtProjectPaths = buildList {
  fun visit(descriptor: org.gradle.api.initialization.ProjectDescriptor) {
    // Only projects with a build script apply `composeai.base-conventions` (and therefore own a
    // `ktfmtCheck`/`ktfmtFormat` task).
    if (descriptor.buildFile.exists()) add(descriptor.path)
    descriptor.children.forEach(::visit)
  }
  // Start from the root's children: the root project can't apply `composeai.base-conventions`
  // (a build-logic plugin on the root classpath leaks to every subproject and collides with their
  // versioned plugin aliases), so the root carries no ktfmt and is left out.
  rootProject.children.forEach(::visit)
}

System.setProperty("composeai.ktfmtProjectPaths", ktfmtProjectPaths.joinToString(","))
