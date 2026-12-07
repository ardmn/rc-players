package ee.schimke.composeai.rcplayer.editstream.js

/** A JavaScript `Uint8Array`: how bytes cross between the page and this module. */
public external class Uint8Array : JsAny {
  public val length: Int
}

private fun newUint8Array(length: Int): Uint8Array = js("new Uint8Array(length)")

private fun byteAt(array: Uint8Array, index: Int): Byte = js("array[index]")

private fun setByte(array: Uint8Array, index: Int, value: Byte): Unit = js("array[index] = value")

// One call across the boundary per byte. Kotlin/Wasm's arrays live on the GC heap rather than in
// linear memory, so there is no view to hand over; a document is a few kilobytes, which this copies
// in tens of microseconds.
internal fun Uint8Array.toByteArray(): ByteArray = ByteArray(length) { byteAt(this, it) }

internal fun ByteArray.toUint8Array(): Uint8Array {
  val out = newUint8Array(size)
  for (i in indices) setByte(out, i, this[i])
  return out
}
