// The root project's aggregate and release tasks, applied from `build.gradle.kts`.
//
// Nothing in this file reaches a published artifact: it registers tasks that fan out to the
// modules (ktfmt, build-logic's tests) or name the coordinates a release uploads. That is why it
// is its own file. The publish plan (`.github/scripts/maven-publish-plan.sh`) treats
// `build.gradle.kts` as a shared build input and publishes every module when it changes; this file
// is outside that set, so editing the release wiring does not re-upload unchanged players.
// Anything that changes what a module builds -- a plugin, a dependency, a convention -- belongs in
// `build.gradle.kts` or build-logic instead.

// `./gradlew ktfmtCheck` already fans out to every project that applies the plugin via Gradle's
// task-name matching. These aggregates exist so one task name works from the root and from CI.
// The ktfmt-carrying project paths are gathered in `settings.gradle.kts` and handed over via a
// system property (read through a configuration-cache-tracked provider).
val ktfmtProjectPaths = providers.systemProperty("composeai.ktfmtProjectPaths").get().split(",")

// `check` at the root, so `./gradlew check` — what CI runs, and what every contributor runs —
// reaches build-logic's own tests.
//
// `build-logic` is an `includeBuild`, and Gradle's task-name matching does not descend into an
// included build, so `PublishedArtifactIdsTest` would have been running for nobody. It pins the
// three copies of the path-to-artifact-id mapping against each other; a released POM naming a
// coordinate that was never uploaded cannot be withdrawn. Tests nothing runs are not a safety net.
//
// Attached to the root's own `check` rather than registered as one: `LifecycleBasePlugin` arrives
// here from elsewhere, and registering a second `check` fails that plugin's apply.
val buildLogicTests = gradle.includedBuild("build-logic").task(":test")

tasks.matching { it.name == "check" }.configureEach { dependsOn(buildLogicTests) }

tasks.register("ktfmtCheckAll") {
  group = "verification"
  description = "Runs ktfmtCheck across every module in this build."
  ktfmtProjectPaths.forEach { dependsOn("$it:ktfmtCheck") }
}

tasks.register("ktfmtFormatAll") {
  group = "formatting"
  description = "Runs ktfmtFormat across every module in this build."
  ktfmtProjectPaths.forEach { dependsOn("$it:ktfmtFormat") }
}

// The published surface, in dependency order. `release.yml` drives this rather than a bare
// `publish` so a module that does not publish (the wasm host, the three build-only
// tools) can never be swept in by task-name matching, and so the list of coordinates this repo
// owns is written down in exactly one place.
val publishedProjects =
  mapOf(
    ":rc-player-trace" to "rc-player-trace",
    ":rc-player-protocol" to "rc-player-protocol",
    ":rc-player-runtime" to "rc-player-runtime",
    ":rc-player-compose" to "rc-player-compose",
    ":rc-player-3d" to "rc-player-3d",
    ":rc-player-edit" to "rc-player-edit",
    ":rc-player-edit-stream" to "rc-player-edit-stream",
    ":rc-player-edit-stream-js-dist" to "rc-player-edit-stream-js-dist",
    ":rc-player-edit-stream-grpc" to "rc-player-edit-stream-grpc",
    ":rc-player-embedded" to "rc-player-embedded",
    ":rc-player-aot" to "rc-player-aot",
    ":rc-player-aot-gradle-plugin" to "rc-player-aot-gradle-plugin",
    ":rc-creation-bridge" to "rc-creation-bridge",
    ":rc-creation-androidx" to "rc-creation-androidx",
    ":rc-creation-writer" to "rc-creation-writer",
    ":rc-creation-expression" to "rc-creation-expression",
    ":rc-creation-compose" to "rc-creation-compose",
    ":rc-creation-compose-ui" to "rc-creation-compose-ui",
    ":rc-creation-foundation" to "rc-creation-foundation",
    ":rc-creation-wear-material3" to "rc-creation-wear-material3",
    ":rc-widget-core" to "rc-widget-core",
    ":rc-widget-creation" to "rc-widget-creation",
    ":rc-widget-creation-androidx" to "rc-widget-creation-androidx",
    ":rc-widget-launcher-core" to "rc-widget-launcher-core",
    ":rc-widget-launcher-cmp" to "rc-widget-launcher-cmp",
    ":rc-widget-launcher" to "rc-widget-launcher",
    ":rc-widget-wear" to "rc-widget-wear",
    ":rc-widget-wear-live" to "rc-widget-wear-live",
    ":rc-live-media" to "rc-live-media",
    ":rc-live-media-creation" to "rc-live-media-creation",
    ":rc-live-media-compose" to "rc-live-media-compose",
    ":rc-time-series" to "rc-time-series",
    ":rc-time-series-creation" to "rc-time-series-creation",
    ":rc-time-series-compose" to "rc-time-series-compose",
    ":rc-localised-text" to "rc-localised-text",
    ":rc-localised-text-creation" to "rc-localised-text-creation",
    ":rc-localised-text-compose" to "rc-localised-text-compose",
    ":rc-part-visibility" to "rc-part-visibility",
    ":rc-part-visibility-creation" to "rc-part-visibility-creation",
    ":rc-part-visibility-compose" to "rc-part-visibility-compose",
    ":rc-structured-data" to "rc-structured-data",
    ":rc-structured-data-creation" to "rc-structured-data-creation",
    ":rc-structured-data-compose" to "rc-structured-data-compose",
    ":rc-reactive-data" to "rc-reactive-data",
    ":rc-reactive-data-creation" to "rc-reactive-data-creation",
    ":rc-reactive-data-compose" to "rc-reactive-data-compose",
    ":rc-extension-expansion" to "rc-extension-expansion",
    ":rc-conformance-runner" to "rc-conformance-runner",
    ":rc-conformance-testballoon" to "rc-conformance-testballoon",
    ":rc-conformance-corpus" to "rc-conformance-corpus",
    ":third-party-rc-embedded-player" to "third-party-rc-embedded-player",
    // Named for what it contains rather than for the project that wraps it. Kept in step with
    // `PublishedArtifactIds` in build-logic by `PublishedArtifactIdsTest`, which reads both.
    ":third-party-remote-compose-player-dist" to "remote-compose-player-js-dist",
  )

// Which of those a release actually uploads.
//
// `-Pcomposeai.publishSet` is computed by `.github/scripts/maven-publish-plan.sh`: a module
// publishes when its own files changed since the tag it last published at, when something it
// depends on is publishing, or when a shared build input moved. Absent the property, everything
// publishes — the old behaviour, and the right default for a local run or a recovery release.
//
// Absent and empty mean different things and must not be collapsed: absent is "no plan ran,
// publish everything", empty is "the plan ran and found nothing". Deliberately mirrors
// `PublishedVersions.parsePublishSet`, which the modules and `:bom` use — the root build script
// applies no build-logic plugin, so it cannot see that class, and this is the one place the rule
// is restated.
val publishSet =
  providers
    .gradleProperty("composeai.publishSet")
    .orNull
    ?.split(",")
    ?.map(String::trim)
    ?.filter(String::isNotEmpty)
    ?.toSet()

val projectsToPublish =
  publishedProjects.filterValues { publishSet == null || it in publishSet }.keys

// An id the plan named that matches no module here is drift between the plan and the build, and it
// fails silently in the dangerous direction: the filter above simply does not match it, the module
// does not publish, and `publishPlayers` succeeds having uploaded one coordinate fewer than the
// release believes it did. Central refuses a second upload of a version, so that module then never
// ships at that version at all.
//
// Nothing else catches it. `PublishedArtifactIdsTest` pins this table against the build files, but
// the plan derives its ids independently in `maven-publish-plan.sh` — and that script has already
// dropped two modules once, from a `projectDir` line ktfmt had wrapped. This is the seam where the
// two representations meet, so it is where they are compared.
val unknownPublishSetIds = publishSet.orEmpty() - publishedProjects.values.toSet()

require(unknownPublishSetIds.isEmpty()) {
  "composeai.publishSet names ${unknownPublishSetIds.sorted()}, which match no published module. " +
    "Known ids: ${publishedProjects.values.sorted()}. " +
    "The publish plan and this build disagree; publishing would silently skip them."
}

tasks.register("publishPlayers") {
  group = "publishing"
  description = "Publishes the player artifacts this release changed to Maven Central."
  // `:bom` publishes whenever anything does: it is the index of the release, naming each skipped
  // module at the version it is already on Central. A plan that ran and found nothing uploads
  // nothing at all — a BOM identical to the previous one but for its own version is a Central
  // deployment that ships no change (compose-ai-tools#5532). Consumers track the BOM through
  // Central (Renovate), so they only ever see versions that were uploaded.
  if (publishSet == null || publishSet.isNotEmpty()) dependsOn(":bom:publishToMavenCentral")
  projectsToPublish.forEach { dependsOn("$it:publishToMavenCentral") }
}

tasks.register("publishPlayersToMavenLocal") {
  group = "publishing"
  description = "Publishes every player artifact this repository owns to mavenLocal."
  dependsOn(":bom:publishToMavenLocal")
  publishedProjects.keys.forEach { dependsOn("$it:publishToMavenLocal") }
}

// What `publishPlayers` would upload, one artifact id per line. Reading it back off the task graph
// rather than re-deriving it in YAML is what lets a release state what it actually published.
// (It fed `record-published.py` until the baseline moved to Central and that script was deleted.)
tasks.register("printPublishSet") {
  group = "publishing"
  description = "Print the artifact id of each module publishPlayers would upload."
  notCompatibleWithConfigurationCache("Reports a configuration-time decision at execution time")
  val ids = projectsToPublish.mapNotNull { publishedProjects[it] }.sorted()
  doLast { ids.forEach(::println) }
}
