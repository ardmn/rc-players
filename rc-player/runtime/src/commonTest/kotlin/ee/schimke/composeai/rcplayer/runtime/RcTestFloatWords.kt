package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcFloatWord

/** A quiet NaN's bits; AndroidX's `Utils.asNan` puts a variable id in its low bits. */
internal const val NAN_REFERENCE_BITS = 0x7fc00000

/** A word that reads float variable [id], as `Utils.asNan(id)` encodes it. */
internal fun variableReference(id: Int): RcFloatWord = RcFloatWord(NAN_REFERENCE_BITS or id)
