package ee.schimke.composeai.rcwidget.creation.androidx

import androidx.compose.remote.creation.compose.layout.RemoteCornerRadius
import androidx.compose.remote.creation.compose.state.RemoteFloat

// AndroidX `1.0.0-alpha26` counterpart to `:rc-widget-creation`'s `RcCornerRadiusCompat.kt`.
internal fun rcCornerRadius(x: RemoteFloat, y: RemoteFloat = x): RemoteCornerRadius =
  RemoteCornerRadius(x, y)
