package ee.schimke.composeai.rcmedia

/**
 * Marks the live media operations: an experiment in showing cameras and videos inside a Remote
 * Compose document. The operations are an extension of this library's own, which no player decodes
 * unless its host opts in, and their format may change without notice.
 */
@RequiresOptIn(
  message =
    "Live media operations are an experiment: their format and API may change without notice, " +
      "and only a player that opts in can play a document that uses them.",
  level = RequiresOptIn.Level.ERROR,
)
@Retention(AnnotationRetention.BINARY)
@Target(AnnotationTarget.CLASS, AnnotationTarget.FUNCTION, AnnotationTarget.PROPERTY)
public annotation class ExperimentalRcLiveMedia
