@file:Suppress("RestrictedApi", "RestrictedApiAndroidX")

package ee.schimke.composeai.rcwidget.launcher

import android.app.PendingIntent
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Rect
import android.os.Looper
import android.widget.RemoteViews
import androidx.compose.remote.core.CoreDocument
import androidx.compose.remote.core.Operation
import androidx.compose.remote.core.RemoteComposeBuffer
import androidx.compose.remote.core.operations.layout.ActionOperation
import androidx.compose.remote.core.operations.layout.ClickModifierOperation
import androidx.compose.remote.core.operations.layout.ClickModifierOperation2
import androidx.compose.remote.core.operations.layout.Component
import androidx.compose.remote.core.operations.layout.LayoutComponent
import androidx.compose.remote.core.operations.layout.MultiClickModifier
import androidx.compose.remote.core.operations.layout.MultiClickModifierOperation2
import androidx.compose.remote.core.operations.layout.modifiers.HostActionMetadataOperation
import androidx.compose.remote.core.operations.layout.modifiers.HostActionOperation
import androidx.compose.remote.core.operations.layout.modifiers.RunActionOperation
import androidx.compose.remote.player.core.RemoteDocument
import androidx.compose.remote.player.view.RemoteComposePlayer
import ee.schimke.composeai.rcwidget.launcher.core.R

/**
 * A fixed-size snapshot for launchers without draw instructions. Call on the main thread with the
 * actual slot size in pixels, and render again on resize. [tap] binds a numeric host action and its
 * optional text metadata to a distinct intent and accessibility label.
 *
 * Supports rectangular single-tap layout modifiers in tree order, not gestures, transforms,
 * animation or live state. Unknown actions, excessive sizes and ambiguous taps throw so providers
 * can use their ordinary fallback. Use only with self-contained widget documents.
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
  require(widthPx in 1..4096 && heightPx in 1..4096)
  require(pixels <= minOf(2_000_000L, metrics.widthPixels.toLong() * metrics.heightPixels))
  val bytes =
    prepareForViewPlayer(document, metrics.density, context.resources.configuration.fontScale)
  val core =
    CoreDocument().apply {
      initFromBuffer(RemoteComposeBuffer.fromInputStream(bytes.inputStream()))
    }
  val player = RemoteComposePlayer(context)
  player.setDocument(RemoteDocument(core))
  layoutSnapshot(player, widthPx, heightPx)
  val bitmap = Bitmap.createBitmap(widthPx, heightPx, Bitmap.Config.ARGB_8888)
  player.draw(Canvas(bitmap))
  val views = RemoteViews(context.packageName, R.layout.rc_widget_snapshot)
  views.setImageViewBitmap(R.id.rc_image, bitmap)
  views.setContentDescription(R.id.rc_image, description)
  // A host may reapply the same RemoteViews after a resize or a data change.
  views.removeAllViews(R.id.rc_regions)
  var count = 0
  fun visit(component: Component, clip: Rect) {
    if (!component.isVisible) return
    val coords = IntArray(4)
    component.getBoundsInSemanticParent(coords, null)
    val bounds = Rect(coords[0], coords[1], coords[2], coords[3])
    if (!bounds.intersect(clip)) return
    if (component is LayoutComponent) {
      val tapAction =
        snapshotAction(component.componentModifiers.list) ?: snapshotAction(component.list)
      tapAction?.let { action ->
        require(++count <= 32)
        val (intent, label) =
          when (action) {
            is HostActionOperation -> tap(action.actionId, null)
            is HostActionMetadataOperation ->
              tap(
                action.actionId,
                requireNotNull(core.remoteComposeState.getFromId(action.metadataId) as? String),
              )
            else -> error("Unsupported snapshot action")
          }
        val region = RemoteViews(context.packageName, R.layout.rc_widget_region)
        region.setViewPadding(
          R.id.rc_insets,
          bounds.left,
          bounds.top,
          widthPx - bounds.right,
          heightPx - bounds.bottom,
        )
        region.setOnClickPendingIntent(R.id.rc_target, intent)
        region.setContentDescription(R.id.rc_target, label)
        views.addView(R.id.rc_regions, region)
      }
    }
    for (child in component.list) if (child is Component) visit(child, bounds)
  }
  val slot = Rect(0, 0, widthPx, heightPx)
  for (child in requireNotNull(core.rootLayoutComponent).list) if (child is Component)
    visit(child, slot)
  return views
}

// Each modifier covers the entire component. Two handlers would silently mask one another.
internal fun snapshotAction(modifiers: List<Operation>): Operation? {
  var result: Operation? = null
  for (modifier in modifiers) {
    val actions =
      when (modifier) {
        is ClickModifierOperation -> modifier.list
        is ClickModifierOperation2 -> modifier.list
        is MultiClickModifier ->
          if (modifier.clickType == MultiClickModifier.CLICK_TYPE_SINGLE) modifier.list
          else continue
        is MultiClickModifierOperation2 ->
          if (modifier.clickType == MultiClickModifierOperation2.CLICK_TYPE_SINGLE) modifier.list
          else continue
        else -> continue
      }

    require(result == null) { "Multiple single-tap modifiers on one component" }
    // The writer declares what an action reads (its metadata's text) in the click that first uses
    // it. RunActionOperation is not an ActionOperation: kept, so the caller refuses it.
    result = actions.single { it is ActionOperation || it is RunActionOperation }
  }
  return result
}
