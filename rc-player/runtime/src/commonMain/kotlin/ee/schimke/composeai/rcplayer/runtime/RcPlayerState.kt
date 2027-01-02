package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcAddMesh2D
import ee.schimke.composeai.rcplayer.protocol.RcAndroidSystemColors
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcBooleanConstant
import ee.schimke.composeai.rcplayer.protocol.RcCanvasContent
import ee.schimke.composeai.rcplayer.protocol.RcClickArea
import ee.schimke.composeai.rcplayer.protocol.RcColorAttribute
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcColorExpression
import ee.schimke.composeai.rcplayer.protocol.RcColorTheme
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcConditionalOperations
import ee.schimke.composeai.rcplayer.protocol.RcDataMapLookup
import ee.schimke.composeai.rcplayer.protocol.RcDebugMessage
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDynamicFloatList
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatList
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHapticFeedback
import ee.schimke.composeai.rcplayer.protocol.RcHapticType
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHostAction
import ee.schimke.composeai.rcplayer.protocol.RcHostMetadataAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedActionValue
import ee.schimke.composeai.rcplayer.protocol.RcHostNames
import ee.schimke.composeai.rcplayer.protocol.RcIdList
import ee.schimke.composeai.rcplayer.protocol.RcIdLookup
import ee.schimke.composeai.rcplayer.protocol.RcIdMap
import ee.schimke.composeai.rcplayer.protocol.RcImageAttribute
import ee.schimke.composeai.rcplayer.protocol.RcImpulseStart
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcLongConstant
import ee.schimke.composeai.rcplayer.protocol.RcLoopOperation
import ee.schimke.composeai.rcplayer.protocol.RcMatrixConstant
import ee.schimke.composeai.rcplayer.protocol.RcMatrixExpression
import ee.schimke.composeai.rcplayer.protocol.RcMatrixVectorMath
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcParticleCompare
import ee.schimke.composeai.rcplayer.protocol.RcParticleDefine
import ee.schimke.composeai.rcplayer.protocol.RcParticleLoop
import ee.schimke.composeai.rcplayer.protocol.RcPathData
import ee.schimke.composeai.rcplayer.protocol.RcPathExpression
import ee.schimke.composeai.rcplayer.protocol.RcPlaySound
import ee.schimke.composeai.rcplayer.protocol.RcPropertyBundleLookup
import ee.schimke.composeai.rcplayer.protocol.RcPropertyBundleModifier
import ee.schimke.composeai.rcplayer.protocol.RcRootContentBehavior
import ee.schimke.composeai.rcplayer.protocol.RcRootContentDescription
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcSystemVariables
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextFromFloat
import ee.schimke.composeai.rcplayer.protocol.RcTextLength
import ee.schimke.composeai.rcplayer.protocol.RcTextLookup
import ee.schimke.composeai.rcplayer.protocol.RcTextLookupInt
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.protocol.RcTextSubtext
import ee.schimke.composeai.rcplayer.protocol.RcTextTransform
import ee.schimke.composeai.rcplayer.protocol.RcTheme
import ee.schimke.composeai.rcplayer.protocol.RcTimeAttribute
import ee.schimke.composeai.rcplayer.protocol.RcTouchExpression
import ee.schimke.composeai.rcplayer.protocol.RcUpdateDynamicFloatList
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatExpressionChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerExpressionChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueStringChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcWakeIn
import ee.schimke.composeai.rcplayer.trace.RcFrameStats
import ee.schimke.composeai.rcplayer.trace.RcTraceCategory
import ee.schimke.composeai.rcplayer.trace.rcTrace
import kotlin.coroutines.cancellation.CancellationException

private const val MAX_LOOP_ITERATIONS = 10_000

/**
 * The `sp` size AndroidX publishes as `RemoteContext.ID_FONT_SIZE`, before density and font scale.
 *
 * Matches what both vendored AndroidX players load (`14f * fontScale * density`); a document that
 * divides a captured text size by this id recovers its authored `sp` only if every player agrees on
 * the 14.
 */
private const val DEFAULT_FONT_SIZE_SP = 14f

/** Final component geometry in Remote Compose's pixel coordinate space. */
public data class RcComponentGeometry(
  val width: Float,
  val height: Float,
  val localX: Float,
  val localY: Float,
  val rootX: Float,
  val rootY: Float,
)

/** Typed runtime values for the CMP player; independent from AndroidX `RemoteContext`. */
public class RcPlayerState
private constructor(
  document: RcDocument,
  namedValues: Map<String, RcNamedValue>,
  private val eventSink: (RcPlayerEvent) -> Unit,
  private val onInvalidated: () -> Unit,
  private val effectSink: (RcPlayerEffect) -> Unit,
  private val timeSource: RcTimeSource,
  /**
   * Host resolution for a `ColorTheme`'s recorded resource indices — see [applyColorTheme]. The
   * default resolves nothing, which is correct for a host with no system palette to offer (a
   * desktop JVM, a browser): every themed colour then renders as its captured fallback, exactly as
   * it did before this parameter existed.
   */
  private val systemColorLookup: (name: String) -> Int?,
  private val soundSink: (RcSoundEffect) -> Unit,
  particleRandomSeed: Long,
  particleLimits: RcParticleExecutionLimits,
  /** What every state of [document] starts from, scanned once; null scans [document] here. */
  seed: RcPlayerStateSeed?,
) {
  public constructor(
    document: RcDocument,
    namedValues: Map<String, RcNamedValue> = emptyMap(),
    eventSink: (RcPlayerEvent) -> Unit = {},
    onInvalidated: () -> Unit = {},
    effectSink: (RcPlayerEffect) -> Unit = {},
    timeSource: RcTimeSource = RcTimeSource.System,
    systemColorLookup: (name: String) -> Int? = { null },
    soundSink: (RcSoundEffect) -> Unit = {},
    particleRandomSeed: Long = RcFloatExpressionEvaluator.DEFAULT_RANDOM_SEED,
    particleLimits: RcParticleExecutionLimits = RcParticleExecutionLimits(),
  ) : this(
    document,
    namedValues,
    eventSink,
    onInvalidated,
    effectSink,
    timeSource,
    systemColorLookup,
    soundSink,
    particleRandomSeed,
    particleLimits,
    seed = null,
  )

  /**
   * A state of [seed]'s document that copies what [seed] scanned instead of scanning the document
   * again: for a host that plays many cards of one template, where each card needs a state of its
   * own but every state starts from the same document. Equivalent to the document constructor.
   */
  public constructor(
    seed: RcPlayerStateSeed,
    namedValues: Map<String, RcNamedValue> = emptyMap(),
    eventSink: (RcPlayerEvent) -> Unit = {},
    onInvalidated: () -> Unit = {},
    effectSink: (RcPlayerEffect) -> Unit = {},
    timeSource: RcTimeSource = RcTimeSource.System,
    systemColorLookup: (name: String) -> Int? = { null },
    soundSink: (RcSoundEffect) -> Unit = {},
    particleRandomSeed: Long = RcFloatExpressionEvaluator.DEFAULT_RANDOM_SEED,
    particleLimits: RcParticleExecutionLimits = RcParticleExecutionLimits(),
  ) : this(
    seed.document,
    namedValues,
    eventSink,
    onInvalidated,
    effectSink,
    timeSource,
    systemColorLookup,
    soundSink,
    particleRandomSeed,
    particleLimits,
    seed,
  )

  /** Binary-compatible JVM constructor for clients compiled before sound and particle support. */
  public constructor(
    document: RcDocument,
    namedValues: Map<String, RcNamedValue> = emptyMap(),
    eventSink: (RcPlayerEvent) -> Unit = {},
    onInvalidated: () -> Unit = {},
    effectSink: (RcPlayerEffect) -> Unit = {},
    timeSource: RcTimeSource = RcTimeSource.System,
    systemColorLookup: (name: String) -> Int? = { null },
  ) : this(
    document,
    namedValues,
    eventSink,
    onInvalidated,
    effectSink,
    timeSource,
    systemColorLookup,
    soundSink = {},
    particleRandomSeed = RcFloatExpressionEvaluator.DEFAULT_RANDOM_SEED,
    particleLimits = RcParticleExecutionLimits(),
  )

  /** What evaluates and runs the operations of the player's extensions; null when it has none. */
  public var extensionHandler: RcExtensionHandler? = null

  /** The texts [currentText] is having extensions evaluate. */
  private val evaluatingAgain = mutableSetOf<Int>()

  /** The values an extension's operation evaluates: a document's, under any override. */
  private val evaluatedValues =
    object : RcExtensionValues {
      override val state: RcPlayerState
        get() = this@RcPlayerState

      override fun setText(id: Int, value: String) {
        if (id !in textOverrides) texts[id] = value
      }

      override fun setFloat(id: Int, value: Float) = updateFloat(id, value)

      override fun setInteger(id: Int, value: Int) {
        if (id !in overriddenIntegers) this@RcPlayerState.setInteger(id, value)
      }

      override fun setColor(id: Int, argb: Int) = computeColor(id, argb)
    }

  /** The values an extension's action sets: a value change, which stays. */
  private inner class ActionValues : RcExtensionValues {
    var changed = false

    override val state: RcPlayerState
      get() = this@RcPlayerState

    override fun setText(id: Int, value: String) {
      this@RcPlayerState.setText(id, value)
      changed = true
    }

    override fun setFloat(id: Int, value: Float) {
      overrideFloat(id, value)
      changed = true
    }

    override fun setInteger(id: Int, value: Int) {
      overrideInteger(id, value)
      changed = true
    }

    override fun setColor(id: Int, argb: Int) {
      if (id in colorOverrides) return
      performedColors.add(id)
      colors[id] = argb
      changed = true
    }
  }

  /** Has [operation]'s extension work out the values it declares, if there is one. */
  public fun evaluateExtension(operation: RcExtensionOperation) {
    extensionHandler?.evaluate(operation, evaluatedValues)
  }

  /** The document this state plays: the one it was built for, or the last it [absorb]ed. */
  public var document: RcDocument = document
    private set

  /** What this state was seeded from, for [carryFrom]; null when it scanned its own document. */
  private var seed: RcPlayerStateSeed? = seed

  /**
   * Takes [next], the seed of a later version of this state's document, in place: the next version
   * of a stream that changed its layout and its plain value declarations (constants, colours and
   * texts added, changed or removed) but nothing else this state indexes ([RcPlayerStateSeed.
   * continuesInPlace]). Everything the state holds carries over as it is: what actions set, the
   * clock, animations, touches. A value whose declaration changed takes the new declaration, as
   * [redeclare] does, and one the version no longer declares is forgotten.
   *
   * A player that keeps its state keeps everything it built over it too, so a component the version
   * did not change need not be composed again.
   *
   * Returns false, having changed nothing, when [next] changed more than that, or this state was
   * not built from a seed: then the version needs a state of its own.
   */
  public fun absorb(next: RcPlayerStateSeed): Boolean {
    val current = seed ?: return false
    if (next === current) return true
    if (!current.continuesInPlace(next)) return false
    val before = declared ?: current.values
    val after = next.values
    val numeric = HashSet<Int>()
    numeric += before.floats.keys
    numeric += before.integers.keys
    numeric += after.floats.keys
    numeric += after.integers.keys
    for (id in numeric) {
      val float = after.floats[id]
      val integer = after.integers[id]
      if (before.floats[id] == float && before.integers[id] == integer) continue
      if (setFloatOverride(id, enabled = false)) expressionMemos.remove(id)
      overriddenIntegers.remove(id)
      if (float != null) storeFloat(id, float) else floats.remove(id)
      if (integer != null) integers[id] = integer else integers.remove(id)
    }
    absorbValues(before.colors, after.colors) { id, argb ->
      performedColors.remove(id)
      if (argb != null) setColor(id, argb) else if (id !in colorOverrides) colors.remove(id)
    }
    absorbValues(before.baseTexts, after.baseTexts) { id, text ->
      textOverrides.remove(id)
      if (text != null) {
        baseTexts[id] = text
        texts[id] = text
      } else {
        baseTexts.remove(id)
        texts.remove(id)
      }
    }
    absorbValues(before.booleans, after.booleans) { id, value ->
      if (value != null) booleans[id] = value else booleans.remove(id)
    }
    absorbValues(before.longs, after.longs) { id, value ->
      if (value != null) longs[id] = value else longs.remove(id)
    }
    documentLongIds = after.longs.keys.toSet()
    document = next.document
    seed = next
    declared = null
    // Where each computed text is computed is read from the document's nesting, which the version
    // may have moved.
    textProducersCache = null
    return true
  }

  /**
   * Calls [apply] for each id whose value differs between [before] and [after], null if removed.
   */
  private inline fun <V> absorbValues(
    before: Map<Int, V>,
    after: Map<Int, V>,
    apply: (id: Int, value: V?) -> Unit,
  ) {
    for ((id, value) in after) if (before[id] != value) apply(id, value)
    for (id in before.keys) if (id !in after) apply(id, null)
  }

  /**
   * Takes over what [previous], a state of the version before this one, was changed to at run time,
   * so a document that changes by edits keeps it (docs/design/RC_STREAM.md, "Keep the player's
   * state"). [mapId] moves an id of [previous]'s document to this one's, as the edits renumbered
   * it.
   *
   * What carries is what the player owns: a value a document action set (`ValueIntegerChange`,
   * `ValueFloatChange`, `ValueStringChange` and their expression forms). Each carries only while
   * its declaration is unchanged: the same constant, or still an expression. A version that changed
   * a value's declaration means the new one, so that value starts from it. Both states must have
   * been built from seeds ([RcPlayerStateSeed]); otherwise nothing carries.
   *
   * Call it right after construction, before the state is first read.
   */
  public fun carryFrom(previous: RcPlayerState, mapId: (Int) -> Int) {
    // Only a document's own ids, the range a changeset renumbers: below it are the player's
    // system variables, above it NaN-boxed expression operators. Neither is the document's to keep.
    fun carriable(id: Int): Boolean =
      id in RcFirstDocumentId until RcFirstOperatorId && id !in RcSystemVariables.ALL
    val before = previous.declared ?: previous.seed?.values ?: return
    val after = seed?.values ?: return
    fun declaredAlike(id: Int, next: Int, old: Map<Int, *>, new: Map<Int, *>): Boolean =
      when {
        !carriable(id) || !carriable(next) -> false
        old.containsKey(id) -> new.containsKey(next) && old[id] == new[next]
        else -> !new.containsKey(next)
      }
    for (id in previous.overriddenIntegers) {
      val next = mapId(id)
      val value = previous.integers.peek(id) ?: continue
      if (!declaredAlike(id, next, before.integers, after.integers)) continue
      if ((id in previous.integerExpressions) != (next in integerExpressions)) continue
      overriddenIntegers.add(next)
      integers[next] = value
      floats[next] = value.toFloat()
    }
    for (id in previous.overriddenFloats) {
      val next = mapId(id)
      val value = previous.floats.peek(id) ?: continue
      if (!declaredAlike(id, next, before.floats, after.floats)) continue
      if ((id in previous.floatExpressions) != (next in floatExpressions)) continue
      setFloatOverride(next, enabled = true)
      // Both views of it: an integer expression reads the other one.
      if (next in overriddenIntegers) floats[next] = value else storeFloat(next, value)
    }
    for ((id, value) in previous.textOverrides) {
      val next = mapId(id)
      if (!declaredAlike(id, next, before.baseTexts, after.baseTexts)) continue
      textOverrides[next] = value
      texts[next] = value
    }
    for (id in previous.performedColors) {
      val next = mapId(id)
      val value = previous.colors.peek(id) ?: continue
      if (!declaredAlike(id, next, before.colors, after.colors)) continue
      performedColors.add(next)
      colors[next] = value
    }
    // The clock: the document's "time since load" and the frame it was last at, so time-driven
    // values neither jump back to zero nor report a whole frame's delta at the first frame.
    documentLoadTimeMillis = previous.documentLoadTimeMillis
    frameTimeSeconds = previous.frameTimeSeconds
    frameEpochMillis = previous.frameEpochMillis
    lastAnimationTimeSeconds = previous.lastAnimationTimeSeconds
    // A tween or spring under way, where the expression it animates is unchanged. Ids inside an
    // expression move with the remap too, so an expression that names a moved id compares unequal
    // and starts afresh: a value it now eases toward may be another's.
    for ((id, runtime) in previous.floatExpressionRuntimes) {
      if (!runtime.hasAnimation) continue
      val next = mapId(id)
      if (!carriable(id) || !carriable(next)) continue
      val expression = floatExpressions[next] ?: continue
      if (expression != previous.floatExpressions[id]?.copy(id = next)) continue
      floatExpressionRuntime(expression).adopt(runtime)
      previous.floats.peek(id)?.let { floats[next] = it }
    }
    // Where a drag left each touch-driven value, while its touch expression is unchanged.
    for (operation in previous.document.operations) {
      if (operation !is RcTouchExpression) continue
      val next = mapId(operation.id)
      if (!carriable(operation.id) || !carriable(next)) continue
      if (touchExpressions[next] != operation.copy(id = next)) continue
      previous.floats.peek(operation.id)?.let { storeFloat(next, it) }
    }
  }

  /**
   * The declarations as [redeclare] changed them since [seed]: what [carryFrom] compares a next
   * version's against. Null until the first redeclaration, when the seed's are copied.
   */
  private var declared: RcSeedValues? = null

  /**
   * Takes new values for declarations this document already has: the next version of a stream that
   * changed only values (a text, a number, a colour), so that this state, and everything the player
   * built over it, plays that version too. Each takes effect as the document's own declaration
   * would: a value an action set is replaced by it, since the document now means the new one.
   *
   * Returns false, having changed nothing, when any of [operations] is not a value declaration of a
   * document id: then the version needs a state of its own.
   */
  public fun redeclare(operations: List<RcOperation>): Boolean {
    val values = seed?.values ?: return false
    if (operations.any { !redeclarable(it) }) return false
    val declared =
      declared
        ?: RcSeedValues().also {
          it.floats.putAll(values.floats)
          it.integers.putAll(values.integers)
          it.colors.putAll(values.colors)
          it.baseTexts.putAll(values.baseTexts)
          it.booleans.putAll(values.booleans)
          it.longs.putAll(values.longs)
          declared = it
        }
    for (operation in operations) {
      when (operation) {
        is RcFloatConstant -> {
          val id = operation.id
          val value = operation.value.value
          declared.floats[id] = value
          declared.integers[id] = value.toInt()
          if (setFloatOverride(id, enabled = false)) expressionMemos.remove(id)
          overriddenIntegers.remove(id)
          storeFloat(id, value)
          integers[id] = value.toInt()
        }
        is RcIntegerConstant -> {
          declared.integers[operation.id] = operation.value
          declared.floats[operation.id] = operation.value.toFloat()
          overriddenIntegers.remove(operation.id)
          if (setFloatOverride(operation.id, enabled = false)) expressionMemos.remove(operation.id)
          setInteger(operation.id, operation.value)
        }
        is RcColorConstant -> {
          declared.colors[operation.id] = operation.argb
          setColor(operation.id, operation.argb)
        }
        is RcTextData -> {
          declared.baseTexts[operation.id] = operation.text
          baseTexts[operation.id] = operation.text
          textOverrides.remove(operation.id)
          texts[operation.id] = operation.text
        }
        is RcBooleanConstant -> {
          declared.booleans[operation.id] = operation.value
          booleans[operation.id] = operation.value
        }
        is RcLongConstant -> {
          declared.longs[operation.id] = operation.value
          longs[operation.id] = operation.value
        }
        else -> error("Not redeclarable: $operation")
      }
    }
    return true
  }

  private fun redeclarable(operation: RcOperation): Boolean {
    val id =
      when (operation) {
        is RcFloatConstant -> operation.id
        is RcIntegerConstant -> operation.id
        is RcColorConstant -> operation.id
        is RcTextData -> operation.id
        is RcBooleanConstant -> operation.id
        is RcLongConstant -> operation.id
        else -> return false
      }
    // A system variable is the player's; a named one is the host's to set too, and its value
    // decides what clearing the host's override restores: both take a state of their own.
    return id in RcFirstDocumentId until RcFirstOperatorId &&
      id !in RcSystemVariables.ALL &&
      variableNames.values.none { it.id == id }
  }

  /** This document's touch expressions by id, for [carryFrom]. */
  private val touchExpressions: Map<Int, RcTouchExpression> by lazy {
    document.operations.filterIsInstance<RcTouchExpression>().associateBy { it.id }
  }

  /**
   * Called with the id of every value the player reads ([valueReadObserver]): through an accessor,
   * or while it evaluates an operation (a canvas computing a text as it draws reads its inputs
   * straight from these maps). A host can map each id to observable state, so whatever read it is
   * invalidated when, and only when, that value changes ([valueSignature]). Null, the default,
   * observes nothing.
   */
  public var valueReadObserver: ((id: Int) -> Unit)? = null

  /**
   * Depth of the state's own evaluation of the document: refreshing derived values from new inputs
   * ([applyLayoutContentStateOperations], the expressions a published geometry feeds). Its reads
   * are the evaluation, not a use of the values, so they are not reported to [valueReadObserver]:
   * what reads an output is told when the output moves. Reporting them subscribed whatever
   * triggered the refresh (a component's measure pass) to every input of every expression, the
   * clock among them, so each frame's new time invalidated it, and it refreshed again.
   */
  private var internalEvaluation = 0

  private val noteMapRead: (Int) -> Unit = { id ->
    if (internalEvaluation == 0) valueReadObserver?.invoke(id)
  }

  private inline fun <T> evaluating(block: () -> T): T {
    internalEvaluation++
    try {
      return block()
    } finally {
      internalEvaluation--
    }
  }

  private val floats = RcObservedValues<Float>(noteMapRead)
  private val componentValues: Map<Int, List<RcComponentValue>> =
    seed?.componentValues ?: rcComponentValuesOf(document)
  private val binaryData: Map<Int, ee.schimke.composeai.rcplayer.protocol.RcBinaryData> =
    seed?.binaryData ?: rcBinaryDataOf(document)
  private val docVariableMappings:
    Map<Int, List<ee.schimke.composeai.rcplayer.protocol.RcMapRcDocVariables>> =
    seed?.docVariableMappings ?: rcDocVariableMappingsOf(document)
  private val componentGeometries = mutableMapOf<Int, RcComponentGeometry>()
  private val componentContentWidths = mutableMapOf<Int, Float>()
  private val componentContentHeights = mutableMapOf<Int, Float>()
  private val colors = RcObservedValues<Int>(noteMapRead)
  private val baseTexts = mutableMapOf<Int, String>()
  private val textOverrides = mutableMapOf<Int, String>()
  private val texts = RcObservedValues<String>(noteMapRead)
  private val integers = RcObservedValues<Int>(noteMapRead)
  private val booleans = RcObservedValues<Boolean>(noteMapRead)
  private val longs = RcObservedValues<Long>(noteMapRead)
  private val basePaths = mutableMapOf<Int, RcPathData>()
  private val paths = RcObservedValues<RcPathData>(noteMapRead)
  private val variableNames = mutableMapOf<String, RcNamedVariable>()
  private val documentNamedValues = mutableMapOf<String, RcNamedValue>()

  /** The ids the document itself gave a long (a `LongConstant`), before any host override. */
  private var documentLongIds: Set<Int> = emptySet()
  private val matrices = mutableMapOf<Int, RcMatrixConstant>()
  private val computedMatrices = mutableMapOf<Int, FloatArray>()
  private val idLists = mutableMapOf<Int, RcIdList>()
  private val floatLists = mutableMapOf<Int, RcFloatList>()
  private val dynamicFloatLists = RcObservedValues<FloatArray>(noteMapRead)

  /**
   * Host float-array overrides, kept apart from [dynamicFloatLists] so the document cannot undo
   * them: replaying a `DynamicFloatList` declaration resizes the list it owns, and an override of
   * another length would otherwise be zero-filled away on the next frame. Reads check here first.
   */
  private val floatArrayOverrides = RcObservedValues<FloatArray>(noteMapRead)

  /**
   * Host bitmap overrides by image id: encoded bytes a player decodes ([imageOverride]). Observed,
   * and part of [valueSignature], so whatever draws the bitmap is redrawn when the host swaps it.
   */
  private val imageOverrides = RcObservedValues<ByteArray>(noteMapRead)
  // Keep the underlying document image's decoded size intact while a host image is shown.
  private val overrideImageSizes = mutableMapOf<Int, Long>()

  /** Colour ids the host overrides by name; document writes to them are ignored ([setColor]). */
  private val colorOverrides = mutableSetOf<Int>()

  /** Colour ids an extension's action set, which what computes them leaves alone. */
  private val performedColors = mutableSetOf<Int>()
  private val idMaps = mutableMapOf<Int, RcIdMap>()
  private val bitmaps = mutableMapOf<Int, RcBitmapData>()
  private val propertyBundleIndex: RcPropertyBundleIndex =
    seed?.propertyBundleIndex ?: rcPropertyBundleIndexOf(document)
  private val propertyBundles: MutableMap<Int, MutableMap<Int, Int>> =
    propertyBundleIndex.bundles.mapValuesTo(mutableMapOf()) { LinkedHashMap(it.value) }
  private val floatExpressionEvaluator = RcFloatExpressionEvaluator(arrays = ::floatArray)
  private val pathExpressionGenerator = RcPathExpressionGenerator(floatExpressionEvaluator)
  private val mesh2DGenerator = RcMesh2DGenerator(floatExpressionEvaluator)

  /**
   * The meshes `AddMesh2D` last expanded, by id. Like the View player's paint-context mesh cache
   * they outlive the frame: a mesh is drawable wherever its definition has already been painted.
   */
  private val meshes2D = mutableMapOf<Int, RcMesh2DGeometry>()

  /** Document-scope meshes whose channels read no variable, expanded once; see [mesh2D]. */
  private val constantDocumentMeshes2D = mutableMapOf<Int, RcMesh2DGeometry>()
  private val soundRuntime = RcSoundRuntime(::resolve, soundSink)
  private val particleRuntime: RcParticleRuntime
  private val floatExpressionRuntimes = mutableMapOf<Int, RcFloatExpressionRuntime>()

  /**
   * Ids a host or document action has overridden, which document outputs must leave alone.
   *
   * AndroidX's `RemoteComposeState.overrideFloat` / `overrideInteger` set a flag that makes every
   * later `updateFloat` / `updateInteger` on that id a no-op, and `ValueFloatChange`,
   * `ValueFloatExpressionChange` and their integer siblings write through the override. It is the
   * whole mechanism behind a mutable remote value: `rememberMutableRemoteFloat(0.5f)` is *declared*
   * as a constant `FloatExpression` that the flat operation list re-applies on every frame, so
   * without the flag a click stores `value + step` and the very next frame's declaration puts `0.5`
   * back — the stepper, slider and switch cells all "worked" for exactly one repaint and never
   * showed it.
   */
  private val overriddenFloats = mutableSetOf<Int>()
  // The intersection of float overrides and initialized animations. Most host pins are inputs.
  private var overriddenAnimationCount = 0
  private val overriddenIntegers = mutableSetOf<Int>()
  private val floatExpressions: Map<Int, RcFloatExpression> =
    seed?.floatExpressions
      ?: document.operations.filterIsInstance<RcFloatExpression>().associateBy { it.id }
  private val integerExpressions: Map<Int, RcIntegerExpression> =
    seed?.integerExpressions
      ?: document.operations.filterIsInstance<RcIntegerExpression>().associateBy { it.outId }
  private val impulseTimelines = mutableListOf<Pair<RcImpulseStart, RcImpulseTimeline>>()
  private val conditionalPreviousValues =
    mutableListOf<Pair<RcConditionalOperations, Pair<Float, Float>>>()
  /**
   * System ids something *else* has claimed, which [loadSystemVariables] must therefore not drive.
   *
   * The player owns 1..37 — `RemoteComposeState.START_ID` is 42 and everything below it belongs to
   * `RemoteContext` — so a conforming document cannot collide and this set is empty for every
   * document that has ever been published. Hand-built ones do collide: several of this repo's own
   * test documents allocate in the reserved range, and so does a host that pokes [setFloat] at a
   * low id. For those, the claim standing is far less surprising than the clock silently replacing
   * a value the caller can see it set — and it costs one set lookup per variable per frame.
   *
   * Seeded from the document's *declarations* and extended by [setFloat]; only values loaded once
   * need the guard, because anything recomputed during a frame runs after [beginFrame] and
   * overwrites the system value on its own.
   *
   * A declaration here means one that **writes a value**. A `NamedVariable` does not: AndroidX's
   * `NamedVariable.apply` only registers the name against the id. Naming a system variable is how a
   * document exposes `year` or `dayOfMonth` to its host, and counting that as a claim stopped the
   * player loading the very value being named — a calendar that names its fields drew them as 0.
   */
  private val claimedSystemIds: MutableSet<Int> =
    (seed?.claimedSystemIds ?: rcClaimedSystemIdsOf(document)).toMutableSet()

  /**
   * The claims the document made for itself, which clearing a host override must leave standing.
   */
  private val documentClaimedSystemIds: Set<Int> = claimedSystemIds.toSet()

  /**
   * The reserved ids — the clock, the calendar, the pointer; all below 64 — that evaluating the
   * document has actually read since it loaded, one bit each.
   *
   * What the player schedules for a document follows from what it read: a clock read once a second
   * has to be drawn again a second later, a continuous one every frame, and a pointer read on every
   * move. Recording the reads where they happen ([resolve], [integerVariable]) answers that
   * exactly. Predicting it from the document instead could only over- or under-report: a scan of
   * the encoded bytes took every path's NaN-boxed commands — `MOVE` is 10, `CUBIC` 14 — for reads
   * of `OFFSET_TO_UTC` and the touch position, and ticked every icon once a second.
   */
  private var reservedIdsRead = 0L

  /** Whether a `TimeAttribute` has read the wall clock, which it does without naming an id. */
  private var timeAttributeReadClock = false
  private var timeAttributeReadContinuousClock = false

  /**
   * The same reads as [reservedIdsRead] and the time attributes', since [forgetRecentClockReads]:
   * what the document read on the frames since the player last asked. An animation that has ended
   * (a "live" badge that is gone) stops reading the clock, and the player stops drawing it.
   */
  private var recentReservedIdsRead = 0L
  private var recentTimeAttributeReadClock = false
  private var recentTimeAttributeReadContinuousClock = false

  private fun noteRead(id: Int) {
    if (id in 0 until Long.SIZE_BITS) noteReservedReads(1L shl id)
    noteValueRead(id)
  }

  private fun noteReservedReads(bits: Long) {
    reservedIdsRead = reservedIdsRead or bits
    recentReservedIdsRead = recentReservedIdsRead or bits
    if (bits and CLOCK_BITS != 0L) clockReadCount++
  }

  /**
   * How many reads of the clock or the calendar anything the player evaluated has made, directly or
   * through an expression over them. A draw that leaves it unchanged drew nothing that moves as
   * time passes, so it need not run again on the next frame for that alone.
   */
  public var clockReadCount: Long = 0L
    private set

  /**
   * The reserved ids (the clock, the pointer, …) each float expression read to compute its value,
   * as [reservedIdsRead] bits. Evaluating an expression is not a use of what it read: the player
   * evaluates every one of a layout's expressions each composition, including one only a component
   * that is gone reads. Reading the expression's value is ([noteRead]), and carries these with it.
   * A card's pulsing "live" badge then asks for a frame every vsync only while it is shown.
   */
  private val expressionReservedReads = HashMap<Int, Long>()

  /** Records a read for [layoutReads] alone: not the reserved-id reads [noteRead] also tracks. */
  private fun noteValueRead(id: Int) {
    if (id < 0) return
    // Reading an expression's value, as a float or as an integer (a visibility, a data-map
    // copy), reads what it was computed from.
    if (expressionReservedReads.isNotEmpty()) expressionReservedReads[id]?.let(::noteReservedReads)
    when {
      evaluatingFloatExpression -> recordExpressionInput(id)
      paintDepth == 0 -> layoutReads.add(id)
    }
  }

  /**
   * Ids something read outside a paint pass: composition, measure, placement and layer blocks, and
   * every operation evaluated there but a float expression's. A changed value that reaches one of
   * these has to recompose; one that reaches none only has to be drawn again ([onRepaint]).
   */
  private val layoutReads = RcIdSet()

  private var changedIds = IntArray(4)

  /** Nesting depth of [beginPaint]: reads inside a paint pass are not [layoutReads]. */
  private var paintDepth = 0

  /**
   * A float expression's reads are what it is computed from, not a use of the value: they are kept
   * as edges to the expression ([expressionInputs]) so that a value counts as read for layout only
   * when something downstream of it is.
   */
  private var evaluatingFloatExpression = false
  private var expressionReads = IntArray(8)
  private var expressionReadCount = 0
  private val expressionInputs = mutableMapOf<Int, IntArray>()
  private var expressionDependents: Map<Int, IntArray>? = null

  private fun recordExpressionInput(id: Int) {
    if (expressionReadCount == expressionReads.size)
      expressionReads = expressionReads.copyOf(expressionReadCount * 2)
    expressionReads[expressionReadCount++] = id
  }

  private fun recordExpressionInputs(expressionId: Int) {
    val known = expressionInputs[expressionId]
    var merged = known
    for (i in 0 until expressionReadCount) {
      val input = expressionReads[i]
      if (merged == null || input !in merged) merged = (merged ?: IntArray(0)) + input
    }
    if (merged !== known && merged != null) {
      expressionInputs[expressionId] = merged
      expressionDependents = null
    }
  }

  /** Marks the start of a paint pass; reads until the matching [endPaint] are drawing's. */
  public fun beginPaint() {
    paintDepth++
  }

  public fun endPaint() {
    paintDepth--
  }

  /**
   * Called instead of the invalidation callback when published geometry changed values that only
   * drawing reads. Null, the default, keeps every change a full invalidation.
   */
  public var onRepaint: (() -> Unit)? = null

  /**
   * Called instead of the invalidation callback when published geometry changed values something
   * laid out reads (when only drawing reads them, [onRepaint] is enough), by a host that tracks
   * each value's readers ([valueReadObserver]): it evaluates the document's derived values again
   * and tells only what read one that moved, as for any other changed input. A player also calls it
   * after writing values itself, such as a scroll's range. Null, the default, keeps the
   * invalidation callback.
   */
  public var onValuesChanged: (() -> Unit)? = null

  /**
   * Called before the actions of a click, a touch or a click area run, however it was made (a
   * screen reader's activation included): a host that edits the document's text writes what was
   * typed first, so the actions send it. Null, the default, does nothing.
   */
  public var onBeforeActions: (() -> Unit)? = null

  /** Whether any of [changed], or anything computed from them, has been read outside painting. */
  private fun reachesLayout(changed: IntArray, count: Int): Boolean {
    val dependents =
      expressionDependents
        ?: buildMap<Int, IntArray> {
            expressionInputs.forEach { (expression, inputs) ->
              inputs.forEach { input -> put(input, (get(input) ?: IntArray(0)) + expression) }
            }
          }
          .also { expressionDependents = it }
    val visited = HashSet<Int>()
    val pending = ArrayDeque<Int>()
    for (i in 0 until count) pending.addLast(changed[i])
    while (pending.isNotEmpty()) {
      val id = pending.removeFirst()
      if (!visited.add(id)) continue
      if (id in layoutReads) return true
      dependents[id]?.forEach(pending::addLast)
    }
    return false
  }

  private fun hasRead(id: Int): Boolean =
    id in 0 until Long.SIZE_BITS && reservedIdsRead and (1L shl id) != 0L

  private fun hasReadSystem(ids: Set<Int>): Boolean = ids.any {
    hasRead(it) && it !in claimedSystemIds
  }

  /**
   * Whether anything the player evaluated has read the clock or the calendar, so the document
   * changes as time passes: it needs drawing again at least once a second.
   */
  public val readsClock: Boolean
    get() = timeAttributeReadClock || hasReadSystem(RcSystemVariables.CLOCK)

  /**
   * Whether anything the player evaluated has read a clock that moves every frame — continuous
   * seconds or the animation clock — so the document needs drawing on every frame.
   */
  public val readsContinuousClock: Boolean
    get() = timeAttributeReadContinuousClock || hasReadSystem(RcSystemVariables.CONTINUOUS)

  private fun hasRecentlyReadSystem(ids: Set<Int>): Boolean = ids.any {
    it in 0 until Long.SIZE_BITS &&
      recentReservedIdsRead and (1L shl it) != 0L &&
      it !in claimedSystemIds
  }

  /** [readsClock], for the reads since [forgetRecentClockReads] only. */
  public val readClockRecently: Boolean
    get() = recentTimeAttributeReadClock || hasRecentlyReadSystem(RcSystemVariables.CLOCK)

  /**
   * Whether a read since [forgetRecentClockReads] moves every second: a whole-seconds clock
   * ([RcSystemVariables.EVERY_SECOND]) or a time attribute. Without one, a [readClockRecently]
   * document reads only minutes, hours or the calendar, which change at most once a minute.
   */
  public val readSecondsClockRecently: Boolean
    get() = recentTimeAttributeReadClock || hasRecentlyReadSystem(RcSystemVariables.EVERY_SECOND)

  /** [readsContinuousClock], for the reads since [forgetRecentClockReads] only. */
  public val readContinuousClockRecently: Boolean
    get() =
      recentTimeAttributeReadContinuousClock || hasRecentlyReadSystem(RcSystemVariables.CONTINUOUS)

  /** Starts a new window for [readClockRecently] and [readContinuousClockRecently]. */
  public fun forgetRecentClockReads() {
    recentReservedIdsRead = 0L
    recentTimeAttributeReadClock = false
    recentTimeAttributeReadContinuousClock = false
  }

  /**
   * The host's density and font scale, published as [RcSystemVariables.DENSITY] and
   * [RcSystemVariables.FONT_SIZE].
   *
   * Held rather than taken at construction because the state outlives the thing that changes them:
   * the player is remembered on the document alone, so a rotation or an accessibility text change
   * recomposes around the same [RcPlayerState] and has to be able to correct these in place.
   *
   * 1.0 is the honest default for a host that has not said: a document that defers its density then
   * resolves at 1:1 rather than against a guess.
   */
  private var hostDensity: Float = 1f
  private var hostFontScale: Float = 1f

  private var documentLoadTimeMillis = timeSource.currentTimeMillis()
  private var frameTimeSeconds: Float = 0f
  private var frameEpochMillis: Long = documentLoadTimeMillis
  /**
   * The previous frame's animation clock, so the first frame reports a zero delta rather than its
   * own timestamp. NaN is the "no frame yet" marker — no real frame time is NaN.
   */
  private var lastAnimationTimeSeconds: Float = Float.NaN

  public val animationTimeSeconds: Float
    get() = frameTimeSeconds

  /**
   * The wall clock this frame was begun at, in epoch milliseconds — the [RcTimeSource]'s reading,
   * which is what AndroidX operations that time themselves off `RemoteClock` read.
   */
  public val frameWallClockMillis: Long
    get() = frameEpochMillis

  /** Whether a stateful float tween or spring still needs another evaluation frame. */
  public val hasActiveFloatAnimations: Boolean
    get() {
      if (overriddenAnimationCount != 0) return hasUnpinnedActiveFloatAnimations()
      return floatExpressionRuntimes.values.any { it.isAnimating(frameTimeSeconds) }
    }

  private fun hasUnpinnedActiveFloatAnimations(): Boolean = floatExpressionRuntimes.any { entry ->
    entry.value.isAnimating(frameTimeSeconds) && entry.key !in overriddenFloats
  }

  /**
   * Variables the document itself keeps moving, as opposed to ones a host or an action pokes.
   *
   * The distinction exists for the implicit graphics-layer tween (see [RcAnimatableFloat]): easing
   * towards a value that is already being redrawn every frame would draw the layer a third of a
   * second behind its own source, so those are followed directly and only genuinely discrete
   * changes ease. `remote-player-compose` classifies the same way and from the same four facts —
   * clock reads, component values, expressions carrying a `FloatAnimation`, and anything that
   * depends on one — with touch expressions added here because a dragged value is the same case:
   * the finger is the clock.
   *
   * Resolved from the document's shape once, not per frame, and deliberately not from observed
   * cadence: a player only gets frames it asked for, so a value that has not moved yet and a value
   * that moves every frame look identical until one of them does.
   */
  private val continuouslyDrivenIds: Set<Int> by lazy {
    val expressions = document.operations.filterIsInstance<RcFloatExpression>()
    val driven = mutableSetOf<Int>()
    RcSystemVariables.MOVING.forEach { if (it !in claimedSystemIds) driven += it }
    componentValues.values.flatten().forEach { driven += it.valueId }
    document.operations.filterIsInstance<RcTouchExpression>().forEach { driven += it.id }
    expressions.forEach { if (it.animation != null) driven += it.id }
    // An expression is only as static as what it reads, so close over the dependency graph. The
    // document is finite and each pass adds at least one id, so this terminates.
    var growing = true
    while (growing) {
      growing = false
      expressions.forEach { expression ->
        if (expression.id in driven) return@forEach
        if (expression.expression.any { word -> word.referencedId?.let { it in driven } == true }) {
          driven += expression.id
          growing = true
        }
      }
    }
    driven
  }

  /** Whether [id] is one of the document's own moving values — see [continuouslyDrivenIds]. */
  public fun isContinuouslyDriven(id: Int): Boolean =
    id in continuouslyDrivenIds && acceptsDocumentFloat(id)

  public val rootContentBehavior: RcRootContentBehavior? =
    if (seed != null) seed.rootContentBehavior
    else document.operations.filterIsInstance<RcRootContentBehavior>().lastOrNull()

  public val rootContentDescription: String?
    get() =
      document.operations
        .filterIsInstance<RcRootContentDescription>()
        .lastOrNull()
        ?.textId
        ?.takeUnless { it == 0 }
        ?.let(texts::get)

  /** AndroidX replaces an equal click-area registration before inserting its latest bounds. */
  public val clickAreas: List<RcClickArea>
    get() = buildList {
      document.operations.filterIsInstance<RcClickArea>().forEach { area ->
        removeAll {
          it.id == area.id &&
            text(it.contentDescriptionId) == text(area.contentDescriptionId) &&
            text(it.metadataId) == text(area.metadataId)
        }
        add(area)
      }
    }

  init {
    val values =
      RcSeedValues(
        floats,
        integers,
        colors,
        baseTexts,
        booleans,
        longs,
        basePaths,
        matrices,
        idLists,
        floatLists,
        idMaps,
        bitmaps,
        variableNames,
      )
    if (seed != null) seed.copyInto(values) else values.load(document)
    componentValues.values.flatten().forEach {
      if (it.valueId !in floats) storeFloat(it.valueId, 0f)
    }
    document.operations.filterIsInstance<RcDynamicFloatList>().forEach(::applyDataOperation)
    document.operations.filterIsInstance<RcTouchExpression>().forEach { operation ->
      if (operation.id !in floats) storeFloat(operation.id, resolve(operation.defaultValue))
    }
    // Snapshot what the *document* recorded for each named variable, before any host override is
    // applied. `setNamedValue` has no inverse, so without this a host that stops supplying a value
    // has no way back — see [clearNamedValue].
    //
    // Only the types a host can supply ([RcHostValueType.hostSuppliable]). `IMAGE_TYPE` has no
    // `RcNamedValue` case, so `readNamedValue` throws for it — and doing that here would fail
    // *construction* of every document that merely declares an image variable, override or not.
    // There is nothing to restore for a variable a host cannot set in the first place.
    // An image override is removed on clear rather than restored, so it records nothing here.
    variableNames.forEach { (name, variable) ->
      if (
        variable.type.namedVariableCarriesHostValue() && variable.type != RcNamedVariable.IMAGE_TYPE
      ) {
        documentNamedValues[name] = readNamedValue(name)
      }
    }
    documentLongIds = longs.keys.toSet()
    namedValues.forEach { (name, value) -> setNamedValue(name, value) }
    soundRuntime.prepare(document.operations)
    particleRuntime =
      RcParticleRuntime(
        document.operations.filterIsInstance<RcParticleDefine>(),
        particleRandomSeed,
        particleLimits,
        ::resolve,
        ::updateFloat,
      ) {
        effectSink(RcPlayerEffect.NextFrame)
      }
    beginFrame()
  }

  public fun resolve(word: RcFloatWord): Float =
    word.referencedId?.let { id ->
      noteRead(id)
      floats[id]
    } ?: word.value

  public fun float(id: Int): Float? = floats[id]

  public fun color(id: Int): Int = colors[id] ?: 0

  /**
   * Everything the player holds at [id], in a value that is equal from one call to the next exactly
   * when none of it changed: what a host that observes reads ([valueReadObserver]) compares to know
   * which ids moved. It reads nothing through the observer.
   */
  public fun valueSignature(id: Int): Any =
    RcValueSignature(
      floats.peek(id)?.toRawBits(),
      integers.peek(id),
      texts.peek(id),
      colors.peek(id),
      longs.peek(id),
      booleans.peek(id),
      paths.peek(id),
      (floatArrayOverrides.peek(id) ?: dynamicFloatLists.peek(id))?.toList(),
      imageOverrides.peek(id),
    )

  /**
   * Text [id] as last computed, which is for a frame: an action reads [currentText]. So does an
   * extension that [currentText] has evaluate a text again, through this.
   */
  public fun text(id: Int): String? = if (evaluatingAgain.isEmpty()) texts[id] else currentText(id)

  /**
   * The integer view at [id] as stored, null when none is, without noting a read; unlike [integer],
   * it does not answer an unwritten id below [LITERAL_ID_LIMIT] with the id itself.
   */
  internal fun storedInteger(id: Int): Int? = integers.peek(id)

  /**
   * The colour at [id] as stored, null when none is, without noting a read; see [storedInteger].
   */
  internal fun storedColor(id: Int): Int? = colors.peek(id)

  public fun binaryData(id: Int): ee.schimke.composeai.rcplayer.protocol.RcBinaryData? =
    binaryData[id]

  public fun docVariableMappings(
    docId: Int,
  ): List<ee.schimke.composeai.rcplayer.protocol.RcMapRcDocVariables> =
    docVariableMappings[docId].orEmpty()

  public fun path(id: Int): RcPathData? = paths[id]

  /**
   * Reads an integer property from [componentId]'s property bundle, returning [defaultValue] when
   * the component has no bundle or does not define [propertyId].
   */
  public fun componentProperty(componentId: Int, propertyId: Int, defaultValue: Int = 0): Int {
    val resolvedId = propertyBundleIndex.contentParentComponentIds[componentId] ?: componentId
    return propertyBundles[resolvedId]?.get(propertyId) ?: defaultValue
  }

  /**
   * Sets [propertyId] to [value] in [componentId]'s property bundle, creating a bundle if absent.
   * Returns `false` without mutating when the bundle already holds
   * [RcPropertyBundleModifier.MAX_ENTRIES] distinct keys and [propertyId] is not present.
   */
  public fun setComponentProperty(componentId: Int, propertyId: Int, value: Int): Boolean {
    val resolvedId = propertyBundleIndex.contentParentComponentIds[componentId] ?: componentId
    val bundle = propertyBundles.getOrPut(resolvedId) { LinkedHashMap() }
    if (propertyId !in bundle && bundle.size >= RcPropertyBundleModifier.MAX_ENTRIES) {
      return false
    }
    val previous = bundle.put(propertyId, value)
    if (previous != value) {
      effectSink(RcPlayerEffect.NextFrame)
    }
    return true
  }

  private fun resolvePropertyBundleComponentId(
    operation: RcPropertyBundleLookup,
    enclosingComponentId: Int? = null,
  ): Int? =
    if (operation.componentId == RcPropertyBundleLookup.SELF_COMPONENT_ID) {
      enclosingComponentId ?: propertyBundleIndex.selfLookupTargets[operation]
    } else {
      propertyBundleIndex.contentParentComponentIds[operation.componentId] ?: operation.componentId
    }

  private fun applyPropertyBundleLookup(
    operation: RcPropertyBundleLookup,
    enclosingComponentId: Int?,
  ) {
    val targetId = resolvePropertyBundleComponentId(operation, enclosingComponentId)
    val value =
      if (targetId != null) {
        propertyBundles[targetId]?.get(operation.propertyId) ?: operation.defaultValue
      } else {
        operation.defaultValue
      }
    setInteger(operation.valueId, value)
  }

  public fun setPath(id: Int, path: RcPathData) {
    paths[id] = path
  }

  public fun beginFrame(
    timeSeconds: Float = 0f,
    epochMillis: Long = timeSource.currentTimeMillis(),
  ): Unit =
    rcTrace(RcTraceCategory.FRAME, "rc:beginFrame") {
      frameTimeSeconds = timeSeconds
      frameEpochMillis = epochMillis
      paths.clear()
      paths.putAll(basePaths)
      texts.clear()
      texts.putAll(baseTexts)
      texts.putAll(textOverrides)
      computedMatrices.clear()
      loadSystemVariables()
      particleRuntime.beginFrame()
    }

  /**
   * Runs a `ParticlesCreate` the draw stream reached: it re-seeds the system's particles, as the
   * View player's `ParticlesCreate.paint` does on every paint.
   */
  public fun seedParticles(operation: RcParticleDefine): Unit = particleRuntime.reseed(operation.id)

  /** Immutable particle values for deterministic conformance traces. */
  public fun particleSnapshot(id: Int): List<List<Float>> = particleRuntime.snapshot(id)

  /**
   * Evolves a particle system once and invokes [block] with each particle published as variables.
   */
  public fun forEachParticle(operation: RcParticleLoop, block: () -> Unit) {
    particleRuntime.forEach(operation, block)
  }

  /** Applies a particle comparison and invokes [block] for each affected particle. */
  public fun compareParticles(operation: RcParticleCompare, block: () -> Unit) {
    particleRuntime.compare(operation, block)
  }

  /**
   * Publishes the values AndroidX's `TimeVariables` loads into `RemoteContext` at the top of every
   * frame — the wall clock, the calendar and the player's own animation clock.
   *
   * These ids are how a document animates *without* an animation: the indeterminate circular
   * progress indicator in `remote-m3` builds its sweep from a float expression over
   * [RcSystemVariables.CONTINUOUS_SEC], and nothing about that expression says "animation" to a
   * player that only looks for one. Before they were loaded here, the reference resolved to its own
   * raw `NaN` bits (see [resolve]) and every arc derived from it was drawn at `NaN`, which Skia
   * discards — so the whole indicator, track included, came out as an empty frame (#4264) while the
   * AndroidX and TypeScript players animated it.
   *
   * Loaded unconditionally rather than only for the ids a document reads: the map lookup a
   * reference costs is the same either way, and a conditional load would have to keep its own list
   * of which operations can name a variable, which is the thing that went stale here in the first
   * place.
   *
   * An id the document or the host has claimed for itself is left alone — see [claimedSystemIds].
   */
  private fun loadSystemVariables() {
    val snapshot = timeSource.snapshot(frameEpochMillis)
    // Local milliseconds-within-the-second. Every zone offset in the IANA database is a whole
    // number of minutes, so the epoch's sub-second remainder is also the local one; `mod` rather
    // than `%` so a pre-epoch instant stays in 0..999 instead of going negative.
    val millisOfSecond = frameEpochMillis.mod(1000L)
    val secondsIntoTheHour = snapshot.minute * 60f + snapshot.second
    loadSystem(RcSystemVariables.CONTINUOUS_SEC, secondsIntoTheHour + millisOfSecond * 0.001f)
    loadSystem(RcSystemVariables.TIME_IN_SEC, secondsIntoTheHour)
    loadSystem(RcSystemVariables.TIME_IN_MIN, snapshot.hour * 60f + snapshot.minute)
    loadSystem(RcSystemVariables.TIME_IN_HR, snapshot.hour.toFloat())
    loadSystem(RcSystemVariables.CALENDAR_MONTH, snapshot.month.toFloat())
    loadSystem(RcSystemVariables.OFFSET_TO_UTC, snapshot.offsetSeconds.toFloat())
    loadSystem(RcSystemVariables.WEEK_DAY, snapshot.isoDayOfWeek.toFloat())
    loadSystem(RcSystemVariables.DAY_OF_MONTH, snapshot.dayOfMonth.toFloat())
    loadSystem(RcSystemVariables.DAY_OF_YEAR, snapshot.dayOfYear.toFloat())
    loadSystem(RcSystemVariables.YEAR, snapshot.year.toFloat())
    // The animation clock is the *frame* time, not the wall clock: it is what the host advances
    // (and what a test can hold still), and it is already zeroed at the document's first frame.
    val previous = lastAnimationTimeSeconds
    loadSystem(RcSystemVariables.ANIMATION_TIME, frameTimeSeconds)
    loadSystem(
      RcSystemVariables.ANIMATION_DELTA_TIME,
      if (previous.isNaN()) 0f else frameTimeSeconds - previous,
    )
    lastAnimationTimeSeconds = frameTimeSeconds
    // Not clocks, but loaded on the same pass for the same reason: a document that reads them and
    // is handed nothing resolves the reference to its own raw NaN bits, and every size derived from
    // it becomes NaN. See RcSystemVariables.DENSITY.
    loadHostDensity()
    if (RcSystemVariables.EPOCH_SECOND !in claimedSystemIds) {
      setInteger(RcSystemVariables.EPOCH_SECOND, frameEpochMillis.floorDiv(1000L).toInt())
    }
  }

  private fun loadSystem(id: Int, value: Float) {
    // A float only, as AndroidX loads it. Mirrored into the integers too, the clock would answer
    // an integer read of its id — and ids this low are also how documents write literal constants,
    // so `Visibility.VISIBLE` (1) would read as the seconds into the hour.
    if (id !in claimedSystemIds) {
      floats[id] = value
      integers.remove(id)
    }
  }

  /**
   * Tells the document what density it is being played at.
   *
   * Only a `RemoteDensity.Host` capture reads these; a capture that folded its density into
   * constants is unaffected by any value here. Non-finite and non-positive arguments are ignored
   * rather than stored: they reach documents as a divisor, and a host that briefly reports a zero
   * density during layout should not turn a document's geometry into `NaN` for the frame.
   */
  public fun setHostDensity(density: Float, fontScale: Float = 1f) {
    if (density.isFinite() && density > 0f) hostDensity = density
    if (fontScale.isFinite() && fontScale > 0f) hostFontScale = fontScale
    // Published now rather than at the next [beginFrame]: the constructor's own frame has already
    // loaded the 1.0 placeholders, and a host telling the state its density before the first draw
    // must not have that draw resolve against them.
    loadHostDensity()
  }

  private fun loadHostDensity() {
    loadSystem(RcSystemVariables.DENSITY, hostDensity)
    loadSystem(RcSystemVariables.FONT_SIZE, DEFAULT_FONT_SIZE_SP * hostFontScale * hostDensity)
    // As AndroidX's `RemoteContext.header` loads them: the declared size, in pixels at the density
    // the document is played at when its sizes are in dp.
    val header = document.header
    val scale = if (header.densityBehavior == RcHeader.DENSITY_BEHAVIOR_DP) hostDensity else 1f
    loadSystem(RcSystemVariables.WINDOW_WIDTH, header.width * scale)
    loadSystem(RcSystemVariables.WINDOW_HEIGHT, header.height * scale)
  }

  /** Evaluates AndroidX `TimeAttribute.paint` against one wall-clock snapshot for this frame. */
  public fun applyTimeAttribute(operation: RcTimeAttribute) {
    val type = operation.type.executionValue
    val now = timeSource.snapshot(frameEpochMillis)
    val selectedMillis = longs[operation.timeId] ?: frameEpochMillis
    // Counting from now, or reading the current time's fields, is a read of the clock.
    if (type in 0..2 || selectedMillis == frameEpochMillis) noteTimeAttributeClockRead(operation)
    val selected =
      if (selectedMillis == frameEpochMillis) now else timeSource.snapshot(selectedMillis)
    val deltaMillis =
      when (type) {
        0,
        1,
        2 -> selected.epochMillis - now.epochMillis
        3,
        4,
        5 -> {
          val argumentId =
            requireNotNull(operation.argumentIds.firstOrNull()) {
              "TimeAttribute type $type requires one argument id"
            }
          // No long at the argument — a host long cleared on an id the document gives no
          // `LongConstant` — is read as now, as a missing instant is (`TimeAttribute.java:243-
          // 244`); AndroidX would cast a null and throw (`:259-260`). The native Swift player
          // reads it the same way. The subtraction wraps, as AndroidX's `long` one does (`:260`).
          val argument =
            longs[argumentId]
              ?: frameEpochMillis.also {
                if (selectedMillis != frameEpochMillis) noteTimeAttributeClockRead(operation)
              }
          selected.epochMillis - argument
        }
        else -> 0L
      }
    val value =
      when (type) {
        0,
        3 -> deltaMillis.toFloat() * 0.001f
        1,
        4 -> (deltaMillis.toDouble() * 0.001 / 60.0).toFloat()
        2,
        5 -> (deltaMillis.toDouble() * 0.001 / 3600.0).toFloat()
        6 -> selected.second.toFloat()
        7 -> selected.minute.toFloat()
        8 -> selected.hour.toFloat()
        9 -> selected.dayOfMonth.toFloat()
        10 -> (selected.month - 1).toFloat()
        11 -> (selected.isoDayOfWeek - 1).toFloat()
        12 -> selected.year.toFloat()
        14 -> (selected.epochMillis - documentLoadTimeMillis).toFloat() * 0.001f
        15 -> selected.dayOfYear.toFloat()
        else -> return
      }
    updateFloat(id = operation.outId, value = value)
  }

  /** A time attribute that measures from now reads the clock, and so needs a frame as it moves. */
  private fun noteTimeAttributeClockRead(operation: RcTimeAttribute) {
    timeAttributeReadClock = true
    recentTimeAttributeReadClock = true
    clockReadCount++
    if (operation.type.requiresContinuousFrames) {
      timeAttributeReadContinuousClock = true
      recentTimeAttributeReadContinuousClock = true
    }
  }

  public fun requestWakeIn(operation: RcWakeIn) {
    effectSink(RcPlayerEffect.WakeIn(resolve(operation.seconds)))
  }

  /**
   * Tells the host the document asked for something this player won't play, so it drew less than
   * the document describes (a frame past its operation budget, a value it can't use). The host may
   * treat the document as unplayable and show something else, or throw [cause] to fail fast.
   */
  public fun reportPlaybackFailure(reason: String, cause: Throwable? = null) {
    eventSink(RcPlayerEvent.PlaybackFailure(reason, cause))
  }

  /** Emits AndroidX `DebugMessage.apply` as a typed host diagnostic. */
  public fun emitDebugMessage(operation: RcDebugMessage) {
    eventSink(
      RcPlayerEvent.DebugMessage(
        message = text(operation.textId) ?: "null",
        value = resolve(operation.value),
        flags = operation.flags,
      ),
    )
  }

  /** Evaluates AndroidX `ConditionalOperations.paint`, including its stateful CHANGED predicate. */
  public fun evaluateConditional(operation: RcConditionalOperations): Boolean {
    val left = resolve(operation.left)
    val right = resolve(operation.right)
    return when (operation.type) {
      RcConditionalOperations.EQUAL -> left == right
      RcConditionalOperations.NOT_EQUAL -> left != right
      RcConditionalOperations.LESS_THAN -> left < right
      RcConditionalOperations.LESS_THAN_OR_EQUAL -> left <= right
      RcConditionalOperations.GREATER_THAN -> left > right
      RcConditionalOperations.GREATER_THAN_OR_EQUAL -> left >= right
      RcConditionalOperations.CHANGED -> {
        val previous = conditionalPreviousValues.firstOrNull { it.first === operation }?.second
        val changed =
          if (previous == null) left != 0f || right != 0f
          else previous.first != left || previous.second != right
        conditionalPreviousValues.removeAll { it.first === operation }
        conditionalPreviousValues += operation to (left to right)
        changed
      }
      else -> false
    }
  }

  /**
   * Runs AndroidX's ascending exclusive-upper-bound loop with a hard resource bound.
   *
   * Java's loop condition is always `index < until`; negative steps therefore only produce zero
   * iterations unless they would enter an infinite loop. Dynamic zero/non-finite steps are caught
   * here because AndroidX only validates literal values while decoding.
   */
  public fun forEachLoopValue(operation: RcLoopOperation, block: (Float) -> Unit) {
    val from = resolve(operation.from)
    val until = resolve(operation.until)
    val step = resolve(operation.step)
    require(from.isFinite() && until.isFinite() && step.isFinite()) {
      "Loop bounds and step must be finite"
    }
    if (!(from < until)) return
    require(step > 0f) { "Loop step must be positive when from < until" }
    var value = from
    var iterations = 0
    while (value < until) {
      require(iterations++ < MAX_LOOP_ITERATIONS) { "Loop exceeds $MAX_LOOP_ITERATIONS iterations" }
      if (operation.indexVariableId != 0) {
        updateFloat(id = operation.indexVariableId, value = value)
        loopDependents(operation.indexVariableId).forEach(::applyFloatExpression)
      }
      block(value)
      val next = value + step
      require(next > value) { "Loop step does not advance the index" }
      value = next
    }
  }

  private val loopDependentExpressions = mutableMapOf<Int, List<RcFloatExpression>>()

  /**
   * The float expressions that read loop index [indexId], directly or through each other, in
   * document order. The creation fork's writer used to hoist an index formula (`i * 20`, its
   * dp-to-px scale) into the header, outside the loop, and documents written that way exist.
   * Re-evaluating them here for each value of the index draws what their author meant. AndroidX
   * does not: `LoopOperation.paint` applies only the loop's own operations per iteration, and a
   * header expression that listens to the index is only marked dirty (`CanvasLoopReadBackTest` in
   * `:rc-creation-bridge` shows it drawing every iteration at one place). The writer now keeps such
   * a formula in the loop, where both players evaluate it.
   */
  private fun loopDependents(indexId: Int): List<RcFloatExpression> =
    loopDependentExpressions.getOrPut(indexId) {
      val expressions = document.operations.filterIsInstance<RcFloatExpression>()
      val reads = mutableSetOf(indexId)
      var growing = true
      while (growing) {
        growing = false
        expressions.forEach { expression ->
          if (expression.id in reads) return@forEach
          if (
            expression.expression.any { word -> word.referencedId?.let { it in reads } == true }
          ) {
            reads += expression.id
            growing = true
          }
        }
      }
      expressions.filter { it.id in reads }
    }

  /**
   * Evaluates one immutable impulse container while keeping Java's per-instance initial-pass bit.
   */
  public fun evaluateImpulse(operation: RcImpulseStart): RcImpulsePhase {
    val timeline =
      impulseTimelines.firstOrNull { (candidate) -> candidate === operation }?.second
        ?: RcImpulseTimeline().also { impulseTimelines += operation to it }
    val startAt = resolve(operation.startAt)
    val phase = timeline.evaluate(frameTimeSeconds, startAt, resolve(operation.duration))
    when (phase) {
      RcImpulsePhase.WAITING -> effectSink(RcPlayerEffect.WakeIn(startAt - frameTimeSeconds))
      RcImpulsePhase.INITIALIZE,
      RcImpulsePhase.PROCESS -> effectSink(RcPlayerEffect.NextFrame)
      RcImpulsePhase.IDLE -> Unit
    }
    return phase
  }

  public fun applyTextOperation(operation: RcOperation) {
    when (operation) {
      // A text not (yet) produced reads as empty, as AndroidX's text operations read it: a merge
      // over a value computed later in the frame draws, and the next pass fills it in.
      is RcTextMerge -> {
        val value = texts[operation.leftId].orEmpty() + texts[operation.rightId].orEmpty()
        require(value.length <= 16 * 1024) { "TextMerge output exceeds AndroidX's 16K limit" }
        texts[operation.outId] = value
      }
      is RcTextLength ->
        updateFloat(
          id = operation.outId,
          value = texts[operation.textId].orEmpty().length.toFloat(),
        )
      is RcTextSubtext -> {
        val value = texts[operation.textId].orEmpty()
        // Clamped to the text, as AndroidX's substring is: a range past a shorter value than the
        // document was written for selects what there is.
        val start = resolve(operation.start).toInt().coerceIn(0, value.length)
        val length = resolve(operation.length).toInt()
        texts[operation.outId] =
          if (length == -1) value.substring(start)
          else value.substring(start, (start + length.coerceAtLeast(0)).coerceAtMost(value.length))
      }
      is RcTextTransform -> {
        val value = texts[operation.textId].orEmpty()
        val start = resolve(operation.start).toInt()
        val length = resolve(operation.length).toInt()
        // A transform that names no range — a plain `uppercase`, say — carries no meaningful
        // length,
        // and the wire may spell that 0 as readily as -1. Reading 0 literally selects nothing, so
        // every such transform produced an empty string. A zero-length selection is not something a
        // document asks a transform for; "to the end" is.
        val selected =
          if (length <= 0) value.substring(start, value.length)
          else value.substring(start, start + length)
        texts[operation.outId] =
          when (operation.operation) {
            1 -> selected.lowercase()
            2 -> selected.uppercase()
            3 -> selected.trim()
            4 -> selected.capitalizeWords()
            5 -> selected.capitalizeFirstCharacter()
            else -> selected
          }
      }
      is RcTextFromFloat ->
        texts[operation.outId] =
          RcTextFormatter.format(
            resolve(operation.value),
            operation.digitsBefore,
            operation.digitsAfter,
            operation.flags,
          )
      is RcTextLookup -> {
        val id = requireNotNull(idLists[operation.listId]).ids[resolve(operation.index).toInt()]
        texts[operation.outId] = requireNotNull(texts[id])
      }
      is RcTextLookupInt -> {
        val id =
          requireNotNull(idLists[operation.listId])
            .ids[requireNotNull(integers[operation.indexId.also(::noteValueRead)])]
        texts[operation.outId] = requireNotNull(texts[id])
      }
      else -> error("Not a runtime text operation: ${operation.opcode}")
    }
  }

  public fun applyDataOperation(operation: RcOperation) {
    when (operation) {
      is RcIdLookup ->
        // `RemoteComposeState.getId` answers -1 when the collection id names no id list (a text,
        // a float, or nothing at all) rather than failing the document.
        setInteger(
          operation.outId,
          idLists[operation.listId]?.ids?.get(resolve(operation.index).toInt()) ?: -1,
        )
      is RcDataMapLookup -> {
        val key = requireNotNull(texts[operation.keyTextId])
        val entry =
          requireNotNull(idMaps[operation.mapId]).entries.firstOrNull { it.name == key }
            ?: error("Missing AndroidX data-map key '$key'")
        // The output reads what this entry was computed from, and nothing an earlier lookup copied.
        expressionReservedReads.remove(operation.outId)
        when (entry.type) {
          RcIdMap.TYPE_STRING -> texts[operation.outId] = requireNotNull(texts[entry.id])
          RcIdMap.TYPE_INT ->
            setInteger(operation.outId, requireNotNull(integers[entry.id.also(::noteValueRead)]))
          RcIdMap.TYPE_FLOAT ->
            if (acceptsDocumentFloat(operation.outId)) {
              storeFloat(operation.outId, requireNotNull(floats[entry.id.also(::noteValueRead)]))
              expressionReservedReads[entry.id]?.let {
                expressionReservedReads[operation.outId] = it
              }
            }
          // A missing long (a host long cleared on an id with no `LongConstant`) reads 0, as on
          // the native Swift player; AndroidX would cast a null and throw.
          RcIdMap.TYPE_LONG -> setInteger(operation.outId, (longs[entry.id] ?: 0L).toInt())
          RcIdMap.TYPE_BOOLEAN ->
            setInteger(operation.outId, if (requireNotNull(booleans[entry.id])) 1 else 0)
          else -> error("Unknown AndroidX data-map type ${entry.type}")
        }
      }
      is RcPropertyBundleLookup -> applyPropertyBundleLookup(operation, enclosingComponentId = null)
      is RcDynamicFloatList -> {
        val length = resolve(operation.length).toInt()
        require(length in 0..RcFloatList.MAX_VALUES) {
          "Dynamic float-list length $length is outside AndroidX's 0..${RcFloatList.MAX_VALUES} range"
        }
        val existing = dynamicFloatLists[operation.id]
        if (existing == null || existing.size != length) {
          dynamicFloatLists[operation.id] = FloatArray(length)
        }
      }
      is RcUpdateDynamicFloatList -> {
        val values = dynamicFloatLists[operation.listId]
        if (values != null) {
          val index = resolve(operation.index).toInt()
          if (index in values.indices) values[index] = resolve(operation.value)
        }
      }
      else -> error("Not a runtime data operation: ${operation.opcode}")
    }
  }

  public fun applyIntegerExpression(operation: RcIntegerExpression) {
    if (operation.outId in overriddenIntegers) return
    setInteger(
      operation.outId,
      RcIntegerExpressionEvaluator.evaluate(operation, ::integerVariable),
    )
  }

  public fun applyImageAttribute(operation: RcImageAttribute) {
    val bitmap =
      requireNotNull(bitmaps[operation.imageId]) { "Missing bitmap ${operation.imageId}" }
    // A host image (`RcNamedValue.Image`) replaces the bitmap whatever size the document declared,
    // as AndroidX's `overrideData` resizes the `BitmapData` to the bitmap it is given.
    val loaded =
      when {
        operation.imageId in imageOverrides -> overrideImageSizes[operation.imageId]
        bitmap.hasPlaceholderSize() -> loadedImageSizes[operation.imageId]
        else -> null
      }
    updateFloat(
      id = operation.outId,
      value =
        when (operation.type) {
          RcImageAttribute.IMAGE_WIDTH -> (loaded?.ushr(32)?.toInt() ?: bitmap.width).toFloat()
          RcImageAttribute.IMAGE_HEIGHT -> (loaded?.toInt() ?: bitmap.height).toFloat()
          else -> error("Unknown AndroidX image attribute ${operation.type}")
        },
    )
  }

  private val loadedImageSizes = mutableMapOf<Int, Long>()

  /**
   * Records the decoded size of bitmap [imageId], once the renderer has it. A URL or file bitmap is
   * declared with a placeholder size — 1 x 1, or 0 x 0 for any encoding — so until then
   * `ImageAttribute` can only report the placeholder; afterwards it reports the image's own size,
   * as AndroidX does once its loader updates the `BitmapData`. A host image set by name reports its
   * own size too, whatever the document declared.
   */
  public fun setLoadedImageSize(imageId: Int, width: Int, height: Int) {
    val sizes = if (imageOverrides.peek(imageId) != null) overrideImageSizes else loadedImageSizes
    sizes[imageId] = (width.toLong() shl 32) or (height.toLong() and 0xffffffffL)
  }

  private fun RcBitmapData.hasPlaceholderSize(): Boolean =
    width <= 0 ||
      height <= 0 ||
      (width == 1 &&
        height == 1 &&
        (encoding == RcBitmapData.ENCODING_URL || encoding == RcBitmapData.ENCODING_FILE))

  public fun applyColorAttribute(operation: RcColorAttribute) {
    val color = color(operation.colorId)
    val red = ((color shr 16) and 0xff) / 255f
    val green = ((color shr 8) and 0xff) / 255f
    val blue = (color and 0xff) / 255f
    val maximum = maxOf(red, green, blue)
    val minimum = minOf(red, green, blue)
    val delta = maximum - minimum
    updateFloat(
      id = operation.outId,
      value =
        when (operation.type) {
          RcColorAttribute.COLOR_HUE -> {
            var sector =
              when {
                maximum == minimum -> 0f
                maximum == red -> ((green - blue) / delta) % 6f
                maximum == green -> (blue - red) / delta + 2f
                else -> (red - green) / delta + 4f
              }
            var hue = (sector * 60f) % 360f
            if (hue < 0f) hue += 360f
            hue / 360f
          }
          RcColorAttribute.COLOR_SATURATION -> if (maximum == minimum) 0f else delta / maximum
          RcColorAttribute.COLOR_BRIGHTNESS -> maximum
          RcColorAttribute.COLOR_RED -> red
          RcColorAttribute.COLOR_GREEN -> green
          RcColorAttribute.COLOR_BLUE -> blue
          RcColorAttribute.COLOR_ALPHA -> ((color shr 24) and 0xff) / 255f
          else -> error("Unknown AndroidX color attribute ${operation.type}")
        },
    )
  }

  public fun applyColorExpression(operation: RcColorExpression) {
    val stats = RcFrameStats.current
    if (stats != null) stats.exprsEvaluated++
    val result =
      when (operation.mode) {
        in RcColorExpression.COLOR_COLOR_INTERPOLATE..RcColorExpression.ID_ID_INTERPOLATE -> {
          val first = if (operation.mode and 1 != 0) color(operation.first) else operation.first
          val second = if (operation.mode and 2 != 0) color(operation.second) else operation.second
          RcColorEvaluator.interpolate(first, second, resolve(RcFloatWord(operation.third)))
        }
        RcColorExpression.HSV_MODE ->
          RcColorEvaluator.hsv(
            operation.modeAndAlpha shr 16,
            resolve(RcFloatWord(operation.first)),
            resolve(RcFloatWord(operation.second)),
            resolve(RcFloatWord(operation.third)),
          )
        RcColorExpression.ARGB_MODE ->
          RcColorEvaluator.argb(
            (operation.modeAndAlpha shr 16) / 1024f,
            resolve(RcFloatWord(operation.first)),
            resolve(RcFloatWord(operation.second)),
            resolve(RcFloatWord(operation.third)),
          )
        RcColorExpression.IDARGB_MODE ->
          RcColorEvaluator.argb(
            resolve(RcFloatWord(0x7fc00000 or (operation.modeAndAlpha ushr 16))),
            resolve(RcFloatWord(operation.first)),
            resolve(RcFloatWord(operation.second)),
            resolve(RcFloatWord(operation.third)),
          )
        else -> error("Unknown AndroidX color-expression mode ${operation.mode}")
      }
    computeColor(operation.outId, result)
  }

  /**
   * Resolve one themed colour for [requestedTheme] and load it under the operation's output id.
   *
   * A `ColorTheme` carries, per mode, a **resource index** naming an `android.R.color` and a
   * literal **fallback**. The fallback is what a host without that palette draws; the index is what
   * a host with one is meant to read. [systemColorLookup] is that host — it maps a resource name to
   * an ARGB value and returns `null` when the platform has no such resource, which is the ordinary
   * case off Android and below API 34 rather than an error. When it returns `null` the captured
   * fallback stands, so a document is never made worse by resolution being unavailable.
   *
   * [requestedTheme] must already be a concrete mode. `RcTheme.SYSTEM` and `RcTheme.UNSPECIFIED`
   * mean "ask the host", and this is not the layer that can ask — resolve them before calling (the
   * Compose player does it with `isSystemInDarkTheme`). Passing one through unresolved would select
   * dark, because anything that is not `LIGHT` is dark here; that is the branch, not a default.
   */
  public fun applyColorTheme(operation: RcColorTheme, requestedTheme: Int) {
    val light = requestedTheme == RcTheme.LIGHT
    val index = if (light) operation.lightModeIndex else operation.darkModeIndex
    val fallback = if (light) operation.lightModeFallback else operation.darkModeFallback
    // The group must resolve, by name, to the one whose table this is. An index means nothing
    // without knowing whose table it indexes, so a document that names another vendor's group — or
    // names none at all, which is how `colorGroupId = 0` reads — keeps its fallbacks rather than
    // being recoloured out of Android's. `GenerateBaselineFixture` writes exactly such an
    // operation, and the embedded player requires the name too, so anything looser would also make
    // the two players disagree on the same bytes.
    val resolved =
      if (colorGroupName(operation.colorGroupId) != RcAndroidSystemColors.GROUP) {
        null
      } else {
        RcAndroidSystemColors.nameAt(index)?.let(systemColorLookup)
      }
    computeColor(operation.outId, resolved ?: fallback)
  }

  /**
   * The colour group a themed colour names, or `null` when the document did not record one.
   *
   * The group reaches the wire as a text id rather than a string, so it is resolved the same way
   * any other document text is.
   */
  private fun colorGroupName(colorGroupId: Int): String? =
    texts[colorGroupId] ?: baseTexts[colorGroupId]

  public fun floatList(id: Int): RcFloatList? = floatLists[id]

  public fun floatValues(id: Int): FloatArray? =
    floatArrayOverrides[id]?.copyOf()
      ?: dynamicFloatLists[id]?.copyOf()
      ?: floatLists[id]?.values?.map(::resolve)?.toFloatArray()

  public fun setDynamicFloatValues(id: Int, values: FloatArray) {
    val target = requireNotNull(dynamicFloatLists[id]) { "Missing dynamic float list $id" }
    require(target.size == values.size) {
      "Dynamic float list $id has ${target.size} values; layout compute requires ${values.size}"
    }
    values.copyInto(target)
  }

  /**
   * Applies the state operations a layout container carries alongside its child components.
   *
   * AndroidX executes a document's operations in order as it walks the layout, so a `CoreText`
   * reading id 70 sees the `TEXT_LOOKUP_INT` that published it two operations earlier. The layout
   * tree keeps components and drops everything else, so without this replay those ids were never
   * computed and the text rendered empty. [beginFrame] resets derived text every frame, so this
   * must run per frame rather than once at load.
   *
   * Anything that is not a state operation — draw commands, modifiers, actions, nested containers —
   * is left to the renderer that owns it.
   */
  public fun applyContentStateOperations(
    children: List<RcLinkedNode>,
    requestedTheme: Int = RcTheme.UNSPECIFIED,
  ) {
    var currentTheme = RcTheme.UNSPECIFIED
    children.forEach { child ->
      val operation = (child as? RcLinkedNode.Operation)?.operation
      currentTheme = applyContentStateOperation(operation, currentTheme, requestedTheme)
    }
  }

  /**
   * Replays state operations from layout-content containers with lexical theme scoping.
   *
   * A nested content block inherits the theme active in its parent, but any theme markers it
   * contains stop at that container's boundary. This mirrors the wire tree without letting a dark
   * branch suppress an otherwise untagged sibling.
   */
  public fun applyLayoutContentStateOperations(
    children: List<RcLinkedNode>,
    requestedTheme: Int = RcTheme.UNSPECIFIED,
  ) {
    fun applyScope(
      nodes: List<RcLinkedNode>,
      inheritedTheme: Int,
      applyDirect: Boolean,
      allowPropertyBundleLookup: Boolean,
      enclosingComponentId: Int?,
      isBranch: Boolean = false,
    ) {
      var currentTheme = inheritedTheme
      nodes.forEach { node ->
        when (node) {
          is RcLinkedNode.Operation ->
            if (
              applyDirect ||
                (allowPropertyBundleLookup &&
                  (node.operation is RcPropertyBundleLookup || node.operation is RcTheme)) ||
                // What an extension evaluates follows from what it reads alone, so like a constant
                // it is there whether the branch that declares it is taken or not: what comes
                // after the branch may read it, and is resolved before the branch is drawn.
                (isBranch && (node.operation is RcExtensionOperation || node.operation is RcTheme))
            ) {
              currentTheme =
                applyContentStateOperation(
                  node.operation,
                  currentTheme,
                  requestedTheme,
                  enclosingComponentId,
                )
            }
          is RcLinkedNode.Container if applyDirect && node.isThemedColorLoop() -> {
            val loop = node.operation as RcLoopOperation
            // AndroidX's level 6 widget writer sets a themed colour from a loop — a `Theme(DARK)`
            // and a `Theme(LIGHT)` section, each a one-pass loop over a `ColorExpression` — which
            // AndroidX's flat stream runs where it stands; skipping the body left that colour
            // unset. Only that shape is replayed here (see [isThemedColorLoop]): colours that come
            // out the same however often the loop runs. Any other
            // loop is the draw pass's alone, so nothing stateful in it runs twice. A loop whose
            // bounds do not resolve to a finite, advancing range is left to the draw pass to
            // report, and one under the other theme's marker does not run, as the draw pass skips
            // it.
            val theme = currentTheme
            val visible =
              requestedTheme == RcTheme.UNSPECIFIED ||
                theme == RcTheme.UNSPECIFIED ||
                theme == requestedTheme
            if (visible) {
              runCatching {
                forEachLoopValue(loop) {
                  applyScope(
                    node.children,
                    theme,
                    applyDirect = true,
                    allowPropertyBundleLookup = true,
                    enclosingComponentId = enclosingComponentId,
                  )
                }
              }
            }
          }
          is RcLinkedNode.Container -> {
            // A canvas-operations block is a scope too. Its own draw runs in the draw phase, but
            // the values it *publishes* — a `ColorAttribute` decomposing the container colour, an
            // expression over one — are read by siblings that come later in the document and are
            // resolved during composition, which happens first. AndroidX executes one flat op list
            // in wire order, so there the sibling always sees them; skipping this scope left those
            // ids at 0. What that looked like: `remote-m3`'s disabled button, whose label colour is
            // `onSurface`'s channels at 38% alpha — the alpha resolved to 0 and the label rendered
            // fully transparent, over a container the same expression chain painted correctly.
            //
            // A `CanvasContent` is the same: up to API level 7 a canvas's drawing is written in
            // one,
            // and a text beside an icon reads the colour the icon's canvas defines there.
            //
            // Replaying is safe to do twice: everything `applyContentStateOperation` handles is a
            // pure function of its inputs, and the draw pass re-runs the block in order anyway.
            val isContentScope =
              node.operation is RcRootLayout ||
                node.operation is RcLayoutContent ||
                node.operation is RcCanvasContent ||
                node.operation.opcode == RcOpcodes.CANVAS_OPERATIONS
            val layoutId = node.operation.layoutComponentIdOrNull()
            // Only layout/content scopes eagerly replay property-bundle lookups; conditional,
            // loop, function and action containers must NOT bypass their predicates.
            val isPropertyLookupScope =
              allowPropertyBundleLookup && (isContentScope || layoutId != null)
            applyScope(
              node.children,
              currentTheme,
              isContentScope,
              isPropertyLookupScope,
              layoutId ?: enclosingComponentId,
              isBranch = (applyDirect || isBranch) && node.operation is RcConditionalOperations,
            )
          }
        }
      }
    }

    // The document root is itself a content scope. AndroidX executes one FLAT operation list in
    // wire order, so an operation declared at top level — a `ColorExpression` over two constants, a
    // `ColorTheme` pair — runs there exactly like one nested in a layout. Skipping the root left
    // those out ids unset, so `color(outId)` answered 0 and a `CoreText` reading one rendered fully
    // transparent — while `composeSupportReport` counted the id as declared and passed the document
    // as renderable. Same shape as the canvas-scope bug the comment above records, one level up.
    evaluating {
      applyScope(
        children,
        RcTheme.UNSPECIFIED,
        applyDirect = true,
        allowPropertyBundleLookup = true,
        enclosingComponentId = null,
      )
    }
  }

  /**
   * A loop of the themed-colour shape: no index variable, and only colour interpolations at a
   * literal tween that read no colour the loop itself writes — so running it again gives the same
   * colours, however often it runs.
   */
  private fun RcLinkedNode.Container.isThemedColorLoop(): Boolean {
    if ((operation as? RcLoopOperation)?.indexVariableId != 0) return false
    val expressions = children.map {
      (it as? RcLinkedNode.Operation)?.operation as? RcColorExpression ?: return false
    }
    val written = expressions.mapTo(mutableSetOf()) { it.outId }
    return expressions.all { expression ->
      val mode = expression.mode
      mode in RcColorExpression.COLOR_COLOR_INTERPOLATE..RcColorExpression.ID_ID_INTERPOLATE &&
        !RcFloatWord(expression.third).isNaNEncoded &&
        (mode and 1 == 0 || expression.first !in written) &&
        (mode and 2 == 0 || expression.second !in written)
    }
  }

  private fun applyContentStateOperation(
    operation: RcOperation?,
    currentTheme: Int,
    requestedTheme: Int,
    enclosingComponentId: Int? = null,
  ): Int =
    try {
      applyContentStateOperationUnchecked(
        operation,
        currentTheme,
        requestedTheme,
        enclosingComponentId,
      )
    } catch (invalid: RuntimeException) {
      // A data operation this player cannot evaluate (an unknown expression token or colour
      // attribute, a lookup of an id the document never defined) is skipped, its output keeping
      // its previous value, and the host is told: it runs while the host composes, so a throw
      // here would fail the host's whole composition.
      if (invalid is CancellationException) throw invalid
      reportPlaybackFailure(
        invalid.message ?: invalid::class.simpleName ?: "Invalid document",
        invalid,
      )
      currentTheme
    }

  private fun applyContentStateOperationUnchecked(
    operation: RcOperation?,
    currentTheme: Int,
    requestedTheme: Int,
    enclosingComponentId: Int?,
  ): Int {
    if (operation is RcTheme) return operation.theme
    val visible =
      requestedTheme == RcTheme.UNSPECIFIED ||
        currentTheme == RcTheme.UNSPECIFIED ||
        currentTheme == requestedTheme
    if (!visible) return currentTheme
    when (operation) {
      // Float producers run before the text operations that reference them: a TEXT_FROM_FLOAT
      // reading an id no expression has computed resolves to the reference's own NaN bits and
      // formats as garbage. Wire order is the document's order, so one pass suffices.
      is RcFloatExpression -> applyFloatExpression(operation)
      is RcIntegerExpression -> applyIntegerExpression(operation)
      is RcColorTheme -> applyColorTheme(operation, requestedTheme)
      is RcColorExpression -> applyColorExpression(operation)
      is RcColorAttribute -> applyColorAttribute(operation)
      // A field of a time, or how far off it is: a text in the layout reads it as it reads any
      // other value, so leaving it to the draw pass showed that text without it.
      is RcTimeAttribute -> applyTimeAttribute(operation)
      // An image's width or height declared outside the canvas that draws it (a writer that puts
      // declarations ahead of the layout does that) is read by that canvas's draws, whose own pass
      // never reaches this operation: without it `drawBitmap(image, 0, 0, image.width, …)` drew a
      // rectangle of no size. A bitmap that is not in the document is left alone, as before.
      is RcImageAttribute -> if (operation.imageId in bitmaps) applyImageAttribute(operation)
      is RcIdLookup,
      is RcDataMapLookup -> applyDataOperation(operation)
      is RcPropertyBundleLookup -> applyPropertyBundleLookup(operation, enclosingComponentId)
      is RcTextMerge,
      is RcTextLength,
      is RcTextSubtext,
      is RcTextTransform,
      is RcTextFromFloat,
      is RcTextLookup,
      is RcTextLookupInt -> applyTextOperation(operation)
      is RcExtensionOperation -> evaluateExtension(operation)
      else -> Unit
    }
    return currentTheme
  }

  public fun executeLayoutCompute(children: List<RcLinkedNode>) {
    children.forEach { child ->
      val operation =
        (child as? RcLinkedNode.Operation)?.operation
          ?: error("Nested containers are not supported inside LayoutCompute")
      when (operation) {
        is RcFloatExpression -> applyFloatExpression(operation)
        is RcIntegerExpression -> applyIntegerExpression(operation)
        is RcDynamicFloatList,
        is RcUpdateDynamicFloatList,
        is RcIdLookup,
        is RcDataMapLookup,
        is RcPropertyBundleLookup -> applyDataOperation(operation)
        is RcTextMerge,
        is RcTextLength,
        is RcTextSubtext,
        is RcTextTransform,
        is RcTextFromFloat,
        is RcTextLookup,
        is RcTextLookupInt -> applyTextOperation(operation)
        is RcColorExpression -> applyColorExpression(operation)
        is RcImageAttribute -> applyImageAttribute(operation)
        is RcColorAttribute -> applyColorAttribute(operation)
        is RcMatrixExpression -> applyMatrixExpression(operation)
        is RcMatrixVectorMath -> applyMatrixVectorMath(operation)
        is RcPathExpression -> applyPathExpression(operation)
        is RcFloatConstant,
        is RcColorConstant,
        is RcTextData,
        is RcIntegerConstant,
        is RcBooleanConstant,
        is RcLongConstant,
        is RcPathData,
        is RcMatrixConstant,
        is RcIdList,
        is RcFloatList,
        is RcIdMap,
        is RcBitmapData,
        is RcNamedVariable -> Unit // Immutable declarations were loaded when the state was created.
        else -> error("Opcode ${operation.opcode} cannot execute inside LayoutCompute")
      }
    }
  }

  public fun evaluateLayoutCompute(block: RcLayoutComputeBlock, bounds: FloatArray): FloatArray {
    require(bounds.size == 6) {
      "LayoutCompute requires x, y, width, height, parent width, parent height"
    }
    setDynamicFloatValues(block.operation.boundsId, bounds)
    executeLayoutCompute(block.children)
    return requireNotNull(floatValues(block.operation.boundsId)) {
      "Missing layout-compute bounds list ${block.operation.boundsId}"
    }
  }

  private fun floatArray(id: Int): FloatArray? =
    floatArrayOverrides[id]
      ?: dynamicFloatLists[id]
      ?: floatLists[id]?.values?.map(::resolve)?.toFloatArray()

  /**
   * Runs an `AddMesh2D` the draw stream reached: evaluates its vertex expressions against the
   * current frame's values and stores the geometry under its id, as `AddMesh2D.paint` does.
   */
  public fun applyAddMesh2D(operation: RcAddMesh2D): RcMesh2DGeometry =
    mesh2DGenerator.expand(operation, ::resolve).also { meshes2D[operation.meshId] = it }

  /**
   * The geometry `AddMesh2D` last stored under [meshId].
   *
   * A mesh no draw stream has painted is one the document declares at its own scope, which no draw
   * pass runs. It is expanded from the document's last definition at each use, so channels that
   * read the clock or a host value follow them (and are noted as reads, so the canvas redraws). A
   * definition whose channels read nothing variable is expanded once and kept.
   */
  public fun mesh2D(meshId: Int): RcMesh2DGeometry? {
    meshes2D[meshId]?.let {
      return it
    }
    constantDocumentMeshes2D[meshId]?.let {
      return it
    }
    val definition =
      document.operations.lastOrNull { it is RcAddMesh2D && it.meshId == meshId } as RcAddMesh2D?
        ?: return null
    val geometry = mesh2DGenerator.expand(definition, ::resolve)
    if (!definition.readsVariables()) constantDocumentMeshes2D[meshId] = geometry
    return geometry
  }

  public fun applyPathExpression(operation: RcPathExpression) {
    setPath(operation.id, pathExpressionGenerator.generate(operation, ::resolve))
  }

  public fun applyFloatExpression(operation: RcFloatExpression) {
    if (operation.id in overriddenFloats) return
    // Inputs unchanged since its last evaluation: its value stands, as Compose's `derivedStateOf`
    // keeps a value whose dependencies did not move. The inputs are read through the observed maps,
    // so whatever evaluates this (a component's draw) still depends on them.
    val memo = if (evaluatingFloatExpression) null else expressionMemo(operation)
    val inputs = memo?.let { currentInputs(it.ids) }
    if (
      memo != null &&
        inputs != null &&
        memo.inputs?.contentEquals(inputs) == true &&
        floats.peek(operation.id)?.toRawBits() == memo.output
    ) {
      return
    }
    val runtime = floatExpressionRuntime(operation)
    val nested = evaluatingFloatExpression
    evaluatingFloatExpression = true
    if (!nested) expressionReadCount = 0
    val readBefore = reservedIdsRead
    val recentBefore = recentReservedIdsRead
    reservedIdsRead = 0L
    val value =
      try {
        runtime.evaluate(frameTimeSeconds, ::resolve)
      } finally {
        evaluatingFloatExpression = nested
        val read = reservedIdsRead
        if (read != 0L) expressionReservedReads[operation.id] = read
        else expressionReservedReads.remove(operation.id)
        // An expression evaluated inside another's evaluation is part of computing that one.
        reservedIdsRead = if (nested) readBefore or read else readBefore
        recentReservedIdsRead = if (nested) recentBefore or read else recentBefore
      }
    if (!nested) recordExpressionInputs(operation.id)
    setFloat(operation.id, value)
    if (memo != null) {
      memo.inputs = inputs
      memo.output = floats.peek(operation.id)?.toRawBits() ?: value.toRawBits()
    }
  }

  private fun floatExpressionRuntime(operation: RcFloatExpression): RcFloatExpressionRuntime =
    floatExpressionRuntimes.getOrPut(operation.id) {
      RcFloatExpressionRuntime(operation, ::floatArray).also {
        if (it.hasAnimation && operation.id in overriddenFloats) overriddenAnimationCount++
      }
    }

  /**
   * What an expression's value depends on, when that is only the values it names: none of its words
   * is an operator that is random, keeps registers, runs commands or reads loop variables, none
   * reads an array, and it does not ease ([RcFloatExpression.animation]) over the frame clock. Null
   * for any other, which is evaluated every time.
   */
  private fun expressionMemo(operation: RcFloatExpression): RcExpressionMemo? =
    expressionMemos
      .getOrPut(operation.id) {
        if (operation.animation != null) return@getOrPut RcExpressionMemo.NONE
        val ids = mutableListOf<Int>()
        for (word in operation.expression) {
          if (!word.isNaNEncoded) continue
          // Classified exactly as [RcFloatExpressionEvaluator] reads a word.
          val payload = word.bits and NAN_PAYLOAD
          when {
            // An array the expression's operators read by id: its contents are not a value here.
            payload and ID_REGION_MASK == ID_REGION_ARRAY -> return@getOrPut RcExpressionMemo.NONE
            payload in (OPERATOR_BASE + 1)..(OPERATOR_BASE + LAST_OPERATOR) ->
              if (payload - OPERATOR_BASE in UNMEMOIZABLE_OPERATORS) {
                return@getOrPut RcExpressionMemo.NONE
              }
            else -> word.referencedId?.let(ids::add)
          }
        }
        RcExpressionMemo(ids.distinct().toIntArray())
      }
      .takeIf { it !== RcExpressionMemo.NONE }

  /**
   * The raw bits of each of [ids] as the expression would resolve them, read as it would read them.
   */
  private fun currentInputs(ids: IntArray): IntArray =
    IntArray(ids.size) { i -> floats[ids[i]]?.toRawBits() ?: UNSET_INPUT }

  private val expressionMemos = HashMap<Int, RcExpressionMemo>()

  public fun applyMatrixVectorMath(operation: RcMatrixVectorMath) {
    val matrix = matrixValues(operation.matrixId)
    val input = operation.inputs.map(::resolve)
    val output = FloatArray(operation.outputs.size)
    if (operation.type == 0) {
      output.indices.forEach { row ->
        var result = matrix[3 + row * 4]
        input.indices.forEach { column -> result += matrix[column + row * 4] * input[column] }
        output[row] = result
      }
    } else {
      val input4 = FloatArray(4).also { it[3] = 1f }
      input.forEachIndexed { index, value -> input4[index] = value }
      val output4 = FloatArray(4)
      output4.indices.forEach { row ->
        input4.indices.forEach { column ->
          output4[row] += matrix[column + row * 4] * input4[column]
        }
      }
      output.indices.forEach { output[it] = output4[it] / output4[3] }
    }
    operation.outputs.forEachIndexed { index, id -> updateFloat(id = id, value = output[index]) }
  }

  public fun applyMatrixExpression(operation: RcMatrixExpression) {
    computedMatrices[operation.id] = RcMatrixEvaluator.evaluate(operation.expression, ::resolve)
  }

  public fun matrixValues(id: Int): FloatArray {
    computedMatrices[id]?.let {
      return it.copyOf()
    }
    val source = requireNotNull(matrices[id]) { "Missing matrix $id" }
    return FloatArray(16).also { matrix ->
      matrix[0] = 1f
      matrix[5] = 1f
      matrix[10] = 1f
      matrix[15] = 1f
      when (source.values.size) {
        16 -> source.values.forEachIndexed { index, value -> matrix[index] = resolve(value) }
        9 -> {
          val values = source.values.map(::resolve)
          matrix[0] = values[0]
          matrix[1] = values[1]
          matrix[3] = values[2]
          matrix[4] = values[3]
          matrix[5] = values[4]
          matrix[6] = values[5]
          matrix[8] = values[6]
          matrix[9] = values[7]
          matrix[10] = values[8]
          matrix[11] = 0f
          matrix[12] = 0f
          matrix[13] = 0f
          matrix[14] = 0f
          matrix[15] = 1f
        }
        else -> error("AndroidX matrix ${source.id} has ${source.values.size} values")
      }
    }
  }

  public fun namedVariable(name: String): RcNamedVariable? = variableNames[resolveName(name)]

  /** [RcHostNames.resolve] over this document's declarations. */
  private fun resolveName(name: String): String =
    RcHostNames.resolve(name = name, declaredNames = variableNames.keys)

  public fun executeClick(block: RcClickActionBlock) {
    executeActions(
      block.children,
      source = ActionSource.Input,
      containerName = "ClickModifier(${block.type})",
    )
  }

  /** Dispatches every legacy click area containing the point, matching `CoreDocument.onClick`. */
  public fun executeClickAreasAt(x: Float, y: Float): Int =
    rcTrace(RcTraceCategory.INPUT, "rc:clickAreaHitTest") { executeClickAreasAtUnchecked(x, y) }

  private fun executeClickAreasAtUnchecked(x: Float, y: Float): Int {
    var dispatched = 0
    clickAreas.forEach { area ->
      if (
        x >= resolve(area.left) &&
          x < resolve(area.right) &&
          y >= resolve(area.top) &&
          y < resolve(area.bottom)
      ) {
        executeClickArea(area)
        dispatched++
      }
    }
    return dispatched
  }

  public fun executeClickArea(area: RcClickArea) {
    onBeforeActions?.invoke()
    eventSink(RcPlayerEvent.HostActionMetadata(area.id, text(area.metadataId).orEmpty()))
  }

  /**
   * Publishes the pointer's position, in document coordinates, as AndroidX's `ID_TOUCH_POS_X` and
   * `ID_TOUCH_POS_Y` (13 and 14).
   *
   * `CoreDocument.touchDown`, `touchDrag` and `touchUp` all load these before they notify anything
   * else, so a document can read where the pointer is — or where it was last lifted — from any
   * expression. Returns whether the document reads either, which is when a repaint is worth asking
   * for.
   */
  public fun publishTouchPosition(x: Float, y: Float): Boolean {
    val xId = RcTouchExpressionRuntime.ID_TOUCH_POS_X
    val yId = RcTouchExpressionRuntime.ID_TOUCH_POS_Y
    if (acceptsDocumentFloat(xId)) storeFloat(xId, x)
    if (acceptsDocumentFloat(yId)) storeFloat(yId, y)
    return readsTouchPosition
  }

  /**
   * Whether anything the player evaluated has read the touch slots — an expression, a draw
   * coordinate, a layout dimension, a conditional's operand. Each is evaluated on the first frame
   * that shows it, before any pointer has moved, so the first move already knows.
   */
  private val readsTouchPosition: Boolean
    get() =
      hasRead(RcTouchExpressionRuntime.ID_TOUCH_POS_X) ||
        hasRead(RcTouchExpressionRuntime.ID_TOUCH_POS_Y)

  public fun executeTouch(block: RcTouchActionBlock) {
    executeActions(
      block.children,
      source = ActionSource.Input,
      containerName =
        "Touch${block.type.name.lowercase().replaceFirstChar(Char::uppercase)}Modifier",
    )
  }

  private enum class ActionSource {
    Input,
    Paint,
  }

  /** Paint can update document values in wire order, but cannot invoke host actions. */
  public fun executeRunAction(children: List<RcLinkedNode>) {
    executeActions(children, source = ActionSource.Paint, containerName = "RunAction")
  }

  private fun executeActions(
    children: List<RcLinkedNode>,
    source: ActionSource,
    containerName: String,
  ): Unit =
    rcTrace(RcTraceCategory.INPUT, "rc:actions") {
      if (source == ActionSource.Input) onBeforeActions?.invoke()
      executeActionsUnchecked(children, source, containerName)
    }

  private fun executeActionsUnchecked(
    children: List<RcLinkedNode>,
    source: ActionSource,
    containerName: String,
  ) {
    var changed = false
    children.forEach { child ->
      val operation =
        (child as? RcLinkedNode.Operation)?.operation
          ?: error("Nested containers are not supported inside $containerName")
      // Match AndroidX's default ENABLE_RUN_ACTION_HOST_ACTIONS policy. Skip before
      // resolving names or payloads, and keep running subsequent value changes.
      if (
        source == ActionSource.Paint &&
          (operation is RcHostAction ||
            operation is RcHostMetadataAction ||
            operation is RcHostNamedAction ||
            // What a vendor's action does outside the document is not known here.
            operation is RcExtensionOperation)
      )
        return@forEach
      when (operation) {
        is RcHostAction -> eventSink(RcPlayerEvent.HostAction(operation.actionId))
        is RcHostMetadataAction ->
          eventSink(
            RcPlayerEvent.HostActionMetadata(
              operation.actionId,
              currentText(operation.metadataTextId).orEmpty(),
            ),
          )
        is RcHostNamedAction ->
          eventSink(
            RcPlayerEvent.HostNamedAction(
              requireNotNull(text(operation.nameTextId)) {
                "Missing host action name text ${operation.nameTextId}"
              },
              resolveHostActionValue(operation.value),
            ),
          )
        is RcHapticFeedback -> performHapticFeedback(operation)
        is RcPlaySound -> playSound(operation)
        // AndroidX applies nested TextData while inflating ClickModifier, then ignores it during
        // onClick. RcPlayerState already loaded the flat document's text before layout.
        is RcTextData -> Unit
        is RcValueIntegerChangeAction -> {
          overrideInteger(operation.targetValueId, operation.value)
          changed = true
        }
        is RcValueIntegerExpressionChangeAction -> {
          // `CoreDocument.evaluateIntExpression` overrides the target only when the document
          // defines the expression; an action naming one it never defined changes nothing.
          val expression = integerExpressions[operation.expressionId.toInt()]
          if (expression != null) {
            overrideInteger(
              operation.targetValueId.toInt(),
              RcIntegerExpressionEvaluator.evaluate(expression, ::integerVariable),
            )
            changed = true
          }
        }
        is RcValueStringChangeAction -> {
          // `RemoteContext.overrideText` loads the source text only when it exists: an action
          // naming a text the document never defined leaves the target as it was.
          val text = currentText(operation.valueId)
          if (text != null) {
            setText(operation.targetValueId, text)
            changed = true
          }
        }
        is RcValueFloatChangeAction -> {
          overrideFloat(operation.targetValueId, resolve(operation.value))
          changed = true
        }
        is RcValueFloatExpressionChangeAction -> {
          val expression =
            requireNotNull(floatExpressions[operation.expressionId]) {
              "Missing float action expression ${operation.expressionId}"
            }
          val runtime = floatExpressionRuntime(expression)
          overrideFloat(
            operation.targetValueId,
            runtime.evaluate(frameTimeSeconds, ::resolve),
          )
          changed = true
        }
        is RcExtensionOperation -> {
          val handler =
            extensionHandler
              ?: error("No extension \"${operation.extensionId}\" runs inside $containerName")
          val values = ActionValues()
          handler.perform(operation, values)
          if (values.changed) changed = true
        }
        else -> error("Opcode ${operation.opcode} cannot execute inside $containerName")
      }
    }
    if (changed && source == ActionSource.Input) onInvalidated()
  }

  /**
   * The op that computes each text an action can compute again ([currentText]), by the text it
   * writes. Only a text whose every input is plain qualifies: written by exactly one draw-time text
   * op ([applyTextOperation]), or one of an extension's that evaluates it, that runs once each
   * frame — at the top level, or in components and canvases (never inside a conditional, loop,
   * impulse, function, state branch or theme) — from texts that are constant or qualify themselves,
   * with no op reading its own output. Whether any other op ran, or how often, is the draw's to
   * know, so such a text is sent as the last frame left it.
   */
  private var textProducersCache: Map<Int, RcOperation>? = null

  private val textProducers: Map<Int, RcOperation>
    get() = textProducersCache ?: textProducersOf().also { textProducersCache = it }

  private fun textProducersOf(): Map<Int, RcOperation> {
    val producers = mutableMapOf<Int, MutableList<RcOperation>>()
    val scoped = mutableSetOf<Int>()
    var theme = RcTheme.UNSPECIFIED
    fun visit(nodes: List<RcLinkedNode>, plain: Boolean) {
      nodes.forEach { node ->
        val operation =
          when (node) {
            is RcLinkedNode.Operation -> node.operation
            is RcLinkedNode.Container -> node.operation
          }
        if (operation is RcTheme) theme = operation.theme
        textOutputs(operation).forEach { outId ->
          producers.getOrPut(outId) { mutableListOf() } += operation
          if (!plain || theme != RcTheme.UNSPECIFIED) scoped += outId
        }
        if (node is RcLinkedNode.Container) {
          visit(node.children, plain && operation.opcode in EVERY_FRAME_CONTAINERS)
        }
      }
    }
    // A document that doesn't link plays nothing anyway.
    val linked = runCatching { RcDocumentLinker.link(document) }.getOrNull()
    linked?.let { visit(it.operations, plain = true) }

    val qualifies = mutableMapOf<Int, Boolean>()
    fun qualifies(id: Int, path: MutableSet<Int>): Boolean {
      val written = producers[id] ?: return true
      qualifies[id]?.let {
        return it
      }
      if (!path.add(id)) return false
      val result =
        written.size == 1 &&
          id !in scoped &&
          textInputs(written.single()).all { it != id && qualifies(it, path) }
      path.remove(id)
      qualifies[id] = result
      return result
    }
    return producers.keys
      .filter { qualifies(it, mutableSetOf()) }
      .associateWith { producers.getValue(it).single() }
  }

  private fun textOutputs(operation: RcOperation): Collection<Int> =
    when (operation) {
      is RcTextMerge -> listOf(operation.outId)
      is RcTextSubtext -> listOf(operation.outId)
      is RcTextTransform -> listOf(operation.outId)
      is RcTextFromFloat -> listOf(operation.outId)
      is RcTextLookup -> listOf(operation.outId)
      is RcTextLookupInt -> listOf(operation.outId)
      // Which of them is a text is the extension's to know; evaluating it again sets each.
      is RcExtensionOperation ->
        if (operation.opensContainer) emptyList() else operation.declaredIds
      else -> emptyList()
    }

  private fun textInputs(operation: RcOperation): List<Int> =
    when (operation) {
      is RcTextMerge -> listOf(operation.leftId, operation.rightId)
      is RcTextSubtext -> listOf(operation.textId)
      is RcTextTransform -> listOf(operation.textId)
      is RcTextLookup -> idLists[operation.listId]?.ids.orEmpty()
      is RcTextLookupInt -> idLists[operation.listId]?.ids.orEmpty()
      else -> emptyList()
    }

  /**
   * Text [id] as it stands now, for an action that sends or stores it.
   *
   * [beginFrame] resets every text to its load-time value and a draw computes it again, so between
   * frames — when input runs — a text a canvas computes reads as it was at load unless that canvas
   * redrew this frame. AndroidX keeps a computed text until the op runs again: a slider's release
   * sends the value the drag left, formatted in the canvas, though nothing has redrawn since. So
   * the ops that compute [id] run again here, from the current values, inputs first. What an
   * extension evaluates is evaluated again.
   */
  public fun currentText(id: Int): String? {
    if (id in textOverrides) return texts[id]
    val producer = textProducers[id] ?: return texts[id]
    textInputs(producer).forEach(::currentText)
    if (producer !is RcExtensionOperation) {
      runCatching { applyTextOperation(producer) }
    } else if (evaluatingAgain.add(id)) {
      // It reads its own inputs, which only it knows, by [text]; one that leads back here stands.
      runCatching { evaluateExtension(producer) }
      evaluatingAgain.remove(id)
    }
    return texts[id]
  }

  /** Dispatches a player-local effect without exposing it as a host action callback. */
  public fun performHapticFeedback(operation: RcHapticFeedback) {
    require(operation.type.wireValue >= 0) {
      "AndroidX haptic feedback type must be non-negative: ${operation.type.wireValue}"
    }
    effectSink(RcPlayerEffect.HapticFeedback(operation.type))
  }

  /** Resolves a dynamic synthesis definition, if present, then dispatches playback to the host. */
  public fun playSound(operation: RcPlaySound) {
    soundRuntime.play(operation)
  }

  private fun resolveHostActionValue(value: RcHostNamedActionValue): RcHostActionValue =
    when (value) {
      RcHostNamedActionValue.None -> RcHostActionValue.None
      is RcHostNamedActionValue.FloatValue ->
        RcHostActionValue.FloatValue(
          requireNotNull(floats[value.valueId]) { "Missing host action float ${value.valueId}" },
        )
      is RcHostNamedActionValue.IntegerValue ->
        RcHostActionValue.IntegerValue(
          requireNotNull(integers[value.valueId]) {
            "Missing host action integer ${value.valueId}"
          },
        )
      is RcHostNamedActionValue.TextValue ->
        RcHostActionValue.TextValue(
          requireNotNull(currentText(value.valueId)) {
            "Missing host action text ${value.valueId}"
          },
        )
      is RcHostNamedActionValue.FloatListValue ->
        RcHostActionValue.FloatListValue(
          requireNotNull(floatValues(value.valueId)) {
              "Missing host action float list ${value.valueId}"
            }
            .toList(),
        )
    }

  /**
   * The integer at [id], or null when nothing is there.
   *
   * An id below `RemoteComposeState.START_ID` (42) that nothing wrote answers its own value, as
   * AndroidX's does: creation code writes some enum constants as bare ids — `Visibility.VISIBLE` as
   * id 1 — so reading them as unset hid those components.
   */
  public fun integer(id: Int): Int? {
    noteValueRead(id)
    return integers[id] ?: id.takeIf { it in 0 until LITERAL_ID_LIMIT }
  }

  /**
   * An id an integer expression marks as a *variable*, as AndroidX reads it.
   *
   * The player's clock and calendar are loaded as floats only (see [loadSystem]), so an
   * `IntegerExpression` over `TIME_IN_SEC` — a digital clock's `seconds % 2` blink — resolved 0
   * here however far the clock had moved. AndroidX `RemoteComposeState.updateFloat` mirrors every
   * float into the integer map, and the embedded player resolves the same reads from its clock
   * since androidx/androidx@c73c596e9, so a system value is read as its float truncated. The
   * expression marks the word as a reference, which is what keeps this from colliding with the
   * literal small ints [integer] protects.
   */
  private fun integerVariable(id: Int): Int {
    noteRead(id)
    return integers[id]
      ?: if (id in RcSystemVariables.ALL && id !in claimedSystemIds) floats[id]?.toInt() ?: 0 else 0
  }

  /**
   * The resource id a draw operation names — AndroidX `PaintOperation.getId`.
   *
   * The low 16 bits are the id. With bit 30 set they are instead an integer variable holding the
   * id, which is how a document picks a path or bitmap at run time.
   */
  public fun drawId(raw: Int): Int {
    val id = raw and DRAW_ID_MASK
    return if (raw and DRAW_ID_DEREFERENCE != 0) integer(id) ?: 0 else id
  }

  public fun boolean(id: Int): Boolean? = booleans[id]

  public fun long(id: Int): Long? = longs[id]

  /** Writes a document float unless a host or action has overridden [id]. */
  public fun updateFloat(id: Int, value: Float) {
    if (acceptsDocumentFloat(id)) setFloat(id = id, value = value)
  }

  /** Moves the float controlled by the current gesture and takes over an existing override. */
  public fun adoptFloat(id: Int, value: Float) {
    if (setFloatOverride(id, enabled = false)) expressionMemos.remove(id)
    setFloat(id, value)
  }

  private fun setFloatOverride(id: Int, enabled: Boolean): Boolean {
    val changed = if (enabled) overriddenFloats.add(id) else overriddenFloats.remove(id)
    if (changed && floatExpressionRuntimes[id]?.hasAnimation == true) {
      overriddenAnimationCount += if (enabled) 1 else -1
    }
    return changed
  }

  private fun acceptsDocumentFloat(id: Int): Boolean =
    overriddenFloats.isEmpty() || id !in overriddenFloats

  /** Writes a float slot directly, without changing a float override's ownership. */
  public fun setFloat(id: Int, value: Float) {
    if (id in RcSystemVariables.ALL) claimedSystemIds.add(id)
    storeFloat(id, value)
  }

  // AndroidX RemoteComposeState.updateFloat publishes both numeric views. Integer expressions
  // consume float results (including comparisons) through the same ID, truncating toward zero.
  // AndroidX writes only a value `!=` the one it holds (RemoteComposeState.java:300; unset is 0),
  // so a zero over a zero keeps its sign; NaN is never equal to itself and is always written.
  private fun storeFloat(id: Int, value: Float) {
    val previous = floats.peek(id) ?: 0f
    floats[id] = if (value == previous) previous else value
    integers[id] = value.toInt()
  }

  public fun hasComponentValues(componentId: Int): Boolean = componentId in componentValues

  /**
   * Whether the document reads only [componentId]'s width and height, never where it is: then a
   * player can publish the size from the measure pass and needs no callback each time the component
   * moves (in a scrolling list, every frame).
   */
  public fun readsComponentSizeOnly(componentId: Int): Boolean =
    componentValues[componentId]?.all {
      it.type == RcComponentValue.WIDTH || it.type == RcComponentValue.HEIGHT
    } == true

  /** Whether any component's geometry is read back by the document through a `ComponentValue`. */
  public val hasAnyComponentValues: Boolean
    get() = componentValues.isNotEmpty()

  /**
   * Publishes geometry after placement. The callback fires only when an exposed float changes, so
   * the first layout schedules one settling pass and stable geometry cannot form a measure loop.
   */
  public fun publishComponentGeometry(
    componentId: Int,
    geometry: RcComponentGeometry,
  ): Boolean = publishComponentGeometry(componentId, geometry, refreshExpressions = true)

  /**
   * Publishes geometry while allowing a bounded external settling pass to own expression refresh.
   */
  public fun publishComponentGeometry(
    componentId: Int,
    geometry: RcComponentGeometry,
    refreshExpressions: Boolean,
  ): Boolean {
    componentGeometries[componentId] = geometry
    return publishComponentValues(componentId, geometry, refreshExpressions)
  }

  /**
   * Publishes a component's measured size from inside a measure pass, keeping its last position.
   *
   * The settling counterpart of [publishComponentGeometry]. A player that measures the layout more
   * than once before it draws — AndroidX re-measures until `ComponentValue` stops moving — calls
   * this from the measure pass, so an expression over a component's width is already refreshed when
   * the next pass reads it. It does not raise the invalidation callback: the caller is measuring
   * again anyway, and an invalidation from inside a measure pass would only buy a redundant frame.
   * Position is not known until placement, so it keeps whatever was last published — nothing on the
   * first frame — and [publishComponentGeometry] still owns it.
   */
  public fun publishComponentSize(componentId: Int, width: Float, height: Float): Boolean {
    val geometry =
      componentGeometries[componentId]?.copy(width = width, height = height)
        ?: RcComponentGeometry(width, height, 0f, 0f, 0f, 0f)
    componentGeometries[componentId] = geometry
    return publishComponentValues(
      componentId,
      geometry,
      refreshExpressions = true,
      invalidate = false,
    )
  }

  /**
   * [publishComponentSize] for a size that moved after the component's first layout (a bounds
   * animation, a resize), outside any settling pass: a change is announced as
   * [publishComponentGeometry] announces one. When nothing laid out reads it, or anything computed
   * from it, only drawing again is asked for ([onRepaint]); otherwise the invalidation callback. A
   * component easing its size publishes on every frame of the animation, and a rounded clip reads
   * its size, so recomposing the whole player for each was a recomposition per frame.
   */
  public fun publishComponentSizeChange(componentId: Int, width: Float, height: Float): Boolean {
    val geometry =
      componentGeometries[componentId]?.copy(width = width, height = height)
        ?: RcComponentGeometry(width, height, 0f, 0f, 0f, 0f)
    componentGeometries[componentId] = geometry
    return publishComponentValues(
      componentId,
      geometry,
      refreshExpressions = true,
      invalidate = true,
    )
  }

  /** Supplies the scrollable content extent used by alpha18 CONTENT_WIDTH/CONTENT_HEIGHT. */
  public fun publishComponentContentSize(
    componentId: Int,
    width: Float? = null,
    height: Float? = null,
  ): Boolean {
    width?.let { componentContentWidths[componentId] = it }
    height?.let { componentContentHeights[componentId] = it }
    return componentGeometries[componentId]?.let { publishComponentValues(componentId, it) }
      ?: false
  }

  private fun publishComponentValues(
    componentId: Int,
    geometry: RcComponentGeometry,
    refreshExpressions: Boolean = true,
    invalidate: Boolean = true,
  ): Boolean = evaluating {
    publishComponentValuesEvaluated(componentId, geometry, refreshExpressions, invalidate)
  }

  private fun publishComponentValuesEvaluated(
    componentId: Int,
    geometry: RcComponentGeometry,
    refreshExpressions: Boolean,
    invalidate: Boolean,
  ): Boolean {
    var changed = false
    var changedCount = 0
    componentValues[componentId].orEmpty().forEach { binding ->
      if (!acceptsDocumentFloat(binding.valueId)) return@forEach
      val value =
        when (binding.type) {
          RcComponentValue.WIDTH -> geometry.width
          RcComponentValue.HEIGHT -> geometry.height
          RcComponentValue.LOCAL_X -> geometry.localX
          RcComponentValue.LOCAL_Y -> geometry.localY
          RcComponentValue.ROOT_X -> geometry.rootX
          RcComponentValue.ROOT_Y -> geometry.rootY
          RcComponentValue.CONTENT_WIDTH -> componentContentWidths[componentId] ?: geometry.width
          RcComponentValue.CONTENT_HEIGHT -> componentContentHeights[componentId] ?: geometry.height
          else -> error("Unknown ComponentValue type ${binding.type}")
        }
      if (floats[binding.valueId] == null || floats[binding.valueId] != value) {
        storeFloat(binding.valueId, value)
        if (changedCount == changedIds.size) changedIds = changedIds.copyOf(changedCount * 2)
        changedIds[changedCount++] = binding.valueId
        changed = true
      }
    }
    if (changed && refreshExpressions) {
      // ComponentValue is a variable source in AndroidX. Expressions listening to it are refreshed
      // before the settling draw, including expressions used by layout modifiers rather than a
      // CanvasOperations block.
      document.operations.filterIsInstance<RcFloatExpression>().forEach(::applyFloatExpression)
      if (invalidate) {
        // A component animating its bounds publishes new geometry every frame of the animation, as
        // AndroidX does. When nothing laid out reads it — only a canvas draws with it — drawing
        // again is enough, rather than recomposing the whole tree each frame.
        val repaint = onRepaint
        val valuesChanged = onValuesChanged
        if (repaint != null && !reachesLayout(changedIds, changedCount)) repaint()
        else if (valuesChanged != null) valuesChanged() else onInvalidated()
      }
    }
    return changed
  }

  /** A colour worked out by an expression, a theme or an extension: under what an action set. */
  private fun computeColor(id: Int, argb: Int) {
    if (id !in performedColors) setColor(id, argb)
  }

  /**
   * A document write to the colour [id], which replaces what an action set. Ignored while the host
   * overrides that colour by name, as AndroidX's `RemoteComposeState.updateColor` is — otherwise an
   * expression-backed named colour would replace the host's value every frame.
   */
  public fun setColor(id: Int, argb: Int) {
    if (id in colorOverrides) return
    performedColors.remove(id)
    colors[id] = argb
  }

  public fun setText(id: Int, value: String) {
    textOverrides[id] = value
    texts[id] = value
  }

  public fun setInteger(id: Int, value: Int) {
    if (integers[id] == value) return
    integers[id] = value
    floats[id] = value.toFloat()
  }

  /** An equal write leaves ownership and the value's bits alone, as AndroidX View does. */
  private fun overrideFloat(id: Int, value: Float) {
    if (value == (floats.peek(id) ?: 0f)) return
    setFloatOverride(id, enabled = true)
    expressionReservedReads.remove(id)
    setFloat(id, value)
  }

  /**
   * Writes a named float while constructing a frame. If the frame rejects the input with an
   * [IllegalArgumentException], restores both numeric views and their ownership.
   */
  public fun <T> withNamedFloatOverride(name: String, value: Float, buildFrame: () -> T): T {
    val variable = requireNotNull(namedVariable(name)) { "Unknown named float '$name'" }
    require(variable.type == RcNamedVariable.FLOAT_TYPE) { "'$name' is not a named float" }
    val variableId = variable.id
    val previousFloat = floats.peek(variableId)
    val previousInteger = integers.peek(variableId)
    val previousClockReads = expressionReservedReads[variableId]
    val wasOverridden = variableId in overriddenFloats
    val wasClaimed = variableId in claimedSystemIds
    overrideFloat(variableId, value)
    return try {
      buildFrame()
    } catch (error: IllegalArgumentException) {
      if (previousFloat == null) floats.remove(variableId) else floats[variableId] = previousFloat
      if (previousInteger == null) integers.remove(variableId)
      else integers[variableId] = previousInteger
      if (previousClockReads == null) expressionReservedReads.remove(variableId)
      else expressionReservedReads[variableId] = previousClockReads
      setFloatOverride(variableId, enabled = wasOverridden)
      if (wasClaimed) claimedSystemIds.add(variableId) else claimedSystemIds.remove(variableId)
      throw error
    }
  }

  private fun overrideInteger(id: Int, value: Int) {
    overriddenIntegers += id
    setInteger(id, value)
  }

  public fun setLong(id: Int, value: Long) {
    longs[id] = value
  }

  /**
   * The value [name] currently holds, typed by the variable's AndroidX type.
   *
   * The counterpart to [setNamedValue]: a host driving a document needs to read a value back — an
   * action inside the document can change one — and this is also how [clearNamedValue] knows what
   * the document recorded before any override.
   */
  public fun namedValue(name: String): RcNamedValue = readNamedValue(resolveName(name))

  /**
   * Restore [name] to the value the document recorded, discarding any host override.
   *
   * The inverse [setNamedValue] never had. A host holding named values in a map will eventually
   * *remove* one, and the only sensible reading of that is "stop overriding it", which needs the
   * pre-override value — captured at construction, because by the time a removal happens the
   * original has been overwritten. The recorded value is written back whoever wrote last, so a
   * value a document action changed is restored too; a named system variable goes back to the clock
   * instead, and a long with no `LongConstant` to nothing.
   *
   * A name the document does not declare is a no-op, as it is for [setNamedValue]: there is no
   * override to remove.
   */
  public fun clearNamedValue(hostName: String) {
    val name = resolveName(hostName)
    val variable = variableNames[name] ?: return
    when (variable.type) {
      // The override sits on top of whatever list the document keeps; removing it is the restore.
      RcNamedVariable.FLOAT_ARRAY_TYPE -> floatArrayOverrides.remove(variable.id)
      // Likewise the document's own bitmap is untouched beneath an image override.
      RcNamedVariable.IMAGE_TYPE -> {
        imageOverrides.remove(variable.id)
        overrideImageSizes.remove(variable.id)
      }
      RcNamedVariable.STRING_TYPE -> {
        // A text override outlives the frame it was set in: `beginFrame` rebuilds `texts` from
        // `baseTexts` and then re-applies `textOverrides` on top, every frame. So clearing one
        // means *removing* the override, not writing the old string back — writing it back would
        // install a fresh override that happens to hold the document's text, and the document
        // could never change it again.
        textOverrides.remove(variable.id)
        baseTexts[variable.id]?.let { texts[variable.id] = it } ?: texts.remove(variable.id)
      }
      RcNamedVariable.COLOR_TYPE -> {
        // Drop the override before restoring, so the document's own writes (a colour expression
        // naming this id) land again; the remembered value stands until the next one does.
        colorOverrides.remove(variable.id)
        performedColors.remove(variable.id)
        (documentNamedValues[name] as? RcNamedValue.Color)?.let { colors[variable.id] = it.argb }
      }
      RcNamedVariable.LONG_TYPE -> {
        // A long with no `LongConstant` behind it holds nothing: a time attribute reading it falls
        // back to the clock, as AndroidX `TimeAttribute.paint` does with no constant at the id. So
        // the document's value to go back to is that absence, not the `0L` `readNamedValue`
        // reports for it.
        val recorded = documentNamedValues[name] as? RcNamedValue.LongValue
        if (variable.id in documentLongIds && recorded != null) {
          longs[variable.id] = recorded.value
        } else {
          longs.remove(variable.id)
        }
      }
      RcNamedVariable.FLOAT_TYPE -> {
        if (setFloatOverride(variable.id, enabled = false)) expressionMemos.remove(variable.id)
        if (variable.id in RcSystemVariables.ALL && variable.id !in documentClaimedSystemIds) {
          claimedSystemIds.remove(variable.id)
        } else {
          val recorded = documentNamedValues[name] as? RcNamedValue.FloatValue
          if (recorded != null) setFloat(variable.id, recorded.value)
        }
      }
      RcNamedVariable.INT_TYPE ->
        if (variable.id in RcSystemVariables.ALL && variable.id !in documentClaimedSystemIds) {
          claimedSystemIds.remove(variable.id)
        } else {
          documentNamedValues[name]?.let { setNamedValue(name, it) }
        }
      else -> documentNamedValues[name]?.let { setNamedValue(name, it) }
    }
  }

  /**
   * Whether an `RcNamedVariable.type` is one [RcNamedValue] models, and therefore one a host can
   * read or override.
   *
   * `IMAGE_TYPE` is carried as encoded bytes ([RcNamedValue.Image]), which a player decodes.
   */
  private fun Int.namedVariableCarriesHostValue(): Boolean =
    RcHostValueType.ofWire(this)?.hostSuppliable == true

  private fun readNamedValue(name: String): RcNamedValue {
    val variable = requireNotNull(variableNames[name]) { "Unknown named variable '$name'" }
    return when (variable.type) {
      // `texts` is rebuilt per frame from `baseTexts`, so during construction — when
      // `documentNamedValues` is captured — only `baseTexts` holds the document's own string.
      RcNamedVariable.STRING_TYPE ->
        RcNamedValue.Text(texts[variable.id] ?: baseTexts[variable.id].orEmpty())
      RcNamedVariable.FLOAT_TYPE -> RcNamedValue.FloatValue(floats[variable.id] ?: 0f)
      RcNamedVariable.COLOR_TYPE -> RcNamedValue.Color(colors[variable.id] ?: 0)
      RcNamedVariable.INT_TYPE -> RcNamedValue.Integer(integers[variable.id] ?: 0)
      RcNamedVariable.LONG_TYPE -> RcNamedValue.LongValue(longs[variable.id] ?: 0L)
      RcNamedVariable.FLOAT_ARRAY_TYPE ->
        RcNamedValue.FloatArrayValue(floatValues(variable.id)?.toList().orEmpty())
      RcNamedVariable.IMAGE_TYPE ->
        (imageOverrides[variable.id] ?: documentEncodedImage(variable.id))?.let {
          RcNamedValue.Image(it)
        }
          ?: throw IllegalArgumentException(
            "Named image '$name' holds no encoded bitmap: none set, and the document's is not inline",
          )
      else ->
        throw IllegalArgumentException(
          "Named variable '$name' has AndroidX type ${variable.type}, which carries no host value",
        )
    }
  }

  /**
   * Override the named variable [hostName] with [value].
   *
   * A name the document does not declare is ignored, as AndroidX ignores a named override with no
   * matching variable. A host typically holds one map of values for a family of documents, and not
   * every document declares every name; throwing made each host filter its map against the
   * document's `RcNamedVariable`s before handing it over. A declared name written with an
   * incompatible type is still an error — that is a host bug, not a document that happens not to
   * use the value. An array no float list holds ([RcFloatList.canHold]) is ignored, as a throw in
   * composition crashes the app.
   */
  public fun setNamedValue(hostName: String, value: RcNamedValue) {
    val name = resolveName(hostName)
    val variable = variableNames[name] ?: return
    if (!value.fitsWireType(variable.type)) {
      throw IllegalArgumentException(
        "Named variable '$name' has AndroidX type ${variable.type}, incompatible with ${value::class.simpleName}",
      )
    }
    if (value is RcNamedValue.FloatArrayValue && !RcFloatList.canHold(value.values)) return
    val stats = RcFrameStats.current
    if (stats != null) stats.namedValueWrites++
    when (value) {
      is RcNamedValue.Text -> setText(variable.id, value.value)
      is RcNamedValue.FloatValue -> overrideFloat(variable.id, value.value)
      is RcNamedValue.Color -> {
        colorOverrides.add(variable.id)
        performedColors.remove(variable.id)
        colors[variable.id] = value.argb
      }
      is RcNamedValue.Integer -> {
        if (variable.id in RcSystemVariables.ALL) claimedSystemIds.add(variable.id)
        setInteger(variable.id, value.value)
      }
      is RcNamedValue.LongValue -> longs[variable.id] = value.value
      // AndroidX's `setNamedBooleanOverride` is an integer override of 1 or 0.
      is RcNamedValue.BooleanValue ->
        setNamedValue(name, RcNamedValue.Integer(if (value.value) 1 else 0))
      is RcNamedValue.FloatArrayValue ->
        floatArrayOverrides[variable.id] = value.values.toFloatArray()
      is RcNamedValue.Image -> {
        val bytes = value.encodedUnsafe()
        if (imageOverrides.put(variable.id, bytes) !== bytes) overrideImageSizes.remove(variable.id)
      }
    }
  }

  /**
   * The encoded bitmap a host set for image [id] through its name ([RcNamedValue.Image]), which a
   * player draws in place of the document's; null when none is set. Not copied: read only.
   */
  public fun imageOverride(id: Int): ByteArray? = imageOverrides[id]

  /** The document's own bitmap [id] as encoded bytes, when it holds it inline as an image file. */
  private fun documentEncodedImage(id: Int): ByteArray? =
    bitmaps[id]
      ?.takeIf {
        it.encoding == RcBitmapData.ENCODING_INLINE &&
          it.type != RcBitmapData.TYPE_RAW8888 &&
          it.type != RcBitmapData.TYPE_RAW8
      }
      ?.data
      ?.copyOf()
}

public fun RcOperation.isLayoutComputeExecutable(): Boolean =
  when (this) {
    is RcFloatExpression,
    is RcIntegerExpression,
    is RcDynamicFloatList,
    is RcUpdateDynamicFloatList,
    is RcIdLookup,
    is RcDataMapLookup,
    is RcPropertyBundleLookup,
    is RcTextMerge,
    is RcTextLength,
    is RcTextSubtext,
    is RcTextTransform,
    is RcTextFromFloat,
    is RcTextLookup,
    is RcTextLookupInt,
    is RcColorExpression,
    is RcImageAttribute,
    is RcColorAttribute,
    is RcMatrixExpression,
    is RcMatrixVectorMath,
    is RcPathExpression,
    is RcFloatConstant,
    is RcColorConstant,
    is RcTextData,
    is RcIntegerConstant,
    is RcBooleanConstant,
    is RcLongConstant,
    is RcPathData,
    is RcMatrixConstant,
    is RcIdList,
    is RcFloatList,
    is RcIdMap,
    is RcBitmapData,
    is RcNamedVariable -> true
    else -> false
  }

private fun String.capitalizeWords(): String =
  buildString(length) {
    var nextIsUpper = true
    for (character in this@capitalizeWords) {
      if (character.isWhitespace()) {
        nextIsUpper = true
        append(character)
      } else if (nextIsUpper) {
        append(character.titlecaseChar())
        nextIsUpper = false
      } else {
        append(character)
      }
    }
  }

private fun String.capitalizeFirstCharacter(): String {
  val index = indexOfFirst { !it.isWhitespace() }
  if (index < 0) return this
  return substring(0, index) + this[index].titlecaseChar() + substring(index + 1)
}

public sealed interface RcNamedValue {
  public data class Text(val value: String) : RcNamedValue

  public data class FloatValue(val value: Float) : RcNamedValue

  public data class Color(val argb: Int) : RcNamedValue

  public data class Integer(val value: Int) : RcNamedValue

  public data class LongValue(val value: Long) : RcNamedValue

  /** A boolean, which AndroidX keeps as an integer-typed name holding 1 or 0. */
  public data class BooleanValue(val value: Boolean) : RcNamedValue

  /** A float array — `FLOAT_ARRAY_TYPE` — the list the document reads at that name's id. */
  public data class FloatArrayValue(val values: List<Float>) : RcNamedValue

  /**
   * A bitmap — `IMAGE_TYPE` — as encoded image bytes (PNG, JPEG, WebP: what the platform decodes):
   * drawn wherever the document draws that name's bitmap, in place of the one the document holds,
   * at the document's size for it. This module holds the bytes only; a player decodes them.
   */
  public class Image(encoded: ByteArray) : RcNamedValue {
    // Copied in and out, so neither the host nor a reader can change an image already handed over.
    private val bytes: ByteArray = encoded.copyOf()

    /** The encoded image. */
    public val encoded: ByteArray
      get() = bytes.copyOf()

    internal fun encodedUnsafe(): ByteArray = bytes

    override fun equals(other: Any?): Boolean = other is Image && bytes.contentEquals(other.bytes)

    override fun hashCode(): Int = bytes.contentHashCode()

    override fun toString(): String = "Image(${bytes.size} bytes)"
  }
}

public sealed interface RcPlayerEvent {
  public data class HostAction(val actionId: Int) : RcPlayerEvent

  public data class HostActionMetadata(val actionId: Int, val metadata: String) : RcPlayerEvent

  public data class HostNamedAction(val name: String, val value: RcHostActionValue) : RcPlayerEvent

  /** AndroidX prints this to stdout; CMP exposes it without imposing a platform logging API. */
  public data class DebugMessage(val message: String, val value: Float, val flags: Int) :
    RcPlayerEvent

  /**
   * The player drew less than the document describes because the document asked for something it
   * won't play: [reason] says what, e.g. "Too many operations executed" for a frame past the
   * drawing budget. Where AndroidX's player throws out of the frame, this one stops that part of
   * the frame and reports it, possibly once per frame; a host may treat the document as unplayable.
   * [cause] is what the player caught, if it caught something: a host that would rather fail fast
   * (a debug build) can throw it from its event sink, which runs on the frame that failed, and so
   * crash where AndroidX's player would, with the original stack trace.
   */
  public data class PlaybackFailure(val reason: String, val cause: Throwable? = null) :
    RcPlayerEvent
}

/** Effects fulfilled by the local CMP host rather than forwarded to the embedding application. */
public sealed interface RcPlayerEffect {
  public data class HapticFeedback(val type: RcHapticType) : RcPlayerEffect

  public data class WakeIn(val seconds: Float) : RcPlayerEffect

  public data object NextFrame : RcPlayerEffect
}

public sealed interface RcHostActionValue {
  public data object None : RcHostActionValue

  public data class FloatValue(val value: Float) : RcHostActionValue

  public data class IntegerValue(val value: Int) : RcHostActionValue

  public data class TextValue(val value: String) : RcHostActionValue

  /** Immutable snapshot: later document list mutations cannot change an already emitted event. */
  public data class FloatListValue(val value: List<Float>) : RcHostActionValue
}

/** `RemoteComposeState.START_ID`: ids below it are the player's own, or literal constants. */
private const val LITERAL_ID_LIMIT = 42

/** `PaintOperation.VALUE_MASK`. */
private const val DRAW_ID_MASK = 0xffff

/** `PaintOperation.PTR_DEREFERENCE`. */
private const val DRAW_ID_DEREFERENCE = 0x40000000

/**
 * A set of non-negative ids: one bit each below [DENSE_LIMIT], where a document's ids live, and a
 * hash set above it, so an id read from the wire never sizes an allocation.
 */
internal class RcIdSet {
  private var words = LongArray(4)
  private var sparse: HashSet<Int>? = null

  /** Adds [id]; returns whether it was absent. */
  fun add(id: Int): Boolean {
    if (id >= DENSE_LIMIT) return (sparse ?: HashSet<Int>().also { sparse = it }).add(id)
    val word = id ushr 6
    if (word >= words.size) words = words.copyOf(maxOf(word + 1, words.size * 2))
    val bit = 1L shl (id and 63)
    if (words[word] and bit != 0L) return false
    words[word] = words[word] or bit
    return true
  }

  operator fun contains(id: Int): Boolean {
    if (id >= DENSE_LIMIT) return sparse?.contains(id) == true
    val word = id ushr 6
    return word < words.size && words[word] and (1L shl (id and 63)) != 0L
  }

  private companion object {
    const val DENSE_LIMIT = 1 shl 16
  }
}

/**
 * Containers whose content draws once each frame: the components and canvases a text op can sit in
 * and still run every frame. A state layout draws one branch; everything else (conditionals, loops,
 * impulses, functions) runs its body some number of times the draw decides.
 */
private val EVERY_FRAME_CONTAINERS: Set<Int> =
  setOf(
    RcOpcodes.LAYOUT_ROOT,
    RcOpcodes.LAYOUT_CONTENT,
    RcOpcodes.LAYOUT_BOX,
    RcOpcodes.LAYOUT_TEXT_INPUT,
    RcOpcodes.LAYOUT_ROW,
    RcOpcodes.LAYOUT_COLUMN,
    RcOpcodes.LAYOUT_CANVAS,
    RcOpcodes.LAYOUT_CANVAS_CONTENT,
  )

/** [RcSystemVariables.CLOCK] as `RcPlayerState`'s reserved-read bits. */
private val CLOCK_BITS: Long =
  RcSystemVariables.CLOCK.filter { it in 0 until Long.SIZE_BITS }
    .fold(0L) { bits, id -> bits or (1L shl id) }

/** [RcPlayerState.valueSignature]: each map's value at one id. */
private data class RcValueSignature(
  val float: Int?,
  val integer: Int?,
  val text: String?,
  val color: Int?,
  val long: Long?,
  val boolean: Boolean?,
  val path: RcPathData?,
  val floats: List<Float>?,
  /** Compared by identity: each override the host sets is its own copy of the bytes. */
  val image: ByteArray?,
)

/**
 * A value map that reports each id it is asked for ([RcPlayerState.valueReadObserver]); [peek]
 * reads without.
 */
private class RcObservedValues<V>
private constructor(private val onRead: (Int) -> Unit, private val backing: LinkedHashMap<Int, V>) :
  MutableMap<Int, V> by backing {
  constructor(onRead: (Int) -> Unit) : this(onRead, LinkedHashMap())

  override fun get(key: Int): V? {
    onRead(key)
    return backing[key]
  }

  override fun containsKey(key: Int): Boolean {
    onRead(key)
    return backing.containsKey(key)
  }

  fun peek(key: Int): V? = backing[key]
}

/**
 * An expression's inputs ([ids]) as they were at its last evaluation ([inputs]), and the value it
 * computed then ([output], raw bits): it stands while both hold. See `applyFloatExpression`.
 */
private class RcExpressionMemo(val ids: IntArray) {
  var inputs: IntArray? = null
  var output: Int? = null

  companion object {
    /** An expression that is evaluated every time. */
    val NONE = RcExpressionMemo(IntArray(0))
  }
}

private const val NAN_PAYLOAD = 0x7fffff
private const val OPERATOR_BASE = RcFloatExpressionEvaluator.OFFSET
private const val LAST_OPERATOR = 79
private const val ID_REGION_MASK = 0x700000
private const val ID_REGION_ARRAY = 0x200000
/** A float that resolves to nothing: a value no real float has as its raw bits here. */
private const val UNSET_INPUT = 0x7fc0dead

/** Random (39, 40, 42), registers (56–63), commands (64–69) and loop variables (70–72). */
private val UNMEMOIZABLE_OPERATORS: Set<Int> = setOf(39, 40, 42) + (56..72)

/** The first id a document allocates; below it are the player's system variables. */
internal const val RcFirstDocumentId = 42

/** NaN-boxed words from here up are expression operators, not ids. */
internal const val RcFirstOperatorId = 0x300000
