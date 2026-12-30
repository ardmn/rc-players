package ee.schimke.composeai.rclowering

import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression

/**
 * An integer the player works out. Use the operators, and [RcLoweringScope.store] for one that is
 * used more than once. All arithmetic is on 32 bits, and a division drops what is left over.
 */
public sealed interface RcInt {
  public data class Constant(val value: Int) : RcInt

  /** The integer [id], or a float's whole part. */
  public data class Variable(val id: Int) : RcInt

  /** [token] of [RcIntegerExpression] on [operands], in the order they are put on the stack. */
  public class Operation
  internal constructor(
    internal val token: Int,
    internal val operands: List<RcInt>,
  ) : RcInt {
    /** How many values it takes in an expression. */
    internal val size: Int = operands.sumOf { if (it is Operation) it.size else 1 } + 1
  }
}

public fun Int.rc(): RcInt = RcInt.Constant(this)

public operator fun RcInt.plus(other: RcInt): RcInt =
  if (other == ZERO) this
  else if (this == ZERO) other else of(RcIntegerExpression.ADD, this, other) { a, b -> a + b }

public operator fun RcInt.minus(other: RcInt): RcInt =
  if (other == ZERO) this else of(RcIntegerExpression.SUB, this, other) { a, b -> a - b }

public operator fun RcInt.times(other: RcInt): RcInt =
  if (other == ONE) this else of(RcIntegerExpression.MUL, this, other) { a, b -> a * b }

public operator fun RcInt.div(other: RcInt): RcInt =
  if (other == ONE) this else of(RcIntegerExpression.DIV, this, other) { a, b -> a / b }

public operator fun RcInt.rem(other: RcInt): RcInt =
  of(RcIntegerExpression.MOD, this, other) { a, b -> a % b }

public operator fun RcInt.plus(other: Int): RcInt = this + other.rc()

public operator fun RcInt.minus(other: Int): RcInt = this - other.rc()

public operator fun RcInt.times(other: Int): RcInt = this * other.rc()

public operator fun RcInt.div(other: Int): RcInt = this / other.rc()

public operator fun RcInt.rem(other: Int): RcInt = this % other.rc()

public fun min(a: RcInt, b: RcInt): RcInt =
  of(RcIntegerExpression.MIN, a, b) { x, y -> minOf(x, y) }

public fun max(a: RcInt, b: RcInt): RcInt =
  of(RcIntegerExpression.MAX, a, b) { x, y -> maxOf(x, y) }

public fun abs(a: RcInt): RcInt =
  if (a is RcInt.Constant) kotlin.math.abs(a.value).rc()
  else RcInt.Operation(RcIntegerExpression.ABS, listOf(a))

/**
 * [then] when [condition] is more than 0, and [otherwise] when not. Both are worked out, so neither
 * may be one that can fail.
 */
public fun ifPositive(condition: RcInt, then: RcInt, otherwise: RcInt): RcInt =
  when {
    condition is RcInt.Constant -> if (condition.value > 0) then else otherwise
    then == otherwise -> then
    else -> RcInt.Operation(RcIntegerExpression.IFELSE, listOf(otherwise, then, condition))
  }

/** More than 0 when this is less than [other]. */
public infix fun RcInt.isLess(other: RcInt): RcInt = other - this

/** More than 0 when this is [other] or more. */
public infix fun RcInt.isAtLeast(other: RcInt): RcInt = this - other + 1

/** 1 when this is more than 0, and 0 when not. */
public fun RcInt.flag(): RcInt = min(max(this, ZERO), ONE)

/** The first of [cases] whose condition is more than 0, or else [otherwise]. */
public fun choose(cases: List<Pair<RcInt, RcInt>>, otherwise: RcInt): RcInt =
  cases.foldRight(otherwise) { (condition, value), rest -> ifPositive(condition, value, rest) }

/** 1 when the bit [index] of [bits] is set, counted from the lowest, and 0 when not. */
public fun bit(bits: RcInt, index: RcInt): RcInt =
  of(RcIntegerExpression.SHR, bits, index) { a, b -> a shr b } % 2

private val ZERO = RcInt.Constant(0)
private val ONE = RcInt.Constant(1)

private fun of(token: Int, a: RcInt, b: RcInt, evaluate: (Int, Int) -> Int): RcInt =
  if (a is RcInt.Constant && b is RcInt.Constant) evaluate(a.value, b.value).rc()
  else RcInt.Operation(token, listOf(a, b))

/** Writes integers as the player's expressions, in several where one would be too long. */
internal class RcIntWriter(private val scope: RcLoweringScope) {
  fun write(id: Int, value: RcInt) {
    val values = ArrayList<Int>()
    var marked = 0
    fun add(word: Int, mark: Boolean) {
      if (mark) marked = marked or (1 shl values.size)
      values += word
    }
    fun visit(node: RcInt) {
      when (node) {
        is RcInt.Constant -> add(node.value, mark = false)
        is RcInt.Variable -> {
          require(node.id < RcIntegerExpression.OFFSET) {
            "An integer expression can't read the id ${node.id}"
          }
          add(node.id, mark = true)
        }
        is RcInt.Operation -> {
          node.operands.forEach(::visit)
          add(node.token, mark = true)
        }
      }
    }
    visit(short(value, MAX_VALUES))
    scope.emit(RcIntegerExpression(id, marked, values))
  }

  /** [value] with as much of it stored first as it takes for the rest to have [room] values. */
  private fun short(value: RcInt, room: Int): RcInt {
    if (value !is RcInt.Operation || value.size <= room) return value
    val operands = value.operands.map { short(it, MAX_VALUES) }.toMutableList()
    fun size() = operands.sumOf { if (it is RcInt.Operation) it.size else 1 } + 1
    while (size() > room) {
      val largest = operands.indices.maxBy { (operands[it] as? RcInt.Operation)?.size ?: 1 }
      operands[largest] = scope.store(operands[largest])
    }
    return RcInt.Operation(value.token, operands)
  }

  private companion object {
    /** An expression says which of its values are ids or operators with a bit for each. */
    const val MAX_VALUES = 32
  }
}
