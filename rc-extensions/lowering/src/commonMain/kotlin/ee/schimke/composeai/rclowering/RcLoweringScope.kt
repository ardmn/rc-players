package ee.schimke.composeai.rclowering

import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcCollapsibleColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcCollapsibleRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcComponentStart
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcFitBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatList
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcFlowLayout
import ee.schimke.composeai.rcplayer.protocol.RcIdList
import ee.schimke.composeai.rcplayer.protocol.RcImageLayout
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcLongConstant
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcStateLayout
import ee.schimke.composeai.rcplayer.protocol.RcSystemVariables
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextLookupInt
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcplayer.protocol.RcWireIdField
import ee.schimke.composeai.rcplayer.protocol.RcWireScanSink
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter
import ee.schimke.composeai.rcplayer.protocol.startsContainer

/**
 * Where an [RcExtensionLowering] writes. [emit] puts an operation where the extension's was;
 * constants ([text], [texts], [numbers], [long]) go ahead of the whole document, each once however
 * many operations need it.
 */
public class RcLoweringScope
internal constructor(
  /** The document as it was, but with the body of each macro as the operations after it. */
  public val document: RcDocument,
  extensions: RcWireExtensions,
) {
  private val usage = RcIdUsage(document, extensions)
  private val constants = ArrayList<RcOperation>()
  private val body = ArrayList<RcOperation>()
  private val shared = HashMap<Any, Int>()
  private val notes = LinkedHashSet<RcLoweringNote>()
  private var name = ""
  private var nextId = ID_LIMIT - 1
  private var operationsLeft = MAX_OPERATIONS
  private var nextArray = LAST_ARRAY_ID

  /** Where in [document] the operation being lowered is. */
  public var index: Int = 0
    private set

  internal fun begin(index: Int, name: String) {
    this.index = index
    this.name = name
  }

  internal fun operations(): List<RcOperation> = constants + body

  internal fun notes(): List<RcLoweringNote> = notes.toList()

  /** Says that the player will show the operation being lowered differently. */
  public fun note(change: RcLoweringNote.Change, message: String) {
    notes += RcLoweringNote(name, change, message)
  }

  /** Writes [operation] where the extension's operation was. */
  public fun emit(operation: RcOperation) {
    body += operation
  }

  /** Writes [operation] ahead of the document, for a constant with an id of its own. */
  public fun declare(operation: RcOperation) {
    constants += operation
  }

  /**
   * An id for a value, a text, a path or a picture. AndroidX's player drops what is set by an id of
   * [ID_LIMIT] or more, and says nothing.
   */
  public fun newId(): Int {
    while (nextId in usage.used) nextId--
    require(nextId >= FIRST_ID) { "The document has no ids left for what it is lowered to" }
    return nextId--
  }

  /** An id for a list, which has to be one of those an expression takes for a list. */
  public fun newArrayId(): Int {
    while (nextArray in usage.used) nextArray--
    return nextArray--
  }

  /** The id of the constant text [value]. */
  public fun text(value: String): Int =
    shared.getOrPut(value) { newId().also { declare(RcTextData(it, value)) } }

  /** The id of a list of the constant texts [values]. */
  public fun texts(values: List<String>): Int {
    val ids = values.map(::text)
    return shared.getOrPut("texts" to ids) { newArrayId().also { declare(RcIdList(it, ids)) } }
  }

  /** The id of a list of [values]. */
  public fun numbers(values: List<Float>): Int =
    shared.getOrPut("numbers" to values) {
      newArrayId().also { declare(RcFloatList(it, values.map(RcFloatWord::literal))) }
    }

  /** The id of the constant long [value]. */
  public fun long(value: Long): Int =
    shared.getOrPut(value) { newId().also { declare(RcLongConstant(it, value)) } }

  /** Writes the integer [id], which the app may set by [name] and is [initial] until it does. */
  public fun emitNamedInt(id: Int, name: String, initial: Int) {
    val first = named(name, RcNamedVariable.INT_TYPE, id) { RcIntegerConstant(id, initial) }
    if (first != id) emitInt(id, RcInt.Variable(first))
  }

  /** As [emitNamedInt], for a float. */
  public fun emitNamedFloat(id: Int, name: String, initial: Float) {
    val constant = RcFloatConstant(id, RcFloatWord.literal(initial))
    val first = named(name, RcNamedVariable.FLOAT_TYPE, id) { constant }
    if (first != id) emitFloat(id, listOf(RcFloats.value(first)))
  }

  /** As [emitNamedInt], for a text that is empty until the app sets it. */
  public fun emitNamedText(id: Int, name: String) {
    val first = named(name, RcNamedVariable.STRING_TYPE, id) { RcTextData(id, "") }
    if (first != id) emitText(id, listOf(RcText.Id(first)))
  }

  /** The id of a picture that the app may set by [name], with nothing to see until it does. */
  public fun namedPicture(name: String): Int {
    val key = RcNamedVariable.IMAGE_TYPE to name
    return shared[key]
      ?: newId().also { id ->
        named(name, RcNamedVariable.IMAGE_TYPE, id) {
          RcBitmapData(
            id,
            1,
            1,
            RcBitmapData.TYPE_PNG_8888,
            RcBitmapData.ENCODING_INLINE,
            NO_PICTURE,
          )
        }
      }
  }

  /**
   * The id that has [name], which is [id] unless another took it before: a player knows one value
   * by a name, so any more are copies of it.
   */
  private fun named(name: String, type: Int, id: Int, initial: () -> RcOperation): Int =
    shared.getOrPut(type to name) {
      declare(initial())
      declare(RcNamedVariable(id, type, USER + name))
      id
    }

  /** Writes what [value] is, and returns it as something short enough to use more than once. */
  public fun store(value: RcInt): RcInt =
    when (value) {
      is RcInt.Constant,
      is RcInt.Variable -> value
      is RcInt.Operation -> newId().let { id -> RcInt.Variable(id).also { emitInt(id, value) } }
    }

  /** Writes the integer [id], which is [value]. */
  public fun emitInt(id: Int, value: RcInt) {
    if (value is RcInt.Constant) emit(RcIntegerConstant(id, value.value))
    else RcIntWriter(this).write(id, value)
  }

  /** Writes the float [id], worked out by [expression] in the player's reverse Polish notation. */
  public fun emitFloat(id: Int, expression: List<RcFloatWord>) {
    emit(RcFloatExpression(id, expression, animation = null))
  }

  /** Writes the text [id], which is [parts] one after the other. */
  public fun emitText(id: Int, parts: List<RcText>) {
    val joined = joined(parts)
    when {
      joined.isEmpty() -> emit(RcTextData(id, ""))
      joined.size == 1 -> {
        when (val only = joined.single()) {
          is RcText.Literal -> emit(RcTextData(id, only.text))
          is RcText.Id -> emit(RcTextMerge(id, only.id, text("")))
        }
      }
      else -> {
        val ids = joined.map { if (it is RcText.Id) it.id else text((it as RcText.Literal).text) }
        val last =
          ids.subList(1, ids.lastIndex).fold(ids.first()) { left, right ->
            newId().also { emit(RcTextMerge(it, left, right)) }
          }
        emit(RcTextMerge(id, last, ids.last()))
      }
    }
  }

  /** The one of [values] that [index] says. */
  public fun pick(values: List<String>, index: RcInt): RcText {
    if (index is RcInt.Constant) return RcText.Literal(values[index.value])
    if (values.distinct().size == 1) return RcText.Literal(values.first())
    val at = store(index) as RcInt.Variable
    val id = newId()
    emit(RcTextLookupInt(id, texts(values), at.id))
    return RcText.Id(id)
  }

  /** The text [id] always is, or null when it isn't always the same. */
  public fun constantText(id: Int): String? = (usage.constant(id) as? RcTextData)?.text

  /** The integer [id] always is, or null when it isn't always the same. */
  public fun constantInteger(id: Int): Int? = (usage.constant(id) as? RcIntegerConstant)?.value

  /** The long [id] always is, or null when it isn't always the same. */
  public fun constantLong(id: Int): Long? = (usage.constant(id) as? RcLongConstant)?.value

  /** The float [word] always is, or null when it isn't always the same. */
  public fun constantFloat(word: RcFloatWord): Float? {
    val id = word.referencedId ?: return word.value
    return when (val constant = usage.constant(id)) {
      is RcFloatConstant -> constant.value.takeUnless { it.isNaNEncoded }?.value
      is RcIntegerConstant -> constant.value.toFloat()
      else -> null
    }
  }

  /**
   * The size of the component that is drawn where the operation is, or of the document when it is
   * in none.
   */
  public fun drawnSize(): Pair<RcFloatWord, RcFloatWord> {
    val component = enclosing().firstNotNullOfOrNull { document.operations[it].sizedComponentId() }
    if (component == null) {
      if (enclosingDefinition() != null) {
        note(
          RcLoweringNote.Change.Approximate,
          "in a definition with no component around it, it has the size of the whole document",
        )
      }
      return RcFloats.value(RcSystemVariables.WINDOW_WIDTH) to
        RcFloats.value(RcSystemVariables.WINDOW_HEIGHT)
    }
    val (width, height) = newId() to newId()
    emit(RcComponentValue(RcComponentValue.WIDTH, component, width))
    emit(RcComponentValue(RcComponentValue.HEIGHT, component, height))
    return RcFloats.value(width) to RcFloats.value(height)
  }

  /**
   * Whether the player has room to run [count] more operations each time it draws, which are then
   * taken. A player stops drawing after 20,000 in all, and the document's own need some of them.
   */
  public fun takeOperations(count: Int): Boolean {
    if (count > operationsLeft) return false
    operationsLeft -= count
    return true
  }

  /** The paint that the operation is drawn with. */
  public fun paint(): RcPaintSettings {
    val component =
      enclosing().firstOrNull {
        document.operations[it].sizedComponentId() != null
      }
    val settings = RcPaintSettings()
    val start = component ?: enclosingDefinition()?.plus(1) ?: 0
    val trail = RcPaintTrail(document.operations, settings, ::constantFloat)
    trail.follow(start, index)
    if (trail.isUncertain) {
      note(
        RcLoweringNote.Change.Approximate,
        "it has the paint that is set on a condition before it, whether that is met or not",
      )
    }
    return settings
  }

  /** Where the containers that the operation is in start, from the nearest one out. */
  private fun enclosing(): Sequence<Int> = sequence {
    var closed = 0
    for (at in index - 1 downTo 0) {
      val operation = document.operations[at]
      if (operation.opcode == RcOpcodes.CONTAINER_END) closed++
      else if (operation.startsContainer || operation.opensMacro) {
        if (closed > 0) closed--
        // What a definition is in isn't what it is used in.
        else if (operation.opensDefinition) return@sequence else yield(at)
      }
    }
  }

  /** Where the definition that the operation is in starts, or null when it is in none. */
  private fun enclosingDefinition(): Int? {
    var open = 0
    for (at in index - 1 downTo 0) {
      val operation = document.operations[at]
      if (operation.opcode == RcOpcodes.CONTAINER_END) open--
      else if (operation.startsContainer || operation.opensMacro) {
        if (open < 0) open++ else if (operation.opensDefinition) return at
      }
    }
    return null
  }

  /** What the document says the text [id] is to begin with. */
  public fun initialText(id: Int): String? =
    document.operations.firstNotNullOfOrNull { (it as? RcTextData)?.takeIf { it.id == id }?.text }

  private companion object {
    /** The names that an app sets values by all start with it. */
    const val USER = "USER:"

    /** A PNG of one clear pixel. */
    val NO_PICTURE =
      ("89504e470d0a1a0a0000000d49484452000000010000000108060000001f15c4890000000b4944415478da63" +
          "6000020000050001e9fadcd80000000049454e44ae426082")
        .hexToByteArray()

    const val ID_LIMIT = 10_000

    /** Half of what a player runs before it stops. */
    const val MAX_OPERATIONS = 10_000

    /** Those below it are the player's own. */
    const val FIRST_ID = 42
    const val LAST_ARRAY_ID = 0x2FFFFF
  }
}

/** The id that [RcComponentValue] knows a component by that has a size of its own. */
private fun RcOperation.sizedComponentId(): Int? =
  when (this) {
    is RcCanvasLayout -> componentId
    is RcBoxLayout -> componentId
    is RcColumnLayout -> componentId
    is RcRowLayout -> componentId
    is RcFlowLayout -> componentId
    is RcFitBoxLayout -> componentId
    is RcStateLayout -> componentId
    is RcCollapsibleColumnLayout -> componentId
    is RcCollapsibleRowLayout -> componentId
    is RcImageLayout -> componentId
    is RcTextLayout -> componentId
    is RcCoreText -> componentId.takeUnless { it == -1 }
    is RcComponentStart -> componentId
    else -> null
  }

/** Part of a text: either the same always, or the text an id is. */
public sealed interface RcText {
  public data class Literal(val text: String) : RcText

  public data class Id(val id: Int) : RcText
}

/** [parts] with the literals that are next to each other in one, and no empty ones. */
private fun joined(parts: List<RcText>): List<RcText> {
  val joined = ArrayList<RcText>()
  for (part in parts) {
    val last = joined.lastOrNull()
    when {
      part is RcText.Literal && part.text.isEmpty() -> {}
      part is RcText.Literal && last is RcText.Literal ->
        joined[joined.lastIndex] = RcText.Literal(last.text + part.text)
      else -> joined += part
    }
  }
  return joined
}

/** Which ids a document uses, and which of them are constants. */
private class RcIdUsage(document: RcDocument, extensions: RcWireExtensions) {
  val used = HashSet<Int>()
  private val computed = HashSet<Int>()
  private val mentions = HashMap<Int, MutableList<RcOperation>>()

  init {
    val output = RcWireWriter()
    document.operations.forEach { RcDocumentCodec.encodeOperation(output, it, extensions) }
    val bytes = output.toByteArray()
    val ids = LinkedHashSet<Int>()
    RcDocumentCodec.scan(
      bytes,
      object : RcWireScanSink {
        override fun idField(offset: Int, kind: Int) {
          ids += RcWireIdField.read(bytes, offset, kind)
        }

        override fun operation(start: Int, end: Int, operation: RcOperation) {
          for (id in ids) mentions.getOrPut(id, ::ArrayList) += operation
          // Each that computes a value has its id first.
          if (operation.opcode in COMPUTING) computed += ids.first()
          if (operation is RcExtensionOperation) computed += operation.declaredIds
          ids.clear()
        }
      },
      extensions,
    )
    used += mentions.keys
  }

  /** The one operation that says what [id] is, unless anything else could say so too. */
  fun constant(id: Int): RcOperation? {
    if (id in computed) return null
    val all = mentions[id] ?: return null
    val declared = all.filter { declares(it, id) }
    if (declared.size != 1) return null
    return declared.single().takeIf {
      all.all { it === declared.single() || it is RcExtensionOperation || it.opcode in READERS }
    }
  }

  private fun declares(operation: RcOperation, id: Int): Boolean =
    when (operation) {
      is RcTextData -> operation.id == id
      is RcIntegerConstant -> operation.id == id
      is RcLongConstant -> operation.id == id
      is RcFloatConstant -> operation.id == id
      else -> false
    }

  private companion object {
    /** Operations that work out the value they declare, and only read the other ones they name. */
    val COMPUTING =
      setOf(
        RcOpcodes.ANIMATED_FLOAT,
        RcOpcodes.INTEGER_EXPRESSION,
        RcOpcodes.ID_LIST,
        RcOpcodes.TEXT_FROM_FLOAT,
        RcOpcodes.TEXT_LENGTH,
        RcOpcodes.TEXT_LOOKUP,
        RcOpcodes.TEXT_LOOKUP_INT,
        RcOpcodes.TEXT_MERGE,
        RcOpcodes.TEXT_SUBTEXT,
        RcOpcodes.TEXT_TRANSFORM,
      )

    /** Operations that set none of the values they name, but for their own. Any other might. */
    val READERS =
      COMPUTING +
        setOf(
          RcOpcodes.LAYOUT_TEXT,
          RcOpcodes.CORE_TEXT,
          RcOpcodes.DRAW_TEXT_ANCHOR,
          RcOpcodes.DRAW_TEXT_RUN,
          RcOpcodes.ACCESSIBILITY_SEMANTICS,
          RcOpcodes.HOST_NAMED_ACTION,
        )
  }
}
