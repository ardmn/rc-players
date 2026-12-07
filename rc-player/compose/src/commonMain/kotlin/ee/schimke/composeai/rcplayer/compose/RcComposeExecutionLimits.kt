package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.Spacer
import androidx.compose.runtime.Composable
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.snapshots.SnapshotStateMap
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent

/** AndroidX's default `Limits.MAX_OP_COUNT` for a Compose draw. */
internal const val DEFAULT_MAXIMUM_DRAW_OPERATIONS = 20_000

/**
 * Execution limits supplied by the host for a Compose player.
 *
 * @property maximumDrawOperations Maximum number of visited operations and loop iterations per
 *   outer draw. Synchronous draws within that draw share its count. Independent canvases and
 *   embedded documents keep separate counts. An embedded player uses the host's limit.
 */
public data class RcComposeExecutionLimits(
  public val maximumDrawOperations: Int = DEFAULT_MAXIMUM_DRAW_OPERATIONS,
) {
  init {
    require(maximumDrawOperations > 0) { "maximumDrawOperations must be positive" }
  }
}

/**
 * Plays encoded [bytes] with the host's [executionLimits]. The limits apply after preparation, when
 * the player draws.
 */
@Composable
public fun RcComposePlayer(
  bytes: ByteArray,
  executionLimits: RcComposeExecutionLimits,
  modifier: Modifier = Modifier,
  theme: RcPlayerTheme = RcPlayerTheme.System,
  namedValues: SnapshotStateMap<String, RcNamedValue> = rememberRcNamedValues(),
  onEvent: (RcPlayerEvent) -> Unit = {},
  typefaces: RcTypefaceLoader = RcTypefaceLoader.Default,
  systemColors: (name: String) -> Color? = rememberRcPlatformSystemColors(),
  customComponents: RcCustomComponentRegistry = RcCustomComponentRegistry.Empty,
) {
  val prepared = rememberRcPreparedDocument(bytes) ?: return Spacer(modifier)
  RcComposePlayer(
    prepared = prepared,
    executionLimits = executionLimits,
    modifier = modifier,
    theme = theme,
    namedValues = namedValues,
    onEvent = onEvent,
    typefaces = typefaces,
    systemColors = systemColors,
    customComponents = customComponents,
  )
}

/**
 * Plays [prepared] with the host's [executionLimits]. Replacing the limits takes effect at the next
 * outer draw and preserves the player's session.
 */
@Composable
public fun RcComposePlayer(
  prepared: RcPreparedDocument,
  executionLimits: RcComposeExecutionLimits,
  modifier: Modifier = Modifier,
  theme: RcPlayerTheme = RcPlayerTheme.System,
  namedValues: SnapshotStateMap<String, RcNamedValue> = rememberRcNamedValues(),
  onEvent: (RcPlayerEvent) -> Unit = {},
  typefaces: RcTypefaceLoader = RcTypefaceLoader.Default,
  systemColors: (name: String) -> Color? = rememberRcPlatformSystemColors(),
  customComponents: RcCustomComponentRegistry = RcCustomComponentRegistry.Empty,
) {
  val drawOperationLimit = remember { mutableIntStateOf(executionLimits.maximumDrawOperations) }
  SideEffect { drawOperationLimit.intValue = executionLimits.maximumDrawOperations }
  RcComposePlayerResolved(
    prepared = prepared,
    modifier = modifier,
    theme = theme.resolve(),
    namedValues = namedValues,
    onEvent = onEvent,
    typefaces = typefaces,
    systemColors = systemColors,
    customComponents = customComponents,
    drawOperationLimit = drawOperationLimit,
  )
}
