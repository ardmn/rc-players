package ee.schimke.composeai.rclowering

/**
 * The paint a drawing operation is drawn with, as the words of a `PaintData`. A document's paint
 * goes on from one operation to the next, so what a lowering sets for its own drawing it puts back.
 */
public class RcPaintSettings internal constructor() {
  /** The words each setting was last set with. */
  private val settings = HashMap<Int, List<Int>>()

  /** The colour as ARGB, or null when it is the colour of an id. */
  public val color: Int?
    get() = if (colorId != null) null else settings[COLOR]?.get(1) ?: BLACK

  /** The id of the colour, when it is one. */
  public val colorId: Int?
    get() = settings[COLOR]?.takeIf { it[0].type == COLOR_ID }?.get(1)

  /** The words that set the paint back to these settings after [changed] was applied to it. */
  public fun restoring(changed: List<Int>): List<Int> {
    val other = RcPaintSettings()
    other.apply(changed)
    val slots = other.settings.keys.toMutableSet()
    // A colour brings its own alpha with it, so one that was set apart goes on again after it. A
    // matrix is that of the shader there is.
    if (COLOR in slots) slots += ALPHA
    if (SHADER in slots) slots += SHADER_MATRIX
    return slots.sorted().flatMap { settings[it] ?: DEFAULTS[it].orEmpty() }
  }

  internal fun copy(): RcPaintSettings = RcPaintSettings().also { it.settings += settings }

  override fun equals(other: Any?): Boolean = other is RcPaintSettings && settings == other.settings

  override fun hashCode(): Int = settings.hashCode()

  internal fun apply(words: List<Int>) {
    var index = 0
    while (index < words.size) {
      val size = size(words, index)
      // One this doesn't know, whose length it can't tell either.
      if (size == null || index + size > words.size) return
      val type = words[index].type
      val slot =
        when (type) {
          COLOR_ID -> COLOR
          GRADIENT,
          TEXTURE -> SHADER
          COLOR_FILTER_ID,
          CLEAR_COLOR_FILTER -> COLOR_FILTER
          else -> type
        }
      settings[slot] = words.subList(index, index + size).toList()
      index += size
    }
  }

  private fun size(words: List<Int>, at: Int): Int? {
    val high = words[at] ushr 16
    return when (words[at].type) {
      STROKE_CAP,
      STYLE,
      IMAGE_FILTER_QUALITY,
      ANTI_ALIAS,
      STROKE_JOIN,
      FILTER_BITMAP,
      BLEND_MODE,
      CLEAR_COLOR_FILTER -> 1
      TEXT_SIZE,
      COLOR,
      STROKE_WIDTH,
      STROKE_MITER,
      SHADER,
      ALPHA,
      COLOR_FILTER,
      TYPEFACE,
      COLOR_ID,
      COLOR_FILTER_ID,
      SHADER_MATRIX -> 2
      FONT_AXIS -> 1 + 2 * high
      PATH_EFFECT -> 1 + high
      TEXTURE -> 4
      GRADIENT -> {
        val colors = (words.getOrNull(at + 1) ?: return null) and 0xff
        val stops = words.getOrNull(at + 2 + colors) ?: return null
        val places = listOf(5, 4, 2).getOrNull(high) ?: return null
        3 + colors + stops + places
      }
      else -> null
    }
  }

  private val Int.type: Int
    get() = this and 0xffff

  public companion object {
    private const val TEXT_SIZE = 1
    private const val COLOR = 4
    private const val STROKE_WIDTH = 5
    private const val STROKE_MITER = 6
    private const val STROKE_CAP = 7
    private const val STYLE = 8
    private const val SHADER = 9
    private const val IMAGE_FILTER_QUALITY = 10
    private const val GRADIENT = 11
    private const val ALPHA = 12
    private const val COLOR_FILTER = 13
    private const val ANTI_ALIAS = 14
    private const val STROKE_JOIN = 15
    private const val TYPEFACE = 16
    private const val FILTER_BITMAP = 17
    private const val BLEND_MODE = 18
    private const val COLOR_ID = 19
    private const val COLOR_FILTER_ID = 20
    private const val CLEAR_COLOR_FILTER = 21
    private const val SHADER_MATRIX = 22
    private const val FONT_AXIS = 23
    private const val TEXTURE = 24
    private const val PATH_EFFECT = 25
    private const val BLACK = 0xff000000.toInt()

    /** What the player has where a document sets nothing. */
    private val DEFAULTS =
      mapOf(
        COLOR to listOf(COLOR, BLACK),
        STROKE_WIDTH to listOf(STROKE_WIDTH, 0),
        STROKE_CAP to listOf(STROKE_CAP),
        STYLE to listOf(STYLE),
        SHADER to listOf(SHADER, 0),
        STROKE_JOIN to listOf(STROKE_JOIN),
      )

    /** Fills what is drawn with the paint's colour. */
    public val Fill: List<Int> = listOf(STYLE, SHADER, 0)

    /** Draws lines of [width] in the paint's colour, with round ends and corners. */
    public fun roundStroke(width: Int): List<Int> =
      listOf(
        STYLE or (1 shl 16),
        STROKE_WIDTH,
        width,
        STROKE_CAP or (1 shl 16),
        STROKE_JOIN or (1 shl 16),
        SHADER,
        0,
      )

    /** Draws lines of [width] in the paint's colour, which end where they end. */
    public fun flatStroke(width: Int): List<Int> =
      listOf(STYLE or (1 shl 16), STROKE_WIDTH, width, STROKE_CAP, STROKE_JOIN, SHADER, 0)

    /**
     * Fills with a gradient from the top to [height], a float word, of [from] to [to]: ARGB, or
     * with [areIds] the ids of two colours. The paint's own colour is made opaque for it, since the
     * alpha of that applies to a gradient too.
     */
    public fun verticalGradient(from: Int, to: Int, areIds: Boolean, height: Int): List<Int> =
      listOf(COLOR, BLACK, STYLE, GRADIENT) +
        listOf(if (areIds) (3 shl 16) or 2 else 2, from, to, 0, 0, 0, 0, height, 0)
  }
}
