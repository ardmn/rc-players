package ee.schimke.composeai.rcvisibility

/** Marks part visibility, an experiment whose format and API may change at any time. */
@RequiresOptIn(message = "Part visibility is an experiment.")
@Retention(AnnotationRetention.BINARY)
@Target(
  AnnotationTarget.CLASS,
  AnnotationTarget.CONSTRUCTOR,
  AnnotationTarget.FUNCTION,
  AnnotationTarget.PROPERTY,
)
public annotation class ExperimentalRcPartVisibility
