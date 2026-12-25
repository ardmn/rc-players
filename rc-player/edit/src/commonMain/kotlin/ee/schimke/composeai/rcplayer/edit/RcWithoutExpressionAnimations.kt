package ee.schimke.composeai.rcplayer.edit

import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression

/**
 * This document with value-change animation specs stripped from every [RcFloatExpression].
 *
 * A document whose host values have been baked for a single static frame (such as a launcher
 * widget, after [hardcodeNamedValues]) still keeps any animation spec the author attached to
 * derived float expressions (for example via `animateRemoteFloat`). Those animation specs prevent
 * [foldConstantExpressions] and [optimize] from folding now-constant expressions into literal
 * floats. Stripping them before [optimize] lets constant animated expressions fold away.
 *
 * Returns this document itself when no float expression carries an animation spec.
 */
public fun RcDocument.withoutExpressionAnimations(): RcDocument {
  if (operations.none { it is RcFloatExpression && !it.animation.isNullOrEmpty() }) return this
  return copy(
    operations =
      operations.map { op ->
        if (op is RcFloatExpression && !op.animation.isNullOrEmpty()) op.copy(animation = null)
        else op
      },
  )
}
