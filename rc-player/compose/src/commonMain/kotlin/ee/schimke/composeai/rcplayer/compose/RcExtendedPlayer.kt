package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.Spacer
import androidx.compose.runtime.Composable
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.snapshots.SnapshotStateMap
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent

/** Plays encoded [bytes] that may use the operations of [extensions]. */
@Composable
@ExperimentalRcPlayerApi
@ExperimentalRcWireExtension
public fun RcComposePlayer(
  bytes: ByteArray,
  extensions: RcPlayerExtensions,
  modifier: Modifier = Modifier,
  theme: RcPlayerTheme = RcPlayerTheme.System,
  namedValues: SnapshotStateMap<String, RcNamedValue> = rememberRcNamedValues(),
  onEvent: (RcPlayerEvent) -> Unit = {},
  typefaces: RcTypefaceLoader = RcTypefaceLoader.Default,
  systemColors: (name: String) -> Color? = rememberRcPlatformSystemColors(),
  customComponents: RcCustomComponentRegistry = RcCustomComponentRegistry.Empty,
  executionLimits: RcComposeExecutionLimits = RcComposeExecutionLimits(),
) {
  val prepared = rememberRcPreparedDocument(bytes, extensions) ?: return Spacer(modifier)
  RcComposePlayer(
    prepared,
    extensions,
    modifier,
    theme,
    namedValues,
    onEvent,
    typefaces,
    systemColors,
    customComponents,
    executionLimits,
  )
}

/**
 * Plays a [document] that may use the operations of [extensions]. Decode it with their
 * [RcPlayerExtensions.wire].
 */
@Composable
@ExperimentalRcPlayerApi
@ExperimentalRcWireExtension
public fun RcComposePlayer(
  document: RcDocument,
  extensions: RcPlayerExtensions,
  modifier: Modifier = Modifier,
  theme: RcPlayerTheme = RcPlayerTheme.System,
  namedValues: SnapshotStateMap<String, RcNamedValue> = rememberRcNamedValues(),
  onEvent: (RcPlayerEvent) -> Unit = {},
  typefaces: RcTypefaceLoader = RcTypefaceLoader.Default,
  systemColors: (name: String) -> Color? = rememberRcPlatformSystemColors(),
  customComponents: RcCustomComponentRegistry = RcCustomComponentRegistry.Empty,
  executionLimits: RcComposeExecutionLimits = RcComposeExecutionLimits(),
) {
  val prepared = remember(document) { RcPreparedDocument(document) }
  RcComposePlayer(
    prepared,
    extensions,
    modifier,
    theme,
    namedValues,
    onEvent,
    typefaces,
    systemColors,
    customComponents,
    executionLimits,
  )
}

/** Plays a [prepared] document that may use the operations of [extensions]. */
@Composable
@ExperimentalRcPlayerApi
@ExperimentalRcWireExtension
public fun RcComposePlayer(
  prepared: RcPreparedDocument,
  extensions: RcPlayerExtensions,
  modifier: Modifier = Modifier,
  theme: RcPlayerTheme = RcPlayerTheme.System,
  namedValues: SnapshotStateMap<String, RcNamedValue> = rememberRcNamedValues(),
  onEvent: (RcPlayerEvent) -> Unit = {},
  typefaces: RcTypefaceLoader = RcTypefaceLoader.Default,
  systemColors: (name: String) -> Color? = rememberRcPlatformSystemColors(),
  customComponents: RcCustomComponentRegistry = RcCustomComponentRegistry.Empty,
  executionLimits: RcComposeExecutionLimits = RcComposeExecutionLimits(),
) {
  val drawOperationLimit = remember { mutableIntStateOf(executionLimits.maximumDrawOperations) }
  SideEffect { drawOperationLimit.intValue = executionLimits.maximumDrawOperations }
  val rewritten = rememberRcRewritten(prepared::document, prepared, extensions)
  RcComposePlayerResolved(
    prepared = rewritten?.shown ?: prepared,
    modifier = modifier,
    theme = theme.resolve(),
    namedValues = namedValues,
    onEvent = onEvent,
    typefaces = typefaces,
    systemColors = systemColors,
    customComponents = customComponents,
    extensions = extensions,
    drawOperationLimit = drawOperationLimit,
    valueChanges = rewritten?.values,
  )
}
