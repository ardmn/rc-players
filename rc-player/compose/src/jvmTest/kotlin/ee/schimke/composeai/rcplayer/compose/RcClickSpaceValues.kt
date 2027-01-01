package ee.schimke.composeai.rcplayer.compose

internal const val LARGE_INSET = 30f

/** What a 10.4 px padding insets at most and at least, whichever way it is rounded. */
internal const val NARROWEST_INSET = 11

internal const val WIDEST_INSET = 10

internal const val MIN_CLICKS = 2

internal const val MAX_CLICKS = 3

internal enum class Component {
  BOX,
  ROW_DIRECT,
  ROW_CONTENT,
  COLUMN_DIRECT,
  COLUMN_CONTENT,
  TEXT,
  CORE_TEXT;

  val isText: Boolean
    get() = this == TEXT || this == CORE_TEXT
}

internal enum class Step {
  NONE,
  PADDING,
  FRACTIONAL_PADDING,
  LARGE_PADDING,
  OFFSET_FORWARD,
  OFFSET_BACK,
  CLIP,
  ROUNDED_CLIP,
  SCROLL,
  TOUCH_DOWN;

  /** How far a padding step narrows the box on each side. */
  val inset: Float
    get() =
      when (this) {
        PADDING -> RcClickChainPlayer.PADDING_INSET
        FRACTIONAL_PADDING -> NARROWEST_INSET.toFloat()
        LARGE_PADDING -> LARGE_INSET
        else -> 0f
      }
}

internal enum class Surroundings {
  ALONE,
  OVER_CLICKABLE_SIBLING,
  IN_CLICKABLE_PARENT,
  WITH_CLICKABLE_CHILD,
  SIDE_BY_SIDE,
}

internal enum class Point {
  CENTRE,
  LEFT_IN,
  LEFT_OUT,
  TOP_IN,
  TOP_OUT,
  RIGHT_IN,
  RIGHT_OUT,
  BOTTOM_IN,
  BOTTOM_OUT,
  OUT_3,
  OUT_30,
}

internal enum class Gesture(
  val secondFinger: Boolean = false,
  val secondMoves: Boolean = false,
  val firstUpFirst: Boolean = false,
  val mouse: Boolean = false,
) {
  TAP,
  MOUSE(mouse = true),
  DOUBLE_TAP,
  HOLD,
  SECOND_UP_FIRST_STILL(secondFinger = true),
  FIRST_UP_FIRST_STILL(secondFinger = true, firstUpFirst = true),
  SECOND_UP_FIRST_MOVING(secondFinger = true, secondMoves = true),
  FIRST_UP_FIRST_MOVING(secondFinger = true, secondMoves = true, firstUpFirst = true),
  LEAVE,
  LEAVE_AND_RETURN,
  LEAVE_ONTO_EDGE,
  MOUSE_LEAVE(mouse = true),
  MOUSE_STAYS(mouse = true),
  LEAVE_TO_CUT_OFF,
  DRIFT,
}

internal enum class Change {
  NONE,
  BOX_MOVES,
  SAME_DOCUMENT,
  ACTIONS_REPLACED,
  FIRST_ACTION_REPLACED,
  LAST_ACTION_REPLACED,
  THREE_CLICKS_TO_TWO,
  ONE_CLICK_TO_SEVERAL,
  ALL_CLICKS_TO_ONE,
  HIDDEN;

  val replacesDocument: Boolean
    get() = this !in listOf(NONE, BOX_MOVES, SAME_DOCUMENT, HIDDEN)

  /** Whether the new document has a new action for the click at [index] of [clicks]. */
  fun replacesAction(index: Int, clicks: Int): Boolean =
    when (this) {
      ACTIONS_REPLACED,
      ONE_CLICK_TO_SEVERAL,
      ALL_CLICKS_TO_ONE -> true
      FIRST_ACTION_REPLACED -> index == 0
      LAST_ACTION_REPLACED -> index == clicks - 1
      else -> false
    }
}

internal enum class Side {
  LEFT,
  TOP,
  RIGHT,
  BOTTOM,
}
