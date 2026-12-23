package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.waitForUpOrCancellation
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.text.BasicSecureTextField
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.foundation.text.input.InputTransformation
import androidx.compose.foundation.text.input.KeyboardActionHandler
import androidx.compose.foundation.text.input.TextFieldBuffer
import androidx.compose.foundation.text.input.TextFieldDecorator
import androidx.compose.foundation.text.input.TextFieldLineLimits
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.NonRestartableComposable
import androidx.compose.runtime.ProvidableCompositionLocal
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.focus.FocusManager
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChangedIgnoreConsumed
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.approachLayout
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PlatformImeOptions
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.constrainHeight
import androidx.compose.ui.unit.constrainWidth
import androidx.compose.ui.unit.dp
import ee.schimke.composeai.rcplayer.protocol.RcAccessibilitySemantics
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcTextInputLayout
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import kotlinx.coroutines.flow.collectLatest

/**
 * Makes a document's text inputs (AndroidX `TextInputLayout`) editable, and is told their text.
 *
 * Without one (the default) an input is drawn as the box it extends, as AndroidX's player draws it
 * without text input support. Provide one through [LocalRcTextInputHost] to get a text field in the
 * place of the text the input binds.
 *
 * What the user types belongs to the player, like any value a document changes, and is gone with
 * it. A host that shows the document again, or writes the text itself (to clear a sent message,
 * say), keeps it in the `namedValues` it gives the player:
 * ```
 * RcTextInputHost { name, value, edited ->
 *   if (edited || name in namedValues) namedValues[name] = RcNamedValue.Text(value)
 * }
 * ```
 */
@ExperimentalRcPlayerApi
public fun interface RcTextInputHost {
  /**
   * The text of an input, once when the document is first shown and then each time it changes.
   * [name] is the name the document declares for the string the input binds; an input whose string
   * has none can be edited but is not reported. [edited] tells what the user typed from what the
   * document or the host wrote.
   */
  public fun onTextChanged(name: String, value: String, edited: Boolean)
}

/** The host of the text inputs below; null (the default) leaves them read-only. */
@ExperimentalRcPlayerApi
public val LocalRcTextInputHost: ProvidableCompositionLocal<RcTextInputHost?> =
  staticCompositionLocalOf {
    null
  }

/** The text inputs of a document, found once. */
internal class RcTextInputs(document: RcDocument) {
  /** By component id: the layout tree keeps an input as the box it extends. */
  val byComponentId: Map<Int, RcTextInputLayout> =
    document.operations.filterIsInstance<RcTextInputLayout>().associateBy { it.componentId }

  /** The declared names of the strings the inputs bind, by text id. */
  val names: Map<Int, String> =
    byComponentId.values
      .mapTo(HashSet()) { it.textId }
      .let { bound ->
        document.operations
          .filterIsInstance<RcNamedVariable>()
          .filter { it.type == RcNamedVariable.STRING_TYPE && it.id in bound }
          .associate { it.id to it.name }
      }
}

/** The field that has the focus, among those of a player and of the documents embedded in it. */
internal class RcTextInputFocus {
  var field: RcTextInputField? by mutableStateOf(null)
    private set

  /** The input the touch being handled went down in. */
  var touched: RcTextInputField? = null

  fun gained(field: RcTextInputField) {
    this.field = field
  }

  /** Editing [field] is over, by any way out of it: it keeps what was typed. */
  fun lost(field: RcTextInputField) {
    if (this.field !== field) return
    field.commit()
    this.field = null
  }
}

/** Made by the outermost player for the documents embedded in it. */
internal val LocalRcTextInputFocus = staticCompositionLocalOf<RcTextInputFocus?> { null }

/** The editing of one player's document, or of a stream's: its versions keep it. */
internal class RcTextInputSession(val focus: RcTextInputFocus) {
  /** The inputs of the version shown, by component id. */
  var inputs: Map<Int, RcTextInputLayout> by mutableStateOf(emptyMap())
    private set

  /** The fields being shown. */
  val fields = mutableSetOf<RcTextInputField>()

  private var names: Map<Int, String> = emptyMap()
  private val reported = mutableMapOf<String, String>()
  private lateinit var state: RcPlayerState
  private lateinit var host: RcTextInputHost
  private lateinit var invalidate: () -> Unit

  fun show(
    inputs: RcTextInputs,
    state: RcPlayerState,
    host: RcTextInputHost,
    invalidate: () -> Unit,
  ) {
    this.inputs = inputs.byComponentId
    this.names = inputs.names
    this.state = state
    this.host = host
    this.invalidate = invalidate
    // Typed text is the document's before the action a click runs reads it, whoever clicks.
    state.onBeforeActions = { focus.field?.commit() }
  }

  fun text(textId: Int): String = state.text(textId).orEmpty()

  /** Writes what the user typed. */
  fun write(textId: Int, value: String) {
    state.setText(textId, value)
    report(textId, value, edited = true)
    (state.onValuesChanged ?: invalidate)()
  }

  /** Called when the document may have changed: its strings go to their fields and to the host. */
  fun follow() {
    fields.forEach { it.follow(text(it.textId)) }
    names.keys.forEach { report(it, text(it), edited = false) }
  }

  private fun report(textId: Int, value: String, edited: Boolean) {
    val name = names[textId] ?: return
    if (reported.put(name, value) != value) host.onTextChanged(name, value, edited)
  }
}

/** The session of the document being composed; null where its inputs are read-only. */
internal val LocalRcTextInputSession = staticCompositionLocalOf<RcTextInputSession?> { null }

/** The editing of [prepared]'s inputs, or null without a [RcTextInputHost]. */
@Composable
internal fun rcTextInputSession(
  prepared: RcPreparedDocument,
  state: RcPlayerState,
  invalidate: () -> Unit,
): RcTextInputSession? {
  val host = LocalRcTextInputHost.current ?: return null
  val focus = LocalRcTextInputFocus.current ?: remember { RcTextInputFocus() }
  val session = remember(prepared.lineage, focus) { RcTextInputSession(focus) }
  session.show(prepared.textInputs, state, host, invalidate)
  SideEffect { session.follow() }
  return session
}

/** The field of one input: the text as it is typed, and when that becomes the document's string. */
internal class RcTextInputField(private val session: RcTextInputSession, var textId: Int) {
  /** The document's string as this field last showed or wrote it. */
  private var documentText = Snapshot.withoutReadObservation { session.text(textId) }

  val state = TextFieldState(documentText)
  val focusRequester = FocusRequester()

  /** On the input's box, as [positioned] says. */
  val bringIntoViewRequester = BringIntoViewRequester()
  private var boxSize = IntSize.Zero

  /** The heights of the box and of all it is in. */
  var heights: List<Int> by mutableStateOf(emptyList())
    private set

  fun positioned(box: LayoutCoordinates, edited: Boolean) {
    boxSize = box.size
    if (edited) {
      heights = generateSequence(box) { it.parentCoordinates }.map { it.size.height }.toList()
    }
  }

  /** Scrolls what the input is in until all of its box shows, with a [gap] around it. */
  suspend fun bringIntoView(gap: Float) {
    val (width, height) = boxSize
    bringIntoViewRequester.bringIntoView(Rect(0f, -gap, width.toFloat(), height + gap))
  }

  /** Writes the text into the document, unless it is there already. */
  fun commit() {
    val text = state.text.toString()
    if (text == documentText) return
    documentText = text
    session.write(textId, text)
  }

  /** The document's string is [text]: shown, unless it would replace text not yet written. */
  fun follow(text: String) {
    if (text == documentText) return
    val typing = state.text.toString() != documentText
    documentText = text
    if (!typing) state.setTextAndPlaceCursorAtEnd(text)
  }
}

/** The input the composition is inside of. */
internal data class RcTextInputScope(
  val session: RcTextInputSession,
  val layout: RcTextInputLayout,
  val field: RcTextInputField,
  /** What the document says of the input to a screen reader, which reads it for the field. */
  val accessibility: List<RcAccessibilitySemantics>,
) {
  fun label(): String? =
    accessibility
      .firstOrNull { it.contentDescriptionId != 0 }
      ?.let { session.text(it.contentDescriptionId) }

  fun hint(): String? = layout.hintId.takeIf { it != 0 }?.let(session::text)
}

internal val LocalRcTextInputScope = compositionLocalOf<RcTextInputScope?> { null }

/** The input being composed, when [textId] is the string it edits. */
@Composable
internal fun rcTextInputOf(textId: Int): RcTextInputScope? =
  LocalRcTextInputScope.current?.takeIf { it.layout.textId == textId }

/** `BasicText`, or in its place the field of the [input] whose string it shows. */
@Composable
@NonRestartableComposable
internal fun RcTextOrInput(
  input: RcTextInputScope?,
  text: String,
  modifier: Modifier,
  onTextLayout: (TextLayoutResult) -> Unit,
  style: TextStyle,
  overflow: TextOverflow,
  maxLines: Int,
  autoSize: TextAutoSize? = null,
) {
  if (input != null) {
    // Another document's input in the same place is another field, without the focus of this one.
    key(input.field) { RcTextInput(input, input.label(), input.hint(), style, modifier) }
  } else {
    BasicText(
      text = text,
      modifier = modifier,
      onTextLayout = onTextLayout,
      style = style,
      overflow = overflow,
      maxLines = maxLines,
      autoSize = autoSize,
    )
  }
}

/** The scope of the box [componentId], or null when it is not an input that can be edited. */
@Composable
internal fun rcTextInputScope(
  componentId: Int,
  accessibility: List<RcAccessibilitySemantics>,
  declined: Boolean,
): RcTextInputScope? {
  val session = LocalRcTextInputSession.current ?: return null
  val layout = session.inputs[componentId] ?: return null
  // What takes no click, being invisible, takes no text either.
  if (declined) return null
  val field = remember(session) { RcTextInputField(session, layout.textId) }
  // A stream's next version may have renumbered it.
  field.textId = layout.textId
  return RcTextInputScope(session, layout, field, accessibility)
}

/**
 * A tap anywhere in the input's box, its padding included, focuses its field, and does not reach a
 * clickable the input sits in. What is inside the box comes first: the field itself, or a button.
 */
internal fun Modifier.rcTextInputTarget(scope: RcTextInputScope): Modifier {
  val field = scope.field
  val focus = scope.session.focus
  return bringIntoViewRequester(field.bringIntoViewRequester)
    .onGloballyPositioned { field.positioned(it, edited = focus.field === field) }
    .pointerInput(field, focus) {
      awaitEachGesture {
        val down = awaitFirstDown(requireUnconsumed = false)
        focus.touched = field
        if (down.isConsumed) return@awaitEachGesture
        down.consume()
        val up = waitForUpOrCancellation() ?: return@awaitEachGesture
        up.consume()
        field.focusRequester.requestFocus()
      }
    }
}

/**
 * For the outermost player: a touch outside the input being edited ends editing, as AndroidX's
 * editor does. It ends as the finger lifts, after whatever was pressed, because the document moves
 * when the keyboard goes; or as soon as the finger scrolls something.
 */
internal fun Modifier.rcTextInputDismiss(
  focus: RcTextInputFocus,
  focusManager: FocusManager,
): Modifier =
  pointerInput(focus, focusManager) {
    awaitEachGesture {
      awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
      focus.touched = null
      var scrolls: Boolean
      do {
        // The final pass: the inputs and everything pressed have had the event.
        val event = awaitPointerEvent(PointerEventPass.Final)
        if (focus.field == null || focus.field === focus.touched) return@awaitEachGesture
        scrolls = event.changes.any { it.isConsumed && it.positionChangedIgnoreConsumed() }
      } while (!scrolls && event.changes.any { it.pressed })
      // A tap on another input takes the focus there: the keyboard stays.
      if (scrolls || focus.touched == null) focusManager.clearFocus()
    }
  }

/**
 * The text field of [scope]'s input, in the place of the text component that shows its string. Its
 * attributes work as in AndroidX's `RcTextInputField`: the text is written on every change, or only
 * when editing ends for `FLAG_COMMIT_ON_DONE`.
 */
@Composable
internal fun RcTextInput(
  scope: RcTextInputScope,
  label: String?,
  hint: String?,
  style: TextStyle,
  modifier: Modifier,
) {
  val (session, layout, field) = scope
  val focus = session.focus
  val focusManager = LocalFocusManager.current
  DisposableEffect(field) {
    session.fields += field
    onDispose {
      focus.lost(field)
      session.fields -= field
    }
  }
  val gap = with(LocalDensity.current) { INPUT_GAP.toPx() }
  LaunchedEffect(field, gap) {
    // Compose shows the cursor by itself, and this the whole input. Asked again whenever something
    // changes its height: that may be the keyboard opening, and the input was in sight until then.
    snapshotFlow { if (focus.field === field) field.heights else null }
      .collectLatest { if (it != null) field.bringIntoView(gap) }
  }
  if (!layout.hasFlag(TextInputFlag.COMMIT_ON_DONE)) {
    LaunchedEffect(field) {
      snapshotFlow { field.state.text.toString() }.collect { field.commit() }
    }
  }
  val secure =
    layout.keyboardType == TextInputKeyboard.PASSWORD ||
      layout.keyboardType == TextInputKeyboard.NUMBER_PASSWORD
  // A secure field is a single line by construction.
  val singleLine = secure || layout.hasFlag(TextInputFlag.SINGLE_LINE)
  val filter = remember(layout, singleLine) { RcTextInputFilter(layout, singleLine) }
  val fieldModifier =
    modifier
      .semantics {
        if (label != null) contentDescription = label
        layout.autofillType()?.let { contentType = it }
      }
      .focusRequester(field.focusRequester)
      .onFocusChanged { if (it.isFocused) focus.gained(field) else focus.lost(field) }
      .atFinalSize()
      .then(LocalRcTextInputTouch.current(field, focus))
  val keyboardOptions =
    layout.keyboardOptions(LocalRcAutofillImeOptions.current(layout.contentType))
  val onKeyboardAction = KeyboardActionHandler { performDefault ->
    field.commit()
    when (layout.imeAction) {
      TextInputImeAction.NEXT,
      TextInputImeAction.PREVIOUS -> performDefault()
      else -> focusManager.clearFocus()
    }
  }
  val decorator = TextFieldDecorator { inner ->
    if (field.state.text.isEmpty() && !hint.isNullOrEmpty()) {
      BasicText(
        text = hint,
        style = style.copy(color = style.color.copy(alpha = HINT_ALPHA)),
        maxLines = 1,
      )
    }
    inner()
  }
  if (secure) {
    BasicSecureTextField(
      state = field.state,
      modifier = fieldModifier,
      inputTransformation = filter,
      textStyle = style,
      keyboardOptions = keyboardOptions,
      onKeyboardAction = onKeyboardAction,
      cursorBrush = SolidColor(style.color),
      decorator = decorator,
    )
  } else {
    BasicTextField(
      state = field.state,
      modifier = fieldModifier,
      inputTransformation = filter,
      textStyle = style,
      keyboardOptions = keyboardOptions,
      onKeyboardAction = onKeyboardAction,
      lineLimits =
        if (singleLine) TextFieldLineLimits.SingleLine else TextFieldLineLimits.MultiLine(),
      cursorBrush = SolidColor(style.color),
      decorator = decorator,
    )
  }
}

/**
 * The size the document's layout gives it, at once: components are animated to a new size, and a
 * field that has to grow with its text would scroll the text for as long.
 */
private fun Modifier.atFinalSize(): Modifier =
  approachLayout(isMeasurementApproachInProgress = { false }) { measurable, constraints ->
    val (width, height) = lookaheadSize
    val field = measurable.measure(Constraints.fixed(width, height))
    layout(constraints.constrainWidth(width), constraints.constrainHeight(height)) {
      field.place(0, 0)
    }
  }

private const val HINT_ALPHA = 0.4f

/** What shows above and below the input being edited, if there is anything. */
private val INPUT_GAP = 8.dp

/** AndroidX `TextInputLayout.KEYBOARD_*`. */
private object TextInputKeyboard {
  const val UNSPECIFIED = 0
  const val TEXT = 1
  const val ASCII = 2
  const val NUMBER = 3
  const val PHONE = 4
  const val URI = 5
  const val EMAIL = 6
  const val PASSWORD = 7
  const val NUMBER_PASSWORD = 8
  const val DECIMAL = 9
}

/** AndroidX `TextInputLayout.IME_ACTION_*`. */
private object TextInputImeAction {
  const val NONE = 0
  const val DEFAULT = 1
  const val GO = 2
  const val SEARCH = 3
  const val SEND = 4
  const val PREVIOUS = 5
  const val NEXT = 6
  const val DONE = 7
}

/** AndroidX `TextInputLayout.FLAG_*` bits of `inputFlags`. */
private object TextInputFlag {
  const val SINGLE_LINE = 1
  const val COMMIT_ON_DONE = 2
  const val AUTO_CORRECT = 4
  const val CAPITALIZE_CHARACTERS = 8
  const val CAPITALIZE_WORDS = 16
  const val CAPITALIZE_SENTENCES = 32
}

/** AndroidX `TextInputLayout.FILTER_*`. */
private object TextInputFilter {
  const val NONE = 0
  const val DIGITS = 1
  const val DECIMAL = 2
  const val ALPHANUMERIC = 3
  const val HEXADECIMAL = 4
}

/** AndroidX `TextInputLayout.CONTENT_TYPE_*`: what an input holds, for the platform to fill in. */
internal object TextInputContent {
  const val NONE = 0
  const val PERSON_NAME = 1
  const val PERSON_FIRST_NAME = 2
  const val PERSON_LAST_NAME = 3
  const val EMAIL_ADDRESS = 4
  const val PHONE_NUMBER = 5
  const val USERNAME = 6
  const val PASSWORD = 7
  const val NEW_PASSWORD = 8
  const val ONE_TIME_CODE = 9
  const val POSTAL_ADDRESS = 10
  const val POSTAL_CODE = 11
  const val CREDIT_CARD_NUMBER = 12
  const val CREDIT_CARD_EXPIRATION_DATE = 13
  const val CREDIT_CARD_SECURITY_CODE = 14
}

private fun RcTextInputLayout.hasFlag(flag: Int): Boolean = inputFlags and flag != 0

private fun RcTextInputLayout.keyboardOptions(platform: PlatformImeOptions?): KeyboardOptions =
  KeyboardOptions(
    capitalization =
      when {
        hasFlag(TextInputFlag.CAPITALIZE_CHARACTERS) -> KeyboardCapitalization.Characters
        hasFlag(TextInputFlag.CAPITALIZE_WORDS) -> KeyboardCapitalization.Words
        hasFlag(TextInputFlag.CAPITALIZE_SENTENCES) -> KeyboardCapitalization.Sentences
        else -> KeyboardCapitalization.None
      },
    autoCorrectEnabled = hasFlag(TextInputFlag.AUTO_CORRECT),
    keyboardType =
      when (keyboardType) {
        TextInputKeyboard.ASCII -> KeyboardType.Ascii
        TextInputKeyboard.NUMBER -> KeyboardType.Number
        TextInputKeyboard.PHONE -> KeyboardType.Phone
        TextInputKeyboard.URI -> KeyboardType.Uri
        TextInputKeyboard.EMAIL -> KeyboardType.Email
        TextInputKeyboard.PASSWORD -> KeyboardType.Password
        TextInputKeyboard.NUMBER_PASSWORD -> KeyboardType.NumberPassword
        TextInputKeyboard.DECIMAL -> KeyboardType.Decimal
        else -> KeyboardType.Text // UNSPECIFIED, TEXT
      },
    imeAction =
      when (imeAction) {
        TextInputImeAction.NONE -> ImeAction.None
        TextInputImeAction.GO -> ImeAction.Go
        TextInputImeAction.SEARCH -> ImeAction.Search
        TextInputImeAction.SEND -> ImeAction.Send
        TextInputImeAction.PREVIOUS -> ImeAction.Previous
        TextInputImeAction.NEXT -> ImeAction.Next
        TextInputImeAction.DONE -> ImeAction.Done
        // DEFAULT
        else -> if (hasFlag(TextInputFlag.SINGLE_LINE)) ImeAction.Done else ImeAction.Default
      },
    platformImeOptions = platform,
  )

/**
 * The keyboard options that tell the platform what a field holds ([TextInputContent]), provided by
 * the iOS host: Compose does not pass on the semantics there that say so elsewhere.
 */
internal val LocalRcAutofillImeOptions =
  staticCompositionLocalOf<(contentType: Int) -> PlatformImeOptions?> { { null } }

/**
 * What a touch does to a field before Compose gets it, provided by the iOS host: Compose differs
 * from the system's fields there.
 */
internal val LocalRcTextInputTouch =
  staticCompositionLocalOf<(RcTextInputField, RcTextInputFocus) -> Modifier> {
    { _, _ -> Modifier }
  }

private fun RcTextInputLayout.autofillType(): ContentType? =
  when (contentType) {
    TextInputContent.PERSON_NAME -> ContentType.PersonFullName
    TextInputContent.PERSON_FIRST_NAME -> ContentType.PersonFirstName
    TextInputContent.PERSON_LAST_NAME -> ContentType.PersonLastName
    TextInputContent.EMAIL_ADDRESS -> ContentType.EmailAddress
    TextInputContent.PHONE_NUMBER -> ContentType.PhoneNumber
    TextInputContent.USERNAME -> ContentType.Username
    TextInputContent.PASSWORD -> ContentType.Password
    TextInputContent.NEW_PASSWORD -> ContentType.NewPassword
    TextInputContent.ONE_TIME_CODE -> ContentType.SmsOtpCode
    TextInputContent.POSTAL_ADDRESS -> ContentType.PostalAddress
    TextInputContent.POSTAL_CODE -> ContentType.PostalCode
    TextInputContent.CREDIT_CARD_NUMBER -> ContentType.CreditCardNumber
    TextInputContent.CREDIT_CARD_EXPIRATION_DATE -> ContentType.CreditCardExpirationDate
    TextInputContent.CREDIT_CARD_SECURITY_CODE -> ContentType.CreditCardSecurityCode
    else -> null // NONE
  }

/**
 * Applies an input's character filter and maximum length to what is typed or pasted, and keeps a
 * single line free of line breaks. The text that was there, and the cursor, stay in place.
 */
private class RcTextInputFilter(
  private val layout: RcTextInputLayout,
  private val singleLine: Boolean,
) : InputTransformation {
  @OptIn(ExperimentalFoundationApi::class) // `changes`
  override fun TextFieldBuffer.transformInput() {
    // Last first, so the ranges before the one replaced stay valid.
    for (index in changes.changeCount - 1 downTo 0) {
      val range = changes.getRange(index)
      val typed = asCharSequence().substring(range.min, range.max)
      var kept = typed.filter(::accepts)
      if (layout.maxLength > 0) {
        val room = layout.maxLength - (length - typed.length)
        kept = kept.takeCharacters(room.coerceAtLeast(0))
      }
      if (kept != typed) replace(range.min, range.max, kept)
    }
  }

  private fun accepts(char: Char): Boolean =
    if (singleLine && (char == '\n' || char == '\r')) false
    else
      when (layout.filter) {
        TextInputFilter.DIGITS -> char in '0'..'9'
        TextInputFilter.DECIMAL -> char in '0'..'9' || char in ".,-"
        TextInputFilter.HEXADECIMAL -> char in '0'..'9' || char in 'a'..'f' || char in 'A'..'F'
        TextInputFilter.ALPHANUMERIC -> char.isLetterOrDigit()
        else -> true // NONE
      }

  /** The first [count] chars, or one fewer rather than half of a surrogate pair. */
  private fun String.takeCharacters(count: Int): String =
    if (count in 1 until length && this[count - 1].isHighSurrogate()) take(count - 1)
    else take(count)
}
