package ee.schimke.composeai.rclocalised.compose

import androidx.compose.runtime.Composable
import androidx.compose.ui.text.intl.Locale

@Composable
public actual fun currentLocaleSettings(): RcLocaleSettings =
  RcLocaleSettings(Locale.current.toLanguageTag())
