package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.waitForUpOrCancellation
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.text.input.selectAll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.State
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.PointerEventTimeoutCancellationException
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalTextToolbar
import androidx.compose.ui.platform.TextToolbar
import androidx.compose.ui.platform.TextToolbarStatus
import androidx.compose.ui.text.input.PlatformImeOptions
import androidx.compose.ui.uikit.LocalUIViewController
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import kotlin.math.roundToInt
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.useContents
import platform.CoreGraphics.CGPointMake
import platform.CoreGraphics.CGRectGetMinY
import platform.CoreGraphics.CGRectIsEmpty
import platform.Foundation.NSNotificationCenter
import platform.Foundation.NSValue
import platform.UIKit.CGRectValue
import platform.UIKit.UIKeyboardFrameEndUserInfoKey
import platform.UIKit.UIKeyboardWillChangeFrameNotification
import platform.UIKit.UITextContentType
import platform.UIKit.UITextContentTypeCreditCardNumber
import platform.UIKit.UITextContentTypeEmailAddress
import platform.UIKit.UITextContentTypeFamilyName
import platform.UIKit.UITextContentTypeFullStreetAddress
import platform.UIKit.UITextContentTypeGivenName
import platform.UIKit.UITextContentTypeName
import platform.UIKit.UITextContentTypeNewPassword
import platform.UIKit.UITextContentTypeOneTimeCode
import platform.UIKit.UITextContentTypePassword
import platform.UIKit.UITextContentTypePostalCode
import platform.UIKit.UITextContentTypeTelephoneNumber
import platform.UIKit.UITextContentTypeUsername
import platform.UIKit.UIView

/**
 * [content] with its text inputs edited for [host], and kept above the keyboard. The controller
 * must leave that to it (`OnFocusBehavior.DoNothing`).
 */
@Composable
internal fun RcIosTextInputs(host: RcTextInputHost, content: @Composable () -> Unit) {
  val keyboard =
    RcKeyboardOverlap(WindowInsets.ime, LocalUIViewController.current.view, rememberKeyboardTop())
  val menu = LocalTextToolbar.current
  CompositionLocalProvider(
    LocalRcTextInputHost provides host,
    LocalRcAutofillImeOptions provides ::autofillImeOptions,
    LocalRcTextInputTouch provides ::rcTextInputStart,
    LocalTextToolbar provides remember(menu) { RcTextInputMenu(menu) },
  ) {
    RcKeyboardViewport(keyboard, content)
  }
}

/**
 * Where on the screen the top of the keyboard is going to be, as iOS tells before it moves it. Null
 * until then.
 */
@OptIn(ExperimentalForeignApi::class)
@Composable
private fun rememberKeyboardTop(): State<Double?> {
  val top = remember { mutableStateOf<Double?>(null) }
  DisposableEffect(top) {
    val notifications = NSNotificationCenter.defaultCenter
    val observer =
      notifications.addObserverForName(
        name = UIKeyboardWillChangeFrameNotification,
        `object` = null,
        queue = null,
      ) { notification ->
        val frame = notification?.userInfo?.get(UIKeyboardFrameEndUserInfoKey) as? NSValue
        top.value = frame?.CGRectValue()?.takeUnless(::CGRectIsEmpty)?.let(::CGRectGetMinY)
      }
    onDispose { notifications.removeObserver(observer) }
  }
  return top
}

/**
 * The part of [view] the keyboard covers now.
 *
 * Compose's [ime] insets move with the keyboard, but are worked out for the frame the view had when
 * the keyboard started to move. SwiftUI makes a view smaller for the keyboard after that, unless
 * told not to (`.ignoresSafeArea(.keyboard)`), and none of it is covered then: the insets are at
 * most what a keyboard at [keyboardTop] covers of the frame the view has.
 */
@Stable
internal class RcKeyboardOverlap(
  private val ime: WindowInsets,
  private val view: UIView,
  private val keyboardTop: State<Double?>,
) : WindowInsets {
  @OptIn(ExperimentalForeignApi::class)
  override fun getBottom(density: Density): Int {
    val moving = ime.getBottom(density)
    val window = view.window ?: return moving
    val top = CGPointMake(0.0, keyboardTop.value ?: return moving)
    val screen = window.screen.coordinateSpace
    val topInWindow = window.convertPoint(top, fromCoordinateSpace = screen).useContents { y }
    // On its way out of the window, still covering a part.
    if (topInWindow >= window.bounds.useContents { size.height }) return moving
    val topInView = view.convertPoint(top, fromCoordinateSpace = screen).useContents { y }
    val covered = view.bounds.useContents { size.height } - topInView
    return moving.coerceAtMost((covered * density.density).roundToInt().coerceAtLeast(0))
  }

  override fun getLeft(density: Density, layoutDirection: LayoutDirection): Int = 0

  override fun getTop(density: Density): Int = 0

  override fun getRight(density: Density, layoutDirection: LayoutDirection): Int = 0
}

/**
 * The [menu] iOS shows for a field ("Paste", "Select All"), which counts as shown from when it is
 * asked for.
 *
 * Compose (1.12.2) asks for one as an empty field is tapped again, and takes that back when the
 * user types, but only from a menu that is on the screen. One without any items never is: it was
 * still asked for, and came up over the text when the field moved, or grew by a line.
 */
internal class RcTextInputMenu(private val menu: TextToolbar) : TextToolbar {
  override var status = TextToolbarStatus.Hidden
    private set

  override fun showMenu(
    rect: Rect,
    onCopyRequested: (() -> Unit)?,
    onPasteRequested: (() -> Unit)?,
    onCutRequested: (() -> Unit)?,
    onSelectAllRequested: (() -> Unit)?,
  ) {
    status = TextToolbarStatus.Shown
    menu.showMenu(rect, onCopyRequested, onPasteRequested, onCutRequested, onSelectAllRequested)
  }

  override fun hide() {
    status = TextToolbarStatus.Hidden
    menu.hide()
  }
}

/**
 * Makes the touch that starts the editing of [field] do what it does to the system's fields.
 *
 * A tap only starts it. Compose (1.12.2) asks for the menu after every tap that leaves the cursor
 * where it was, this one included; from 1.13.0 only when the field was being edited already. A
 * finger held on the field starts it too, which Compose leaves out.
 */
internal fun rcTextInputStart(field: RcTextInputField, focus: RcTextInputFocus): Modifier =
  Modifier.pointerInput(field, focus) {
    awaitEachGesture {
      // The initial pass, before Compose. A touch that stops a scroll is consumed by then.
      awaitFirstDown(pass = PointerEventPass.Initial)
      if (focus.field === field) return@awaitEachGesture
      try {
        val tap =
          withTimeout(viewConfiguration.longPressTimeoutMillis) {
            waitForUpOrCancellation(PointerEventPass.Initial)
          } ?: return@awaitEachGesture
        if (field.state.text.isEmpty()) {
          tap.consume()
          field.focusRequester.requestFocus()
        } else {
          // Compose places the cursor next. With all selected, that is never where it was.
          field.state.edit { selectAll() }
        }
      } catch (_: PointerEventTimeoutCancellationException) {
        field.focusRequester.requestFocus()
      }
    }
  }

/** Lets iOS offer what it knows for a field: a contact's data, a password, the code of an SMS. */
@OptIn(ExperimentalComposeUiApi::class)
private fun autofillImeOptions(contentType: Int): PlatformImeOptions? {
  val type: UITextContentType =
    when (contentType) {
      TextInputContent.PERSON_NAME -> UITextContentTypeName
      TextInputContent.PERSON_FIRST_NAME -> UITextContentTypeGivenName
      TextInputContent.PERSON_LAST_NAME -> UITextContentTypeFamilyName
      TextInputContent.EMAIL_ADDRESS -> UITextContentTypeEmailAddress
      TextInputContent.PHONE_NUMBER -> UITextContentTypeTelephoneNumber
      TextInputContent.USERNAME -> UITextContentTypeUsername
      TextInputContent.PASSWORD -> UITextContentTypePassword
      TextInputContent.NEW_PASSWORD -> UITextContentTypeNewPassword
      TextInputContent.ONE_TIME_CODE -> UITextContentTypeOneTimeCode
      TextInputContent.POSTAL_ADDRESS -> UITextContentTypeFullStreetAddress
      TextInputContent.POSTAL_CODE -> UITextContentTypePostalCode
      TextInputContent.CREDIT_CARD_NUMBER -> UITextContentTypeCreditCardNumber
      // The other credit card types need iOS 17.
      else -> null
    } ?: return null
  return PlatformImeOptions { textContentType(type) }
}
