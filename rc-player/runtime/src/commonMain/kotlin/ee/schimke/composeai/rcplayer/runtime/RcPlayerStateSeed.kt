package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcAddMesh2D
import ee.schimke.composeai.rcplayer.protocol.RcBinaryData
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcBooleanConstant
import ee.schimke.composeai.rcplayer.protocol.RcClickArea
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcDataMapLookup
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDynamicFloatList
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatList
import ee.schimke.composeai.rcplayer.protocol.RcIdList
import ee.schimke.composeai.rcplayer.protocol.RcIdMap
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression
import ee.schimke.composeai.rcplayer.protocol.RcLongConstant
import ee.schimke.composeai.rcplayer.protocol.RcMapRcDocVariables
import ee.schimke.composeai.rcplayer.protocol.RcMatrixConstant
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcParticleDefine
import ee.schimke.composeai.rcplayer.protocol.RcPathData
import ee.schimke.composeai.rcplayer.protocol.RcRootContentBehavior
import ee.schimke.composeai.rcplayer.protocol.RcRootContentDescription
import ee.schimke.composeai.rcplayer.protocol.RcSoundData
import ee.schimke.composeai.rcplayer.protocol.RcSoundExpression
import ee.schimke.composeai.rcplayer.protocol.RcSystemVariables
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextFromFloat
import ee.schimke.composeai.rcplayer.protocol.RcTextLookup
import ee.schimke.composeai.rcplayer.protocol.RcTextLookupInt
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.protocol.RcTextSubtext
import ee.schimke.composeai.rcplayer.protocol.RcTextTransform
import ee.schimke.composeai.rcplayer.protocol.RcTheme
import ee.schimke.composeai.rcplayer.protocol.RcTouchExpression

/**
 * What every [RcPlayerState] of [document] starts from, scanned from the document once: its
 * declared constants, texts, paths, lists and named variables, and the indexes the state looks
 * expressions and component values up in.
 *
 * A state built from a seed (`RcPlayerState(seed, …)`) copies these instead of walking the
 * document's operations again, and is otherwise the same state: the host's named values, the clock,
 * sound and particles are still its own. Nothing here is written after construction, so one seed
 * can be shared by any number of states on any thread, and built off the main thread ahead of the
 * first frame that needs a state.
 */
public class RcPlayerStateSeed(public val document: RcDocument) {
  internal val componentValues: Map<Int, List<RcComponentValue>> = rcComponentValuesOf(document)
  internal val floatExpressions: Map<Int, RcFloatExpression> =
    document.operations.filterIsInstance<RcFloatExpression>().associateBy { it.id }
  internal val integerExpressions: Map<Int, RcIntegerExpression> =
    document.operations.filterIsInstance<RcIntegerExpression>().associateBy { it.outId }
  internal val claimedSystemIds: Set<Int> = rcClaimedSystemIdsOf(document)
  internal val rootContentBehavior: RcRootContentBehavior? =
    document.operations.filterIsInstance<RcRootContentBehavior>().lastOrNull()
  internal val binaryData: Map<Int, RcBinaryData> = rcBinaryDataOf(document)
  internal val docVariableMappings: Map<Int, List<RcMapRcDocVariables>> =
    rcDocVariableMappingsOf(document)

  internal val values = RcSeedValues().also { it.load(document) }

  /**
   * The operations a state indexes beyond its plain value declarations ([rcIndexedByState]), in
   * document order: what must be unchanged for a state to take a later version in place.
   */
  private val structure: List<RcOperation> by lazy {
    document.operations.filter(::rcIndexedByState)
  }

  /**
   * Whether a state of this document can take [next] in place ([RcPlayerState.absorb]): the same
   * header, the same operations of every kind a state indexes (expressions, touch expressions,
   * component values, images, paths, lists, named variables, sound, particles, computed texts and
   * the rest), the same system ids claimed, and plain values (constants, colours, texts) that
   * differ only at the document's own ids, never at a system or a named variable's. Layout and
   * paint operations may differ in any way: the state holds nothing of them.
   */
  public fun continuesInPlace(next: RcPlayerStateSeed): Boolean {
    if (next === this) return true
    if (document.header != next.document.header) return false
    if (claimedSystemIds != next.claimedSystemIds) return false
    if (structure != next.structure) return false
    val named = values.variableNames.values.mapTo(HashSet()) { it.id }
    fun ownId(id: Int): Boolean =
      id in RcFirstDocumentId until RcFirstOperatorId &&
        id !in RcSystemVariables.ALL &&
        id !in named
    val a = values
    val b = next.values
    return sameExceptOwn(a.floats, b.floats, ::ownId) &&
      sameExceptOwn(a.integers, b.integers, ::ownId) &&
      sameExceptOwn(a.colors, b.colors, ::ownId) &&
      sameExceptOwn(a.baseTexts, b.baseTexts, ::ownId) &&
      sameExceptOwn(a.booleans, b.booleans, ::ownId) &&
      sameExceptOwn(a.longs, b.longs, ::ownId)
  }

  internal fun copyInto(target: RcSeedValues) {
    target.floats.putAll(values.floats)
    target.integers.putAll(values.integers)
    target.colors.putAll(values.colors)
    target.baseTexts.putAll(values.baseTexts)
    target.booleans.putAll(values.booleans)
    target.longs.putAll(values.longs)
    target.basePaths.putAll(values.basePaths)
    target.matrices.putAll(values.matrices)
    target.idLists.putAll(values.idLists)
    target.floatLists.putAll(values.floatLists)
    target.idMaps.putAll(values.idMaps)
    target.bitmaps.putAll(values.bitmaps)
    target.variableNames.putAll(values.variableNames)
  }
}

/** The maps a state's declarations fill: its own, or a seed's to copy from. */
internal class RcSeedValues(
  val floats: MutableMap<Int, Float> = mutableMapOf(),
  val integers: MutableMap<Int, Int> = mutableMapOf(),
  val colors: MutableMap<Int, Int> = mutableMapOf(),
  val baseTexts: MutableMap<Int, String> = mutableMapOf(),
  val booleans: MutableMap<Int, Boolean> = mutableMapOf(),
  val longs: MutableMap<Int, Long> = mutableMapOf(),
  val basePaths: MutableMap<Int, RcPathData> = mutableMapOf(),
  val matrices: MutableMap<Int, RcMatrixConstant> = mutableMapOf(),
  val idLists: MutableMap<Int, RcIdList> = mutableMapOf(),
  val floatLists: MutableMap<Int, RcFloatList> = mutableMapOf(),
  val idMaps: MutableMap<Int, RcIdMap> = mutableMapOf(),
  val bitmaps: MutableMap<Int, RcBitmapData> = mutableMapOf(),
  val variableNames: MutableMap<String, RcNamedVariable> = mutableMapOf(),
) {
  /**
   * Applies [document]'s declarations in order, as a new state does. A float publishes both numeric
   * views, and an integer does too unless the id already holds that integer, as
   * [RcPlayerState.setInteger] does.
   */
  fun load(document: RcDocument) {
    for (operation in document.operations) {
      when (operation) {
        is RcFloatConstant -> {
          val value = operation.value.value
          floats[operation.id] = value
          integers[operation.id] = value.toInt()
        }
        is RcColorConstant -> colors[operation.id] = operation.argb
        is RcTextData -> baseTexts[operation.id] = operation.text
        is RcIntegerConstant ->
          if (integers[operation.id] != operation.value) {
            integers[operation.id] = operation.value
            floats[operation.id] = operation.value.toFloat()
          }
        is RcBooleanConstant -> booleans[operation.id] = operation.value
        is RcLongConstant -> longs[operation.id] = operation.value
        is RcPathData -> basePaths[operation.id] = operation
        is RcMatrixConstant -> matrices[operation.id] = operation
        is RcIdList -> idLists[operation.id] = operation
        is RcFloatList -> floatLists[operation.id] = operation
        is RcIdMap -> idMaps[operation.id] = operation
        is RcBitmapData -> bitmaps[operation.imageId] = operation
        is RcNamedVariable -> variableNames[operation.name] = operation
        else -> Unit
      }
    }
  }
}

/** Whether [a] and [b] differ only at ids [own] accepts. */
private fun <V> sameExceptOwn(a: Map<Int, V>, b: Map<Int, V>, own: (Int) -> Boolean): Boolean {
  for ((id, value) in a) if (b[id] != value && !own(id)) return false
  for (id in b.keys) if (id !in a && !own(id)) return false
  return true
}

/**
 * Whether a state indexes [operation] beyond the plain values it loads: everything [RcPlayerState]
 * and [RcPlayerStateSeed] read from a document's operations other than the constants, colours and
 * texts [RcSeedValues] loads as values. A theme and every computed text is here, because where a
 * text is computed depends on the theme around it.
 */
internal fun rcIndexedByState(operation: RcOperation): Boolean =
  when (operation) {
    is RcFloatConstant,
    is RcIntegerConstant,
    is RcColorConstant,
    is RcTextData,
    is RcBooleanConstant,
    is RcLongConstant -> false
    is RcFloatExpression,
    is RcIntegerExpression,
    is RcComponentValue,
    is RcBinaryData,
    is RcMapRcDocVariables,
    is RcRootContentBehavior,
    is RcRootContentDescription,
    is RcClickArea,
    is RcDynamicFloatList,
    is RcTouchExpression,
    is RcParticleDefine,
    is RcSoundData,
    is RcSoundExpression,
    is RcAddMesh2D,
    is RcPathData,
    is RcMatrixConstant,
    is RcIdList,
    is RcFloatList,
    is RcIdMap,
    is RcBitmapData,
    is RcNamedVariable,
    is RcTheme,
    is RcTextMerge,
    is RcTextSubtext,
    is RcTextTransform,
    is RcTextFromFloat,
    is RcTextLookup,
    is RcTextLookupInt,
    is RcDataMapLookup -> true
    else -> false
  }

/** [document]'s `ComponentValue`s by the component they read. */
internal fun rcComponentValuesOf(document: RcDocument): Map<Int, List<RcComponentValue>> =
  document.operations.filterIsInstance<RcComponentValue>().distinct().groupBy { it.componentId }

/** [document]'s `BinaryData` blobs by id (last declaration wins, matching AndroidX `putObject`). */
internal fun rcBinaryDataOf(document: RcDocument): Map<Int, RcBinaryData> =
  document.operations.filterIsInstance<RcBinaryData>().associateBy { it.id }

/** [document]'s `MapRcDocVariables` mappings grouped by target `RcDocLayout` component id. */
internal fun rcDocVariableMappingsOf(document: RcDocument): Map<Int, List<RcMapRcDocVariables>> =
  document.operations.filterIsInstance<RcMapRcDocVariables>().distinct().groupBy { it.docId }

/** The system ids [document]'s own declarations claim; see `RcPlayerState.claimedSystemIds`. */
internal fun rcClaimedSystemIdsOf(document: RcDocument): Set<Int> = buildSet {
  document.operations.forEach { operation ->
    when (operation) {
      is RcFloatConstant -> add(operation.id)
      is RcIntegerConstant -> add(operation.id)
      is RcTouchExpression -> add(operation.id)
      is RcComponentValue -> add(operation.valueId)
      else -> Unit
    }
  }
}
  .intersect(RcSystemVariables.ALL)
