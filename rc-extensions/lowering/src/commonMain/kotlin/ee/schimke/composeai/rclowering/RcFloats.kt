package ee.schimke.composeai.rclowering

import ee.schimke.composeai.rcplayer.protocol.RcFloatWord

/** The words of a float expression, which a player reads in reverse Polish notation. */
public object RcFloats {
  public val ADD: RcFloatWord = operator(1)
  public val SUBTRACT: RcFloatWord = operator(2)
  public val MULTIPLY: RcFloatWord = operator(3)
  public val DIVIDE: RcFloatWord = operator(4)
  public val MIN: RcFloatWord = operator(6)
  public val MAX: RcFloatWord = operator(7)
  public val ABSOLUTE: RcFloatWord = operator(10)
  public val FLOOR: RcFloatWord = operator(14)
  /** To the nearest whole number, halves up. */
  public val ROUND: RcFloatWord = operator(17)
  /** `otherwise then condition`: [then] when the condition is more than 0. */
  public val IF_ELSE: RcFloatWord = operator(26)
  /** `list index`: a value of a list. */
  public val ELEMENT: RcFloatWord = operator(32)
  /** What a path is drawn along, in its own expressions. */
  public val VARIABLE: RcFloatWord = operator(70)

  /** The value [id], or a list for [ELEMENT], which is told apart by all the bits of its id. */
  public fun value(id: Int): RcFloatWord = RcFloatWord(NAN or id)

  public fun literal(value: Float): RcFloatWord = RcFloatWord.literal(value)

  private fun operator(number: Int): RcFloatWord = RcFloatWord(NAN or (0x310000 + number))

  private const val NAN = 0xff800000.toInt()
}
