package ee.schimke.composeai.rcplayer.compose

import kotlin.random.Random

internal const val SEED = 533

private const val ATTEMPTS = 3_000

private const val CUT_OFF_SCENES = 150

private const val MOVED_OFF_SCENES = 100

/** `-Drc.clickspace.scale=N` (or `RC_CLICKSPACE_SCALE`) multiplies the random scenes. */
internal val scale: Int =
  (System.getProperty("rc.clickspace.scale") ?: System.getenv("RC_CLICKSPACE_SCALE"))?.toInt() ?: 1

/** The dimensions, each with the number of values it has. */
internal enum class Dimension(val size: Int) {
  COMPONENT(Component.entries.size),
  FLATTEN(2),
  CLICKS(2),
  FIRST_MODIFIER(Step.entries.size),
  SECOND_MODIFIER(Step.entries.size),
  THIRD_MODIFIER(Step.entries.size),
  FIRST_SLOT(MAX_CLICKS + 1),
  SURROUNDINGS(Surroundings.entries.size),
  POINT(Point.entries.size),
  POINT_BOX(MAX_CLICKS),
  GESTURE(Gesture.entries.size),
  CHANGE(Change.entries.size),
}

/** A random scene with the dimensions in [fixed] held, or null when no valid one exists. */
internal fun scene(random: Random, fixed: Map<Dimension, Int> = emptyMap()): Scene? {
  repeat(ATTEMPTS) {
    fun pick(dimension: Dimension) = fixed[dimension] ?: random.nextInt(dimension.size)
    // Half of the unfixed changes and modifiers are none, so most scenes stay plain.
    fun pickOften(dimension: Dimension) =
      fixed[dimension] ?: if (random.nextBoolean()) 0 else random.nextInt(dimension.size)
    val surroundings = Surroundings.entries[pick(Dimension.SURROUNDINGS)]
    val scene =
      Scene(
        component = Component.entries[pick(Dimension.COMPONENT)],
        flatten = pick(Dimension.FLATTEN) == 1,
        clicks = MIN_CLICKS + pick(Dimension.CLICKS),
        modifiers =
          listOf(
            Step.entries[pickOften(Dimension.FIRST_MODIFIER)],
            Step.entries[pickOften(Dimension.SECOND_MODIFIER)],
            Step.entries[pickOften(Dimension.THIRD_MODIFIER)],
          ),
        slots =
          listOf(
            pick(Dimension.FIRST_SLOT),
            random.nextInt(MAX_CLICKS + 1),
            random.nextInt(MAX_CLICKS + 1),
          ),
        surroundings = surroundings,
        point = Point.entries[pick(Dimension.POINT)],
        pointBox = pick(Dimension.POINT_BOX),
        side = Side.entries[random.nextInt(Side.entries.size)],
        gesture = Gesture.entries[pick(Dimension.GESTURE)],
        change = Change.entries[pickOften(Dimension.CHANGE)],
        pressed = if (surroundings == Surroundings.SIDE_BY_SIDE) random.nextInt(2) else 0,
        secondBox = random.nextInt(MAX_CLICKS),
        clicksBeforeMove = 0,
      )
    // Half of the moving offsets stand before all clicks, half between two of them.
    val between = 1 + random.nextInt(scene.clicks - 1)
    val placed = if (random.nextBoolean()) scene.copy(clicksBeforeMove = between) else scene
    if (placed.isValid) return placed
  }
  return null
}

/** Every value of every dimension, every pair of values, then seeded random scenes. */
internal fun space(randomScenes: Int): List<Scene> {
  val random = Random(SEED)
  val cells = Dimension.entries.flatMap { d -> (0 until d.size).map { mapOf(d to it) } }
  val pairs =
    Dimension.entries.flatMap { a ->
      Dimension.entries
        .filter { it > a }
        .flatMap { b ->
          (0 until a.size).flatMap { x -> (0 until b.size).map { y -> mapOf(a to x, b to y) } }
        }
    }
  return (cells + pairs).mapNotNull { scene(random, it) } +
    List(randomScenes) { requireNotNull(scene(random)) } +
    // Few chains cut an inside part of a box, so chance alone rarely leaves for one.
    (0 until CUT_OFF_SCENES).mapNotNull {
      scene(random, mapOf(Dimension.GESTURE to Gesture.LEAVE_TO_CUT_OFF.ordinal))
    } +
    // Nor does it often leave an inner box that is moved off a small component.
    (0 until MOVED_OFF_SCENES).mapNotNull {
      scene(
        random,
        mapOf(
          Dimension.GESTURE to Gesture.LEAVE.ordinal,
          Dimension.FIRST_MODIFIER to Step.LARGE_PADDING.ordinal,
          Dimension.FIRST_SLOT to 0,
          Dimension.SECOND_MODIFIER to Step.OFFSET_FORWARD.ordinal,
        ),
      )
    }
}
