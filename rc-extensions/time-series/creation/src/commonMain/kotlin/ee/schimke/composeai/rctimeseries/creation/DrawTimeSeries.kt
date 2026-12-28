package ee.schimke.composeai.rctimeseries.creation

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.remember
import ee.schimke.composeai.rccreation.common.AnimatedFloatExpression
import ee.schimke.composeai.rccreation.common.RemoteContext
import ee.schimke.composeai.rccreation.common.TouchStop
import ee.schimke.composeai.rccreation.compose.capture.writer
import ee.schimke.composeai.rccreation.compose.layout.RemoteDrawScope
import ee.schimke.composeai.rccreation.compose.layout.drawExtension
import ee.schimke.composeai.rccreation.compose.layout.remoteItemFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemotePaint
import ee.schimke.composeai.rccreation.compose.state.rf
import ee.schimke.composeai.rctimeseries.ExperimentalRcTimeSeries
import ee.schimke.composeai.rctimeseries.RcDrawTimeBand
import ee.schimke.composeai.rctimeseries.RcDrawTimeSeries
import ee.schimke.composeai.rctimeseries.RcTimeDrawing

/** Draws [series] as a line [width] wide, over the whole canvas and in the colour of [paint]. */
@ExperimentalRcTimeSeries
public fun RemoteDrawScope.drawTimeLine(
  scale: RemoteTimeScale,
  series: RemoteTimeSeries,
  width: RemoteFloat,
  paint: RemotePaint,
): Unit = drawTimeSeries(scale, series, RcTimeDrawing.Line, width, paint)

/**
 * Fills what is between [series] and 0, or the bottom of the graph when that is above 0. When it
 * [fades], the colour of [paint] is what it has at the top of the graph.
 */
@ExperimentalRcTimeSeries
public fun RemoteDrawScope.drawTimeArea(
  scale: RemoteTimeScale,
  series: RemoteTimeSeries,
  paint: RemotePaint,
  fades: Boolean = false,
) {
  val drawing = if (fades) RcTimeDrawing.FadingArea else RcTimeDrawing.Area
  drawTimeSeries(scale, series, drawing, 0f.rf, paint)
}

/** Draws a bar for each value of [buckets], which [rememberBuckets] made, [space] apart. */
@ExperimentalRcTimeSeries
public fun RemoteDrawScope.drawTimeBars(
  scale: RemoteTimeScale,
  buckets: RemoteTimeSeries,
  space: RemoteFloat,
  paint: RemotePaint,
): Unit = drawTimeSeries(scale, buckets, RcTimeDrawing.Bars, space, paint)

private fun RemoteDrawScope.drawTimeSeries(
  scale: RemoteTimeScale,
  series: RemoteTimeSeries,
  drawing: RcTimeDrawing,
  size: RemoteFloat,
  paint: RemotePaint,
) {
  drawExtension(paint) { RcDrawTimeSeries(id(scale.id), id(series.id), drawing, float(size)) }
}

/** Fills what is between [low] and [high], where both have a value. */
@ExperimentalRcTimeSeries
public fun RemoteDrawScope.drawTimeBand(
  scale: RemoteTimeScale,
  low: RemoteTimeSeries,
  high: RemoteTimeSeries,
  paint: RemotePaint,
) {
  drawExtension(paint) { RcDrawTimeBand(id(scale.id), id(low.id), id(high.id)) }
}

/**
 * Where a finger was last dragged to across a graph, as [position] from 0 at its left to 1. It is
 * at the right, the newest, until then. The graph's canvas says it is what is touched, with
 * [followTouch].
 */
@Stable
@ExperimentalRcTimeSeries
public class RemoteTimeScrub internal constructor() {
  public val position: RemoteFloat = remoteItemFloat()
}

@Composable
@ExperimentalRcTimeSeries
public fun rememberTimeScrub(): RemoteTimeScrub = remember { RemoteTimeScrub() }

/** Has a drag across this canvas move [scrub]. Call it once, in the one canvas that moves it. */
@ExperimentalRcTimeSeries
public fun RemoteDrawScope.followTouch(scrub: RemoteTimeScrub) {
  // Remote Compose's own operation: it moves a value with the finger over the component it is in.
  val state = remoteComposeCreationState
  state.writer.addTouchExpression(
    id = state.getId(scrub.position),
    value = 1f,
    min = 0f,
    max = 1f,
    velocityId = 0f,
    touchEffects = 0,
    expression =
      floatArrayOf(
        RemoteContext.FLOAT_TOUCH_POS_X,
        state.getFloatId(width),
        AnimatedFloatExpression.DIV,
      ),
    stopMode = TouchStop.ABSOLUTE_POS,
  )
}
