@file:OptIn(ExperimentalRcPlayerApi::class)

package ee.schimke.composeai.rcplayer.flutter

import android.content.Context
import ee.schimke.composeai.rcplayer.compose.ExperimentalRcPlayerApi
import ee.schimke.composeai.rcplayer.compose.RcComposePlayerView
import ee.schimke.composeai.rcplayer.compose.RcPlayerTheme
import ee.schimke.composeai.rcplayer.runtime.RcHostActionValue
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

private const val VIEW_TYPE = "ee.schimke.composeai/rcplayer"

class RcPlayerFlutterPlugin : FlutterPlugin {
  override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
    binding.platformViewRegistry.registerViewFactory(
      VIEW_TYPE,
      PlayerFactory(binding.binaryMessenger),
    )
  }

  override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) = Unit
}

private class PlayerFactory(private val messenger: BinaryMessenger) :
  PlatformViewFactory(StandardMessageCodec.INSTANCE) {
  override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
    Player(context, MethodChannel(messenger, "$VIEW_TYPE/$viewId"))
}

private class Player(context: Context, private val channel: MethodChannel) :
  PlatformView, MethodChannel.MethodCallHandler {
  private val player = RcComposePlayerView(context)
  private var playing = false
  private var shown = emptySet<String>()

  init {
    player.onEvent = ::onEvent
    channel.setMethodCallHandler(this)
  }

  override fun getView() = player

  override fun dispose() {
    channel.setMethodCallHandler(null)
    player.dispose()
  }

  override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
    when (call.method) {
      "play" -> play(call)
      "values" -> setValues(call.arguments())
      else -> return result.notImplemented()
    }
    result.success(null)
  }

  private fun play(call: MethodCall) {
    player.theme =
      when (call.argument<String>("theme")) {
        "light" -> RcPlayerTheme.Light
        "dark" -> RcPlayerTheme.Dark
        else -> RcPlayerTheme.System
      }
    val document = call.argument<ByteArray>("document") ?: return
    // The view keeps the values the new document also has names for, so `shown` still lists them:
    // the `values` that follows clears those the app left out.
    playing = false
    try {
      player.play(document, lenient = call.argument<Boolean>("lenient") == true)
    } catch (e: Exception) {
      return channel.invokeMethod("error", e.message ?: e.toString())
    }
    playing = true
    channel.invokeMethod("loaded", player.names)
  }

  private fun setValues(values: Map<String, List<Any>>?) {
    // One that isn't a document has said so already, and takes no values.
    if (values == null || !playing) return
    for (name in shown - values.keys) player.clear(name)
    for ((name, value) in values) {
      if (candidates(value).none { player.set(name, it) }) {
        channel.invokeMethod("error", "the document takes no such value for $name: ${value[1]}")
      }
    }
    shown = values.keys
  }

  /** What a Dart value can be in a document: an int is also a float, or a long where it is one. */
  private fun candidates(value: List<Any>): List<RcNamedValue> {
    val (type, content) = value
    return when (type) {
      "text" -> listOf(RcNamedValue.Text(content as String))
      "boolean" -> listOf(RcNamedValue.BooleanValue(content as Boolean))
      "float" -> listOf(RcNamedValue.FloatValue((content as Double).toFloat()))
      "floats" ->
        listOf(RcNamedValue.FloatArrayValue((content as DoubleArray).map(Double::toFloat)))
      "color" -> listOf(RcNamedValue.Color((content as Number).toInt()))
      "time" -> listOf(RcNamedValue.LongValue((content as Number).toLong()))
      else -> {
        val number = (content as Number).toLong()
        listOfNotNull(
          RcNamedValue.Integer(number.toInt()).takeIf { number.toInt().toLong() == number },
          RcNamedValue.LongValue(number),
          RcNamedValue.FloatValue(number.toFloat()),
        )
      }
    }
  }

  private fun onEvent(event: RcPlayerEvent) {
    when (event) {
      is RcPlayerEvent.HostAction -> channel.invokeMethod("event", mapOf("id" to event.actionId))
      is RcPlayerEvent.HostActionMetadata ->
        channel.invokeMethod("event", mapOf("id" to event.actionId, "metadata" to event.metadata))
      is RcPlayerEvent.HostNamedAction ->
        channel.invokeMethod("event", mapOf("name" to event.name, "value" to plain(event.value)))
      is RcPlayerEvent.PlaybackFailure -> channel.invokeMethod("error", event.reason)
      is RcPlayerEvent.DebugMessage -> Unit
    }
  }

  private fun plain(value: RcHostActionValue): Any? =
    when (value) {
      RcHostActionValue.None -> null
      is RcHostActionValue.FloatValue -> value.value.toDouble()
      is RcHostActionValue.IntegerValue -> value.value
      is RcHostActionValue.TextValue -> value.value
      is RcHostActionValue.FloatListValue -> value.value.map(Float::toDouble)
    }
}
