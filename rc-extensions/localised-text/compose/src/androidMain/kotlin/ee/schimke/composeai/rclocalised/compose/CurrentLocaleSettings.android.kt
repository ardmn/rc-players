package ee.schimke.composeai.rclocalised.compose

import android.text.format.DateFormat
import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext

@Composable
public actual fun currentLocaleSettings(): RcLocaleSettings {
  // The app's own language, where it has one. A change of either setting is a new configuration.
  val locale = LocalConfiguration.current.locales[0]
  val hour24 = DateFormat.is24HourFormat(LocalContext.current)
  return RcLocaleSettings(locale.toLanguageTag(), hour24 = hour24)
}
