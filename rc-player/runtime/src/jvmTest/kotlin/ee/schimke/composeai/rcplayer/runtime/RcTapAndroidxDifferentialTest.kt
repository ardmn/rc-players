package ee.schimke.composeai.rcplayer.runtime

import kotlin.random.Random
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * Drives AndroidX's real `PointerInputRouter` ([RcAndroidxClickOracle], with only the overrides of
 * our documented differences) and [RcPointerRouter] with the same generated scenarios. Every step
 * must be equal: the clicks of each frame and of each event, and the claim of each down.
 */
class RcTapAndroidxDifferentialTest {
  @Test
  fun theActionsRunInTheOrderAndroidxRunsThemWhenAFrameIsPaintedBeforeEveryEvent() {
    compareAllSequences(deliverWakes = false)
  }

  @Test
  fun theActionsRunInTheOrderAndroidxRunsThemWhenAFrameIsPaintedAtEveryLongPressDeadline() {
    compareAllSequences(deliverWakes = true)
  }

  @Test
  fun aSingleTapRunsTheSingleInBothRouters() {
    val box = node("box", boxFrame(), modifier(RcClickActionType.SINGLE, "single"))
    val sequence =
      Sequence(
        seed = -1,
        root = document(box),
        steps =
          listOf(
            PointerStep(RcAndroidxClickOracle.DOWN, START_MILLIS, INSIDE_X, INSIDE_Y),
            PointerStep(
              RcAndroidxClickOracle.UP,
              START_MILLIS + TAP_HOLD_MILLIS,
              INSIDE_X,
              INSIDE_Y,
            ),
          ),
      )

    val run = play(sequence, deliverWakes = false)

    assertEquals(listOf(OracleClick("box", "single")), run.oracle.flatMap { it.clicks })
    assertEquals(run.oracle, run.ours)
  }

  @Test
  fun anAccessibilityClickOnAHiddenComponentReachesNoChildInEitherRouter() {
    val child =
      node(
        "child",
        boxFrame(),
        modifier(RcClickActionType.SINGLE, "single"),
        modifier(RcClickActionType.CLICK, "click"),
      )
    val sequence =
      Sequence(
        seed = -1,
        root = document(node("parent", boxFrame(), children = listOf(child))),
        steps =
          listOf(
            VisibilityStep(START_MILLIS, "parent", visible = false),
            SemanticStep(START_MILLIS + TAP_HOLD_MILLIS, "parent"),
          ),
      )

    val run = play(sequence, deliverWakes = false)

    assertEquals(emptyList(), run.oracle.flatMap { it.clicks })
    assertEquals(run.oracle, run.ours)
  }

  @Test
  fun aSingleInsertedBeforeAFiredLongPressThatIsThenRemovedRunsOnTheNextTap() {
    val box = node("box", boxFrame(), modifier(RcClickActionType.LONG, "long"))
    val sequence =
      Sequence(
        seed = -1,
        root = document(box),
        steps = longPressThenReplaceItWith(modifier(RcClickActionType.SINGLE, "single"), index = 0),
      )

    forBothWakeModes {
      assertBothRoutersRun(
        sequence,
        listOf(OracleClick("box", "long"), OracleClick("box", "single")),
        deliverWakes = it,
      )
    }
  }

  @Test
  fun aDownOnAComponentWithNoClickModifierIsNotClaimedWhenTheFiredLongPressWasRemoved() {
    val longBox = node("longBox", boxFrame(), modifier(RcClickActionType.LONG, "long"))
    val plainBox = node("plainBox", boxFrame(left = SECOND_BOX_LEFT_PX))
    val sequence =
      Sequence(
        seed = -1,
        root = document(longBox, plainBox),
        steps =
          listOf(
            PointerStep(RcAndroidxClickOracle.DOWN, START_MILLIS, INSIDE_X, INSIDE_Y),
            PointerStep(RcAndroidxClickOracle.MOVE, firedAt(), INSIDE_X, INSIDE_Y),
            RemoveModifierStep(firedAt(), "longBox", "long"),
            PointerStep(
              RcAndroidxClickOracle.DOWN,
              firedAt() + TAP_HOLD_MILLIS,
              SECOND_BOX_LEFT_PX + INSIDE_X,
              INSIDE_Y,
            ),
          ),
      )

    forBothWakeModes {
      val run = play(sequence, deliverWakes = it)
      assertEquals(
        listOf<Boolean?>(true, null, null, false),
        run.oracle.map { outcome -> outcome.isClaimed },
      )
      assertEquals(run.oracle, run.ours)
    }
  }

  @Test
  fun aSingleRemovedAndInsertedAgainWithTheSameNameHasNoPress() {
    val sequence =
      Sequence(
        seed = -1,
        root = document(node("box", boxFrame(), modifier(RcClickActionType.SINGLE, "single"))),
        steps =
          listOf(
            PointerStep(RcAndroidxClickOracle.DOWN, START_MILLIS, INSIDE_X, INSIDE_Y),
            RemoveModifierStep(START_MILLIS + 1, "box", "single"),
            InsertModifierStep(
              START_MILLIS + 2,
              "box",
              0,
              modifier(RcClickActionType.SINGLE, "single"),
            ),
            PointerStep(
              RcAndroidxClickOracle.UP,
              START_MILLIS + TAP_HOLD_MILLIS,
              INSIDE_X,
              INSIDE_Y,
            ),
          ),
      )

    forBothWakeModes { assertBothRoutersRun(sequence, emptyList(), deliverWakes = it) }
  }

  @Test
  fun aDoubleRemovedAndInsertedAgainWithTheSameNameForgetsItsFirstTap() {
    val sequence =
      Sequence(
        seed = -1,
        root = document(node("box", boxFrame(), modifier(RcClickActionType.DOUBLE, "double"))),
        steps =
          listOf(
            PointerStep(RcAndroidxClickOracle.DOWN, START_MILLIS, INSIDE_X, INSIDE_Y),
            PointerStep(
              RcAndroidxClickOracle.UP,
              START_MILLIS + TAP_HOLD_MILLIS,
              INSIDE_X,
              INSIDE_Y,
            ),
            RemoveModifierStep(START_MILLIS + QUICK_GAP_MILLIS, "box", "double"),
            InsertModifierStep(
              START_MILLIS + QUICK_GAP_MILLIS,
              "box",
              0,
              modifier(RcClickActionType.DOUBLE, "double"),
            ),
            PointerStep(
              RcAndroidxClickOracle.DOWN,
              START_MILLIS + 2 * QUICK_GAP_MILLIS,
              INSIDE_X,
              INSIDE_Y,
            ),
            PointerStep(
              RcAndroidxClickOracle.UP,
              START_MILLIS + 2 * QUICK_GAP_MILLIS + TAP_HOLD_MILLIS,
              INSIDE_X,
              INSIDE_Y,
            ),
          ),
      )

    forBothWakeModes { assertBothRoutersRun(sequence, emptyList(), deliverWakes = it) }
  }

  @Test
  fun aHiddenRootHidesItsChildrenFromTheHitTestInBothRouters() {
    val child = node("child", boxFrame(), modifier(RcClickActionType.SINGLE, "single"))
    val sequence =
      Sequence(
        seed = -1,
        root = document(child),
        steps =
          listOf(
            VisibilityStep(START_MILLIS, "document", visible = false),
            PointerStep(RcAndroidxClickOracle.DOWN, START_MILLIS, INSIDE_X, INSIDE_Y),
          ),
      )

    forBothWakeModes {
      val run = play(sequence, deliverWakes = it)
      assertEquals(listOf<Boolean?>(null, false), run.oracle.map { outcome -> outcome.isClaimed })
      assertEquals(run.oracle, run.ours)
    }
  }

  /** A press on the box that a long press fires in, then [replacement] listed at [index]. */
  private fun longPressThenReplaceItWith(replacement: RectModifier, index: Int): List<Step> =
    listOf(
      PointerStep(RcAndroidxClickOracle.DOWN, START_MILLIS, INSIDE_X, INSIDE_Y),
      PointerStep(RcAndroidxClickOracle.MOVE, firedAt(), INSIDE_X, INSIDE_Y),
      InsertModifierStep(firedAt(), "box", index, replacement),
      RemoveModifierStep(firedAt(), "box", "long"),
      PointerStep(RcAndroidxClickOracle.DOWN, firedAt() + TAP_HOLD_MILLIS, INSIDE_X, INSIDE_Y),
      PointerStep(
        RcAndroidxClickOracle.UP,
        firedAt() + 2 * TAP_HOLD_MILLIS,
        INSIDE_X,
        INSIDE_Y,
      ),
    )

  /** The time just past the long-press timeout of a press that went down at [START_MILLIS]. */
  internal fun firedAt() = START_MILLIS + oracleConfig.longPressTimeoutMillis + 1

  internal fun forBothWakeModes(check: (deliverWakes: Boolean) -> Unit) {
    check(false)
    check(true)
  }

  internal fun assertBothRoutersRun(
    sequence: Sequence,
    expected: List<OracleClick>,
    deliverWakes: Boolean,
  ) {
    val run = play(sequence, deliverWakes)

    val ran =
      run.oracle.flatMap { outcome -> outcome.frames.flatMap { it.clicks } + outcome.clicks }
    assertEquals(expected, ran, "deliverWakes=$deliverWakes")
    assertEquals(run.oracle, run.ours, "deliverWakes=$deliverWakes")
  }

  private fun compareAllSequences(deliverWakes: Boolean) {
    val unequal = mutableListOf<String>()
    val covered = sortedMapOf<String, Int>()
    for (seed in 0 until SEQUENCE_COUNT) {
      val sequence = generate(seed)
      val run = play(sequence, deliverWakes)
      val index = run.oracle.indices.firstOrNull { run.oracle[it] != run.ours[it] }
      if (index != null) unequal += sequence.label(run, index)
      sequence.features(run.oracle).forEach { covered.merge(it, 1, Int::plus) }
    }
    println(
      "deliverWakes=$deliverWakes: $SEQUENCE_COUNT sequences, unequal ${unequal.size}, $covered",
    )
    assertEquals(emptyList(), unequal.take(MISMATCHES_SHOWN), "${unequal.size} unequal")
    // Frames are painted at deadlines only when the wakes are delivered.
    val required = if (deliverWakes) FEATURES else FEATURES - FRAME_CLICKS
    required.forEach { feature ->
      assertTrue(
        (covered[feature] ?: 0) * MIN_COVERAGE_ONE_IN >= SEQUENCE_COUNT,
        "too few sequences with '$feature': $covered",
      )
    }
  }

  /**
   * What the scenario exercised that the oracle's outcome shows, to keep the generator honest. A
   * gesture is open from its down to its up, cancel or a new document.
   */
  private fun Sequence.features(oracle: List<StepOutcome>): List<String> = buildList {
    if (oracle.any { it.clicks.isNotEmpty() }) add(EVENT_CLICKS)
    if (oracle.any { it.frames.isNotEmpty() }) add(FRAME_CLICKS)
    if (oracle.any { it.isClaimed == true }) add(CLAIMED_DOWN)
    if (oracle.any { it.isClaimed == false }) add(UNCLAIMED_DOWN)
    var currentRoot = root
    val heldKeys = mutableMapOf<Int, Set<String>>()
    for (step in steps) {
      when (step) {
        is PointerStep ->
          when (step.subtype) {
            RcAndroidxClickOracle.DOWN -> {
              if (heldKeys.isNotEmpty()) add(SECOND_DOWN)
              val hitKeys = rcHitPath(currentRoot, step.x, step.y).map { it.key.toString() }
              heldKeys[step.pointer] = heldKeys[step.pointer].orEmpty() + hitKeys
              if (heldKeys.size >= THREE_FINGERS_COUNT) add(THREE_FINGERS)
              val hitNodes = currentRoot.allNodes().filter { it.key in hitKeys }
              if (hitNodes.any { it.consumerPosition != null }) add(CONSUMER)
            }
            RcAndroidxClickOracle.UP -> heldKeys.remove(step.pointer)
            RcAndroidxClickOracle.CANCEL -> {
              if (heldKeys.size >= 2) add(CANCEL_WITH_TWO_FINGERS)
              heldKeys.clear()
            }
            RcAndroidxClickOracle.MOVE ->
              if (
                heldKeys[step.pointer].orEmpty().any { key -> consumerKeyOf(currentRoot) == key }
              ) {
                add(CONSUMED_MOVE)
              }
          }
        is VisibilityStep -> currentRoot = currentRoot.withVisible(step.key, step.visible)
        is ReplaceStep -> {
          currentRoot = step.root
          heldKeys.clear()
        }
        is InsertModifierStep -> {
          if (heldKeys.values.any { step.nodeKey in it }) add(INSERTED_ON_HELD_PATH)
          currentRoot =
            currentRoot.withModifiers(step.nodeKey) {
              it.toMutableList().apply { add(step.index, step.modifier) }
            }
        }
        is RemoveModifierStep -> {
          if (heldKeys.values.any { step.nodeKey in it }) add(REMOVED_ON_HELD_PATH)
          currentRoot =
            currentRoot.withModifiers(step.nodeKey) { list ->
              list.filter { it.name != step.modifierName }
            }
        }
        is SemanticStep -> add(ACCESSIBILITY_CLICK)
      }
    }
    if (steps.any { it is ReplaceStep }) add(REPLACED_DOCUMENT)
    if (steps.any { it is VisibilityStep }) add(VISIBILITY_CHANGE)
  }
    .distinct()

  private fun consumerKeyOf(root: RectNode): String? =
    root.allNodes().firstOrNull { it.consumerPosition != null }?.key

  // The runs.

  /** The two routers' outcomes for each step of one scenario. */
  private class Run(val oracle: List<StepOutcome>, val ours: List<StepOutcome>)

  /**
   * Plays [sequence] on both routers, the oracle first (ours is told its consumer's position).
   * Without [deliverWakes] the oracle paints a frame before every pointer event, the up too, and
   * that frame fires every due LONG, so our core delivers every due deadline before any event (the
   * condition this rule is pinned under); with it, at every long-press deadline.
   */
  private fun play(sequence: Sequence, deliverWakes: Boolean): Run {
    val oracle = RcAndroidxClickOracle(sequence.root)
    val longPressTimeout = oracle.config.longPressTimeoutMillis
    val deadlines = sortedSetOf<Long>()
    var previousMillis = Long.MIN_VALUE

    /** A frame at [timeMillis]; what its paint ran. */
    fun paintFrameAt(timeMillis: Long): List<OracleClick> {
      val before = oracle.clicks.size
      oracle.moveClockTo(timeMillis)
      oracle.paintFrame()
      return oracle.clicks.drop(before)
    }

    val oracleHeld = sortedSetOf<Int>()

    fun oracleStep(step: Step): StepOutcome {
      val frames = mutableListOf<FrameClicks>()
      var clicksBeforeStep = emptyList<OracleClick>()
      if (deliverWakes) {
        deadlines.subSet(previousMillis, true, step.timeMillis, true).toList().forEach {
          frames.addIfAny(FrameClicks(it, paintFrameAt(it)))
          deadlines.remove(it)
        }
      } else if (step is PointerStep) {
        clicksBeforeStep = paintFrameAt(step.timeMillis)
      }
      oracle.moveClockTo(step.timeMillis)
      val before = oracle.clicks.size
      var isClaimed: Boolean? = null
      when (step) {
        is PointerStep ->
          when (step.subtype) {
            RcAndroidxClickOracle.CANCEL -> {
              // AndroidX cancels one finger per event; ours ends every finger in one call.
              oracleHeld.forEach { oracle.route(step.subtype, step.x, step.y, pointer = it) }
              oracleHeld.clear()
            }
            else -> {
              val reachedHandler = oracle.route(step.subtype, step.x, step.y, step.pointer)
              if (step.subtype == RcAndroidxClickOracle.DOWN) {
                oracleHeld += step.pointer
                isClaimed = reachedHandler
                deadlines += step.timeMillis + longPressTimeout
              }
              if (step.subtype == RcAndroidxClickOracle.UP) oracleHeld -= step.pointer
            }
          }
        is VisibilityStep -> oracle.setVisible(step.key, step.visible)
        is ReplaceStep -> {
          oracle.replaceDocument(step.root)
          oracleHeld.clear()
        }
        is SemanticStep -> oracle.semanticClick(step.key)
        is InsertModifierStep -> oracle.insertModifier(step.nodeKey, step.index, step.modifier)
        is RemoveModifierStep -> oracle.removeModifier(step.nodeKey, step.modifierName)
      }
      val stepClicks = oracle.clicks.drop(before)
      if (deliverWakes && (step is VisibilityStep || step is ReplaceStep)) {
        frames.addIfAny(FrameClicks(step.timeMillis, paintFrameAt(step.timeMillis)))
      }
      previousMillis = step.timeMillis
      return StepOutcome(
        frames = frames,
        clicks = clicksBeforeStep + stepClicks,
        isClaimed = isClaimed,
      )
    }

    var root = sequence.root
    var layout = RectLayout(root, oracleConfig)
    val router = RcPointerRouter(layout.targetOf(root))
    var now = Long.MIN_VALUE
    val heldKeys = mutableMapOf<Int, Set<String>>()

    /** Delivers every wake due by [timeMillis], as the player does; a wake is delivered once. */
    fun wakeFramesUpTo(timeMillis: Long, frames: MutableList<FrameClicks>) {
      if (!deliverWakes) return
      var previousWake: Long? = null
      while (true) {
        val wakeAt = router.wakeAtMillis?.takeIf { it <= timeMillis && it != previousWake } ?: break
        previousWake = wakeAt
        val frameMillis = maxOf(wakeAt, now)
        frames.addIfAny(FrameClicks(frameMillis, router.onDeadline(frameMillis).map(::oracleClick)))
      }
    }

    fun oursStep(step: Step, consumerKey: String?, consumerPosition: Int): StepOutcome {
      val frames = mutableListOf<FrameClicks>()
      wakeFramesUpTo(step.timeMillis, frames)
      now = step.timeMillis
      var isClaimed: Boolean? = null
      val fired =
        when (step) {
          is PointerStep ->
            when (step.subtype) {
              RcAndroidxClickOracle.DOWN -> {
                heldKeys[step.pointer] =
                  heldKeys[step.pointer].orEmpty() +
                    rcHitPath(root, step.x, step.y).map { it.key.toString() }
                val consumedAt = consumerKey?.takeIf { it in heldKeys.getValue(step.pointer) }
                val result =
                  router.down(
                    timeMillis = step.timeMillis,
                    x = step.x,
                    y = step.y,
                    pointer = step.pointer,
                    consumedAt = consumedAt,
                    consumerPosition = consumerPosition,
                  )
                isClaimed = result.isClaimed
                result.fired
              }
              RcAndroidxClickOracle.MOVE ->
                router.move(
                  timeMillis = step.timeMillis,
                  x = step.x,
                  y = step.y,
                  pointer = step.pointer,
                  consumed = consumerKey != null && consumerKey in heldKeys[step.pointer].orEmpty(),
                )
              RcAndroidxClickOracle.UP ->
                router
                  .up(
                    timeMillis = step.timeMillis,
                    x = step.x,
                    y = step.y,
                    pointer = step.pointer,
                    consumedAt = consumerKey?.takeIf { it in heldKeys[step.pointer].orEmpty() },
                    consumerPosition = consumerPosition,
                  )
                  .also { heldKeys.remove(step.pointer) }
              else -> router.cancel(timeMillis = step.timeMillis).also { heldKeys.clear() }
            }
          is VisibilityStep -> {
            root = root.withVisible(step.key, step.visible)
            layout.set(root)
            wakeFramesUpTo(step.timeMillis, frames)
            emptyList()
          }
          is ReplaceStep -> {
            root = step.root
            layout = RectLayout(root, oracleConfig)
            router.replaceDocument(layout.targetOf(root))
            heldKeys.clear()
            wakeFramesUpTo(step.timeMillis, frames)
            emptyList()
          }
          is SemanticStep -> router.semanticClick(step.key)
          is InsertModifierStep -> {
            root =
              root.withModifiers(step.nodeKey) {
                it.toMutableList().apply { add(step.index, step.modifier) }
              }
            layout.set(root)
            emptyList()
          }
          is RemoveModifierStep -> {
            root =
              root.withModifiers(step.nodeKey) { list ->
                list.filter { it.name != step.modifierName }
              }
            layout.set(root)
            emptyList()
          }
        }
      return StepOutcome(frames = frames, clicks = fired.map(::oracleClick), isClaimed = isClaimed)
    }

    val oracleOutcomes = mutableListOf<StepOutcome>()
    val oursOutcomes = mutableListOf<StepOutcome>()
    for (step in sequence.steps) {
      val consumerKey = root.allNodes().firstOrNull { it.consumerPosition != null }?.key
      val consumerPosition =
        consumerKey?.let(oracle::consumerPosition) ?: LISTED_AFTER_ALL_MODIFIERS
      oracleOutcomes += oracleStep(step)
      oursOutcomes += oursStep(step, consumerKey, consumerPosition)
    }
    return Run(oracle = oracleOutcomes, ours = oursOutcomes)
  }

  private fun oracleClick(click: RcFiredClick) =
    OracleClick(click.nodeKey.toString(), click.modifierKey.toString())

  private fun MutableList<FrameClicks>.addIfAny(frame: FrameClicks) {
    if (frame.clicks.isNotEmpty()) add(frame)
  }

  private val oracleConfig = RcAndroidxClickOracle(document()).config

  // Generation.

  private fun Sequence.label(run: Run, index: Int): String {
    return "seed $seed, first difference at step $index ${steps[index].describe()}\n" +
      "  oracle ${run.oracle[index]}\n  ours   ${run.ours[index]}\n" +
      "  steps ${steps.take(index + 1).map { it.describe() }}\n  document ${root.describe()}\n"
  }

  private fun Step.describe() =
    when (this) {
      is PointerStep ->
        "${listOf("DOWN", "UP", "MOVE", "CANCEL")[subtype]}#$pointer@$timeMillis" +
          "(${x.toInt()},${y.toInt()})"
      is VisibilityStep -> "${if (visible) "show" else "hide"} $key@$timeMillis"
      is ReplaceStep -> "replace@$timeMillis ${root.describe()}"
      is SemanticStep -> "semantic $key@$timeMillis"
      is InsertModifierStep ->
        "insert ${modifier.name}:${modifier.type} at $index of $nodeKey@$timeMillis"
      is RemoveModifierStep -> "remove $modifierName of $nodeKey@$timeMillis"
    }

  private fun RectNode.describe(): String =
    "$key$frame${if (visible) "" else "hidden"}${modifiers.map { "${it.name}:${it.type}" }}" +
      (consumerPosition?.let { "consumer@$it" } ?: "") +
      children.joinToString(prefix = "{", postfix = "}") { it.describe() }

  /**
   * A scenario of gestures, layout changes (modifier lists too, in a press, up to two between two
   * events), accessibility clicks and a consumer. It cannot drive per-modifier frames, a consumer
   * on a node with no click modifier, two consumers, or a component leaving the layout.
   */
  private fun generate(seed: Int): Sequence {
    val random = Random(seed)
    var root = randomDocument(random)
    val firstRoot = root
    var now = START_MILLIS
    var insertedModifiers = 0 // lint-ok: R22 incremented where a modifier is inserted
    val steps = mutableListOf<Step>()

    /** Now and then a layout change, an accessibility click or a new document. */
    fun maybeInsertOneLayoutStep() {
      val nodes = root.allNodes()
      when (random.nextInt(LAYOUT_STEP_ONE_IN)) {
        0 -> {
          val node = nodes.drop(1).randomOrNull(random) ?: return
          steps += VisibilityStep(now, node.key, visible = !node.visible)
          root = root.withVisible(node.key, !node.visible)
        }
        1 -> steps += SemanticStep(now, nodes.random(random).key)
        2 ->
          if (random.nextInt(REPLACE_ONE_IN) == 0) {
            root = randomDocument(random)
            steps += ReplaceStep(now, root)
          }
        in INSERT_CASES -> {
          val node = nodes.drop(1).randomOrNull(random) ?: return
          val index = random.nextInt(0, node.modifiers.size + 1)
          val type = RcClickActionType.entries.random(random)
          val inserted = modifier(type, "${node.key}+${insertedModifiers++}", node.frame)
          steps += InsertModifierStep(now, node.key, index, inserted)
          root = root.withModifiers(node.key) { it.toMutableList().apply { add(index, inserted) } }
        }
        in REMOVE_CASES -> {
          val removable =
            nodes.drop(1).flatMap { node ->
              // A consumer's node keeps a click modifier: the adapter claims for other handlers.
              if (node.consumerPosition != null && node.modifiers.size == 1) emptyList()
              else node.modifiers.map { node to it }
            }
          val (node, removed) = removable.randomOrNull(random) ?: return
          steps += RemoveModifierStep(now, node.key, removed.name)
          root = root.withModifiers(node.key) { list -> list.filter { it.name != removed.name } }
        }
      }
    }

    /** Up to [MAX_LAYOUT_STEPS_BETWEEN_EVENTS] layout steps between two pointer events. */
    fun maybeInsertLayoutStep() =
      repeat(MAX_LAYOUT_STEPS_BETWEEN_EVENTS) { maybeInsertOneLayoutStep() }

    repeat(random.nextInt(1, MAX_GESTURES + 1)) {
      now += GAPS.random(random)
      val unlanded =
        ArrayDeque(FINGER_IDS.shuffled(random).take(random.nextInt(1, MAX_FINGERS + 1)))
      val held = mutableMapOf<Int, Pair<Float, Float>>()
      var movesLeft = MAX_MOVES
      while (unlanded.isNotEmpty() || held.isNotEmpty()) {
        maybeInsertLayoutStep()
        val finger = held.keys.randomOrNull(random)
        when {
          unlanded.isNotEmpty() && (finger == null || random.nextBoolean()) -> {
            val landing = unlanded.removeFirst()
            val point = randomPoint(random, root.allNodes().drop(1))
            held[landing] = point
            steps +=
              PointerStep(RcAndroidxClickOracle.DOWN, now, point.first, point.second, landing)
          }
          finger != null && movesLeft > 0 && random.nextInt(MOVE_ONE_IN) == 0 -> {
            movesLeft--
            val here = held.getValue(finger)
            val point =
              if (random.nextBoolean()) here else randomPoint(random, root.allNodes().drop(1))
            held[finger] = point
            steps += PointerStep(RcAndroidxClickOracle.MOVE, now, point.first, point.second, finger)
          }
          finger != null && random.nextInt(CANCEL_ONE_IN) == 0 -> {
            val point = held.getValue(finger)
            steps +=
              PointerStep(RcAndroidxClickOracle.CANCEL, now, point.first, point.second, finger)
            held.clear()
            unlanded.clear()
          }
          finger != null -> {
            val point = held.getValue(finger)
            steps += PointerStep(RcAndroidxClickOracle.UP, now, point.first, point.second, finger)
            held.remove(finger)
          }
        }
        now += HOLDS.random(random)
      }
    }
    return Sequence(seed = seed, root = firstRoot, steps = steps)
  }

  private fun randomPoint(random: Random, boxes: List<RectNode>): Pair<Float, Float> {
    val box = boxes.randomOrNull(random)?.frame
    return if (box == null || random.nextInt(4) == 0) {
      random.nextInt(0, DOCUMENT_SIZE_PX.toInt()).toFloat() to
        random.nextInt(0, DOCUMENT_SIZE_PX.toInt()).toFloat()
    } else {
      (box.left + random.nextInt(0, box.width.toInt())) to
        (box.top + random.nextInt(0, box.height.toInt()))
    }
  }

  private fun randomDocument(random: Random): RectNode {
    val plain =
      document(
        *Array(random.nextInt(1, MAX_TOP_LEVEL_BOXES + 1)) { randomBox(random, "n$it", depth = 0) },
      )
    val consumerNode =
      plain.allNodes().drop(1).filter { it.modifiers.isNotEmpty() }.randomOrNull(random)
    return if (consumerNode == null || random.nextInt(CONSUMER_ONE_IN) != 0) {
      plain
    } else {
      plain.withConsumer(consumerNode.key, random.nextInt(0, consumerNode.modifiers.size + 1))
    }
  }

  private fun RectNode.withConsumer(key: String, position: Int): RectNode =
    copy(
      consumerPosition = if (this.key == key) position else consumerPosition,
      children = children.map { it.withConsumer(key, position) },
    )

  private fun randomBox(random: Random, key: String, depth: Int): RectNode {
    val size = random.nextInt(MIN_BOX_PX, MAX_BOX_PX + 1).toFloat()
    val left = random.nextInt(0, (DOCUMENT_SIZE_PX - size).toInt()).toFloat()
    val top = random.nextInt(0, (DOCUMENT_SIZE_PX - size).toInt()).toFloat()
    val frame = boxFrame(size = size, left = left, top = top)
    val children =
      if (depth < MAX_DEPTH && random.nextBoolean()) {
        List(random.nextInt(1, MAX_CHILDREN + 1)) { index ->
          randomBox(random, "$key.$index", depth = depth + 1).insideOf(frame, random)
        }
      } else {
        emptyList()
      }
    return node(
      key,
      frame,
      *RcClickActionType.entries
        .shuffled(random)
        .take(random.nextInt(0, MAX_MODIFIERS + 1))
        .let { types ->
          // One CLICK box in 40 has a second CLICK: the case of the difference "two CLICK modifiers
          // of one component".
          if (RcClickActionType.CLICK in types && random.nextInt(SECOND_CLICK_ONE_IN) == 0)
            types + RcClickActionType.CLICK
          else types
        }
        .mapIndexed { index, type -> modifier(type, "$key#$index", frame) }
        .toTypedArray(),
      children = children,
      visible = random.nextInt(HIDDEN_ONE_IN) != 0,
    )
  }

  /** The same box moved and cut to lie inside [parent] (children of AndroidX boxes are inside). */
  private fun RectNode.insideOf(parent: RectFrame, random: Random): RectNode {
    val size = maxOf(minOf(frame.width, parent.width / 2), 1f)
    val left = parent.left + random.nextInt(0, (parent.width - size).toInt() + 1)
    val top = parent.top + random.nextInt(0, (parent.height - size).toInt() + 1)
    val inside = boxFrame(size = size, left = left, top = top)
    return copy(
      frame = inside,
      modifiers = modifiers.map { modifier(it.type, it.name, inside) },
      children = children.map { it.insideOf(inside, random) },
    )
  }

  internal companion object {
    const val SEQUENCE_COUNT = 20000
    const val MISMATCHES_SHOWN = 3
    const val MIN_COVERAGE_ONE_IN = 100
    const val CONSUMER_ONE_IN = 3
    const val SECOND_CLICK_ONE_IN = 40
    const val CANCEL_ONE_IN = 5
    const val HIDDEN_ONE_IN = 8
    const val LAYOUT_STEP_ONE_IN = 12
    const val MAX_LAYOUT_STEPS_BETWEEN_EVENTS = 2
    const val REPLACE_ONE_IN = 4
    val INSERT_CASES = 3..4
    val REMOVE_CASES = 5..6

    const val EVENT_CLICKS = "an event ran a click"
    const val FRAME_CLICKS = "a frame ran a click"
    const val CLAIMED_DOWN = "a claimed down"
    const val UNCLAIMED_DOWN = "an unclaimed down"
    const val SECOND_DOWN = "a down while another finger was down"
    const val THREE_FINGERS = "three fingers down at once"
    const val CANCEL_WITH_TWO_FINGERS = "a cancel with two fingers down"
    const val CONSUMED_MOVE = "a move on a path with a consumer"
    const val CONSUMER = "a down on a path with a consumer"
    const val INSERTED_ON_HELD_PATH = "a modifier inserted on the held path"
    const val REMOVED_ON_HELD_PATH = "a modifier removed on the held path"
    const val REPLACED_DOCUMENT = "a document replaced"
    const val VISIBILITY_CHANGE = "a visibility change"
    const val ACCESSIBILITY_CLICK = "an accessibility click"
    val FEATURES =
      listOf(
        EVENT_CLICKS,
        FRAME_CLICKS,
        CLAIMED_DOWN,
        UNCLAIMED_DOWN,
        SECOND_DOWN,
        THREE_FINGERS,
        CANCEL_WITH_TWO_FINGERS,
        CONSUMED_MOVE,
        CONSUMER,
        INSERTED_ON_HELD_PATH,
        REMOVED_ON_HELD_PATH,
        REPLACED_DOCUMENT,
        VISIBILITY_CHANGE,
        ACCESSIBILITY_CLICK,
      )
    const val START_MILLIS = 9_000L
    const val MAX_GESTURES = 4
    const val MAX_MOVES = 3
    const val MAX_FINGERS = 3
    const val THREE_FINGERS_COUNT = 3
    const val MOVE_ONE_IN = 3

    /** Finger ids: the first slots and the last one, 31 (`HitPathTrackerTest.kt:554`). */
    val FINGER_IDS = listOf(0, 1, 2, 5, 31)
    const val MAX_TOP_LEVEL_BOXES = 3
    const val MAX_CHILDREN = 2
    const val MAX_DEPTH = 2
    const val MAX_MODIFIERS = 4
    const val MIN_BOX_PX = 60
    const val MAX_BOX_PX = 200

    /** Times around the oracle's timeouts: 300 ms double tap, 400 ms long press. */
    val GAPS = listOf(1L, 20L, 50L, 299L, 300L, 301L, 399L, 400L, 401L, 700L)
    val HOLDS = listOf(1L, 10L, 100L, 299L, 300L, 301L, 399L, 400L, 401L, 600L, 1200L)
  }
}
