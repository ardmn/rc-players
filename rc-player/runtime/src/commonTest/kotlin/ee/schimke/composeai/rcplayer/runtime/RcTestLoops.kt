package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcLoopOperation
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcVersion

/** AndroidX `Limits.MAX_OP_COUNT` (Limits.java:24): the loop operations a paint may run. */
internal const val ANDROIDX_MAX_OP_COUNT = 20_000

/** The bound variable of the test loops: an id above RcSystemVariables' (0..35). */
internal const val LOOP_BOUND_ID = 100

/** A loop with no index variable: id 0 (LoopOperation.java:123). */
internal const val NO_INDEX_VARIABLE = 0

/** A loop from 0 in steps of 1 up to the float variable [untilId]. */
internal fun loopUntil(untilId: Int): RcLoopOperation =
  RcLoopOperation(
    indexVariableId = NO_INDEX_VARIABLE,
    from = RcFloatWord.literal(0f),
    step = RcFloatWord.literal(1f),
    until = variableReference(untilId),
  )

/** A version 1.0.0 document of [operations]. */
internal fun testDocument(vararg operations: RcOperation): RcDocument =
  RcDocument(
    header = RcHeader(version = RcVersion(major = 1, minor = 0, patch = 0)),
    operations = operations.toList(),
  )
