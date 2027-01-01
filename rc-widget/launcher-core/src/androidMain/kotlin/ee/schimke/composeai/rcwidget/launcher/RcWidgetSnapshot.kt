@file:Suppress("RestrictedApi", "RestrictedApiAndroidX")

package ee.schimke.composeai.rcwidget.launcher

import android.app.PendingIntent
import android.content.Context
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Rect
import android.graphics.RectF
import android.os.Looper
import android.widget.RemoteViews
import androidx.compose.remote.core.CoreDocument
import androidx.compose.remote.core.Operation
import androidx.compose.remote.core.RemoteComposeBuffer
import androidx.compose.remote.core.RemoteContext
import androidx.compose.remote.core.operations.RootContentBehavior
import androidx.compose.remote.core.operations.Theme
import androidx.compose.remote.core.operations.layout.ActionOperation
import androidx.compose.remote.core.operations.layout.ClickModifierOperation
import androidx.compose.remote.core.operations.layout.ClickModifierOperation2
import androidx.compose.remote.core.operations.layout.Component
import androidx.compose.remote.core.operations.layout.LayoutComponent
import androidx.compose.remote.core.operations.layout.MultiClickModifier
import androidx.compose.remote.core.operations.layout.MultiClickModifierOperation2
import androidx.compose.remote.core.operations.layout.managers.LayoutManager
import androidx.compose.remote.core.operations.layout.modifiers.HostActionMetadataOperation
import androidx.compose.remote.core.operations.layout.modifiers.HostActionOperation
import androidx.compose.remote.core.operations.layout.modifiers.RunActionOperation
import androidx.compose.remote.core.semantics.AccessibleComponent
import androidx.compose.remote.player.core.RemoteDocument
import androidx.compose.remote.player.view.RemoteComposePlayer
import ee.schimke.composeai.rcplayer.edit.RcTargetProfiles
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcTheme
import ee.schimke.composeai.rcplayer.protocol.RcWireLimits
import ee.schimke.composeai.rcplayer.protocol.startsContainer
import ee.schimke.composeai.rcwidget.launcher.core.R
import kotlin.math.sqrt

/**
 * A fixed-size snapshot for launchers without draw instructions. Call on the main thread with the
 * actual slot size in pixels, and render again on resize. [tap] binds a numeric host action and its
 * optional text metadata to a distinct intent and accessibility label.
 *
 * Supports rectangular single-tap layout modifiers and click areas in drawing order, not gestures,
 * transforms, animation or live state. A document that draws differently in the dark has a picture
 * for each theme. Unknown actions, excessive sizes and ambiguous taps throw so providers can use
 * their ordinary fallback; [RcCompatWidgets.remoteViews] is the lenient form, which leaves those
 * taps out and says so. Use only with self-contained widget documents.
 */
public fun widgetSnapshot(
  context: Context,
  document: ByteArray,
  widthPx: Int,
  heightPx: Int,
  description: String,
  tap: (Int, String?) -> Pair<PendingIntent, String>,
): RemoteViews {
  check(Looper.myLooper() == Looper.getMainLooper())
  val metrics = context.resources.displayMetrics
  // Bound both the software canvas and the RemoteViews bitmap charge before allocating.
  val pixels = widthPx.toLong() * heightPx
  require(widthPx in 1..MAX_SIDE_PX && heightPx in 1..MAX_SIDE_PX)
  require(pixels <= minOf(2_000_000L, metrics.widthPixels.toLong() * metrics.heightPixels))
  val snapshot = drawSnapshot(context, document, widthPx, heightPx)
  require(snapshot.problems.isEmpty()) { snapshot.problems.joinToString() }
  return snapshotViews(context, fitBitmaps(context, listOf(snapshot)).single(), description) {
    tap(it.actionId, it.metadata)
  }
}

/** A document drawn at one size: its picture in each theme, and what can be tapped on it. */
internal class Snapshot(
  val widthPx: Int,
  val heightPx: Int,
  val day: Bitmap,
  /** The same bitmap as [day] when the document draws alike in both themes. */
  val night: Bitmap,
  /** The document's own description, else every text it shows. */
  val description: String,
  val taps: List<SnapshotTap>,
  val problems: List<String>,
)

/** A rectangle of a [Snapshot] that sends a numeric host action. Later ones are on top. */
internal class SnapshotTap(
  val bounds: Rect,
  val actionId: Int,
  val metadata: String?,
  val label: String?,
)

/**
 * [document] drawn at [widthPx] × [heightPx] by the AndroidX player, on the main thread. Throws what
 * the document throws as it decodes, lays out or draws; a tap that can't be carried over is a
 * [Snapshot.problems] entry.
 */
internal fun drawSnapshot(
  context: Context,
  document: ByteArray,
  widthPx: Int,
  heightPx: Int,
): Snapshot {
  val configuration = context.resources.configuration
  val bytes =
    prepareForViewPlayer(document, context.resources.displayMetrics.density, configuration.fontScale)
  fun draw(night: Boolean): Pair<CoreDocument, Bitmap> {
    val themed =
      context.createConfigurationContext(
        Configuration(configuration).apply {
          uiMode =
            (uiMode and Configuration.UI_MODE_NIGHT_MASK.inv()) or
              if (night) Configuration.UI_MODE_NIGHT_YES else Configuration.UI_MODE_NIGHT_NO
        }
      )
    val core =
      CoreDocument().apply {
        initFromBuffer(
          RemoteComposeBuffer.fromInputStream(inTheme(bytes, night).inputStream())
        )
      }
    val theme = if (night) Theme.DARK else Theme.LIGHT
    val player = RemoteComposePlayer(themed)
    player.setDocument(RemoteDocument(core))
    // Before Android 13 the player takes the system theme to be light.
    player.setTheme(theme)
    layoutSnapshot(player, widthPx, heightPx)
    val bitmap = Bitmap.createBitmap(widthPx, heightPx, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bitmap)
    player.draw(canvas)
    // The view catches what a document throws and draws an error over it. Painting the document
    // itself, on the canvas the view just gave its context, throws instead.
    val remote = checkNotNull(core.remoteComposeState.remoteContext) { "The document didn't draw" }
    checkNotNull(remote.paintContext) { "The document didn't draw" }
    bitmap.eraseColor(Color.TRANSPARENT)
    canvas.save()
    core.paint(remote, theme)
    canvas.restore()
    return core to bitmap
  }
  val (core, day) = draw(night = false)
  val night =
    draw(night = true).second.let { if (it.sameAs(day)) day.also { _ -> it.recycle() } else it }
  val problems = mutableListOf<String>()
  val taps = snapshotTaps(core, widthPx, heightPx, problems)
  val description =
    core.contentDescription?.takeIf { it.isNotBlank() }
      ?: core.rootLayoutComponent?.let { texts(core, it) }.orEmpty().joinToString()
  return Snapshot(widthPx, heightPx, day, night, description, taps, problems)
}

/**
 * [bytes] with its `Theme` sections settled for one theme. The players only choose between sections
 * at the top of a document, and run both where they are inside its layout, which is where
 * `createThemedRemoteColor(light, dark)` writes them; that colour then never follows the theme.
 */
internal fun inTheme(bytes: ByteArray, night: Boolean): ByteArray {
  val document =
    runCatching { RcDocumentCodec.decode(bytes, RcWireLimits()) }.getOrNull() ?: return bytes
  if (document.operations.none { it is RcTheme }) return bytes
  val other = if (night) RcTheme.LIGHT else RcTheme.DARK
  var skipping = false
  // Containers opened in the section being left out; one opened before it is still closed.
  var depth = 0
  val kept = document.operations.filter { op ->
    when {
      op is RcTheme && depth == 0 -> {
        skipping = op.theme == other
        false
      }
      !skipping -> true
      op.opcode == RcOpcodes.CONTAINER_END -> if (depth == 0) true else false.also { depth-- }
      else -> {
        if (op.startsContainer) depth++
        false
      }
    }
  }
  // What is left still draws blank inside the layout in the AndroidX player (alpha26); lifted
  // ahead of it, as a launcher's document has it, the same colours draw.
  return platformWidgetDocument(
    RcDocumentCodec.encode(document.copy(operations = kept)),
    RcTargetProfiles.WIDGETS_V7,
  )
}

/**
 * [snapshots] with their bitmaps reduced, if need be, to what a launcher accepts for one widget:
 * `AppWidgetService` refuses more than one and a half screens of pixels in all.
 */
internal fun fitBitmaps(context: Context, snapshots: List<Snapshot>): List<Snapshot> {
  val metrics = context.resources.displayMetrics
  val budget = metrics.widthPixels.toLong() * metrics.heightPixels * 3 / 2
  val total = snapshots.sumOf { s ->
    s.widthPx.toLong() * s.heightPx * if (s.night === s.day) 1 else 2
  }
  if (total <= budget) return snapshots
  val scale = sqrt(budget.toDouble() / total)
  fun Bitmap.reduced(): Bitmap =
    Bitmap.createScaledBitmap(
        this,
        (width * scale).toInt().coerceAtLeast(1),
        (height * scale).toInt().coerceAtLeast(1),
        true,
      )
      .also { if (it !== this) recycle() }
  return snapshots.map { s ->
    val themed = s.night !== s.day
    val day = s.day.reduced()
    val night = if (themed) s.night.reduced() else day
    Snapshot(s.widthPx, s.heightPx, day, night, s.description, s.taps, s.problems)
  }
}

/** [snapshot] as `RemoteViews`; a tap [bind] gives nothing for is left out. */
internal fun snapshotViews(
  context: Context,
  snapshot: Snapshot,
  description: String,
  bind: (SnapshotTap) -> Pair<PendingIntent, String>?,
): RemoteViews {
  val views = RemoteViews(context.packageName, R.layout.rc_widget_snapshot)
  // The launcher's own theme picks between the two (`values-night`). One bitmap set twice is
  // parcelled once.
  views.setImageViewBitmap(R.id.rc_image, snapshot.day)
  views.setImageViewBitmap(R.id.rc_image_night, snapshot.night)
  views.setContentDescription(R.id.rc_image, description)
  views.setContentDescription(R.id.rc_image_night, description)
  // A host may reapply the same RemoteViews after a resize or a data change.
  views.removeAllViews(R.id.rc_regions)
  for (tap in snapshot.taps) {
    val (intent, label) = bind(tap) ?: continue
    val region = RemoteViews(context.packageName, R.layout.rc_widget_region)
    region.setViewPadding(
      R.id.rc_insets,
      tap.bounds.left,
      tap.bounds.top,
      snapshot.widthPx - tap.bounds.right,
      snapshot.heightPx - tap.bounds.bottom,
    )
    region.setOnClickPendingIntent(R.id.rc_target, intent)
    region.setContentDescription(R.id.rc_target, label)
    views.addView(R.id.rc_regions, region)
  }
  return views
}

/** What [core], already drawn, can be tapped on, in drawing order. */
private fun snapshotTaps(
  core: CoreDocument,
  widthPx: Int,
  heightPx: Int,
  problems: MutableList<String>,
): List<SnapshotTap> {
  val taps = mutableListOf<SnapshotTap>()
  val slot = Rect(0, 0, widthPx, heightPx)
  val toSlot = contentTransform(core, widthPx, heightPx)
  val remote = core.remoteComposeState.remoteContext
  fun add(bounds: Rect, actionId: Int, metadata: String?, label: String?) {
    val placed = RectF(bounds).also(toSlot::mapRect)
    val rect = Rect(placed.left.toInt(), placed.top.toInt(), placed.right.toInt(), placed.bottom.toInt())
    if (!rect.intersect(slot)) return
    if (taps.size == MAX_TAPS) problems += "More than $MAX_TAPS taps"
    if (taps.size < MAX_TAPS) taps += SnapshotTap(rect, actionId, metadata, label)
  }
  fun visit(component: Component, clip: Rect?) {
    if (!component.isVisible) return
    val bounds = boundsOf(component, remote)
    // Like the player, a component is only tapped inside its parents.
    if (clip != null && !bounds.intersect(clip)) return
    if (component is LayoutComponent) {
      val action =
        snapshotAction(component.componentModifiers.list, problems)
          ?: snapshotAction(component.list, problems)
      when (action) {
        is HostActionOperation ->
          add(bounds, action.actionId, null, labelOf(core, component))
        is HostActionMetadataOperation -> {
          val metadata = core.remoteComposeState.getFromId(action.metadataId) as? String
          if (metadata == null) problems += "Action ${action.actionId} has no metadata text"
          else add(bounds, action.actionId, metadata, labelOf(core, component))
        }
      }
    }
    component.list.filterIsInstance<Component>().sortedBy { it.zIndex }.forEach { visit(it, bounds) }
  }
  core.rootLayoutComponent?.list?.filterIsInstance<Component>()?.forEach { visit(it, null) }
  // The document keeps its click areas in a hash set; order them so a redraw gives the same views.
  for (area in core.clickAreas.sortedWith(compareBy({ it.top }, { it.left }, { it.id }))) {
    val bounds =
      Rect(
        area.left.toInt(),
        area.top.toInt(),
        (area.left + area.width()).toInt(),
        (area.top + area.height()).toInt(),
      )
    add(bounds, area.id, area.metadata, area.contentDescription)
  }
  return taps
}

/** Where the player would hit [component], in the document's pixels. */
private fun boundsOf(component: Component, remote: RemoteContext?): Rect {
  if (remote != null && remote.touchVersion == LayoutManager.FIX_TOUCH_EVENT) {
    val origin = FloatArray(2)
    component.getLocationInWindow(remote, origin)
    return Rect(
      origin[0].toInt(),
      origin[1].toInt(),
      (origin[0] + component.width).toInt(),
      (origin[1] + component.height).toInt(),
    )
  }
  val coords = IntArray(4)
  component.getBoundsInSemanticParent(coords, null)
  return Rect(coords[0], coords[1], coords[2], coords[3])
}

/** The scale and alignment a document of a fixed size is drawn with (`RootContentBehavior`). */
private fun contentTransform(core: CoreDocument, widthPx: Int, heightPx: Int): Matrix {
  val matrix = Matrix()
  if (core.contentSizing != RootContentBehavior.SIZING_SCALE) return matrix
  val scale = FloatArray(2)
  core.computeScale(widthPx.toFloat(), heightPx.toFloat(), scale)
  val spareX = widthPx - core.width * scale[0]
  val spareY = heightPx - core.height * scale[1]
  matrix.setScale(scale[0], scale[1])
  matrix.postTranslate(
    when (core.contentAlignment and 0xF0) {
      RootContentBehavior.ALIGNMENT_HORIZONTAL_CENTER -> spareX / 2
      RootContentBehavior.ALIGNMENT_END -> spareX
      else -> 0f
    },
    when (core.contentAlignment and 0xF) {
      RootContentBehavior.ALIGNMENT_VERTICAL_CENTER -> spareY / 2
      RootContentBehavior.ALIGNMENT_BOTTOM -> spareY
      else -> 0f
    },
  )
  return matrix
}

/** What a screen reader says for a tap on [component]: its own description, else its texts. */
private fun labelOf(core: CoreDocument, component: LayoutComponent): String? {
  val own =
    (component.componentModifiers.list + component.list)
      .filterIsInstance<AccessibleComponent>()
      .firstNotNullOfOrNull { text(core, it.contentDescriptionId) }
  return own ?: texts(core, component).joinToString().ifEmpty { null }
}

/** Every description, or else text, [component] and what is in it show, in order. */
private fun texts(core: CoreDocument, component: Component): List<String> {
  if (!component.isVisible) return emptyList()
  val modifiers = (component as? LayoutComponent)?.componentModifiers?.list.orEmpty()
  val accessible =
    (listOf(component) + modifiers + component.list.filter { it !is Component })
      .filterIsInstance<AccessibleComponent>()
  val own =
    accessible.firstNotNullOfOrNull { text(core, it.contentDescriptionId) }
      ?: accessible.firstNotNullOfOrNull { text(core, it.textId) }
  return listOfNotNull(own) +
    component.list.filterIsInstance<Component>().flatMap { texts(core, it) }
}

private fun text(core: CoreDocument, id: Int?): String? =
  id?.let { core.remoteComposeState.getFromId(it) as? String }?.takeIf { it.isNotBlank() }

/**
 * The one host action a single tap on a component with [modifiers] sends. Each modifier covers the
 * entire component and a view sends one intent, so what else the tap does goes in [problems].
 */
internal fun snapshotAction(
  modifiers: List<Operation>,
  problems: MutableList<String>,
): Operation? {
  val actions = modifiers.flatMap { modifier ->
    when (modifier) {
      is ClickModifierOperation -> modifier.list
      is ClickModifierOperation2 -> modifier.list
      is MultiClickModifier ->
        modifier.list.takeIf { modifier.clickType == MultiClickModifier.CLICK_TYPE_SINGLE }.orEmpty()
      is MultiClickModifierOperation2 ->
        modifier.list
          .takeIf { modifier.clickType == MultiClickModifierOperation2.CLICK_TYPE_SINGLE }
          .orEmpty()
      else -> emptyList()
    }
      // The writer declares what an action reads (its metadata's text) in the click that first uses
      // it. RunActionOperation is not an ActionOperation, but it does something too.
      .filter { it is ActionOperation || it is RunActionOperation }
  }
  val (host, other) =
    actions.partition { it is HostActionOperation || it is HostActionMetadataOperation }
  other.forEach { problems += "A tap's ${it.javaClass.simpleName} can't run in a picture" }
  if (host.size > 1) problems += "A tap sends ${host.size} host actions; only the first is kept"
  return host.firstOrNull()
}

internal const val MAX_SIDE_PX: Int = 4096
private const val MAX_TAPS = 32
