package ee.schimke.composeai.rcconformance.engine

import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.semantics.SemanticsActions
import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertEquals

/**
 * `handlesAt`'s hit box for one node: [handlerHitBounds]. The press box arrives already in root
 * coordinates; that the player maps it through ancestor scales and clips is `RcPaddedPressTest`'s.
 */
val HandlerHitBoundsTest by testSuite {
  test("a click answers inside the padding written before it") {
    for (action in listOf(SemanticsActions.OnClick, SemanticsActions.OnLongClick)) {
      assertEquals(press, handlerHitBounds(action, press, whole))
    }
  }

  /** `scroll -> padding -> onClick`: the scroll is pressed over the whole viewport. */
  test("a scroll keeps the nodes bounds") {
    assertEquals(whole, handlerHitBounds(SemanticsActions.ScrollBy, press, whole))
  }

  /** Handlers that cover the whole component publish no press box. */
  test("without a press box a click keeps the nodes bounds") {
    assertEquals(whole, handlerHitBounds(SemanticsActions.OnClick, null, whole))
  }
}

/** A 100px component at (0, 0), its click inside 20px of padding written before it. */
private val press = Rect(20f, 20f, 80f, 80f)

private val whole = Rect(0f, 0f, 100f, 100f)
