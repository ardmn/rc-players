package ee.schimke.composeai.rclocalised

/**
 * Marks the localised text operations: values a player turns into text in its reader's language.
 * They are an extension of this library's own, which no player decodes unless its host passes it
 * the extension, and their format may change without notice.
 */
@RequiresOptIn(
  message =
    "Localised text operations are an experiment: their format and API may change without notice, " +
      "and only a player that is given the extension shows them.",
  level = RequiresOptIn.Level.ERROR,
)
@Retention(AnnotationRetention.BINARY)
@Target(AnnotationTarget.CLASS, AnnotationTarget.FUNCTION, AnnotationTarget.PROPERTY)
public annotation class ExperimentalRcLocalisedText
