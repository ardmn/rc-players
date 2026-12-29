@file:OptIn(ExperimentalRcStructuredData::class)

package ee.schimke.composeai.rcdata.creation

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.remember
import ee.schimke.composeai.rccreation.compose.action.RemoteAction
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.layout.RemoteExtensionContainer
import ee.schimke.composeai.rccreation.compose.layout.RemoteExtensionScope
import ee.schimke.composeai.rccreation.compose.layout.remoteExtensionAction
import ee.schimke.composeai.rccreation.compose.layout.remoteExtensionBoolean
import ee.schimke.composeai.rccreation.compose.layout.remoteExtensionFloat
import ee.schimke.composeai.rccreation.compose.layout.remoteExtensionInt
import ee.schimke.composeai.rccreation.compose.layout.remoteExtensionString
import ee.schimke.composeai.rccreation.compose.layout.remoteItemInt
import ee.schimke.composeai.rccreation.compose.state.RemoteBoolean
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteInt
import ee.schimke.composeai.rccreation.compose.state.RemoteString
import ee.schimke.composeai.rccreation.compose.state.RemoteValue
import ee.schimke.composeai.rcdata.ExperimentalRcStructuredData
import ee.schimke.composeai.rcdata.RcDataForEach
import ee.schimke.composeai.rcdata.RcDataFormat
import ee.schimke.composeai.rcdata.RcDataHostAction
import ee.schimke.composeai.rcdata.RcDataRef
import ee.schimke.composeai.rcdata.RcDataSource
import ee.schimke.composeai.rcdata.RcDataStep
import ee.schimke.composeai.rcdata.RcDataType
import ee.schimke.composeai.rcdata.RcDataValue
import ee.schimke.composeai.rcdata.RcDataWrite
import ee.schimke.composeai.rcdata.rcDataPath
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import kotlin.jvm.JvmName
import kotlin.reflect.KClass
import kotlin.reflect.KProperty
import kotlin.reflect.KProperty1

/**
 * Where a type keeps each of its properties: the step a serializer's own annotations give it, such
 * as Moshi's `@Json(name)` or protobuf's field number. It also says which property is a type's key.
 */
@ExperimentalRcStructuredData
public fun interface RcDataNames {
  public fun step(property: KProperty1<*, *>): RcDataStep

  /**
   * The property that tells elements of [type] in a list apart, for a [RemoteForEach] that is given
   * no key of its own; null when they have none. [keyedBy] sets it.
   */
  public fun key(type: KClass<*>): KProperty1<*, *>? = null

  public companion object {
    /** Each property under its own name. */
    public val PropertyNames: RcDataNames = RcDataNames { RcDataStep.Field(it.name) }
  }
}

/**
 * These names, with [key] as the key of each `E` in a list, wherever the document repeats one:
 * `MoshiNames.keyedBy(Item::sku)`.
 */
@ExperimentalRcStructuredData
public inline fun <reified E : Any> RcDataNames.keyedBy(key: KProperty1<E, *>): RcDataNames =
  keyedBy(E::class, key)

@PublishedApi
internal fun RcDataNames.keyedBy(type: KClass<*>, key: KProperty1<*, *>): RcDataNames =
  KeyedNames(this, type, key)

/** Equal when it says the same, so a document can make it as it is recorded. */
private data class KeyedNames(
  private val names: RcDataNames,
  private val type: KClass<*>,
  private val key: KProperty1<*, *>,
) : RcDataNames by names {
  override fun key(type: KClass<*>) = if (type == this.type) key else names.key(type)
}

/**
 * A part of the host's structured data, as the `T` it will hold when the document plays. While it
 * is being recorded there is no `T`: a property ([get]) is a path to follow, and a [value] is a
 * remote value that takes what is there.
 *
 * ```
 * val order = rememberDataSource<Order>("order", RcJson, names = MoshiNames)
 * RemoteText(order[Order::customer][Customer::name].value)
 * RemoteForEach(order[Order::items], key = Item::id) { item ->
 *   RemoteText(
 *     item[Item::title].value,
 *     RemoteModifier.clickable(valueChangeAction(item[Item::done], !item[Item::done].value)),
 *   )
 * }
 * ```
 */
@Stable
@ExperimentalRcStructuredData
public class RemoteData<out T : Any>
internal constructor(internal val part: RemotePart, internal val names: RcDataNames) {
  /** The part at the jq-like [path] ([rcDataPath]), for data no type describes. */
  public fun <R : Any> at(path: String): RemoteData<R> = part(rcDataPath(path))

  internal fun <R : Any> part(steps: List<RcDataStep>): RemoteData<R> =
    RemoteData(part.at(steps), names)

  /**
   * What the part is declared under, for a field of another extension's operation that reads it.
   */
  public val partId: RemoteInt
    get() = part.id

  /** Whether the part is there. */
  public val exists: RemoteBoolean
    get() = boolean(RcDataType.Presence)

  internal fun boolean(type: RcDataType): RemoteBoolean =
    part.value(type, "false") { remoteExtensionBoolean(it) }

  internal fun int(type: RcDataType): RemoteInt = part.value(type, "0") { remoteExtensionInt(it) }

  internal fun float(): RemoteFloat = part.value(RcDataType.Float, "0") { remoteExtensionFloat(it) }

  /** The part as text whatever its type, or [fallback]: a number too big for an [Int], say. */
  public fun asText(fallback: String = ""): RemoteString =
    part.value(RcDataType.Text, fallback) { remoteExtensionString(it) }

  override fun equals(other: Any?): Boolean =
    other is RemoteData<*> && part === other.part && names == other.names

  override fun hashCode(): Int = part.hashCode()
}

/**
 * A part of the data as the document has it: [id] is what the operation that declares the part
 * declares. Each is declared once, by the first thing that reads it, so the parts and values read
 * of one are kept here. [steps] lead to it from [base], a source or a loop's item (itself, for one
 * of those).
 */
internal class RemotePart(
  val id: RemoteInt,
  /** Shared by all the parts of a source, those of its loops' items too. */
  val changes: PendingChanges,
  base: RemotePart? = null,
  private val steps: List<RcDataStep> = emptyList(),
) {
  private val base = base ?: this
  private val parts = HashMap<List<RcDataStep>, RemotePart>()
  private val values = HashMap<Pair<RcDataType, String>, RemoteValue<*>>()

  fun at(more: List<RcDataStep>): RemotePart {
    if (more.isEmpty()) return this
    val from = base
    val path = steps + more
    return from.parts.getOrPut(path) {
      RemotePart(remoteExtensionInt { RcDataRef(it, id(from.id), path) }, changes, from, path)
    }
  }

  /** The steps from [other] to this, a part of it or itself; null for one that is not in it. */
  fun within(other: RemotePart): List<RcDataStep>? =
    if (base === other.base && steps.take(other.steps.size) == other.steps)
      steps.drop(other.steps.size)
    else null

  /** What is there as [type], or what an action that is being recorded assigned to it. */
  @Suppress("UNCHECKED_CAST")
  fun <V : RemoteValue<*>> value(
    type: RcDataType,
    fallback: String,
    create: (RemoteExtensionScope.(id: Int) -> RcExtensionOperation) -> V,
  ): V = changes.of(this, type) as V? ?: changes.origin(this).read(type, fallback, create)

  @Suppress("UNCHECKED_CAST")
  private fun <V : RemoteValue<*>> read(
    type: RcDataType,
    fallback: String,
    create: (RemoteExtensionScope.(id: Int) -> RcExtensionOperation) -> V,
  ): V =
    values.getOrPut(type to fallback) { create { RcDataValue(it, id(id), type, fallback) } } as V
}

private val NoData = byteArrayOf()

/**
 * The structured value the host supplies under [name], in [format], as the `T` it holds. [names]
 * says where `T` and the types in it keep their properties. [initial] is what the document shows
 * until the host supplies a value.
 *
 * It writes the operations of [ee.schimke.composeai.rcdata.RcStructuredData], so the document's
 * profile has to allow a vendor's (`profile.withVendorExtensions()`). A source that nothing reads
 * is not in the document.
 */
@Composable
@ExperimentalRcStructuredData
public fun <T : Any> rememberDataSource(
  name: String,
  format: RcDataFormat,
  names: RcDataNames = RcDataNames.PropertyNames,
  initial: ByteArray = NoData,
): RemoteData<T> =
  // A source as a key compares the bytes it starts with.
  remember(format, names, RcDataSource(0, name, format.id, initial)) {
    val source = remoteExtensionInt { RcDataSource(it, name, format.id, initial) }
    RemoteData(RemotePart(source, PendingChanges()), names)
  }

/** The part [property] is. */
@ExperimentalRcStructuredData
public operator fun <T : Any, R : Any> RemoteData<T>.get(
  property: KProperty1<T, R?>,
): RemoteData<R> = part(listOf(names.step(property)))

/**
 * What this property is, under a name of its own. A string, a number or a boolean is its value:
 * ```
 * var RemoteData<Talk>.votes by Talk::votes   // talk.votes is talk[Talk::votes].value
 * val RemoteData<Talk>.speaker by Talk::speaker // talk.speaker is talk[Talk::speaker]
 * ```
 *
 * A `var` can be assigned in an action that takes changes, such as an `optimisticUpdate`; anywhere
 * else that fails as the document is recorded.
 */
@ExperimentalRcStructuredData
public operator fun <T : Any, R : Any> KProperty1<T, R?>.getValue(
  data: RemoteData<T>,
  property: KProperty<*>,
): RemoteData<R> = data[this]

@ExperimentalRcStructuredData
@JvmName("getTextProperty")
public operator fun <T : Any> KProperty1<T, String?>.getValue(
  data: RemoteData<T>,
  property: KProperty<*>,
): RemoteString = data[this].value

@ExperimentalRcStructuredData
@JvmName("getIntProperty")
public operator fun <T : Any> KProperty1<T, Int?>.getValue(
  data: RemoteData<T>,
  property: KProperty<*>,
): RemoteInt = data[this].value

@ExperimentalRcStructuredData
@JvmName("getBooleanProperty")
public operator fun <T : Any> KProperty1<T, Boolean?>.getValue(
  data: RemoteData<T>,
  property: KProperty<*>,
): RemoteBoolean = data[this].value

@ExperimentalRcStructuredData
@JvmName("getFloatProperty")
public operator fun <T : Any> KProperty1<T, Float?>.getValue(
  data: RemoteData<T>,
  property: KProperty<*>,
): RemoteFloat = data[this].value

@ExperimentalRcStructuredData
@JvmName("getDoubleProperty")
public operator fun <T : Any> KProperty1<T, Double?>.getValue(
  data: RemoteData<T>,
  property: KProperty<*>,
): RemoteFloat = data[this].value

@ExperimentalRcStructuredData
@JvmName("setTextProperty")
public operator fun <T : Any> KProperty1<T, String?>.setValue(
  data: RemoteData<T>,
  property: KProperty<*>,
  value: RemoteString,
) {
  data[this] = value
}

@ExperimentalRcStructuredData
@JvmName("setIntProperty")
public operator fun <T : Any> KProperty1<T, Int?>.setValue(
  data: RemoteData<T>,
  property: KProperty<*>,
  value: RemoteInt,
) {
  data[this] = value
}

@ExperimentalRcStructuredData
@JvmName("setBooleanProperty")
public operator fun <T : Any> KProperty1<T, Boolean?>.setValue(
  data: RemoteData<T>,
  property: KProperty<*>,
  value: RemoteBoolean,
) {
  data[this] = value
}

@ExperimentalRcStructuredData
@JvmName("setFloatProperty")
public operator fun <T : Any> KProperty1<T, Float?>.setValue(
  data: RemoteData<T>,
  property: KProperty<*>,
  value: RemoteFloat,
) {
  data[this] = value
}

@ExperimentalRcStructuredData
@JvmName("setDoubleProperty")
public operator fun <T : Any> KProperty1<T, Double?>.setValue(
  data: RemoteData<T>,
  property: KProperty<*>,
  value: RemoteFloat,
) {
  data[this] = value
}

@ExperimentalRcStructuredData
@JvmName("setPartProperty")
public operator fun <T : Any, R : Any> KProperty1<T, R?>.setValue(
  data: RemoteData<T>,
  property: KProperty<*>,
  value: RemoteData<R>,
) {
  data[this] = value
}

/** Changes the part [property] is, as assigning a name of its own does. */
@ExperimentalRcStructuredData
@JvmName("setText")
public operator fun <T : Any> RemoteData<T>.set(
  property: KProperty1<T, String?>,
  value: RemoteString,
) {
  change(property, RcDataType.Text, value)
}

@ExperimentalRcStructuredData
@JvmName("setInt")
public operator fun <T : Any> RemoteData<T>.set(property: KProperty1<T, Int?>, value: RemoteInt) {
  change(property, RcDataType.Integer, value)
}

@ExperimentalRcStructuredData
@JvmName("setBoolean")
public operator fun <T : Any> RemoteData<T>.set(
  property: KProperty1<T, Boolean?>,
  value: RemoteBoolean,
) {
  change(property, RcDataType.Boolean, value)
}

@ExperimentalRcStructuredData
@JvmName("setFloat")
public operator fun <T : Any> RemoteData<T>.set(
  property: KProperty1<T, Float?>,
  value: RemoteFloat,
) {
  change(property, RcDataType.Float, value)
}

@ExperimentalRcStructuredData
@JvmName("setDouble")
public operator fun <T : Any> RemoteData<T>.set(
  property: KProperty1<T, Double?>,
  value: RemoteFloat,
) {
  change(property, RcDataType.Float, value)
}

private fun <T : Any> RemoteData<T>.change(
  property: KProperty1<T, *>,
  type: RcDataType,
  value: RemoteValue<*>,
) {
  val data = part<Any>(listOf(names.step(property)))
  part.changes.add(RemoteDataChange(data, type, value))
}

/** Changes the part [property] is to all that is in [value], an object or a list. */
@ExperimentalRcStructuredData
@JvmName("setPart")
public operator fun <T : Any, R : Any> RemoteData<T>.set(
  property: KProperty1<T, R?>,
  value: RemoteData<R>,
) {
  part.changes.addWhole(this[property], value)
}

/**
 * What [recordChanges] was given for [data]: a [value] of the type [type], or with no type all that
 * is in another part, whose [RemoteData.partId] is the value.
 */
@ExperimentalRcStructuredData
public class RemoteDataChange
internal constructor(
  public val data: RemoteData<*>,
  public val type: RcDataType?,
  public val value: RemoteValue<*>,
  internal val from: RemotePart? = null,
)

/**
 * What [block] assigns to parts of this one's source, for an action that makes changes of them. In
 * [block] a part that was assigned reads as what it was assigned, as a variable does, so each is
 * here once, with its last value.
 */
@ExperimentalRcStructuredData
public fun RemoteData<*>.recordChanges(block: () -> Unit): List<RemoteDataChange> =
  part.changes.record(block)

/** What an action being recorded has assigned to a source's parts, if one is. */
internal class PendingChanges {
  private var made: LinkedHashMap<RemotePart, RemoteDataChange>? = null

  fun of(part: RemotePart, type: RcDataType): RemoteValue<*>? =
    made?.get(part)?.takeIf { it.type == type }?.value

  /** The part that [part] was taken from when one around it was assigned, or [part] itself. */
  fun origin(part: RemotePart): RemotePart {
    val changes = made ?: return part
    for (change in changes.values.reversed()) {
      val rest = part.within(change.data.part) ?: continue
      return change.from?.at(rest) ?: continue
    }
    return part
  }

  fun add(change: RemoteDataChange) {
    recording()[change.data.part] = change
  }

  /** [to] is all that [value] is now, with what was assigned in it. */
  fun addWhole(to: RemoteData<*>, value: RemoteData<*>) {
    val changes = recording()
    if (to.part === value.part) return
    val from = value.part.changes.origin(value.part)
    val inside =
      value.part.changes.made.orEmpty().values.mapNotNull { change ->
        change.data.part.within(value.part)?.takeIf { it.isNotEmpty() }?.let { it to change }
      }
    changes.keys.removeAll { it.within(to.part) != null }
    add(RemoteDataChange(to, null, from.id, from))
    for ((rest, change) in inside) {
      add(RemoteDataChange(to.part<Any>(rest), change.type, change.value, change.from))
    }
  }

  private fun recording() =
    checkNotNull(made) {
      "Data can only be assigned in an action that changes its source, such as optimisticUpdate"
    }

  fun record(block: () -> Unit): List<RemoteDataChange> {
    val before = made
    val changes = LinkedHashMap<RemotePart, RemoteDataChange>()
    made = changes
    try {
      block()
    } finally {
      made = before
    }
    return changes.values.toList()
  }
}

/** The element at [index]. */
@ExperimentalRcStructuredData
public operator fun <E : Any> RemoteData<List<E>>.get(index: Int): RemoteData<E> =
  part(listOf(RcDataStep.Index(index)))

/** The element whose [key] is [value], wherever it is in the list. */
@ExperimentalRcStructuredData
public fun <E : Any> RemoteData<List<E>>.withKey(
  key: KProperty1<E, *>,
  value: String,
): RemoteData<E> = part(listOf(RcDataStep.Key(names.step(key), value)))

/** How many elements the list has. */
@ExperimentalRcStructuredData
public val RemoteData<List<*>>.size: RemoteInt
  get() = int(RcDataType.Count)

@ExperimentalRcStructuredData
@get:JvmName("getTextValue")
public val RemoteData<String>.value: RemoteString
  get() = asText()

@ExperimentalRcStructuredData
@get:JvmName("getIntValue")
public val RemoteData<Int>.value: RemoteInt
  get() = int(RcDataType.Integer)

@ExperimentalRcStructuredData
@get:JvmName("getBooleanValue")
public val RemoteData<Boolean>.value: RemoteBoolean
  get() = boolean(RcDataType.Boolean)

@ExperimentalRcStructuredData
@get:JvmName("getFloatValue")
public val RemoteData<Float>.value: RemoteFloat
  get() = float()

@ExperimentalRcStructuredData
@get:JvmName("getDoubleValue")
public val RemoteData<Double>.value: RemoteFloat
  get() = float()

/** Writes [value] into [data] when it runs: the document shows it, and the host is told. */
@ExperimentalRcStructuredData
@JvmName("textChangeAction")
public fun valueChangeAction(data: RemoteData<String>, value: RemoteString): RemoteAction =
  data.write(RcDataType.Text, value)

@ExperimentalRcStructuredData
@JvmName("intChangeAction")
public fun valueChangeAction(data: RemoteData<Int>, value: RemoteInt): RemoteAction =
  data.write(RcDataType.Integer, value)

@ExperimentalRcStructuredData
@JvmName("booleanChangeAction")
public fun valueChangeAction(data: RemoteData<Boolean>, value: RemoteBoolean): RemoteAction =
  data.write(RcDataType.Boolean, value)

@ExperimentalRcStructuredData
@JvmName("floatChangeAction")
public fun valueChangeAction(data: RemoteData<Float>, value: RemoteFloat): RemoteAction =
  data.write(RcDataType.Float, value)

@ExperimentalRcStructuredData
@JvmName("doubleChangeAction")
public fun valueChangeAction(data: RemoteData<Double>, value: RemoteFloat): RemoteAction =
  data.write(RcDataType.Float, value)

private fun RemoteData<*>.write(type: RcDataType, value: RemoteValue<*>): RemoteAction =
  remoteExtensionAction {
    RcDataWrite(id(part.id), type, id(value))
  }

/** Calls the host's action [name] with [data], a whole subtree of it, when it runs. */
@ExperimentalRcStructuredData
public fun hostAction(name: String, data: RemoteData<*>): RemoteAction = remoteExtensionAction {
  RcDataHostAction(name, id(data.part.id))
}

/**
 * Lays out [content] once for each element [list] has when the document plays, in the layout around
 * the call: `content` is recorded once, with a [RemoteData] that stands for the element, and its
 * position.
 *
 * An element keeps what it holds when others are added, removed or moved if it is known by a key:
 * [key], or else the one that the source's names give an `E` ([keyedBy]). Without either it is
 * known by its position, as is an element whose key is missing or is an earlier one's.
 *
 * A state that `content` makes, such as `remember { MutableRemoteBoolean(false) }`, is one for each
 * element, and one made outside it is one that every element shares.
 */
@Composable
@RemoteComposable
@ExperimentalRcStructuredData
public inline fun <reified E : Any> RemoteForEach(
  list: RemoteData<List<E>>,
  key: KProperty1<E, *>? = null,
  noinline content: @RemoteComposable @Composable (item: RemoteData<E>, index: RemoteInt) -> Unit,
) {
  IndexedForEach(list, E::class, key, content)
}

/** As the other [RemoteForEach], for [content] that does not read an element's position. */
@Composable
@RemoteComposable
@ExperimentalRcStructuredData
public inline fun <reified E : Any> RemoteForEach(
  list: RemoteData<List<E>>,
  key: KProperty1<E, *>? = null,
  noinline content: @RemoteComposable @Composable (item: RemoteData<E>) -> Unit,
) {
  ForEach(list, E::class, key, index = null, content)
}

@Composable
@RemoteComposable
@PublishedApi
internal fun <E : Any> IndexedForEach(
  list: RemoteData<List<E>>,
  type: KClass<E>,
  key: KProperty1<E, *>?,
  content: @RemoteComposable @Composable (item: RemoteData<E>, index: RemoteInt) -> Unit,
) {
  val index = remember(list) { remoteItemInt() }
  ForEach(list, type, key, index) { item -> content(item, index) }
}

@Composable
@RemoteComposable
@PublishedApi
internal fun <E : Any> ForEach(
  list: RemoteData<List<E>>,
  type: KClass<E>,
  key: KProperty1<E, *>?,
  index: RemoteInt?,
  content: @RemoteComposable @Composable (item: RemoteData<E>) -> Unit,
) {
  val item =
    remember(list) { RemoteData<E>(RemotePart(remoteItemInt(), list.part.changes), list.names) }
  val steps = listOfNotNull((key ?: list.names.key(type))?.let(list.names::step))
  RemoteExtensionContainer(
    remember(list, steps, index) {
      {
        RcDataForEach(
          declare(item.part.id),
          index?.let { declare(it) } ?: RcDataForEach.NoIndex,
          id(list.part.id),
          steps,
        )
      }
    },
  ) {
    content(item)
  }
}
