package ee.schimke.composeai.rcplayer.edit

import androidx.compose.remote.core.RcPlatformServices
import androidx.compose.remote.creation.RemoteComposeWriter
import kotlin.random.Random

/**
 * Simulator-like screens written as plain canvas operations by AndroidX's `RemoteComposeWriter`
 * (alpha24), the way the Android simulator's display-list transcoder writes each frame: a matrix
 * per save level, clips, a paint written only where it changes, rects, paths, text runs (each a
 * `TextData` the writer allocates an id for) and bitmaps by URL. A frame is 0.5–8 KiB.
 *
 * [RcEditStreamScenarios] turns these into the sequences a stream sees: a clock ticking, a switch
 * toggled, a list scrolled, a row inserted, text typed, and unrelated screens.
 */
internal object RcEditStreamScreens {
  data class Row(val key: Int, val title: String, val subtitle: String, val on: Boolean)

  data class Screen(
    val clock: String = "10:00",
    val title: String = "Settings",
    val rows: List<Row> = defaultRows(),
    val scroll: Float = 0f,
    val field: String = "",
    val battery: Int = 80,
    val width: Int = 1080,
    val height: Int = 2400,
  )

  fun defaultRows(count: Int = 14): List<Row> =
    List(count) { Row(it, TITLES[it % TITLES.size], "Subtitle for item $it", it % 3 == 0) }

  private const val ROW_HEIGHT = 168f
  private const val LIST_TOP = 260f
  private const val LIST_BOTTOM_INSET = 420f

  /** [screen] as a document's bytes. */
  fun settings(screen: Screen): ByteArray {
    val w = RemoteComposeWriter(screen.width, screen.height, "display", RcPlatformServices.None)
    val pen = Pen(w)
    val width = screen.width.toFloat()
    val height = screen.height.toFloat()
    pen.fill(0xFFF7F2FA.toInt())
    w.drawRect(0f, 0f, width, height)

    // Status bar: the clock, a battery icon, a signal icon.
    w.save()
    pen.fill(0xFF1D1B20.toInt(), textSize = 42f)
    w.drawTextRun(screen.clock, 0, screen.clock.length, 0, screen.clock.length, 48f, 66f, false)
    w.drawPath(w.addPathData(rect(width - 140f, 30f, width - 140f + screen.battery * 0.8f, 66f)))
    w.drawPath(w.addPathData(triangle(width - 240f, 66f, 40f)))
    w.restore()

    // App bar: a title and an avatar bitmap.
    w.save()
    w.translate(0f, 110f)
    pen.fill(0xFFF7F2FA.toInt())
    w.drawRect(0f, 0f, width, 140f)
    pen.fill(0xFF1D1B20.toInt(), textSize = 64f)
    w.drawTextRun(screen.title, 0, screen.title.length, 0, screen.title.length, 48f, 96f, false)
    val avatar = w.addBitmapUrl("https://sim.example/img/avatar-7f3a.png", 96, 96)
    w.drawBitmap(avatar, width - 144f, 22f, width - 48f, 118f, "")
    w.restore()

    // The list: clipped, scrolled, one save level per row.
    w.save()
    w.clipRect(0f, LIST_TOP, width, height - LIST_BOTTOM_INSET)
    for ((index, row) in screen.rows.withIndex()) {
      val top = LIST_TOP + index * ROW_HEIGHT - screen.scroll
      if (top + ROW_HEIGHT < LIST_TOP || top > height - LIST_BOTTOM_INSET) continue
      w.save()
      w.translate(0f, top)
      pen.fill(if (index % 2 == 0) 0xFFFFFFFF.toInt() else 0xFFFEF7FF.toInt())
      w.drawRect(0f, 0f, width, ROW_HEIGHT - 2f)
      pen.fill(0xFF6750A4.toInt())
      w.drawPath(w.addPathData(icon(48f, 44f, row.key)))
      pen.fill(0xFF1D1B20.toInt(), textSize = 48f)
      w.drawTextRun(row.title, 0, row.title.length, 0, row.title.length, 160f, 72f, false)
      pen.fill(0xFF49454F.toInt(), textSize = 36f)
      w.drawTextRun(row.subtitle, 0, row.subtitle.length, 0, row.subtitle.length, 160f, 124f, false)
      // A switch: its track, then its thumb, on the right when on.
      pen.fill(if (row.on) 0xFF6750A4.toInt() else 0xFFE6E0E9.toInt())
      w.drawRoundRect(width - 200f, 52f, width - 48f, 116f, 32f, 32f)
      pen.fill(if (row.on) 0xFFFFFFFF.toInt() else 0xFF79747E.toInt())
      w.drawCircle(if (row.on) width - 82f else width - 166f, 84f, 24f)
      w.restore()
    }
    w.restore()

    // A text field with a caret.
    w.save()
    w.translate(48f, height - 400f)
    pen.fill(0xFFE6E0E9.toInt())
    w.drawRoundRect(0f, 0f, width - 96f, 140f, 16f, 16f)
    pen.fill(0xFF1D1B20.toInt(), textSize = 48f)
    val text = screen.field.ifEmpty { "Search" }
    w.drawTextRun(text, 0, text.length, 0, text.length, 32f, 88f, false)
    pen.fill(0xFF6750A4.toInt())
    w.drawRect(36f + text.length * 26f, 40f, 40f + text.length * 26f, 104f)
    w.restore()

    // Bottom navigation: four icons and their labels.
    w.save()
    w.translate(0f, height - 220f)
    pen.fill(0xFFF3EDF7.toInt())
    w.drawRect(0f, 0f, width, 220f)
    for (i in 0 until 4) {
      val x = width / 8f * (2 * i + 1)
      pen.fill(if (i == 2) 0xFF6750A4.toInt() else 0xFF49454F.toInt())
      w.drawPath(w.addPathData(icon(x - 30f, 30f, 100 + i)))
      pen.fill(0xFF49454F.toInt(), textSize = 32f)
      val label = NAV[i]
      w.drawTextRun(label, 0, label.length, 0, label.length, x - 50f, 150f, false)
    }
    w.restore()
    return w.encodeToByteArray()
  }

  /** A photo grid: a different screen altogether, for the unrelated-document case. */
  fun gallery(seed: Int, width: Int = 1080, height: Int = 2400): ByteArray {
    val w = RemoteComposeWriter(width, height, "display", RcPlatformServices.None)
    val pen = Pen(w)
    val random = Random(seed)
    pen.fill(0xFF000000.toInt())
    w.drawRect(0f, 0f, width.toFloat(), height.toFloat())
    pen.fill(0xFFFFFFFF.toInt(), textSize = 56f)
    val title = "Photos ${random.nextInt(1000)}"
    w.drawTextRun(title, 0, title.length, 0, title.length, 40f, 160f, false)
    for (i in 0 until 18) {
      val x = (i % 3) * 360f
      val y = 220f + (i / 3) * 360f
      w.save()
      w.translate(x, y)
      w.clipRect(0f, 0f, 356f, 356f)
      val url = "https://sim.example/img/${random.nextLong().toULong().toString(16)}.png"
      val bitmap = w.addBitmapUrl(url, 356, 356)
      w.drawBitmap(bitmap, 0f, 0f, 356f, 356f, "")
      w.restore()
    }
    return w.encodeToByteArray()
  }

  /** The transcoder's paint writing: only what changed since the last draw, then a commit. */
  private class Pen(private val writer: RemoteComposeWriter) {
    private var color: Int? = null
    private var textSize: Float? = null

    fun fill(color: Int, textSize: Float? = null) {
      val paint = writer.rcPaint
      var changed = false
      if (this.color != color) {
        paint.setColor(color)
        this.color = color
        changed = true
      }
      if (textSize != null && this.textSize != textSize) {
        paint.setTextSize(textSize)
        this.textSize = textSize
        changed = true
      }
      if (changed) paint.commit()
    }
  }

  /**
   * Remote Compose's path words: a verb is a NaN, and each segment repeats the point it starts
   * from, as the transcoder's `Path.floats` writes them.
   */
  private class PathWords {
    private val out = ArrayList<Float>()
    private var x = 0f
    private var y = 0f

    private fun verb(code: Int) = out.add(Float.fromBits(0xff800000.toInt() or code))

    fun move(x: Float, y: Float) = apply {
      verb(10)
      out += x
      out += y
      this.x = x
      this.y = y
    }

    fun line(x: Float, y: Float) = apply {
      verb(11)
      out += listOf(this.x, this.y, x, y)
      this.x = x
      this.y = y
    }

    fun cubic(x1: Float, y1: Float, x2: Float, y2: Float, x: Float, y: Float) = apply {
      verb(14)
      out += listOf(this.x, this.y, x1, y1, x2, y2, x, y)
      this.x = x
      this.y = y
    }

    fun close() = apply { verb(15) }

    fun floats(): FloatArray = out.toFloatArray()
  }

  private fun rect(l: Float, t: Float, r: Float, b: Float): FloatArray =
    PathWords().move(l, t).line(r, t).line(r, b).line(l, b).close().floats()

  private fun triangle(x: Float, y: Float, size: Float): FloatArray =
    PathWords().move(x, y).line(x + size, y).line(x + size, y - size).close().floats()

  /** A 72-unit icon at ([x], [y]): a rounded outline and a glyph that depends on [key]. */
  private fun icon(x: Float, y: Float, key: Int): FloatArray {
    val k = (key % 7) * 4f
    return PathWords()
      .move(x + 12f, y)
      .cubic(x + 60f, y, x + 72f, y + 12f, x + 72f, y + 36f)
      .cubic(x + 72f, y + 60f, x + 60f, y + 72f, x + 36f, y + 72f)
      .line(x + 12f, y + 72f)
      .close()
      .move(x + 20f + k, y + 20f)
      .line(x + 52f - k, y + 36f)
      .line(x + 20f + k, y + 52f)
      .close()
      .floats()
  }

  private val TITLES =
    listOf(
      "Wi-Fi",
      "Bluetooth",
      "Airplane mode",
      "Mobile data",
      "Hotspot",
      "Location",
      "Do not disturb",
      "Dark theme",
      "Battery saver",
      "Notifications",
      "Sounds",
      "Display",
      "Storage",
      "Accessibility",
    )

  private val NAV = listOf("Home", "Search", "Settings", "Profile")
}

/** Sequences of documents a stream sees, each named for what changes from frame to frame. */
internal object RcEditStreamScenarios {
  private const val FRAMES = 40

  val all: Map<String, List<ByteArray>> by lazy {
    linkedMapOf(
      "clock" to clock(),
      "toggle" to toggle(),
      "scroll" to scroll(),
      "insert-row" to insertRow(),
      "typing" to typing(),
      "mixed" to mixed(),
      "unrelated" to unrelated(),
    )
  }

  private fun frames(step: (Int) -> RcEditStreamScreens.Screen): List<ByteArray> =
    List(FRAMES) { RcEditStreamScreens.settings(step(it)) }

  private val base = RcEditStreamScreens.Screen()

  /** The status bar's clock ticks a minute a frame. */
  fun clock(): List<ByteArray> = frames {
    base.copy(clock = "10:${(it % 60).toString().padStart(2, '0')}")
  }

  /** One switch flips a frame. */
  fun toggle(): List<ByteArray> {
    var rows = base.rows
    return frames { frame ->
      if (frame > 0) {
        val index = (frame * 5) % 8
        rows = rows.mapIndexed { i, row -> if (i == index) row.copy(on = !row.on) else row }
      }
      base.copy(rows = rows)
    }
  }

  /** The list scrolls 37 px a frame: every row moves, rows enter and leave, ids shift. */
  fun scroll(): List<ByteArray> = frames {
    base.copy(rows = RcEditStreamScreens.defaultRows(30), scroll = it * 37f)
  }

  /** A row is inserted near the top every few frames: everything after it is renumbered. */
  fun insertRow(): List<ByteArray> {
    var rows = RcEditStreamScreens.defaultRows(8)
    var next = 1000
    return frames { frame ->
      if (frame > 0 && frame % 2 == 0) {
        val row = RcEditStreamScreens.Row(next, "New item $next", "Inserted at frame $frame", false)
        next++
        rows = listOf(rows[0], row) + rows.drop(1)
        if (rows.size > 14) rows = rows.dropLast(1)
      }
      base.copy(rows = rows)
    }
  }

  /** A character typed into the text field a frame. */
  fun typing(): List<ByteArray> {
    val text = "remote compose edit streams"
    return frames { base.copy(field = text.take(it % (text.length + 1))) }
  }

  /** Each frame changes one or two random things: clock, a switch, scroll, battery, text. */
  fun mixed(): List<ByteArray> {
    val random = Random(7)
    var screen = base.copy(rows = RcEditStreamScreens.defaultRows(20))
    return frames { frame ->
      if (frame > 0) {
        repeat(1 + random.nextInt(2)) {
          screen =
            when (random.nextInt(5)) {
              0 -> screen.copy(clock = "11:${(frame % 60).toString().padStart(2, '0')}")
              1 -> {
                val index = random.nextInt(screen.rows.size)
                screen.copy(
                  rows =
                    screen.rows.mapIndexed { i, r -> if (i == index) r.copy(on = !r.on) else r },
                )
              }
              2 ->
                screen.copy(scroll = (screen.scroll + random.nextInt(-60, 120)).coerceIn(0f, 2000f))
              3 -> screen.copy(battery = (screen.battery - 1).coerceAtLeast(5))
              else -> screen.copy(field = screen.field + ('a' + random.nextInt(26)))
            }
        }
      }
      screen
    }
  }

  /** Two different screens in turn: nothing to reuse, the worst case. */
  fun unrelated(): List<ByteArray> =
    List(FRAMES) {
      if (it % 2 == 0) RcEditStreamScreens.gallery(it)
      else RcEditStreamScreens.settings(base.copy(clock = "9:${it + 10}"))
    }
}
