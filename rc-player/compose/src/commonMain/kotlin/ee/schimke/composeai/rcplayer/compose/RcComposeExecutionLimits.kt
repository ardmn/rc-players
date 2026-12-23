package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.Spacer
import androidx.compose.runtime.Composable
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.snapshots.SnapshotStateMap
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import ee.schimke.composeai.rcplayer.runtime.DEFAULT_MAXIMUM_CLICK_REENTRANCY_DEPTH
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import ee.schimke.composeai.rcplayer.runtime.requireClickReentrancyDepth

/** AndroidX's default `Limits.MAX_OP_COUNT` for a Compose draw. */
internal const val DEFAULT_MAXIMUM_DRAW_OPERATIONS = 20_000

/** Why a hidden member exists. */
private const val BINARY_COMPATIBILITY_ONLY = "Callers compiled against 4.20.0 link to this member."

/**
 * Execution limits supplied by the host for a Compose player.
 *
 * @property maximumDrawOperations Maximum number of visited operations and loop iterations per
 *   outer draw. Synchronous draws within that draw share its count. Independent canvases and
 *   embedded documents keep separate counts. An embedded player uses the host's limit.
 * @property maximumClickReentrancyDepth How deep accessibility, inspector and host-action clicks
 *   may nest when a host callback clicks again: `m` lets `m + 1` levels run and refuses the next. A
 *   refused accessibility click reports one [RcPlayerEvent.PlaybackFailure] and answers false; an
 *   inspector click reports it and returns nothing. A pointer press is no level: the refusal
 *   escapes only when the refused level is a host action or click area it runs.
 */
public data class RcComposeExecutionLimits(
  public val maximumDrawOperations: Int = DEFAULT_MAXIMUM_DRAW_OPERATIONS,
  public val maximumClickReentrancyDepth: Int = DEFAULT_MAXIMUM_CLICK_REENTRANCY_DEPTH,
) {
  init {
    require(maximumDrawOperations > 0) { "maximumDrawOperations must be positive" }
    requireClickReentrancyDepth(maximumClickReentrancyDepth)
  }

  /** Keeps `<init>(I)V` and its default bridge of 4.20.0 for compiled callers. */
  @Deprecated(BINARY_COMPATIBILITY_ONLY, level = DeprecationLevel.HIDDEN)
  public constructor(
    maximumDrawOperations: Int = DEFAULT_MAXIMUM_DRAW_OPERATIONS,
  ) : this(maximumDrawOperations, DEFAULT_MAXIMUM_CLICK_REENTRANCY_DEPTH)

  /** Keeps `copy(I)` and its default bridge of 4.20.0 for compiled callers. */
  @Deprecated(BINARY_COMPATIBILITY_ONLY, level = DeprecationLevel.HIDDEN)
  public fun copy(
    maximumDrawOperations: Int = this.maximumDrawOperations,
  ): RcComposeExecutionLimits = copy(maximumDrawOperations, maximumClickReentrancyDepth)
}

/**
 * Plays encoded [bytes] with the host's [executionLimits]. The draw limit applies after
 * preparation, when the player draws; the click limit applies at the next click.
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
 * Plays [prepared] with the host's [executionLimits]. Replacing the limits preserves the player's
 * session: the draw limit takes effect at the next outer draw, the click limit at the next click.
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
    clickReentrancyLimit = executionLimits.maximumClickReentrancyDepth,
  )
}
