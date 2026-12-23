/*
 * Copyright 2026 The Android Open Source Project
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */
package ee.schimke.composeai.rcplayer.runtime

import androidx.compose.remote.core.CoreDocument
import androidx.compose.remote.core.Operation
import androidx.compose.remote.core.PaintContext
import androidx.compose.remote.core.RcPlatformServices
import androidx.compose.remote.core.RemoteClock
import androidx.compose.remote.core.RemoteContext
import androidx.compose.remote.core.VariableSupport
import androidx.compose.remote.core.WireBuffer
import androidx.compose.remote.core.input.MetadataUtil
import androidx.compose.remote.core.input.PointerInputEvent
import androidx.compose.remote.core.input.PointerInputRouter
import androidx.compose.remote.core.operations.FloatExpression
import androidx.compose.remote.core.operations.ShaderData
import androidx.compose.remote.core.operations.layout.ActionOperation
import androidx.compose.remote.core.operations.layout.Component
import androidx.compose.remote.core.operations.layout.Container
import androidx.compose.remote.core.operations.layout.DecoratorComponent
import androidx.compose.remote.core.operations.layout.LayoutComponent
import androidx.compose.remote.core.operations.layout.MultiClickModifierOperation2
import androidx.compose.remote.core.operations.layout.RootLayoutComponent
import androidx.compose.remote.core.operations.layout.managers.BoxLayout
import androidx.compose.remote.core.operations.layout.modifiers.EventHandlerModifierOperation
import androidx.compose.remote.core.operations.layout.modifiers.ModifierOperation
import androidx.compose.remote.core.operations.paint.PaintBundle
import androidx.compose.remote.core.operations.utilities.ArrayAccess
import androidx.compose.remote.core.operations.utilities.DataMap
import androidx.compose.remote.core.operations.utilities.StringSerializer
import androidx.compose.remote.core.serialize.MapSerializer

// lint-ok: R37 attribution. The harness is copied from AndroidX compose/remote at 6640f95471fa
// (Apache 2.0, see the notice above) so that the real PointerInputRouter can be driven from our
// tests as AndroidX's own tests drive it: `PointerInputTestUtils.kt` (pointerEvent, addChild),
// `PointerInputTestContext.kt` (context and clock) and `CountingAction.kt` (an action that records
// that it ran), all under compose/remote/remote-core/src/test/java/androidx/compose/remote/core/;
// the component set-up follows `PointerInputRouterMultiClickTest.kt:46-81`.

/** One action that ran: the component and the modifier it belongs to. */
internal data class OracleClick(val nodeKey: String, val modifierName: String)

/**
 * AndroidX's pointer router over a document built from [root]: a `BoxLayout` per node and an
 * AndroidX click operation per modifier, with the overrides of `RcAndroidxDifferenceOps.kt` and an
 * action that appends to [clicks]. Time is [moveClockTo]; a frame is [paintFrame].
 */
internal class RcAndroidxClickOracle(root: RectNode) {
  val clicks = mutableListOf<OracleClick>()
  val config: RcTapConfig
  private val clock = FakeClock()
  private val context = PointerInputTestContext(clock)
  private val router = PointerInputRouter()
  private lateinit var rootComponent: RootLayoutComponent
  private lateinit var document: CoreDocument
  private val components = HashMap<String, Component>()
  private val gesture = OracleGesture()
  private val heldPathKeys = HashMap<Int, Set<String>>()
  private val operations = HashMap<Pair<String, String>, ModifierOperation>()
  private val consumers = HashMap<String, List<ModifierOperation>>()
  private val paintContext = NoDrawPaintContext(context)
  private var nextComponentId = 1

  init {
    context.setPaintContext(paintContext)
    config =
      RcTapConfig(
        doubleTapSlop = context.doubleTapSlop,
        longPressTimeoutMillis = context.longPressTimeoutMillis,
        doubleTapTimeoutMillis = context.doubleTapTimeoutMillis,
      )
    replaceDocument(root)
  }

  /** A new document: the router sees another root, as `PointerInputRouter.java:125-129`. */
  fun replaceDocument(root: RectNode) {
    heldPathKeys.clear()
    components.clear()
    operations.clear()
    consumers.clear()
    gesture.endAll()
    val newRoot =
      RootLayoutComponent(
        0,
        root.frame.left,
        root.frame.top,
        root.frame.width,
        root.frame.height,
        null,
        0,
      )
    root.children.forEach { newRoot.addChild(context, componentOf(it, parent = root)) }
    newRoot.linkParents()
    components[root.key] = newRoot
    // Hidden after the build: a component built hidden is laid out as empty (its children too).
    root.hiddenNodes().forEach { setVisible(it.key, visible = false) }
    rootComponent = newRoot
    document =
      object : CoreDocument() {
        override fun getRootLayoutComponent(): RootLayoutComponent = newRoot
      }
  }

  /**
   * Shows or hides the component of node [key], as a layout change would: `setCurrentVisibility`
   * also tells the descendants (`Component.java:873-883`).
   */
  fun setVisible(key: String, visible: Boolean) {
    checkNotNull(components[key])
      .setCurrentVisibility(if (visible) Component.Visibility.VISIBLE else INVISIBLE)
  }

  /** The accessibility click on node [key]: `Component.onClick` with no location. */
  fun semanticClick(key: String): Boolean =
    checkNotNull(components[key]).onClick(context, document, NO_LOCATION, NO_LOCATION)

  fun moveClockTo(timeMillis: Long) {
    clock.nowMillis = timeMillis
  }

  /**
   * Routes one event of finger [pointer]; whether it reached a handler (`routeEvent`'s status).
   * AndroidX cancels one pointer at a time, so a cancel of all is one [CANCEL] per held finger.
   */
  fun route(subtype: Int, x: Float, y: Float, pointer: Int = 0): Boolean {
    if (subtype == DOWN) {
      // A repeated down of a held finger adds its path: HitPathTracker keeps both until the up.
      heldPathKeys[pointer] = heldPathKeys[pointer].orEmpty() + hitPathKeys(x, y)
    }
    val status = router.routeEvent(context, document, pointerEvent(subtype, x, y, pointer))
    if (subtype == UP) gesture.upRouted(pointer)
    if (subtype == CANCEL) gesture.end(pointer)
    if (subtype == UP || subtype == CANCEL) heldPathKeys.remove(pointer)
    return status and PointerInputRouter.POINTER_STATUS_DISPATCHED != 0
  }

  /**
   * The keys of the components AndroidX's tracker puts on the path of a down at ([x], [y]):
   * `HitPathTracker.java:168-181` and `isHit` at `:251-254`, from the root through each last drawn
   * child that holds the point.
   */
  private fun hitPathKeys(x: Float, y: Float): Set<String> {
    val keyOf = components.entries.associate { (key, component) -> component to key }
    fun isHit(component: Component) =
      !component.isGone && !component.isInvisible && component.contains(context, x, y)
    val path =
      if (!rootComponent.contains(context, x, y)) emptyList()
      else
        generateSequence<Component>(rootComponent) { component ->
            val children =
              if (component is LayoutComponent) component.getPaintOrderChildren(context)
              else component.mList.filterIsInstance<Component>()
            children.lastOrNull(::isHit)
          }
          .toList()
    return path.mapNotNull { keyOf[it] }.toSet()
  }

  /**
   * Adds [modifier] to the list of node [nodeKey] so that it is the [index]th click modifier. A
   * modifier added in a press has had no down.
   */
  fun insertModifier(nodeKey: String, index: Int, modifier: RectModifier) {
    val component = checkNotNull(components[nodeKey])
    val list = (component as LayoutComponent).componentModifiers
    val operation = operationOf(component, nodeKey, modifier)
    // A DOUBLE inserted on a held finger's path joins that path's gesture, with no down seen.
    if (operation is DoubleTapOnHeldPath) {
      heldPathKeys.filterValues { nodeKey in it }.keys.forEach { gesture.join(operation, it) }
    }
    list.add(operation)
    list.modifiersList.remove(operation)
    val clickOperations = list.modifiersList.filter { it in operations.values }
    val after =
      clickOperations.getOrNull(index - 1)?.let { list.modifiersList.indexOf(it) + 1 } ?: 0
    list.modifiersList.add(after, operation)
    (operation as DecoratorComponent).layout(context, component, component.width, component.height)
  }

  /**
   * Removes the modifier named [name] from the list of node [nodeKey]; it is gone with its press.
   */
  fun removeModifier(nodeKey: String, name: String) {
    val component = checkNotNull(components[nodeKey]) as LayoutComponent
    val operation = checkNotNull(operations.remove(nodeKey to name))
    component.componentModifiers.modifiersList.remove(operation)
  }

  /**
   * The number of click modifiers listed before the consumer of node [nodeKey], or null when it has
   * none: what ours calls `consumerPosition`.
   */
  fun consumerPosition(nodeKey: String): Int? {
    val consumer = consumers[nodeKey]?.first() ?: return null
    val list = (components.getValue(nodeKey) as LayoutComponent).componentModifiers.modifiersList
    return list.take(list.indexOf(consumer)).count { it !in consumers.getValue(nodeKey) }
  }

  /** Paints one frame at the clock's time: AndroidX checks a pending long press only there. */
  fun paintFrame() {
    rootComponent.paint(paintContext)
  }

  private fun componentOf(node: RectNode, parent: RectNode): Component {
    val box =
      BoxLayout(
        null,
        nextComponentId++,
        0,
        node.frame.left - parent.frame.left,
        node.frame.top - parent.frame.top,
        node.frame.width,
        node.frame.height,
        0,
        0,
      )
    val consumerAt = node.consumerPosition
    node.modifiers.forEachIndexed { index, modifier ->
      if (consumerAt == index) box.addConsumer(node.key)
      box.mList.add(operationOf(box, node.key, modifier) as Operation)
    }
    if (consumerAt != null && consumerAt >= node.modifiers.size) box.addConsumer(node.key)
    node.children.forEach { box.addChild(context, componentOf(it, parent = node)) }
    components[node.key] = box
    return box
  }

  /** The operation of [modifier], with an action that records its click. */
  private fun operationOf(
    component: Component,
    nodeKey: String,
    modifier: RectModifier,
  ): ModifierOperation {
    val operation: ModifierOperation =
      when (modifier.type) {
        RcClickActionType.CLICK -> ClickThatSkipsAHiddenComponent(component)
        RcClickActionType.SINGLE -> MultiClickModifierOperation2(CLICK_TYPE_SINGLE)
        RcClickActionType.LONG -> LongPressThatEndsTheGesture(gesture)
        RcClickActionType.DOUBLE -> DoubleTapOnHeldPath(gesture)
      }
    val onRun: () -> Unit = {
      if (operation is LongPressThatEndsTheGesture) operation.markFired()
    }
    (operation as Container)
      .list
      .add(RecordingAction(OracleClick(nodeKey, modifier.name), clicks, onRun))
    operations[nodeKey to modifier.name] = operation
    return operation
  }

  /**
   * A handler that consumes the main pass's down, up and move, as `ClickModifierOperationTest.kt:
   * 394-560` builds with `EventHandlerModifierOperation`.
   */
  private fun Component.addConsumer(nodeKey: String) {
    val handlers =
      listOf(
          PointerInputRouter.POINTER_SUBTYPE_DOWN,
          PointerInputRouter.POINTER_SUBTYPE_UP,
          PointerInputRouter.POINTER_SUBTYPE_MOVE,
        )
        .map { consumerOf(it) }
    consumers[nodeKey] = handlers
    mList.addAll(handlers)
  }

  private fun consumerOf(subtype: Int) =
    EventHandlerModifierOperation(
      PointerInputRouter.EVENT_TYPE_POINTER,
      MetadataUtil.pack(
        PointerInputRouter.POINTER_PASS_MAIN,
        subtype,
        PointerInputRouter.POINTER_STATUS_NOT_CONSUMED,
      ),
      PointerInputRouter.POINTER_STATUS_CONSUMED,
      null,
      null,
    )

  private fun RectNode.hiddenNodes(): List<RectNode> =
    listOfNotNull(takeUnless { it.visible }) + children.flatMap { it.hiddenNodes() }

  /** `inflate` forgets the parents of components added before it; `isVisible` follows them. */
  private fun Component.linkParents() {
    mList.filterIsInstance<Component>().forEach {
      it.setParent(this)
      it.linkParents()
    }
  }

  /** Adds [child] and gets it ready for pointer input (`PointerInputTestUtils.kt:62-76`). */
  private fun Component.addChild(context: RemoteContext, child: Component) {
    val x = child.x
    val y = child.y
    val width = child.width
    val height = child.height
    child.inflate()
    child.x = x
    child.y = y
    child.width = width
    child.height = height
    if (child is LayoutComponent) {
      child.componentModifiers.layout(context, child, width, height)
    }
    mList.add(child)
  }

  private fun pointerEvent(subtype: Int, x: Float, y: Float, pointer: Int): PointerInputEvent =
    PointerInputEvent.obtain().apply {
      setPass(PointerInputRouter.POINTER_PASS_DISPATCH)
      setSubtype(subtype)
      data[0] = pointer.toFloat()
      data[1] = x
      data[2] = y
    }

  companion object {
    const val DOWN = PointerInputRouter.POINTER_SUBTYPE_DOWN
    const val MOVE = PointerInputRouter.POINTER_SUBTYPE_MOVE
    const val UP = PointerInputRouter.POINTER_SUBTYPE_UP
    const val CANCEL = PointerInputRouter.POINTER_SUBTYPE_CANCEL
    private const val CLICK_TYPE_SINGLE = MultiClickModifierOperation2.CLICK_TYPE_SINGLE
    private val INVISIBLE = Component.Visibility.INVISIBLE

    /**
     * `Component.onClick` takes (-1, -1) for a click without a location
     * (`Component.java:1612-1613`).
     */
    private const val NO_LOCATION = -1f
  }
}

/** An [ActionOperation] that records that it ran (`CountingAction.kt`) and tells [onRun]. */
private class RecordingAction(
  private val click: OracleClick,
  private val log: MutableList<OracleClick>,
  private val onRun: () -> Unit,
) : Operation(), ActionOperation {
  override fun runAction(context: RemoteContext, document: CoreDocument) {
    log += click
    onRun()
  }

  override fun serializeToString(indent: Int, serializer: StringSerializer) {}

  override fun serialize(serializer: MapSerializer) {}

  override fun write(buffer: WireBuffer) {}

  override fun apply(context: RemoteContext) {}

  override fun deepToString(indent: String): String = "RecordingAction"
}

private const val NANOS_PER_MILLI = 1_000_000L

/** A clock that moves only when told (`PointerInputTestContext.kt`). */
// lint-ok: R13 the start time of AndroidX's FakeClock
internal class FakeClock(var nowMillis: Long = 1_000_000L) : RemoteClock {
  override fun millis(): Long = nowMillis

  override fun nanoTime(): Long = nowMillis * NANOS_PER_MILLI

  override fun getZoneId(): String = RemoteClock.SYSTEM.zoneId

  override fun snapshot(millis: Long?): RemoteClock.TimeSnapshot =
    RemoteClock.SYSTEM.snapshot(millis ?: nowMillis)
}

/**
 * The smallest [RemoteContext] that routes pointer input (`PointerInputTestContext.kt`); a host
 * action goes to [onHostAction], as `ComposeRemoteContext.runAction` sends it to the document.
 */
internal class PointerInputTestContext(
  clock: RemoteClock,
  private val onHostAction: (id: Int, metadata: String) -> Unit = { _, _ -> },
) : RemoteContext(clock) {
  private val floats = HashMap<Int, Float>()

  override fun loadFloat(id: Int, value: Float) {
    floats[id] = value
  }

  override fun overrideFloat(id: Int, value: Float) {
    floats[id] = value
  }

  override fun getFloat(id: Int): Float = floats[id] ?: 0f

  override fun needsRepaint() {}

  override fun loadPathData(instanceId: Int, winding: Int, floatPath: FloatArray) {}

  override fun getPathData(instanceId: Int): FloatArray? = null

  override fun loadVariableName(varName: String, varId: Int, varType: Int) {}

  override fun loadColor(id: Int, color: Int) {}

  override fun setNamedColorOverride(colorName: String, color: Int) {}

  override fun setNamedStringOverride(stringName: String, value: String) {}

  override fun clearNamedStringOverride(stringName: String) {}

  override fun setNamedBooleanOverride(booleanName: String, value: Boolean) {}

  override fun clearNamedBooleanOverride(booleanName: String) {}

  override fun setNamedIntegerOverride(integerName: String, value: Int) {}

  override fun clearNamedIntegerOverride(integerName: String) {}

  override fun setNamedFloatOverride(floatName: String, value: Float) {}

  override fun clearNamedFloatOverride(floatName: String) {}

  override fun setNamedLong(name: String, value: Long) {}

  override fun setNamedDataOverride(dataName: String, value: Any) {}

  override fun clearNamedDataOverride(dataName: String) {}

  override fun addCollection(id: Int, collection: ArrayAccess) {}

  override fun putDataMap(id: Int, map: DataMap) {}

  override fun getDataMap(id: Int): DataMap? = null

  override fun runAction(id: Int, metadata: String) = onHostAction(id, metadata)

  override fun runNamedAction(id: Int, value: Any?) {}

  override fun putObject(id: Int, value: Any) {}

  override fun getObject(id: Int): Any? = null

  override fun hapticEffect(type: Int) {}

  override fun loadBitmap(
    imageId: Int,
    encoding: Short,
    type: Short,
    width: Int,
    height: Int,
    bitmap: ByteArray,
  ) {}

  override fun loadText(id: Int, text: String) {}

  override fun getText(id: Int): String? = null

  override fun loadInteger(id: Int, value: Int) {}

  override fun overrideInteger(id: Int, value: Int) {}

  override fun overrideText(id: Int, valueId: Int) {}

  override fun loadAnimatedFloat(id: Int, animatedFloat: FloatExpression) {}

  override fun loadShader(id: Int, value: ShaderData) {}

  override fun getInteger(id: Int): Int = 0

  override fun getLong(id: Int): Long = 0L

  override fun getColor(id: Int): Int = 0

  override fun listensTo(id: Int, variableSupport: VariableSupport) {}

  override fun updateOps(): Int = 0

  override fun getShader(id: Int): ShaderData? = null

  override fun addClickArea(
    id: Int,
    contentDescriptionId: Int,
    left: Float,
    top: Float,
    right: Float,
    bottom: Float,
    metadataId: Int,
  ) {}
}

/** A [PaintContext] that draws nothing: a frame only has to reach the click modifiers' paint. */
private class NoDrawPaintContext(context: RemoteContext) : PaintContext(context) {
  override fun drawBitmap(
    imageId: Int,
    srcLeft: Int,
    srcTop: Int,
    srcRight: Int,
    srcBottom: Int,
    dstLeft: Int,
    dstTop: Int,
    dstRight: Int,
    dstBottom: Int,
    cdId: Int,
  ) {}

  override fun scale(scaleX: Float, scaleY: Float) {}

  override fun translate(translateX: Float, translateY: Float) {}

  override fun drawArc(l: Float, t: Float, r: Float, b: Float, start: Float, sweep: Float) {}

  override fun drawSector(l: Float, t: Float, r: Float, b: Float, start: Float, sweep: Float) {}

  override fun drawBitmap(id: Int, left: Float, top: Float, right: Float, bottom: Float) {}

  override fun drawCircle(centerX: Float, centerY: Float, radius: Float) {}

  override fun drawLine(x1: Float, y1: Float, x2: Float, y2: Float) {}

  override fun drawOval(left: Float, top: Float, right: Float, bottom: Float) {}

  override fun drawPath(id: Int, start: Float, end: Float) {}

  override fun drawRect(left: Float, top: Float, right: Float, bottom: Float) {}

  override fun savePaint() {}

  override fun restorePaint() {}

  override fun replacePaint(paintBundle: PaintBundle) {}

  override fun drawRoundRect(l: Float, t: Float, r: Float, b: Float, rx: Float, ry: Float) {}

  override fun drawTextOnPath(textId: Int, pathId: Int, hOffset: Float, vOffset: Float) {}

  override fun getTextBounds(textId: Int, start: Int, end: Int, flags: Int, bounds: FloatArray) {}

  override fun layoutComplexText(
    textId: Int,
    start: Int,
    end: Int,
    alignment: Int,
    overflow: Int,
    maxLines: Int,
    maxWidth: Float,
    maxHeight: Float,
    letterSpacing: Float,
    lineHeightAdd: Float,
    lineHeightMultiplier: Float,
    lineBreakStrategy: Int,
    hyphenationFrequency: Int,
    justificationMode: Int,
    underline: Boolean,
    strikethrough: Boolean,
    flags: Int,
  ): RcPlatformServices.ComputedTextLayout? = null

  override fun drawTextRun(
    textId: Int,
    start: Int,
    end: Int,
    contextStart: Int,
    contextEnd: Int,
    x: Float,
    y: Float,
    rtl: Boolean,
  ) {}

  override fun drawComplexText(computedTextLayout: RcPlatformServices.ComputedTextLayout?) {}

  override fun drawTweenPath(path1: Int, path2: Int, tween: Float, start: Float, stop: Float) {}

  override fun tweenPath(out: Int, path1: Int, path2: Int, tween: Float) {}

  override fun combinePath(out: Int, path1: Int, path2: Int, operation: Byte) {}

  override fun applyPaint(paintData: PaintBundle) {}

  override fun matrixScale(scaleX: Float, scaleY: Float, centerX: Float, centerY: Float) {}

  override fun matrixTranslate(translateX: Float, translateY: Float) {}

  override fun matrixSkew(skewX: Float, skewY: Float) {}

  override fun matrixRotate(rotate: Float, pivotX: Float, pivotY: Float) {}

  override fun matrixSave() {}

  override fun matrixRestore() {}

  override fun clipRect(left: Float, top: Float, right: Float, bottom: Float) {}

  override fun clipPath(pathId: Int, regionOp: Int) {}

  override fun roundedClipRect(
    width: Float,
    height: Float,
    topStart: Float,
    topEnd: Float,
    bottomStart: Float,
    bottomEnd: Float,
  ) {}

  override fun reset() {}

  override fun startGraphicsLayer(w: Int, h: Int) {}

  override fun setGraphicsLayer(attributes: HashMap<Int, Any>) {}

  override fun endGraphicsLayer() {}

  override fun getText(id: Int): String? = null

  override fun matrixFromPath(pathId: Int, fraction: Float, vOffset: Float, flags: Int) {}

  override fun drawToBitmap(bitmapId: Int, mode: Int, color: Int) {}
}
