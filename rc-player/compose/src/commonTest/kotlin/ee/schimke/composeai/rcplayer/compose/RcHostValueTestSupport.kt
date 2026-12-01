package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes

/** The bits AndroidX's `Utils.asNan(id)` ORs into an id to box it in a float (Utils.java:35). */
internal const val RC_NAN_BOXED_ID_BITS: Int = -0x800000

/** AndroidX `RowLayout.START` (RowLayout.java:50); ColumnLayout and BoxLayout use the same. */
internal const val LAYOUT_START: Int = 1

/** AndroidX `RowLayout.TOP` (RowLayout.java:53); ColumnLayout and BoxLayout use the same. */
internal const val LAYOUT_TOP: Int = 4

/** The end of a container, a layout's content or a loop body: AndroidX `ContainerEnd`. */
internal val RC_CONTAINER_END: RcNoArg = RcNoArg(RcOpcodes.CONTAINER_END)

/**
 * A layout's animation id when it has no enter or exit animation, as AndroidX's
 * `RemoteComposeWriter.startBox` writes it (RemoteComposeWriter.java:4094 at 66ea9cc4).
 */
internal const val RC_NO_ANIMATION_ID: Int = -1

/** The most bits a Compose `Constraints` gives one bounded axis (the other then gets 13). */
internal const val CONSTRAINTS_SIZE_BITS: Int = 18

/** 2^18 - 2 px: the largest size a `Constraints` axis holds; 2^18 - 1 throws. */
internal const val LARGEST_CONSTRAINTS_PX: Int = (1 shl CONSTRAINTS_SIZE_BITS) - 2

/** 2^20 px: past what a `Constraints` axis holds, and well within an `Int`. */
internal const val PAST_CONSTRAINTS_PX: Int = 1 shl (CONSTRAINTS_SIZE_BITS + 2)

/** A float's significand bits: past 2^24 it no longer holds every integer. */
internal const val FLOAT_SIGNIFICAND_BITS: Int = 24

/** Past `Int.MAX_VALUE`, which `roundToPx` and `toInt` cannot return. */
internal const val PAST_INT_FLOAT: Float = 3e9f

/** A float word that reads variable [id], boxed as AndroidX's `Utils.asNan(id)` boxes it. */
internal fun rcFloatReference(id: Int): RcFloatWord = RcFloatWord(RC_NAN_BOXED_ID_BITS or id)
