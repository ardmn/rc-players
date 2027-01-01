package ee.schimke.composeai.rcreactive

/** Marks reactive data, an experiment whose API and format may change at any time. */
@RequiresOptIn(message = "Reactive data is an experiment.")
@Retention(AnnotationRetention.BINARY)
@Target(
  AnnotationTarget.CLASS,
  AnnotationTarget.CONSTRUCTOR,
  AnnotationTarget.FUNCTION,
  AnnotationTarget.PROPERTY,
  AnnotationTarget.TYPEALIAS,
)
public annotation class ExperimentalRcReactiveData
