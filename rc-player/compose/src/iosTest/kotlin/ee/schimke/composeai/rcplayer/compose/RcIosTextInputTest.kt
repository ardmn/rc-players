package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.platform.TextToolbar
import androidx.compose.ui.platform.TextToolbarStatus
import androidx.compose.ui.unit.Density
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.cinterop.ExperimentalForeignApi
import platform.CoreGraphics.CGRectMake
import platform.UIKit.UIView
import platform.UIKit.UIWindow

@OptIn(ExperimentalForeignApi::class)
class RcIosTextInputTest {
  private val keyboardTop = mutableStateOf<Double?>(null)

  /** What is covered, in pixels at two a point, of a view ending at [bottom] of a window of 800. */
  private fun covered(bottom: Double, ime: Int): Int {
    val window = UIWindow(frame = CGRectMake(0.0, 0.0, 400.0, 800.0))
    val view = UIView(frame = CGRectMake(0.0, 50.0, 400.0, bottom - 50.0))
    window.addSubview(view)
    return RcKeyboardOverlap(WindowInsets(bottom = ime), view, keyboardTop).getBottom(Density(2f))
  }

  @Test
  fun aViewMadeSmallerForTheKeyboardIsNotCoveredByIt() {
    keyboardTop.value = 500.0

    assertEquals(600, covered(bottom = 800.0, ime = 600))
    assertEquals(400, covered(bottom = 700.0, ime = 600))
    assertEquals(0, covered(bottom = 500.0, ime = 600))
    assertEquals(0, covered(bottom = 450.0, ime = 600))
  }

  @Test
  fun theKeyboardCoversNoMoreThanItHasReached() {
    keyboardTop.value = 500.0
    assertEquals(120, covered(bottom = 800.0, ime = 120))

    // On its way out: iOS tells where it ends up, below the window.
    keyboardTop.value = 800.0
    assertEquals(120, covered(bottom = 800.0, ime = 120))

    // Open before the player was shown.
    keyboardTop.value = null
    assertEquals(120, covered(bottom = 800.0, ime = 120))
  }

  @Test
  fun aMenuThatHasNothingToShowIsTakenBackToo() {
    val calls = mutableListOf<String>()
    val menu =
      RcTextInputMenu(
        object : TextToolbar {
          // What Compose says of a menu without items.
          override val status = TextToolbarStatus.Hidden

          override fun showMenu(
            rect: Rect,
            onCopyRequested: (() -> Unit)?,
            onPasteRequested: (() -> Unit)?,
            onCutRequested: (() -> Unit)?,
            onSelectAllRequested: (() -> Unit)?,
          ) {
            calls += "show"
          }

          override fun hide() {
            calls += "hide"
          }
        },
      )

    menu.showMenu(Rect.Zero)
    assertEquals(TextToolbarStatus.Shown, menu.status)

    menu.hide()
    assertEquals(TextToolbarStatus.Hidden, menu.status)
    assertEquals(listOf("show", "hide"), calls)
  }
}
