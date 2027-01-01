package ee.schimke.composeai.rcdata

/** A structured value could not be read, or does not have the shape its format requires. */
public class RcDataException(message: String, cause: Throwable? = null) :
  IllegalArgumentException(message, cause)

/** A kind of structured value a document can name: [RcJson], [RcProtobuf], [RcXml] or a host's. */
@ExperimentalRcStructuredData
public interface RcDataFormat {
  /** What a document's `DataSource` calls it. */
  public val id: String

  /** Reads a whole value; throws [RcDataException] for one that is damaged. */
  public fun parse(bytes: ByteArray): RcDataNode
}

/**
 * A structured value, or a part of one, that the document treats as opaque: it only follows steps,
 * reads scalars and lists elements.
 *
 * Immutable. A write makes a new value that shares every part it did not touch, so [get] and [set]
 * over one path are the two halves of a lens: what was set is what is then read, setting what is
 * already there changes nothing a reader can see, and nothing beside the path moves (a field this
 * document knows nothing of is kept, protobuf's unknown fields included).
 */
@ExperimentalRcStructuredData
public interface RcDataNode {
  /** The part at [step], or null when it is missing. */
  public fun child(step: RcDataStep): RcDataNode?

  /** A list's elements in order; a value that is not a list has none. */
  public val elements: List<RcDataNode>

  /** This part read as [type], or null when it is missing or is not one. */
  public fun scalar(type: RcDataType): RcDataScalar?

  /** This value with [value] where this part's scalar was; null when it cannot hold one. */
  public fun withScalar(value: RcDataScalar): RcDataNode?

  /** This value with [child] at [step]; null when it has no place for it. */
  public fun withChild(step: RcDataStep, child: RcDataNode): RcDataNode?

  /** What a write through the missing part at [step] starts from; null when none can be made. */
  public fun absent(step: RcDataStep): RcDataNode?

  /** This value, or this part alone, in its own format. */
  public fun encode(): ByteArray

  /**
   * What [encode] gave of a part like this one, as such a part again; null when this can't hold
   * one, or the format doesn't tell what the bytes are. Throws [RcDataException] for damaged
   * [bytes].
   */
  public fun decode(bytes: ByteArray): RcDataNode? = null

  /** [decode], for what [encode] gave of one element of this list. */
  public fun decodeElement(bytes: ByteArray): RcDataNode? = decode(bytes)

  /**
   * This list with [elements], each one of its own or from [decodeElement]; null when it is no
   * list.
   */
  public fun withElements(elements: List<RcDataNode>): RcDataNode? = null
}

/** The part at [path], or null when a step of it is missing. */
@ExperimentalRcStructuredData
public fun RcDataNode.get(path: List<RcDataStep>): RcDataNode? =
  path.fold(this as RcDataNode?) { node, step -> node?.child(step) }

/** The part at [path] read as [type], counts and presence included; null when it is missing. */
@ExperimentalRcStructuredData
public fun RcDataNode.read(path: List<RcDataStep>, type: RcDataType): RcDataScalar? {
  val part = get(path)
  return when (type) {
    RcDataType.Count -> RcDataScalar.Integer(part?.elements?.size ?: 0)
    RcDataType.Presence -> RcDataScalar.Integer(if (part != null) 1 else 0)
    else -> part?.scalar(type)
  }
}

/**
 * This value with [value] at [path], adding fields that were missing; null when the path names a
 * list element that is not there, or a place that cannot hold a scalar.
 */
@ExperimentalRcStructuredData
public fun RcDataNode.set(path: List<RcDataStep>, value: RcDataScalar): RcDataNode? {
  if (path.isEmpty()) return if (scalar(value.type) == value) this else withScalar(value)
  val step = path.first()
  val part = child(step) ?: absent(step) ?: return null
  return part.set(path.subList(1, path.size), value)?.let { withChild(step, it) }
}

/** The position of the element an [RcDataStep.Index] or [RcDataStep.Key] names, or -1. */
internal fun List<RcDataNode>.positionOf(step: RcDataStep): Int =
  when (step) {
    is RcDataStep.Index -> if (step.index in indices) step.index else -1
    is RcDataStep.Key -> indexOfFirst { it.keyAt(step.by) == step.value }
    else -> -1
  }

internal fun RcDataNode.keyAt(step: RcDataStep): String? =
  (child(step)?.scalar(RcDataType.Text) as? RcDataScalar.Text)?.value

/** [text] as [type], the way JSON's and XML's numbers and booleans are written. */
internal fun textScalar(text: String, type: RcDataType): RcDataScalar? =
  when (type) {
    RcDataType.Text -> RcDataScalar.Text(text)
    RcDataType.Integer -> text.toIntOrNull()?.let(RcDataScalar::Integer)
    RcDataType.Float -> text.toFloatOrNull()?.let(RcDataScalar::Float)
    RcDataType.Boolean ->
      when (text) {
        "true",
        "1" -> RcDataScalar.Boolean(true)
        "false",
        "0" -> RcDataScalar.Boolean(false)
        else -> null
      }
    RcDataType.Count,
    RcDataType.Presence -> null
  }

internal val RcDataScalar.type: RcDataType
  get() =
    when (this) {
      is RcDataScalar.Text -> RcDataType.Text
      is RcDataScalar.Integer -> RcDataType.Integer
      is RcDataScalar.Float -> RcDataType.Float
      is RcDataScalar.Boolean -> RcDataType.Boolean
    }

internal fun RcDataScalar.asText(): String =
  when (this) {
    is RcDataScalar.Text -> value
    is RcDataScalar.Integer -> value.toString()
    is RcDataScalar.Float -> value.toString()
    is RcDataScalar.Boolean -> value.toString()
  }
