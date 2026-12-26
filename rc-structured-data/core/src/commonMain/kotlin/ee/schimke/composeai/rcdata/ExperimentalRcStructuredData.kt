package ee.schimke.composeai.rcdata

/**
 * Marks the structured data operations: an experiment in reading JSON, protobuf and XML inside a
 * Remote Compose document. The operations are an extension of this library's own, which no player
 * decodes unless its host opts in here, and their format may change without notice.
 */
@RequiresOptIn(
  message =
    "Structured data operations are an experiment: their format and API may change without notice, " +
      "and only a player that opts in can play a document that uses them.",
  level = RequiresOptIn.Level.ERROR,
)
@Retention(AnnotationRetention.BINARY)
@Target(AnnotationTarget.CLASS, AnnotationTarget.FUNCTION, AnnotationTarget.PROPERTY)
public annotation class ExperimentalRcStructuredData
