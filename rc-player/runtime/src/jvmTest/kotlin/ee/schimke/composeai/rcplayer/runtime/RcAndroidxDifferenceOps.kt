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
import androidx.compose.remote.core.RemoteContext
import androidx.compose.remote.core.events.Event
import androidx.compose.remote.core.input.MetadataUtil
import androidx.compose.remote.core.input.PointerInputRouter
import androidx.compose.remote.core.operations.layout.ClickModifierOperation2
import androidx.compose.remote.core.operations.layout.Component
import androidx.compose.remote.core.operations.layout.MultiClickModifierOperation2
import androidx.compose.remote.core.operations.layout.PropertyKeys

// Our core's documented differences from AndroidX's click operations (6640f95471fa, Apache 2.0, see
// the notice above), each the smallest override that makes AndroidX's operation behave as ours.

/** The pass and subtype of a pointer [Event], as the operations read them. */
private val Event.pass: Int
  get() = MetadataUtil.unpackPass(metadata)

private val Event.subtype: Int
  get() = MetadataUtil.unpackSubtype(metadata)

/** The finger of a pointer event: `data[0]`, as the operations read it. */
private val Event.pointerId: Int
  get() = requireNotNull(data).first().toInt()

private val Event.isMainPass: Boolean
  get() = pass == PointerInputRouter.POINTER_PASS_MAIN

/**
 * The DOUBLEs of each finger's gesture and whether a long press fired on it. Ours forgets their
 * first taps when a long press fires and at the up, on the path of that finger only, as Compose's
 * detectTapGestures does (`TapGestureDetector.kt:147-151, :206-210`); AndroidX has no such rule.
 */
internal class OracleGesture {
  private val doublesByPointer = HashMap<Int, LinkedHashSet<DoubleTapOnHeldPath>>()
  private val pointersWithLongPress = HashSet<Int>()

  fun join(double: DoubleTapOnHeldPath, pointer: Int) {
    doublesByPointer.getOrPut(pointer) { LinkedHashSet() } += double
  }

  fun longPressFired(pointer: Int) {
    pointersWithLongPress += pointer
    forgetFirstTaps(pointer)
  }

  /**
   * The up of [pointer] was routed: the first taps of a gesture with a long press are forgotten.
   */
  fun upRouted(pointer: Int) {
    if (pointer in pointersWithLongPress) forgetFirstTaps(pointer)
    end(pointer)
  }

  fun end(pointer: Int) {
    doublesByPointer.remove(pointer)
    pointersWithLongPress -= pointer
  }

  /** A new document: every finger's gesture is over. */
  fun endAll() {
    doublesByPointer.clear()
    pointersWithLongPress.clear()
  }

  private fun forgetFirstTaps(pointer: Int) {
    doublesByPointer[pointer]?.forEach { it.forgetFirstTap() }
  }
}

/**
 * A DOUBLE that reports to its [gesture], and whose first tap can be forgotten. The only change to
 * `MultiClickModifierOperation2` is [forgetFirstTap], which clears `mHasFirstTap`
 * (`MultiClickModifierOperation2.java:133`) as a tap after a fired long press needs.
 */
internal class DoubleTapOnHeldPath(private val gesture: OracleGesture) :
  MultiClickModifierOperation2(CLICK_TYPE_DOUBLE) {
  override fun onEvent(context: RemoteContext, document: CoreDocument, event: Event): Int {
    if (event.isMainPass && event.subtype == PointerInputRouter.POINTER_SUBTYPE_DOWN) {
      gesture.join(this, pointer = event.pointerId)
    }
    return super.onEvent(context, document, event)
  }

  fun forgetFirstTap() {
    HAS_FIRST_TAP.setBoolean(this, false)
  }

  private companion object {
    val HAS_FIRST_TAP =
      MultiClickModifierOperation2::class.java.getDeclaredField("mHasFirstTap").apply {
        isAccessible = true
      }
  }
}

/**
 * A LONG whose fired press ends the gesture: no move cancels it, so it takes the up; AndroidX
 * cancels it when the pointer leaves (`MultiClickModifierOperation2.java:350-355`). The action the
 * oracle adds reports the fire to the [gesture], through [markFired].
 */
internal class LongPressThatEndsTheGesture(private val gesture: OracleGesture) :
  MultiClickModifierOperation2(CLICK_TYPE_LONG) {
  private var hasFired = false

  fun markFired() {
    hasFired = true
    gesture.longPressFired(PRESSING_POINTER.getInt(this))
  }

  override fun onEvent(context: RemoteContext, document: CoreDocument, event: Event): Int {
    if (hasFired && event.subtype == PointerInputRouter.POINTER_SUBTYPE_MOVE) {
      return PointerInputRouter.POINTER_STATUS_NOT_CONSUMED
    }
    val pressingPointer = PRESSING_POINTER.getInt(this)
    val status = super.onEvent(context, document, event)
    val endsPress =
      event.subtype == PointerInputRouter.POINTER_SUBTYPE_UP ||
        event.subtype == PointerInputRouter.POINTER_SUBTYPE_CANCEL
    val isPressingPointer = event.pointerId == pressingPointer
    if (event.isMainPass && endsPress && isPressingPointer) hasFired = false
    return status
  }

  private companion object {
    /** The finger whose down pressed this LONG (`MultiClickModifierOperation2.java:121, 380`). */
    val PRESSING_POINTER =
      MultiClickModifierOperation2::class.java.getDeclaredField("mPointerId").apply {
        isAccessible = true
      }
  }
}

/**
 * A CLICK with a press of its own, as Compose's `clickable` has; AndroidX shares one
 * `PROPERTY_PRESSED` among the CLICKs of a component (`ClickModifierOperation2.java:93-123`). The
 * override swaps this operation's press in and out of that property around each event.
 */
internal open class ClickWithItsOwnPress(private val component: Component) :
  ClickModifierOperation2() {
  private var isPressed = false

  override fun onEvent(context: RemoteContext, document: CoreDocument, event: Event): Int {
    val bundle = component.getOrCreatePropertyBundle()
    bundle.setValue(PropertyKeys.PROPERTY_PRESSED, if (isPressed) 1 else 0)
    val status = super.onEvent(context, document, event)
    isPressed = bundle.getValue(PropertyKeys.PROPERTY_PRESSED, 0) != 0
    return status
  }
}

/**
 * A CLICK that neither runs nor consumes the up when its component is hidden, as AndroidX's SINGLE
 * does (`MultiClickModifierOperation2.java:546-554`); its own CLICK has no such check. The override
 * takes the actions out for that event and clears the status the click would add.
 */
internal class ClickThatSkipsAHiddenComponent(private val component: Component) :
  ClickWithItsOwnPress(component) {
  override fun onEvent(context: RemoteContext, document: CoreDocument, event: Event): Int {
    val isUpOnHiddenComponent =
      event.isMainPass &&
        event.subtype == PointerInputRouter.POINTER_SUBTYPE_UP &&
        !component.isVisible
    if (!isUpOnHiddenComponent) return super.onEvent(context, document, event)

    val actions = ArrayList(mList)
    mList.clear()
    try {
      return super.onEvent(context, document, event) and
        PointerInputRouter.POINTER_STATUS_CONSUMED.inv()
    } finally {
      mList.addAll(actions)
    }
  }
}
