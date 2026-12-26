package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.platform.TextToolbar
import androidx.compose.ui.platform.TextToolbarStatus
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertEquals
import kotlinx.cinterop.ExperimentalForeignApi
import platform.CoreGraphics.CGRectMake
import platform.UIKit.UIView
import platform.UIKit.UIWindow

val RcIosTextInputTest by
  testSuite(testConfig = TestConfig.onMainThread()) {
    testFixture {
      object {
        val keyboardTop = mutableStateOf<Double?>(null)
      }
    } asContextForEach
      {
        test("a view made smaller for the keyboard is not covered by it") {
          keyboardTop.value = 500.0

          assertEquals(600, covered(keyboardTop, bottom = 800.0, ime = 600))
          assertEquals(400, covered(keyboardTop, bottom = 700.0, ime = 600))
          assertEquals(0, covered(keyboardTop, bottom = 500.0, ime = 600))
          assertEquals(0, covered(keyboardTop, bottom = 450.0, ime = 600))
        }

        test("the keyboard covers no more than it has reached") {
          keyboardTop.value = 500.0
          assertEquals(120, covered(keyboardTop, bottom = 800.0, ime = 120))

          // On its way out: iOS tells where it ends up, below the window.
          keyboardTop.value = 800.0
          assertEquals(120, covered(keyboardTop, bottom = 800.0, ime = 120))

          // Open before the player was shown.
          keyboardTop.value = null
          assertEquals(120, covered(keyboardTop, bottom = 800.0, ime = 120))
        }

        test("a menu that has nothing to show is taken back too") {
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
  }

/**
 * One window for every test, which is never let go: iOS closes the scene of the last window
 * released the next time the main run loop turns, and in a test process that crashes, in whatever
 * test it is.
 */
@OptIn(ExperimentalForeignApi::class)
private val window by lazy { UIWindow(frame = CGRectMake(0.0, 0.0, 400.0, 800.0)) }

/** What is covered, in pixels at two a point, of a view ending at [bottom] of a window of 800. */
@OptIn(ExperimentalForeignApi::class)
private fun covered(keyboardTop: MutableState<Double?>, bottom: Double, ime: Int): Int {
  val view = UIView(frame = CGRectMake(0.0, 50.0, 400.0, bottom - 50.0))
  window.addSubview(view)
  return RcKeyboardOverlap(WindowInsets(bottom = ime), view, keyboardTop).getBottom(Density(2f))
}
