package ee.schimke.composeai.rcwidget.creation

import ee.schimke.composeai.rccreation.compose.layout.RemoteOffset
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat

// The alpha25 creation fork passes `RemoteOffset` to `RemoteDrawScope.drawRoundRect`, whereas
// AndroidX `1.0.0-alpha26` introduced `RemoteCornerRadius`. Excluded from
// `generateAndroidxBinding`; remove once the creation fork re-syncs to alpha26.
internal fun rcCornerRadius(x: RemoteFloat, y: RemoteFloat = x): RemoteOffset = RemoteOffset(x, y)
