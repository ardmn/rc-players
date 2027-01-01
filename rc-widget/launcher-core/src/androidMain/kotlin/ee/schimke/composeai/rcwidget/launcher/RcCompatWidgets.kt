package ee.schimke.composeai.rcwidget.launcher

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Looper
import android.util.SizeF
import android.widget.RemoteViews
import ee.schimke.composeai.rcplayer.protocol.RcClickArea
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcHostAction
import ee.schimke.composeai.rcplayer.protocol.RcHostMetadataAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedActionValue
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcWireLimits
import ee.schimke.composeai.rcwidget.RcWidgetActionIds
import ee.schimke.composeai.rcwidget.RcWidgetCaptureSize

/**
 * A Remote Compose document as a launcher widget on any Android version.
 *
 * Where the launcher plays the document (Android 16 and later), it gets the document itself
 * ([RcPlatformWidgets.remoteViews]). Elsewhere, or when the document uses something that launcher's
 * player can't read, it gets a matching picture drawn here by the AndroidX player, with a tappable
 * area over each thing the document lets you tap. See `docs/design/WIDGET_COMPAT.md`.
 */
public object RcCompatWidgets {
  /** How a widget was published. */
  public enum class Rendering {
    /** The launcher plays the document: it animates, and its values stay live. */
    Document,
    /** The launcher shows pictures of it, still until the next update. */
    Picture,
  }

  /** Something in the document that can be tapped. */
  public data class Tap(
    /** The numeric host action, or the click area's id. A named action is given a number. */
    val actionId: Int,
    /** What was registered for [actionId] in the capture, else the named action's name. */
    val payload: String?,
    /**
     * The text the action carries, as the picture shows it. Null for [Rendering.Document], whose
     * player works it out when tapped and delivers it with the intent.
     */
    val metadata: String?,
    /** How the widget is published. A [Rendering.Document] tap's intent must be mutable. */
    val rendering: Rendering,
  )

  /** A widget to publish with `AppWidgetManager.updateAppWidget`. */
  public class Widget(
    public val views: RemoteViews,
    public val rendering: Rendering,
    /** What the document does that the widget won't: for a log, or to choose a fallback. */
    public val problems: List<String>,
  )

  /**
   * [document] as a widget that can be shown at each of [sizes] ([RcWidgetSizing.slotsOf]).
   *
   * Call it on the main thread: a picture is drawn by a view. It throws if the document can't be
   * drawn at all, so a provider can show its own fallback; what is only partly lost is in
   * [Widget.problems]. Values have to be written in first, as for any launcher widget.
   *
   * @param actions the payloads a capture registered (`RcLauncherWidgetCapture.actions`).
   * @param description what a screen reader says for the picture; by default the document's own
   *   description, or the texts it shows.
   * @param onTap the intent a tap sends, or null to leave it out. [tapBroadcast] is the usual one.
   */
  public fun remoteViews(
    context: Context,
    document: ByteArray,
    sizes: List<RcWidgetCaptureSize>,
    actions: Map<Int, String> = emptyMap(),
    description: String? = null,
    onTap: (Tap) -> PendingIntent?,
  ): Widget {
    require(sizes.isNotEmpty()) { "A widget needs a size" }
    require(sizes.all { it.widthDp > 0 && it.heightDp > 0 }) { "Sizes must be positive: $sizes" }
    check(Looper.myLooper() == Looper.getMainLooper()) { "Call on the main thread" }
    val numeric = numericTaps(RcDocumentCodec.decode(document, RcWireLimits()))
    val bytes =
      if (numeric.names.isEmpty()) document else RcDocumentCodec.encode(numeric.document)
    fun payloadOf(id: Int) = actions[id] ?: numeric.names[id]

    if (Build.VERSION.SDK_INT >= RcPlatformWidgets.MIN_HOST_API && plays(context, bytes)) {
      val intents =
        tapIds(numeric.document)
          .mapNotNull { id ->
            onTap(Tap(id, payloadOf(id), null, Rendering.Document))?.let { id to it }
          }
          .toMap()
      val views = RcPlatformWidgets.remoteViews(bytes, intents)
      return Widget(views, Rendering.Document, numeric.problems)
    }

    val density = context.resources.displayMetrics.density
    val drawn = pictureSizes(sizes).associateWith { size ->
      val width = (size.widthDp * density).toInt().coerceAtLeast(1)
      val height = (size.heightDp * density).toInt().coerceAtLeast(1)
      require(width <= MAX_SIDE_PX && height <= MAX_SIDE_PX) { "Too large to draw: $size" }
      drawSnapshot(context, bytes, width, height)
    }
    val snapshots = fitBitmaps(context, drawn.values.toList())
    val views = drawn.keys.toList().zip(snapshots) { size, snapshot ->
      val label = description ?: snapshot.description
      size to
        snapshotViews(context, snapshot, label) { tap ->
          val payload = payloadOf(tap.actionId)
          onTap(Tap(tap.actionId, payload, tap.metadata, Rendering.Picture))?.let {
            it to (tap.label ?: label)
          }
        }
    }
    return Widget(
      combine(views),
      Rendering.Picture,
      (numeric.problems + snapshots.flatMap { it.problems }).distinct(),
    )
  }

  /**
   * [remoteViews]'s `onTap` for a [receiver] of its own: a broadcast [RcPlatformWidgets.tapOf]
   * reads back the same way however the widget was published.
   */
  public fun tapBroadcast(
    context: Context,
    receiver: Class<*>,
    widgetId: Int,
  ): (Tap) -> PendingIntent = { tap ->
    val payload = tap.payload ?: tap.metadata.orEmpty()
    when (tap.rendering) {
      Rendering.Document ->
        RcPlatformWidgets.actionBroadcast(context, receiver, widgetId, tap.actionId, payload)
      Rendering.Picture -> {
        val intent =
          Intent(context, receiver)
            .setAction(RcPlatformWidgets.ACTION_WIDGET_ACTION)
            // Extras aren't part of an intent's identity, and two rows may send one action with
            // different metadata, so the metadata is part of the address.
            .setData(
              Uri.Builder()
                .scheme(context.packageName)
                .authority("widget-picture")
                .appendPath(widgetId.toString())
                .appendPath(tap.actionId.toString())
                .apply { tap.metadata?.let { appendQueryParameter("metadata", it) } }
                .build()
            )
            .putExtra(RcPlatformWidgets.EXTRA_WIDGET_ID, widgetId)
            .putExtra(RcPlatformWidgets.EXTRA_ACTION_ID, tap.actionId)
            .putExtra(RcPlatformWidgets.EXTRA_ACTION_PAYLOAD, payload)
            .putExtra(RcPlatformWidgets.EXTRA_REMOTE_COMPOSE_METADATA, tap.metadata)
        PendingIntent.getBroadcast(
          context,
          tap.actionId,
          intent,
          PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
      }
    }
  }

  /** Whether this device's launcher can read all of [document], recovered as it will be. */
  private fun plays(context: Context, document: ByteArray): Boolean {
    val resources = context.resources
    val played =
      RcPlatformWidgets.forDisplay(
        document,
        resources.displayMetrics.density,
        resources.configuration.fontScale,
      )
    return runCatching { RcPlatformWidgets.violations(played).isEmpty() }.getOrDefault(false)
  }

  /** The sizes worth a picture: a launcher before Android 12 only chooses by orientation. */
  private fun pictureSizes(sizes: List<RcWidgetCaptureSize>): List<RcWidgetCaptureSize> {
    val distinct = sizes.distinct()
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S || distinct.size < 2) {
      return distinct.take(MAX_SIZES)
    }
    val shape = compareBy<RcWidgetCaptureSize> { it.widthDp.toFloat() / it.heightDp }
    return listOf(distinct.maxWith(shape), distinct.minWith(shape)).distinct()
  }

  private fun combine(views: List<Pair<RcWidgetCaptureSize, RemoteViews>>): RemoteViews =
    when {
      views.size == 1 -> views.single().second
      Build.VERSION.SDK_INT >= Build.VERSION_CODES.S ->
        RemoteViews(
          views.associate { (size, view) ->
            SizeF(size.widthDp.toFloat(), size.heightDp.toFloat()) to view
          }
        )
      else -> RemoteViews(views[0].second, views[1].second)
    }

  /** `RemoteViews` takes at most 16 sizes. */
  private const val MAX_SIZES = 16
}

internal class NumericTaps(
  val document: RcDocument,
  val names: Map<Int, String>,
  val problems: List<String>,
)

/**
 * [document] with its named host actions made numeric, the only kind a launcher sends: each name
 * has the id [RcWidgetActionIds] gives it, unless the document already uses that number. A text
 * value becomes the action's metadata; a launcher can't carry any other.
 */
internal fun numericTaps(document: RcDocument): NumericTaps {
  if (document.operations.none { it is RcHostNamedAction }) {
    return NumericTaps(document, emptyMap(), emptyList())
  }
  val texts = document.operations.filterIsInstance<RcTextData>().associate { it.id to it.text }
  val taken = tapIds(document)
  val ids = mutableMapOf<String, Int>()
  val problems = mutableListOf<String>()
  val operations = document.operations.map { op ->
    if (op !is RcHostNamedAction) return@map op
    val name = texts[op.nameTextId]
    if (name == null) {
      problems += "A named action's name isn't a constant text"
      return@map op
    }
    val id =
      ids.getOrPut(name) {
        generateSequence(RcWidgetActionIds().register(name)) { if (it == Int.MAX_VALUE) 1 else it + 1 }
          .first { it !in taken && it !in ids.values }
      }
    when (val value = op.value) {
      is RcHostNamedActionValue.TextValue -> RcHostMetadataAction(id, value.valueId)
      is RcHostNamedActionValue.None -> RcHostAction(id)
      else -> {
        problems += "The value of action \"$name\" isn't text, so it isn't sent"
        RcHostAction(id)
      }
    }
  }
  return NumericTaps(
    document.copy(operations = operations),
    ids.entries.associate { (name, id) -> id to name },
    problems,
  )
}

/** Every number [document] can report a tap with. */
private fun tapIds(document: RcDocument): Set<Int> =
  document.operations.mapNotNullTo(linkedSetOf()) {
    when (it) {
      is RcHostAction -> it.actionId
      is RcHostMetadataAction -> it.actionId
      is RcClickArea -> it.id
      else -> null
    }
  }
