@file:OptIn(
  ExperimentalComposeUiApi::class,
  InternalComposeUiApi::class,
  ExperimentalRcPlayerApi::class,
)

package ee.schimke.composeai.rcplayer.desktop

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.InternalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.focus.FocusManager
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEvent
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.pointer.PointerButton
import androidx.compose.ui.input.pointer.PointerButtons
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.compose.ExperimentalRcPlayerApi
import ee.schimke.composeai.rcplayer.compose.LocalRcTextInputHost
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.compose.RcPlayerTheme
import ee.schimke.composeai.rcplayer.compose.RcTextInputHost
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import kotlin.coroutines.CoroutineContext
import kotlin.math.min
import kotlin.math.roundToInt
import org.jetbrains.skia.Canvas
import org.jetbrains.skia.EncodedImageFormat
import org.jetbrains.skia.Paint
import org.jetbrains.skia.PaintMode
import org.jetbrains.skia.Rect
import org.jetbrains.skia.Surface

/**
 * A document that keeps playing off screen, for a program that shows its pictures and passes on
 * what a person does to them.
 *
 * It needs no display, like [renderRcPicture]. Everything here, and what the document does by
 * itself, runs on [context]'s one thread: call it from there.
 */
public class RcLivePicture
private constructor(
  load: RcViewerLoad.Loaded,
  network: Boolean,
  dark: Boolean,
  context: CoroutineContext,
  onEvent: (RcPlayerEvent) -> Unit,
) : AutoCloseable {
  /** What the player cannot draw of the document. */
  public val problems: List<String> =
    load.skipped.map { "${it.operation}[${it.operationIndex}]: ${it.detail}" }

  private val images = RcPreloadedImages.of(load.document, network)
  private val values = mutableStateMapOf<String, RcNamedValue>()
  private val start = System.nanoTime()
  private val headerDensity = load.document.header.density.takeIf { it > 0f } ?: 1f
  private var theme by mutableStateOf(themeOf(dark))
  private var width = 0
  private var height = 0
  /**
   * How much smaller than asked for the picture is, to stay within [MAX_WIDTH] and [MAX_HEIGHT].
   */
  private var shrink = 1f
  private var resized = true
  private var target: Surface? = null
  private var focus: FocusManager? = null
  /** Whether keys were used last, and not the mouse, so that the focus has an outline. */
  private var keyboard = false
  private var outlined: Rect? = null

  // The scene draws on one surface for good, and a new scene would forget what the document has
  // done. So it gets the largest, and uses a part of it.
  private val scene =
    ImageComposeScene(MAX_WIDTH, MAX_HEIGHT, Density(headerDensity), coroutineContext = context) {
      val manager = LocalFocusManager.current
      SideEffect { focus = manager }
      // Text inputs are only drawn, and can't be typed in, without a host.
      CompositionLocalProvider(LocalRcTextInputHost provides RcTextInputHost { _, _, _ -> }) {
        RcComposePlayer(
          load.document,
          images,
          Modifier.fillMaxSize(),
          theme = theme,
          namedValues = values,
          onEvent = onEvent,
          typefaces = load.typefaces,
        )
      }
    }

  init {
    resize(load.widthPx, load.heightPx)
  }

  /** Lays the document out again in [width] by [height] pixels, keeping what it has done. */
  public fun resize(width: Int, height: Int) {
    require(width > 0 && height > 0) { "$width by $height is not a size" }
    shrink = min(1f, min(MAX_WIDTH.toFloat() / width, MAX_HEIGHT.toFloat() / height))
    this.width = (width * shrink).roundToInt().coerceIn(1, MAX_WIDTH)
    this.height = (height * shrink).roundToInt().coerceIn(1, MAX_HEIGHT)
    scene.constraints = Constraints.fixed(this.width, this.height)
    resized = true
  }

  public fun setTheme(dark: Boolean) {
    theme = themeOf(dark)
  }

  /** Gives the document's value called [name] another value, or its own again when null. */
  public fun setValue(name: String, value: RcNamedValue?) {
    if (value == null) values -= name else values[name] = value
  }

  /** The mouse at [x], [y], in the pixels of [resize]. [down] is whether its button is held. */
  public fun mouse(x: Float, y: Float, action: MouseAction, scroll: Float = 0f) {
    if (action == MouseAction.Press) keyboard = false
    val down = action == MouseAction.Press || action == MouseAction.Drag
    scene.sendPointerEvent(
      when (action) {
        MouseAction.Press -> PointerEventType.Press
        MouseAction.Release -> PointerEventType.Release
        MouseAction.Move,
        MouseAction.Drag -> PointerEventType.Move
        MouseAction.Scroll -> PointerEventType.Scroll
      },
      Offset(x * shrink, y * shrink),
      scrollDelta = Offset(0f, scroll),
      timeMillis = (System.nanoTime() - start) / 1_000_000,
      buttons = PointerButtons(isPrimaryPressed = down),
      button =
        PointerButton.Primary.takeIf {
          action == MouseAction.Press || action == MouseAction.Release
        },
    )
  }

  /**
   * Presses and releases the key called [name], which types [codePoint]. Keys that only type have
   * no name. Arrows that the document has no use for move the focus, as Tab does.
   */
  public fun key(
    name: String?,
    codePoint: Int = 0,
    shift: Boolean = false,
    alt: Boolean = false,
    ctrl: Boolean = false,
    meta: Boolean = false,
  ) {
    val key =
      when {
        name != null -> requireNotNull(KEYS[name]) { "no key has the name $name" }
        codePoint == ' '.code -> Key.Spacebar
        // AWT's codes for letters are the capitals. Shortcuts such as select all go by these.
        codePoint.toChar().lowercaseChar() in 'a'..'z' ->
          Key(codePoint.toChar().uppercaseChar().code)
        else -> Key.Unknown
      }
    fun send(type: KeyEventType, native: Any? = null): Boolean =
      scene.sendKeyEvent(
        KeyEvent(
          key,
          type,
          codePoint,
          isCtrlPressed = ctrl,
          isMetaPressed = meta,
          isAltPressed = alt,
          isShiftPressed = shift,
          nativeEvent = native,
        ),
      )
    val used = send(KeyEventType.KeyDown)
    // A text field takes text from AWT's typed events alone.
    if (codePoint >= ' '.code && !ctrl && !meta) send(KeyEventType.Unknown, TYPED)
    send(KeyEventType.KeyUp)
    if (!used) DIRECTIONS[key]?.let { focus?.moveFocus(it) }
    if (key == Key.Tab || key in DIRECTIONS) keyboard = true
  }

  /** Where the focus is, when it has an outline. */
  private fun focused(): Rect? {
    if (!keyboard) return null
    fun SemanticsNode.find(): SemanticsNode? =
      if (config.getOrNull(SemanticsProperties.Focused) == true) this
      else children.firstNotNullOfOrNull { it.find() }
    val node =
      scene.semanticsOwners.firstNotNullOfOrNull { it.unmergedRootSemanticsNode.find() }
        ?: return null
    // A text field has a cursor instead.
    if (SemanticsProperties.EditableText in node.config) return null
    // All of the component, where the node's own bounds are what is inside its padding.
    val bounds =
      node.layoutInfo.getModifierInfo().firstOrNull()?.coordinates?.boundsInRoot()
        ?: node.boundsInRoot
    return Rect.makeLTRB(bounds.left, bounds.top, bounds.right, bounds.bottom)
  }

  /** Whether the next [png] could differ from the last one. */
  public val changed: Boolean
    get() {
      Snapshot.sendApplyNotifications()
      return resized || scene.hasInvalidations() || focused() != outlined
    }

  /** The document as it is now, as a PNG image. */
  public fun png(): ByteArray {
    Snapshot.sendApplyNotifications()
    // After a new size the first frame lays out, and the second draws what the first measured.
    if (resized) scene.render(System.nanoTime() - start)
    resized = false
    val image = scene.render(System.nanoTime() - start)
    val surface =
      target?.takeIf { it.width == width && it.height == height }
        ?: Surface.makeRasterN32Premul(width, height).also {
          target?.close()
          target = it
        }
    val part = Rect.makeWH(width.toFloat(), height.toFloat())
    surface.canvas.clear(0)
    surface.canvas.drawImageRect(image, part, part)
    image.close()
    outlined = focused()
    outlined?.let { surface.canvas.outline(it) }
    return surface.makeImageSnapshot().use { picture ->
      requireNotNull(picture.encodeToData(EncodedImageFormat.PNG)) { "PNG encoding failed" }.bytes
    }
  }

  /** A blue line with a white one inside it, so that one of them shows on any color. */
  private fun Canvas.outline(part: Rect) {
    Paint().use { paint ->
      paint.mode = PaintMode.STROKE
      paint.strokeWidth = 2f
      paint.color = 0xFF1A73E8.toInt()
      drawRect(part.inflate(-1f), paint)
      paint.color = 0xFFFFFFFF.toInt()
      drawRect(part.inflate(-3f), paint)
    }
  }

  override fun close() {
    scene.close()
    target?.close()
  }

  public enum class MouseAction {
    Press,
    Release,
    Move,
    Drag,
    Scroll,
  }

  public companion object {
    private const val MAX_WIDTH = 2560
    private const val MAX_HEIGHT = 1600

    private fun themeOf(dark: Boolean) = if (dark) RcPlayerTheme.Dark else RcPlayerTheme.Light

    /**
     * Plays the document [bytes], or throws [IllegalArgumentException] with why it can't. [network]
     * lets it fetch the fonts and images that the document names.
     */
    public fun of(
      bytes: ByteArray,
      context: CoroutineContext,
      network: Boolean = true,
      dark: Boolean = false,
      onEvent: (RcPlayerEvent) -> Unit = {},
    ): RcLivePicture =
      when (val load = loadRcViewerDocument("document", bytes, network)) {
        is RcViewerLoad.Loaded -> RcLivePicture(load, network, dark, context, onEvent)
        is RcViewerLoad.Failed -> throw IllegalArgumentException(load.message)
      }
  }
}

private val KEYS =
  mapOf(
    "enter" to Key.Enter,
    "tab" to Key.Tab,
    "escape" to Key.Escape,
    "backspace" to Key.Backspace,
    "delete" to Key.Delete,
    "up" to Key.DirectionUp,
    "down" to Key.DirectionDown,
    "left" to Key.DirectionLeft,
    "right" to Key.DirectionRight,
    "home" to Key.MoveHome,
    "end" to Key.MoveEnd,
    "page_up" to Key.PageUp,
    "page_down" to Key.PageDown,
    "space" to Key.Spacebar,
  )

private val DIRECTIONS =
  mapOf(
    Key.DirectionUp to FocusDirection.Up,
    Key.DirectionDown to FocusDirection.Down,
    Key.DirectionLeft to FocusDirection.Left,
    Key.DirectionRight to FocusDirection.Right,
  )

/** What makes an event a typed one. The text is the Compose event's own, not this character. */
private val TYPED by lazy {
  java.awt.event.KeyEvent(
    object : java.awt.Component() {},
    java.awt.event.KeyEvent.KEY_TYPED,
    0,
    0,
    java.awt.event.KeyEvent.VK_UNDEFINED,
    'a',
  )
}
