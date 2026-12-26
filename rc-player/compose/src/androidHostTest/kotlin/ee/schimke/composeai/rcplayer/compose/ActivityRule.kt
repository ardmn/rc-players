package ee.schimke.composeai.rcplayer.compose

import android.view.View
import android.view.ViewGroup
import androidx.activity.ComponentActivity
import androidx.compose.ui.test.junit4.AndroidComposeTestRule

internal typealias ActivityRule = AndroidComposeTestRule<*, ComponentActivity>

/** The view that Compose draws in, which has the accessibility nodes Android asks for. */
internal fun ActivityRule.composeView(): View =
  generateSequence(listOf<View>(activity.window.decorView)) { level ->
      level
        .flatMap { view ->
          (view as? ViewGroup)
            ?.let { group -> (0 until group.childCount).map(group::getChildAt) }
            .orEmpty()
        }
        .takeIf { it.isNotEmpty() }
    }
    .flatten()
    .first { it.javaClass.simpleName == "AndroidComposeView" }
