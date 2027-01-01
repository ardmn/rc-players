package ee.schimke.composeai.rccreation.common

import kotlin.math.pow
import kotlin.math.withSign

/** Protocol-level ID and colour helpers shared by every creation target. */
public object Utils {
  public fun asNan(value: Int): Float = Float.fromBits(value or -0x800000)

  public fun idFromNan(value: Float): Int = value.toRawBits() and 0x3fffff

  public fun longIdFromNan(value: Float): Long = idFromNan(value).toLong() + 0x100000000L

  public fun idFromLong(value: Long): Long = value - 0x100000000L

  public fun idStringFromNan(value: Float): String = idString(idFromNan(value))

  public fun idString(value: Int): String =
    if (value > 0xfffff) "A_${value and 0xfffff}" else value.toString()

  public fun isVariable(value: Float): Boolean {
    if (!value.isNaN()) return false
    val id = idFromNan(value)
    return id != 0 && (id > 40 || id < 10)
  }

  public fun interpolateColor(from: Int, to: Int, fraction: Float): Int {
    if (fraction.isNaN() || fraction == 0f) return from
    if (fraction == 1f) return to
    fun channel(color: Int, shift: Int): Float = ((color ushr shift) and 0xff) / 255f
    fun linear(value: Float): Float = value.pow(2.2f)
    fun encoded(value: Float): Int = (value.coerceIn(0f, 1f).pow(1f / 2.2f) * 255f).toInt()
    val alpha = ((channel(from, 24) * (1f - fraction) + channel(to, 24) * fraction) * 255f).toInt()
    val red =
      encoded(linear(channel(from, 16)) * (1f - fraction) + linear(channel(to, 16)) * fraction)
    val green =
      encoded(linear(channel(from, 8)) * (1f - fraction) + linear(channel(to, 8)) * fraction)
    val blue =
      encoded(linear(channel(from, 0)) * (1f - fraction) + linear(channel(to, 0)) * fraction)
    return (alpha shl 24) or (red shl 16) or (green shl 8) or blue
  }

  public fun getHue(color: Int): Float = rgbToHsv(color)[0]

  public fun getSaturation(color: Int): Float = rgbToHsv(color)[1]

  public fun getBrightness(color: Int): Float = rgbToHsv(color)[2]

  public fun hsvToRgb(hue: Float, saturation: Float, value: Float): Int {
    val h = ((hue % 1f) + 1f) % 1f * 6f
    val sector = h.toInt()
    val f = h - sector
    val p = value * (1f - saturation)
    val q = value * (1f - saturation * f)
    val t = value * (1f - saturation * (1f - f))
    val (r, g, b) =
      when (sector) {
        0 -> Triple(value, t, p)
        1 -> Triple(q, value, p)
        2 -> Triple(p, value, t)
        3 -> Triple(p, q, value)
        4 -> Triple(t, p, value)
        else -> Triple(value, p, q)
      }
    return ((r * 255f).toInt() shl 16) or ((g * 255f).toInt() shl 8) or (b * 255f).toInt()
  }

  private fun rgbToHsv(color: Int): FloatArray {
    val r = ((color ushr 16) and 0xff) / 255f
    val g = ((color ushr 8) and 0xff) / 255f
    val b = (color and 0xff) / 255f
    val max = maxOf(r, g, b)
    val min = minOf(r, g, b)
    val delta = max - min
    val hue =
      when {
        delta == 0f -> 0f
        max == r -> 60f * (((g - b) / delta) % 6f)
        max == g -> 60f * ((b - r) / delta + 2f)
        else -> 60f * ((r - g) / delta + 4f)
      }
    return floatArrayOf(
      (if (hue < 0f) hue + 360f else hue) / 360f,
      if (max == 0f) 0f else delta / max,
      max,
    )
  }
}

public object ColumnLayout {
  public const val START: Int = 1
  public const val CENTER: Int = 2
  public const val END: Int = 3
  public const val TOP: Int = 4
  public const val BOTTOM: Int = 5
  public const val SPACE_BETWEEN: Int = 6
  public const val SPACE_EVENLY: Int = 7
  public const val SPACE_AROUND: Int = 8
}

public class AnimatedFloatExpression {
  public fun eval(exp: FloatArray, len: Int = exp.size): Float {
    val stack = FloatArray(128)
    var sp = -1
    for (i in 0 until len) {
      val v = exp[i]
      if (!v.isNaN()) {
        stack[++sp] = v
      } else {
        val op = Utils.idFromNan(v) - OFFSET
        when (op) {
          1 -> {
            stack[sp - 1] = stack[sp - 1] + stack[sp]
            sp--
          } // ADD
          2 -> {
            stack[sp - 1] = stack[sp - 1] - stack[sp]
            sp--
          } // SUB
          3 -> {
            stack[sp - 1] = stack[sp - 1] * stack[sp]
            sp--
          } // MUL
          4 -> {
            stack[sp - 1] = stack[sp - 1] / stack[sp]
            sp--
          } // DIV
          5 -> {
            stack[sp - 1] = stack[sp - 1] % stack[sp]
            sp--
          } // MOD
          6 -> {
            stack[sp - 1] = kotlin.math.min(stack[sp - 1], stack[sp])
            sp--
          } // MIN
          7 -> {
            stack[sp - 1] = kotlin.math.max(stack[sp - 1], stack[sp])
            sp--
          } // MAX
          8 -> {
            stack[sp - 1] = stack[sp - 1].toDouble().pow(stack[sp].toDouble()).toFloat()
            sp--
          } // POW
          9 -> {
            stack[sp] = kotlin.math.sqrt(stack[sp])
          } // SQRT
          10 -> {
            stack[sp] = kotlin.math.abs(stack[sp])
          } // ABS
          11 -> {
            stack[sp] = kotlin.math.sign(stack[sp])
          } // SIGN
          12 -> {
            stack[sp - 1] = stack[sp - 1].withSign(stack[sp])
            sp--
          } // COPY_SIGN
          13 -> {
            stack[sp] = kotlin.math.exp(stack[sp])
          } // EXP
          14 -> {
            stack[sp] = kotlin.math.floor(stack[sp])
          } // FLOOR
          15 -> {
            stack[sp] = kotlin.math.log10(stack[sp])
          } // LOG
          16 -> {
            stack[sp] = kotlin.math.ln(stack[sp])
          } // LN
          17 -> {
            val v = stack[sp]
            stack[sp] =
              when {
                v.isNaN() -> 0f
                v >= Int.MAX_VALUE.toFloat() -> Int.MAX_VALUE.toFloat()
                v <= Int.MIN_VALUE.toFloat() -> Int.MIN_VALUE.toFloat()
                else -> kotlin.math.floor(v.toDouble() + 0.5).toFloat()
              }
          } // ROUND (Java Math.round)
          18 -> {
            stack[sp] = kotlin.math.sin(stack[sp])
          } // SIN
          19 -> {
            stack[sp] = kotlin.math.cos(stack[sp])
          } // COS
          20 -> {
            stack[sp] = kotlin.math.tan(stack[sp])
          } // TAN
          21 -> {
            stack[sp] = kotlin.math.asin(stack[sp])
          } // ASIN
          22 -> {
            stack[sp] = kotlin.math.acos(stack[sp])
          } // ACOS
          23 -> {
            stack[sp] = kotlin.math.atan(stack[sp])
          } // ATAN
          24 -> {
            stack[sp - 1] = kotlin.math.atan2(stack[sp - 1], stack[sp])
            sp--
          } // ATAN2
          25 -> {
            stack[sp - 2] = stack[sp] + stack[sp - 1] * stack[sp - 2]
            sp -= 2
          } // MAD
          26 -> {
            stack[sp - 2] = if (stack[sp] > 0f) stack[sp - 1] else stack[sp - 2]
            sp -= 2
          } // IFELSE
          27 -> {
            stack[sp - 2] =
              kotlin.math.min(kotlin.math.max(stack[sp - 2], stack[sp]), stack[sp - 1])
            sp -= 2
          } // CLAMP
          28 -> {
            stack[sp] = stack[sp].toDouble().pow(1.0 / 3.0).toFloat()
          } // CBRT (matches AndroidX AnimatedFloatExpression)
          29 -> {
            stack[sp] = (stack[sp] * (180.0 / kotlin.math.PI)).toFloat()
          } // DEG
          30 -> {
            stack[sp] = (stack[sp] * (kotlin.math.PI / 180.0)).toFloat()
          } // RAD
          31 -> {
            stack[sp] = kotlin.math.ceil(stack[sp])
          } // CEIL
          43 -> {
            val a = stack[sp - 1]
            val b = stack[sp]
            stack[sp - 1] = a * a + b * b
            sp--
          } // SQUARE_SUM
          44 -> {
            stack[sp - 1] = if (stack[sp - 1] > stack[sp]) 1f else 0f
            sp--
          } // STEP
          45 -> {
            stack[sp] = stack[sp] * stack[sp]
          } // SQUARE
          46 -> {
            stack[sp + 1] = stack[sp]
            sp++
          } // DUP
          47 -> {
            stack[sp - 1] = kotlin.math.hypot(stack[sp - 1], stack[sp])
            sp--
          } // HYPOT
          48 -> {
            val tmp = stack[sp]
            stack[sp] = stack[sp - 1]
            stack[sp - 1] = tmp
          } // SWAP
          49 -> {
            val a = stack[sp - 2]
            val b = stack[sp - 1]
            val t = stack[sp]
            stack[sp - 2] = a + (b - a) * t
            sp -= 2
          } // LERP
          50 -> {
            val value = stack[sp - 2]
            val maximum = stack[sp - 1]
            val minimum = stack[sp]
            stack[sp - 2] =
              when {
                value < minimum -> 0f
                value > maximum -> 1f
                else -> ((value - minimum) / (maximum - minimum)).let { it * it * (3f - 2f * it) }
              }
            sp -= 2
          } // SMOOTH_STEP
          51 -> {
            stack[sp] = kotlin.math.log2(stack[sp])
          } // LOG2
          52 -> {
            stack[sp] = 1f / stack[sp]
          } // INV
          53 -> {
            stack[sp] -= stack[sp].toInt()
          } // FRACT
          54 -> {
            val doubled = stack[sp] * 2f
            val value = stack[sp - 1] % doubled
            stack[sp - 1] = if (value < stack[sp]) value else doubled - value
            sp--
          } // PINGPONG
          55 -> Unit // NOP
          73 -> {
            stack[sp] = -stack[sp]
          } // CHANGE_SIGN
          else -> return Float.NaN
        }
      }
    }
    return if (sp >= 0) stack[sp] else Float.NaN
  }

  public companion object {
    public const val OFFSET: Int = 0x310000
    public val ADD: Float = op(1)
    public val SUB: Float = op(2)
    public val MUL: Float = op(3)
    public val DIV: Float = op(4)
    public val MOD: Float = op(5)
    public val MIN: Float = op(6)
    public val MAX: Float = op(7)
    public val POW: Float = op(8)
    public val SQRT: Float = op(9)
    public val ABS: Float = op(10)
    public val SIGN: Float = op(11)
    public val COPY_SIGN: Float = op(12)
    public val EXP: Float = op(13)
    public val FLOOR: Float = op(14)
    public val LOG: Float = op(15)
    public val LN: Float = op(16)
    public val ROUND: Float = op(17)
    public val SIN: Float = op(18)
    public val COS: Float = op(19)
    public val TAN: Float = op(20)
    public val ASIN: Float = op(21)
    public val ACOS: Float = op(22)
    public val ATAN: Float = op(23)
    public val ATAN2: Float = op(24)
    public val MAD: Float = op(25)
    public val IFELSE: Float = op(26)
    public val CLAMP: Float = op(27)
    public val CBRT: Float = op(28)
    public val DEG: Float = op(29)
    public val RAD: Float = op(30)
    public val CEIL: Float = op(31)
    public val A_DEREF: Float = op(32)
    public val A_MAX: Float = op(33)
    public val A_MIN: Float = op(34)
    public val A_SUM: Float = op(35)
    public val A_AVG: Float = op(36)
    public val A_LEN: Float = op(37)
    public val A_SPLINE: Float = op(38)
    public val RAND: Float = op(39)
    public val NOISE_FROM: Float = op(41)
    public val RAND_IN_RANGE: Float = op(42)
    public val SQUARE_SUM: Float = op(43)
    public val STEP: Float = op(44)
    public val SQUARE: Float = op(45)
    public val DUP: Float = op(46)
    public val HYPOT: Float = op(47)
    public val SWAP: Float = op(48)
    public val LERP: Float = op(49)
    public val SMOOTH_STEP: Float = op(50)
    public val LOG2: Float = op(51)
    public val INV: Float = op(52)
    public val FRACT: Float = op(53)
    public val PINGPONG: Float = op(54)
    public val NOP: Float = op(55)
    // LOCAL PATCH (rc-players): a particle comparison's selectors, for `particlesComparison`.
    /** After a particle variable in a two-particle comparison: the first particle's value. */
    public val CMD1: Float = op(64)
    /** After a particle variable in a two-particle comparison: the second particle's value. */
    public val CMD2: Float = op(65)
    public val CMD3: Float = op(66)
    public val CMD4: Float = op(67)
    public val VAR1: Float = op(70)
    public val VAR2: Float = op(71)
    public val VAR3: Float = op(72)
    public val CHANGE_SIGN: Float = op(73)
    public val CUBIC: Float = op(74)
    public val A_SPLINE_LOOP: Float = op(75)
    public val A_SUM_TILL: Float = op(76)
    public val A_SUM_XY: Float = op(77)
    public val A_SUM_SQR: Float = op(78)
    public val A_LERP: Float = op(79)

    private fun op(offset: Int): Float = Utils.asNan(OFFSET + offset)

    public fun isMathOperator(value: Float): Boolean =
      value.isNaN() && Utils.idFromNan(value) in (OFFSET + 1)..(OFFSET + 79)

    public fun toString(values: FloatArray, labels: Array<String?>?): String =
      values
        .mapIndexed { index, value -> labels?.getOrNull(index) ?: Utils.idStringFromNan(value) }
        .joinToString(prefix = "[", postfix = "]")
  }
}

public class IntegerExpressionEvaluator {
  public fun eval(mask: Int, exp: IntArray, len: Int = exp.size): Int {
    val stack = IntArray(64)
    var sp = -1
    for (i in 0 until len) {
      val v = exp[i]
      if ((mask and (1 shl i)) == 0) {
        stack[++sp] = v
      } else {
        when (v) {
          I_ADD -> {
            stack[sp - 1] = stack[sp - 1] + stack[sp]
            sp--
          }
          I_SUB -> {
            stack[sp - 1] = stack[sp - 1] - stack[sp]
            sp--
          }
          I_MUL -> {
            stack[sp - 1] = stack[sp - 1] * stack[sp]
            sp--
          }
          I_DIV -> {
            val d = stack[sp]
            stack[sp - 1] = if (d != 0) stack[sp - 1] / d else 0
            sp--
          }
          I_MOD -> {
            val d = stack[sp]
            stack[sp - 1] = if (d != 0) stack[sp - 1] % d else 0
            sp--
          }
          I_SHL -> {
            stack[sp - 1] = stack[sp - 1] shl stack[sp]
            sp--
          }
          I_SHR -> {
            stack[sp - 1] = stack[sp - 1] shr stack[sp]
            sp--
          }
          I_USHR -> {
            stack[sp - 1] = stack[sp - 1] ushr stack[sp]
            sp--
          }
          I_OR -> {
            stack[sp - 1] = stack[sp - 1] or stack[sp]
            sp--
          }
          I_AND -> {
            stack[sp - 1] = stack[sp - 1] and stack[sp]
            sp--
          }
          I_XOR -> {
            stack[sp - 1] = stack[sp - 1] xor stack[sp]
            sp--
          }
          I_COPY_SIGN -> {
            val sign = stack[sp] shr 31
            stack[sp - 1] = (stack[sp - 1] xor sign) - sign
            sp--
          }
          I_MIN -> {
            stack[sp - 1] = kotlin.math.min(stack[sp - 1], stack[sp])
            sp--
          }
          I_MAX -> {
            stack[sp - 1] = kotlin.math.max(stack[sp - 1], stack[sp])
            sp--
          }
          I_NEG -> {
            stack[sp] = -stack[sp]
          }
          I_ABS -> {
            stack[sp] = kotlin.math.abs(stack[sp])
          }
          I_INCR -> {
            stack[sp] = stack[sp] + 1
          }
          I_DECR -> {
            stack[sp] = stack[sp] - 1
          }
          I_NOT -> {
            stack[sp] = stack[sp].inv()
          }
          I_SIGN -> {
            stack[sp] = if (stack[sp] > 0) 1 else if (stack[sp] < 0) -1 else 0
          }
          I_CLAMP -> {
            stack[sp - 2] =
              kotlin.math.min(kotlin.math.max(stack[sp - 2], stack[sp]), stack[sp - 1])
            sp -= 2
          }
          I_IFELSE -> {
            stack[sp - 2] = if (stack[sp] > 0) stack[sp - 1] else stack[sp - 2]
            sp -= 2
          }
          I_MAD -> {
            stack[sp - 2] = stack[sp] + stack[sp - 1] * stack[sp - 2]
            sp -= 2
          }
          else -> error("Unsupported integer expression opcode: $v")
        }
      }
    }
    return stack[sp]
  }

  public companion object {
    public const val OFFSET: Int = 0x10000
    public const val I_ADD: Int = OFFSET + 1
    public const val I_SUB: Int = OFFSET + 2
    public const val I_MUL: Int = OFFSET + 3
    public const val I_DIV: Int = OFFSET + 4
    public const val I_MOD: Int = OFFSET + 5
    public const val I_SHL: Int = OFFSET + 6
    public const val I_SHR: Int = OFFSET + 7
    public const val I_USHR: Int = OFFSET + 8
    public const val I_OR: Int = OFFSET + 9
    public const val I_AND: Int = OFFSET + 10
    public const val I_XOR: Int = OFFSET + 11
    public const val I_COPY_SIGN: Int = OFFSET + 12
    public const val I_MIN: Int = OFFSET + 13
    public const val I_MAX: Int = OFFSET + 14
    public const val I_NEG: Int = OFFSET + 15
    public const val I_ABS: Int = OFFSET + 16
    public const val I_INCR: Int = OFFSET + 17
    public const val I_DECR: Int = OFFSET + 18
    public const val I_NOT: Int = OFFSET + 19
    public const val I_SIGN: Int = OFFSET + 20
    public const val I_CLAMP: Int = OFFSET + 21
    public const val I_IFELSE: Int = OFFSET + 22
    public const val I_MAD: Int = OFFSET + 23
    public const val I_VAR1: Int = OFFSET + 24
    public const val I_VAR2: Int = OFFSET + 25
  }
}

/**
 * LOCAL PATCH (rc-players): the constants of AndroidX's 2D mesh operations (`AddMesh2D`,
 * `DrawMesh2D`, `MatrixFromMesh2D`, `Mesh2DGenerator`), for [RemoteWriter.addMesh2D].
 */
public object Mesh2D {
  /** The first domain parameter, 0..1, in a mesh channel expression (`VAR1`). */
  public val U: Float = AnimatedFloatExpression.VAR1

  /** The second domain parameter, 0..1, in a mesh channel expression (`VAR2`). */
  public val V: Float = AnimatedFloatExpression.VAR2

  /** u across, v down; defaults to the unit square. */
  public const val LAYOUT_GRID: Int = 0

  /** u is an angle over a full turn, v the radius; defaults to the unit disc. */
  public const val LAYOUT_POLAR: Int = 1

  /** u is an angle, v crosses the band from radius 0.5 to 1. */
  public const val LAYOUT_RING: Int = 2

  /** u along, v across. */
  public const val LAYOUT_STRIP: Int = 3

  /** u is an angle about a shared centre vertex. */
  public const val LAYOUT_FAN: Int = 4

  /** u is arclength along the path in `aux`, v across. */
  public const val LAYOUT_PATH_STRIP: Int = 5

  public const val TYPE_EXPRESSION: Int = 0
  public const val TYPE_VALUES: Int = 1
  public const val TYPE_F16_VALUES: Int = 2

  /** `AddMesh2D.FLAG_ANTIALIAS`. */
  public const val FLAG_ANTIALIAS: Int = 1 shl 8

  /** `DrawMesh2D.BLEND_COLORS_ONLY`. */
  public const val BLEND_COLORS_ONLY: Int = 0

  /** `DrawMesh2D.BLEND_MODULATE`: texel times vertex colour. */
  public const val BLEND_MODULATE: Int = 1

  /** `MatrixFromMesh2D.FLAG_ORIGIN`. */
  public const val MATRIX_ORIGIN: Int = 0

  /** `MatrixFromMesh2D.FLAG_ROTATION`. */
  public const val MATRIX_ROTATION: Int = 1

  /** `MatrixFromMesh2D.FLAG_SCALE`. */
  public const val MATRIX_SCALE: Int = 2

  /** `MatrixFromMesh2D.FLAG_FULL`. */
  public const val MATRIX_FULL: Int = 3

  /** `Limits.MAX_EXPRESSION_SIZE`: the longest a channel expression may be. */
  public const val MAX_EXPRESSION_SIZE: Int = 32

  /** `Limits.MAX_MESH_2D_GRID`: the most `uCount * vCount` a parametric mesh may have. */
  public const val MAX_GRID: Int = 16_384

  /** `Limits.MAX_MESH_2D_VERTICES`. */
  public const val MAX_VERTICES: Int = 16_384

  /** `Limits.MAX_MESH_2D_INDICES`. */
  public const val MAX_INDICES: Int = 49_152
}
