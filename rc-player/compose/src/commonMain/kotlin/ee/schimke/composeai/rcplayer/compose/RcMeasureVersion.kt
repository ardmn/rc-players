package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.Composable
import androidx.compose.runtime.ProvidableCompositionLocal
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.staticCompositionLocalOf
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState

/**
 * The measure version (`FEATURE_MEASURE_VERSION`, header key 17) [RcComposePlayer] lays out a
 * document with when the document declares none. A document's own declared version always wins.
 *
 * Defaults to [RcHeader.MEASURE_VERSION_DEFAULT] (5, `COMPOSITIONAL_MEASURE`), as androidx-main
 * reads an undeclared document. Every released AndroidX player to date (`remote-core` 1.0.0-alpha26
 * included, whose `LayoutManager.DEFAULT_MEASURE_TYPE` is still 4) and the Android 16 platform
 * player read one as [RcHeader.MEASURE_VERSION_ENFORCE_CONSTRAINTS] (4), and their writers declare
 * no version: a host playing documents written for them can provide 4 here to lay them out as their
 * author saw them:
 * ```
 * CompositionLocalProvider(
 *   LocalRcDefaultMeasureVersion provides RcHeader.MEASURE_VERSION_ENFORCE_CONSTRAINTS
 * ) {
 *   RcComposePlayer(bytes)
 * }
 * ```
 *
 * Nested and embedded players inherit it.
 */
public val LocalRcDefaultMeasureVersion: ProvidableCompositionLocal<Int> =
  staticCompositionLocalOf {
    RcHeader.MEASURE_VERSION_DEFAULT
  }

/**
 * Whether the playing document is laid out by measure version 5 or later: its declared version, or
 * the host's [LocalRcDefaultMeasureVersion] when it declares none.
 */
@Composable
@ReadOnlyComposable
internal fun RcPlayerState.compositionalMeasure(): Boolean =
  document.header.measureVersion(LocalRcDefaultMeasureVersion.current) >=
    RcHeader.MEASURE_VERSION_COMPOSITIONAL
