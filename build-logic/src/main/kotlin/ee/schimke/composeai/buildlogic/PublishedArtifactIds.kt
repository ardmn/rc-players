package ee.schimke.composeai.buildlogic

/**
 * The artifact id each published project carries, addressed by project path.
 *
 * A table rather than a rule. The sibling repositories derive the id by flattening the project path
 * (`:data-theme-core` -> `data-theme-core`) and that holds for all but one of the projects here —
 * but `:third-party-remote-compose-player-dist` publishes as `remote-compose-player-js-dist`, and a
 * rule with one exception silently written into it is worse than a list.
 *
 * Something has to know this mapping outside the module that declares it: `project.version` is set
 * while the plugin is applied, long before `composeAiMavenPublishing { artifactId = … }` has run,
 * and both the publish set and `:bom`'s constraints name modules by artifact id while Gradle
 * addresses them by path. `PublishedArtifactIdsTest` reads the real build files and fails if this
 * table and the declarations disagree in either direction, so the duplication cannot rot.
 */
object PublishedArtifactIds {
  val byProjectPath: Map<String, String> =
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
      ":rc-widget-core" to "rc-widget-core",
      ":rc-widget-creation" to "rc-widget-creation",
      ":rc-widget-creation-androidx" to "rc-widget-creation-androidx",
      ":rc-widget-launcher-core" to "rc-widget-launcher-core",
      ":rc-widget-launcher-cmp" to "rc-widget-launcher-cmp",
      ":rc-widget-launcher" to "rc-widget-launcher",
      ":rc-widget-wear" to "rc-widget-wear",
      ":rc-widget-wear-live" to "rc-widget-wear-live",
      ":rc-creation-writer" to "rc-creation-writer",
      ":rc-creation-expression" to "rc-creation-expression",
      ":rc-creation-compose" to "rc-creation-compose",
      ":rc-creation-compose-ui" to "rc-creation-compose-ui",
      ":rc-creation-foundation" to "rc-creation-foundation",
      ":rc-creation-wear-material3" to "rc-creation-wear-material3",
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
      // The vendored TypeScript player's bundle. Named for what it contains rather than for the
      // project that wraps it, and published under that name since 1.53.x — a coordinate cannot be
      // renamed without stranding every consumer that resolves it.
      ":third-party-remote-compose-player-dist" to "remote-compose-player-js-dist",
    )

  /** The artifact id for [projectPath], or null when that project publishes nothing. */
  fun forProjectPath(projectPath: String): String? = byProjectPath[projectPath]
}
