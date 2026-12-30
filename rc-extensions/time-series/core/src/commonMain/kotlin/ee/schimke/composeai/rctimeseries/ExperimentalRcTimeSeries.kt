package ee.schimke.composeai.rctimeseries

/** Marks the time series operations, an experiment whose format may change at any time. */
@RequiresOptIn(message = "Time series operations are an experiment.")
@Retention(AnnotationRetention.BINARY)
@Target(
  AnnotationTarget.CLASS,
  AnnotationTarget.CONSTRUCTOR,
  AnnotationTarget.FUNCTION,
  AnnotationTarget.PROPERTY,
)
public annotation class ExperimentalRcTimeSeries
