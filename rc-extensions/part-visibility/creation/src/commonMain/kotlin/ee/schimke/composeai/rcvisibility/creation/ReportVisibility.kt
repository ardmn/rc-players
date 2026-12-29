package ee.schimke.composeai.rcvisibility.creation

import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.extension
import ee.schimke.composeai.rccreation.compose.state.RemoteString
import ee.schimke.composeai.rcvisibility.ExperimentalRcPartVisibility
import ee.schimke.composeai.rcvisibility.RcReportVisibility
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds

/**
 * Names the component this modifies as a part of the document, whose visibility the app is told of:
 * once [share] of it has been on the screen for [after] without a break, and when it leaves.
 *
 * ```
 * RemoteRow(RemoteModifier.reportVisibility("session", session.id.rs)) { … }
 * ```
 *
 * [value] says which one it is of several with the same [name]. A [share] of 0 is any of it. The
 * app chooses which names it listens to; the player reports no others. A component with no size is
 * never visible.
 */
@ExperimentalRcPartVisibility
public fun RemoteModifier.reportVisibility(
  name: String,
  value: RemoteString? = null,
  share: Float = 0.5f,
  after: Duration = 1.seconds,
): RemoteModifier {
  val afterMillis = after.inWholeMilliseconds
  require(afterMillis in 0..Int.MAX_VALUE) { "$after is not a time a part can be visible for" }
  return extension { RcReportVisibility(name, value?.let(::id), share, afterMillis.toInt()) }
}
