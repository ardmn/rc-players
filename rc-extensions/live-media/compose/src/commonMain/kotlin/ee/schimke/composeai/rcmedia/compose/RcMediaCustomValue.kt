package ee.schimke.composeai.rcmedia.compose

import ee.schimke.composeai.rcmedia.ExperimentalRcLiveMedia
import ee.schimke.composeai.rcmedia.RcMediaCustomType
import ee.schimke.composeai.rcplayer.runtime.RcExtensionValues
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState

/** A value of an app's own: in its state for a document, or an argument of its command. */
@ExperimentalRcLiveMedia
public sealed interface RcMediaCustomValue {
  public data class Boolean(val value: kotlin.Boolean) : RcMediaCustomValue

  public data class Integer(val value: Int) : RcMediaCustomValue

  public data class Float(val value: kotlin.Float) : RcMediaCustomValue

  public data class Text(val value: String) : RcMediaCustomValue
}

private fun RcMediaCustomValue?.number(): Float =
  when (this) {
    is RcMediaCustomValue.Float -> value
    is RcMediaCustomValue.Integer -> value.toFloat()
    is RcMediaCustomValue.Boolean -> if (value) 1f else 0f
    else -> 0f
  }

/** Sets [id], of [type], to [value]: 0 or empty when there is none that can be that. */
internal fun RcExtensionValues.set(id: Int, type: RcMediaCustomType, value: RcMediaCustomValue?) {
  when (type) {
    RcMediaCustomType.Boolean -> setInteger(id, if (value.number() != 0f) 1 else 0)
    // Not by way of a float, which doesn't hold every integer.
    RcMediaCustomType.Integer ->
      setInteger(id, (value as? RcMediaCustomValue.Integer)?.value ?: value.number().toInt())
    RcMediaCustomType.Float -> setFloat(id, value.number())
    RcMediaCustomType.Text -> setText(id, (value as? RcMediaCustomValue.Text)?.value.orEmpty())
  }
}

/** The document's value [id] as it is now, for an action. */
internal fun RcPlayerState.customValue(id: Int, type: RcMediaCustomType): RcMediaCustomValue =
  when (type) {
    RcMediaCustomType.Boolean -> RcMediaCustomValue.Boolean((integer(id) ?: 0) != 0)
    RcMediaCustomType.Integer -> RcMediaCustomValue.Integer(integer(id) ?: 0)
    RcMediaCustomType.Float -> RcMediaCustomValue.Float(float(id) ?: 0f)
    RcMediaCustomType.Text -> RcMediaCustomValue.Text(currentText(id).orEmpty())
  }
