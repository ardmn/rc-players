@file:OptIn(ExperimentalRcStructuredData::class)

package ee.schimke.composeai.rcdata.creation

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.remember
import ee.schimke.composeai.rccreation.compose.action.RemoteAction
import ee.schimke.composeai.rccreation.compose.action.hostAction
import ee.schimke.composeai.rccreation.compose.capture.LocalRemoteComposeCreationState
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteBoxScope
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.componentId
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteValue
import ee.schimke.composeai.rccreation.compose.state.RemoteBoolean
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteInt
import ee.schimke.composeai.rccreation.compose.state.RemoteString
import ee.schimke.composeai.rccreation.compose.state.RemoteValue
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcdata.ExperimentalRcStructuredData
import ee.schimke.composeai.rcdata.RcDataRecorder
import ee.schimke.composeai.rcdata.RcDataStep
import ee.schimke.composeai.rcdata.RcDataType
import ee.schimke.composeai.rcdata.rcDataPath
import kotlin.jvm.JvmName
import kotlin.reflect.KProperty1

/**
 * Where a type keeps each of its properties: the step a serializer's own annotations give it, such
 * as Moshi's `@Json(name)` or protobuf's field number.
 */
@ExperimentalRcStructuredData
public fun interface RcDataNames {
  public fun step(property: KProperty1<*, *>): RcDataStep

  public companion object {
    /** Each property under its own name. */
    public val PropertyNames: RcDataNames = RcDataNames { RcDataStep.Field(it.name) }
  }
}

/**
 * A part of the host's structured data, as the `T` it will hold when the document plays. While it
 * is being recorded there is no `T`: a property ([get]) is a path to follow, and a [value] is a
 * remote value that takes what is there.
 *
 * ```
 * val order = dataSource<Order>("order", RcJson, names = MoshiNames)
 * RemoteText(order[Order::customer][Customer::name].value)
 * RemoteForEach(order[Order::items], key = Item::id) { item, _ ->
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
internal constructor(
  internal val session: RemoteDataSession,
  internal val part: RcDataRecorder.Part,
  internal val names: RcDataNames,
) {
  /** The part at the jq-like [path] ([rcDataPath]), for data no type describes. */
  public fun <R : Any> at(path: String): RemoteData<R> = part(rcDataPath(path))

  internal fun <R : Any> part(steps: List<RcDataStep>): RemoteData<R> =
    RemoteData(session, part + steps, names)

  /** Whether the part is there. */
  public val exists: RemoteBoolean
    get() =
      RemoteBoolean.createNamedRemoteBoolean(
        session.recorder.value(part, RcDataType.Presence, ""),
        false,
        RemoteValue.Domain.None,
      )

  internal fun int(type: RcDataType, fallback: Int): RemoteInt =
    RemoteInt.createNamedRemoteInt(
      session.recorder.value(part, type, fallback.toString()),
      fallback,
      RemoteValue.Domain.None,
    )

  /** The part as text whatever its type, or [fallback]: a number too big for an [Int], say. */
  public fun asText(fallback: String = ""): RemoteString =
    RemoteString.createNamedRemoteString(
      session.recorder.value(part, RcDataType.Text, fallback),
      fallback,
      RemoteValue.Domain.None,
    )

  override fun equals(other: Any?): Boolean =
    other is RemoteData<*> && session === other.session && part == other.part

  override fun hashCode(): Int = part.hashCode()
}

/** One document's recorder, and the component ids of its loops. */
internal class RemoteDataSession(val recorder: RcDataRecorder, private var nextComponentId: Int) {
  fun componentId(): Int = nextComponentId--
}

/** The part [property] is. */
@ExperimentalRcStructuredData
public operator fun <T : Any, R : Any> RemoteData<T>.get(
  property: KProperty1<T, R?>,
): RemoteData<R> = part(listOf(names.step(property)))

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
  get() = int(RcDataType.Count, 0)

@ExperimentalRcStructuredData
@get:JvmName("getTextValue")
public val RemoteData<String>.value: RemoteString
  get() = asText()

@ExperimentalRcStructuredData
@get:JvmName("getIntValue")
public val RemoteData<Int>.value: RemoteInt
  get() = int(RcDataType.Integer, 0)

@ExperimentalRcStructuredData
@get:JvmName("getBooleanValue")
public val RemoteData<Boolean>.value: RemoteBoolean
  get() =
    RemoteBoolean.createNamedRemoteBoolean(
      session.recorder.value(part, RcDataType.Boolean, "false"),
      false,
      RemoteValue.Domain.None,
    )

@ExperimentalRcStructuredData
@get:JvmName("getFloatValue")
public val RemoteData<Float>.value: RemoteFloat
  get() = float()

@ExperimentalRcStructuredData
@get:JvmName("getDoubleValue")
public val RemoteData<Double>.value: RemoteFloat
  get() = float()

private fun RemoteData<*>.float(): RemoteFloat =
  RemoteFloat.createNamedRemoteFloat(
    session.recorder.value(part, RcDataType.Float, "0"),
    0f,
    RemoteValue.Domain.None,
  )

/** Writes [value] into [data] when it runs: the document shows it, and the host is told. */
@ExperimentalRcStructuredData
@JvmName("textChangeAction")
public fun valueChangeAction(data: RemoteData<String>, value: RemoteString): RemoteAction =
  hostAction(data.write(RcDataType.Text), value)

@ExperimentalRcStructuredData
@JvmName("intChangeAction")
public fun valueChangeAction(data: RemoteData<Int>, value: RemoteInt): RemoteAction =
  hostAction(data.write(RcDataType.Integer), value)

@ExperimentalRcStructuredData
@JvmName("booleanChangeAction")
public fun valueChangeAction(data: RemoteData<Boolean>, value: RemoteBoolean): RemoteAction =
  hostAction(data.write(RcDataType.Boolean), value)

@ExperimentalRcStructuredData
@JvmName("floatChangeAction")
public fun valueChangeAction(data: RemoteData<Float>, value: RemoteFloat): RemoteAction =
  hostAction(data.write(RcDataType.Float), value)

@ExperimentalRcStructuredData
@JvmName("doubleChangeAction")
public fun valueChangeAction(data: RemoteData<Double>, value: RemoteFloat): RemoteAction =
  hostAction(data.write(RcDataType.Float), value)

private fun RemoteData<*>.write(type: RcDataType) = session.recorder.write(part, type).rs

/** Calls the host's action [name] with [data], a whole subtree of it, when it runs. */
@ExperimentalRcStructuredData
public fun hostAction(name: String, data: RemoteData<*>): RemoteAction =
  hostAction(data.session.recorder.hostAction(name, data.part).rs)

/**
 * Draws [content] once for each element [list] has when the document plays: `content` is recorded
 * once, with an [RemoteData] that stands for the element and its position. Each element is one box,
 * with [modifier], in the layout around the call.
 *
 * With a [key], an element keeps its box and what it holds when others are added, removed or moved.
 *
 * As `content` is recorded once, a state it makes with `remember` is one that every element shares.
 * [rememberItemState] makes one for each.
 */
@Composable
@RemoteComposable
@ExperimentalRcStructuredData
public fun <E : Any> RemoteForEach(
  list: RemoteData<List<E>>,
  key: KProperty1<E, *>? = null,
  modifier: RemoteModifier = RemoteModifier,
  content:
    @RemoteComposable
    @Composable
    RemoteBoxScope.(item: RemoteData<E>, index: RemoteInt) -> Unit,
) {
  val session = list.session
  val id = remember(session) { session.componentId() }
  val steps = listOfNotNull(key?.let(list.names::step))
  val item =
    remember(list, steps) {
      RemoteData<E>(session, session.recorder.loop(list.part, steps, id), list.names)
    }
  val index =
    remember(item) {
      lazy {
        RemoteInt.createNamedRemoteInt(
          session.recorder.index(item.part),
          0,
          RemoteValue.Domain.None,
        )
      }
    }
  RemoteBox(modifier.componentId(id)) { content(item, index.value) }
}

/**
 * A state of the document's own that each element of a [RemoteForEach] has one of, such as whether
 * a row is open. [item] is the loop's.
 *
 * ```
 * val open = rememberItemState(item) { MutableRemoteBoolean(false) }
 * ```
 */
@Composable
@RemoteComposable
@ExperimentalRcStructuredData
public fun <S : MutableRemoteValue<*>> rememberItemState(
  item: RemoteData<*>,
  create: () -> S,
): S {
  val document = LocalRemoteComposeCreationState.current
  return remember(item, document) {
    create().also { item.session.recorder.own(item.part, document.getId(it)) }
  }
}
