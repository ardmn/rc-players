package ee.schimke.composeai.rcwidget.creation

import ee.schimke.composeai.rccreation.compose.layout.RemoteCornerRadius
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat

internal fun rcCornerRadius(x: RemoteFloat, y: RemoteFloat = x): RemoteCornerRadius =
  RemoteCornerRadius(x, y)
