package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcLoopOperation
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import kotlin.math.max
import kotlin.math.min

/**
 * The loop operations a paint may run in all: AndroidX `Limits.MAX_OP_COUNT` (Limits.java:24),
 * which AndroidX spends on every operation and throws past; here only loops spend it, and stop.
 * Swift twin: `NativeSwiftDocumentDecoder.maxOpCount`.
 */
private const val MAX_OP_COUNT = 20_000

/** The paint rank of a drawing painted at no operation the document holds: after every other. */
private const val UNRANKED = Int.MAX_VALUE

/**
 * A drawing pass counts its loops after what earlier-painted drawings hold, as AndroidX counts a
 * paint (RemoteContext.java:1144). Composing thread. Cost: see [heldByDrawingsPaintedBefore].
 */
internal class RcLoopBudget(
  private val documentOperations: List<RcOperation>,
  private val requestRepaint: (drawingKeys: List<Any>) -> Unit,
) {
  /** A top-level drawing's passes: what they ran, and whether one is in progress. */
  private class DrawingPasses(val drawingKey: Any, val paintRank: Int) {
    /** What its last complete pass ran. */
    var lastPassOperations = 0

    /** What the pass before its last ran: whether the last fell or grew. */
    var previousPassOperations = 0

    /** What its pass in progress has run so far. */
    var currentPassOperations = 0

    /** Whether a pass of it is in progress: from its first loop until the nest it ran in ends. */
    var inProgress = false

    /** Whether its pass in progress has stopped a loop for want of budget. */
    var currentPassCutShort = false

    /** Whether it was released while its pass was in progress: it goes when that pass ends. */
    var releaseWhenPassEnds = false

    /** The last totals of the drawings painted before it, as of [lastTotalsVersion]. */
    var lastTotalsPaintedBefore = 0

    /** The [RcLoopBudget.lastTotalsVersion] [lastTotalsPaintedBefore] was summed at. */
    var lastTotalsVersion = -1

    /** What it holds of the budget: a pass in progress holds at least its last pass's total. */
    val heldOperations: Int
      get() = if (inProgress) max(lastPassOperations, currentPassOperations) else lastPassOperations
  }

  /**
   * One entry into [inPass]: the drawing it draws, if painted, and what is charged to it. Reused
   * from one entry at its depth to the next, so a pass allocates nothing.
   */
  private class PassEntry {
    /** The drawing it draws; null for an unpainted one, whose loops run no pass. */
    var drawingKey: Any? = null

    /** The document operation the drawing paints at, which orders it among the drawings. */
    var paintedAt: RcOperation? = null

    /** The drawing's passes, from the entry's first loop on. */
    var drawingPasses: DrawingPasses? = null

    /** What the drawings painted before it hold; [NOT_COUNTED] until its first loop pass. */
    var heldByEarlierDrawings = NOT_COUNTED
  }

  /** The document positions of its loops, in order. O(N) once. */
  private val documentLoopPositions: List<Int> by lazy {
    documentOperations.indices.filter { documentOperations[it] is RcLoopOperation }
  }

  /** Whether the document holds a loop; macros and functions expand only what it holds. */
  val documentHasLoops: Boolean
    get() = documentLoopPositions.isNotEmpty()

  /** Bumped whenever a drawing's last total changes or a drawing is forgotten. */
  private var lastTotalsVersion = 0

  /** Each live drawing that ran a loop, by the key its host gave it. */
  private val drawings = HashMap<Any, DrawingPasses>()

  /**
   * Live drawings whose last pass stopped a loop for want of budget: they draw more once it frees.
   */
  private val cutShortDrawings = HashSet<DrawingPasses>()

  /** The drawings a repaint is to redraw, gathered until the nest or release ends. */
  private val drawingsToRedraw = LinkedHashSet<Any>()

  /** The [inPass] entries, those below [passDepth] in progress, innermost last. */
  private val passEntries = ArrayList<PassEntry>()

  /** How many [inPass] entries are in progress. */
  private var passDepth = 0

  /**
   * How many passes and loops outside any drawing are in progress. Together they are one nest:
   * whatever a nest runs stays within the budget, and the drawings it started end with it.
   */
  private var nestDepth = 0

  /** What the nest in progress has run. */
  private var operationsSpentInNest = 0

  /** The drawings whose passes the nest in progress started, in the order they started. */
  private val passesStartedInNest = ArrayList<DrawingPasses>()

  /**
   * Runs [block] as a pass of the drawing keyed [drawingKey], painted at [paintedAt]. Painted, its
   * loops count; unpainted (INVISIBLE), the drawing is released and its loops run no pass. Drawn
   * again inside the same nest (`DrawContent` in a loop), it adds to one pass.
   */
  fun <T> inPass(drawingKey: Any, paintedAt: RcOperation?, painted: Boolean, block: () -> T): T {
    if (!painted) release(drawingKey)
    return inNest {
      val passEntry = passEntries.getOrNull(passDepth) ?: PassEntry().also(passEntries::add)
      passEntry.drawingKey = drawingKey.takeIf { painted }
      passEntry.paintedAt = paintedAt
      // A drawing that ran loops before starts a pass even if it runs none now: it then holds none.
      val knownDrawingPasses = drawings[drawingKey].takeIf { painted }
      if (knownDrawingPasses != null) startPass(knownDrawingPasses)
      passEntry.drawingPasses = knownDrawingPasses
      passEntry.heldByEarlierDrawings = NOT_COUNTED
      passDepth++
      try {
        block()
      } finally {
        passDepth--
        passEntry.drawingKey = null
        passEntry.paintedAt = null
        passEntry.drawingPasses = null
        // What a nested pass ran may change what the enclosing one is charged.
        passEntries.getOrNull(passDepth - 1)?.heldByEarlierDrawings = NOT_COUNTED
      }
    }
  }

  /**
   * Forgets the total of the drawing keyed [drawingKey], as for a component that left the
   * composition, and repaints the drawings cut short that can use it. Released during its own pass,
   * the drawing goes when that pass ends.
   */
  fun release(drawingKey: Any) {
    val drawingPasses = drawings[drawingKey] ?: drawingPassesStartedBy(drawingKey) ?: return
    if (drawingPasses.inProgress) {
      drawingPasses.releaseWhenPassEnds = true
    } else {
      forget(drawingPasses)
      requestRepaintOfDrawingsToRedraw()
    }
  }

  /**
   * Runs [operation] as [loop], whose `takePass` spends [passCost]. In a nest outside drawings (a
   * replay) it records nothing; alone (a host without [inPass]) it is a drawing at its position.
   */
  fun runLoop(operation: RcOperation, passCost: Int, loop: (takePass: () -> Boolean) -> Unit) {
    val passEntry = passEntries.getOrNull(passDepth - 1)
    val documentPosition =
      if (passEntry == null && nestDepth == 0) loopPositions.positionOf(operation) else UNRANKED
    if (documentPosition != UNRANKED) {
      inPass(
        drawingKey = LoopOutsideDrawingKey(documentPosition = documentPosition),
        paintedAt = operation,
        painted = true,
      ) {
        runLoop(operation = operation, passCost = passCost, loop = loop)
      }
    } else {
      val drawingKey = passEntry?.drawingKey
      inNest {
        when {
          passEntry == null -> loop { spendOutsideDrawing(passCost) }
          drawingKey == null -> loop { false }
          else -> {
            val drawingPasses =
              drawingPassesInProgress(passEntry = passEntry, drawingKey = drawingKey)
            loop {
              spend(passEntry = passEntry, drawingPasses = drawingPasses, passCost = passCost)
            }
          }
        }
      }
    }
  }

  /** Runs [block] as one nest, so the loops it runs outside any drawing share one budget. */
  fun <T> inOneNest(block: () -> T): T = inNest(block)

  private inline fun <T> inNest(block: () -> T): T {
    if (nestDepth == 0) operationsSpentInNest = 0
    nestDepth++
    return try {
      block()
    } finally {
      nestDepth--
      if (nestDepth == 0) endNest()
    }
  }

  /** Starts a pass of [drawingPasses] unless one is in progress. */
  private fun startPass(drawingPasses: DrawingPasses) {
    if (drawingPasses.inProgress) return
    drawingPasses.inProgress = true
    drawingPasses.currentPassOperations = 0
    drawingPasses.currentPassCutShort = false
    passesStartedInNest += drawingPasses
  }

  /**
   * [passEntry]'s drawing, keyed [drawingKey]: recorded, and its pass started, at its first loop.
   */
  private fun drawingPassesInProgress(passEntry: PassEntry, drawingKey: Any): DrawingPasses {
    val known = passEntry.drawingPasses
    if (known != null) return known

    val drawingPasses =
      drawings.getOrPut(drawingKey) {
        val paintRank =
          (drawingKey as? LoopOutsideDrawingKey)?.documentPosition
            ?: paintRankOf(passEntry.paintedAt)
        DrawingPasses(drawingKey = drawingKey, paintRank = paintRank)
      }
    startPass(drawingPasses)
    passEntry.drawingPasses = drawingPasses
    return drawingPasses
  }

  /**
   * The drawing keyed [drawingKey] if a pass of it is in progress before its first loop: recorded
   * now, so a release reaches it. O(pass depth).
   */
  private fun drawingPassesStartedBy(drawingKey: Any): DrawingPasses? {
    val passEntry =
      (passDepth - 1 downTo 0).firstNotNullOfOrNull { depth ->
        passEntries[depth].takeIf { it.drawingKey == drawingKey }
      }
    return passEntry?.let { drawingPassesInProgress(passEntry = it, drawingKey = drawingKey) }
  }

  /** Finds a drawing's operation among all of the document's. */
  private val operationPositions = DocumentPositionsByIdentity(operations = documentOperations)

  /** Finds a loop run outside any drawing among the document's loops, which it scans alone. */
  private val loopPositions by lazy {
    DocumentPositionsByIdentity(
      operations = documentLoopPositions.map(documentOperations::get),
      documentPositions = documentLoopPositions,
    )
  }

  /**
   * The document position of [paintedAt], found by identity: equal operations in two components
   * paint at two places. [UNRANKED] for one the document does not hold.
   */
  private fun paintRankOf(paintedAt: RcOperation?): Int =
    paintedAt?.let(operationPositions::positionOf) ?: UNRANKED

  private fun spendOutsideDrawing(passCost: Int): Boolean {
    val fits = MAX_OP_COUNT - operationsSpentInNest >= passCost
    if (fits) operationsSpentInNest += passCost
    return fits
  }

  /**
   * Spends [passCost] if both the nest and [drawingPasses] have it left; the drawing has what the
   * drawings painted before it and its own pass so far leave.
   */
  private fun spend(passEntry: PassEntry, drawingPasses: DrawingPasses, passCost: Int): Boolean {
    if (passEntry.heldByEarlierDrawings == NOT_COUNTED) {
      passEntry.heldByEarlierDrawings = heldByDrawingsPaintedBefore(drawingPasses)
    }
    val leftInNest = MAX_OP_COUNT - operationsSpentInNest
    val leftInDrawing =
      MAX_OP_COUNT - passEntry.heldByEarlierDrawings - drawingPasses.currentPassOperations
    val fits = min(leftInNest, leftInDrawing) >= passCost
    if (fits) {
      operationsSpentInNest += passCost
      drawingPasses.currentPassOperations += passCost
    } else {
      drawingPasses.currentPassCutShort = true
    }
    return fits
  }

  /**
   * What the others ranked at or before [drawingPasses] hold; equal ranks have no order. Their last
   * totals are summed once per change, O(k); the growth of passes in progress, O(m) for the m
   * drawings in the nest, at each pass entry and after each nested pass.
   */
  private fun heldByDrawingsPaintedBefore(drawingPasses: DrawingPasses): Int {
    if (drawingPasses.lastTotalsVersion != lastTotalsVersion) {
      drawingPasses.lastTotalsPaintedBefore =
        drawings.values.sumOf {
          if (it.isPaintedBefore(drawingPasses)) it.lastPassOperations else 0
        }
      drawingPasses.lastTotalsVersion = lastTotalsVersion
    }
    val growthInNest = passesStartedInNest.sumOf {
      if (it.isPaintedBefore(drawingPasses)) it.heldOperations - it.lastPassOperations else 0
    }
    return drawingPasses.lastTotalsPaintedBefore + growthInNest
  }

  /** Whether this drawing is charged to [other]: another one ranked at or before it. */
  private fun DrawingPasses.isPaintedBefore(other: DrawingPasses): Boolean =
    this !== other && paintRank <= other.paintRank

  /**
   * Ends every pass the nest started, forgets the drawings released during their pass, and repaints
   * the drawings that would now draw differently: those cut short after a pass that fell, and, past
   * the budget, those holding budget after a pass that grew (they must be cut).
   */
  private fun endNest() {
    passesStartedInNest.forEach(::endPass)
    // Forgotten first, so what a released drawing held neither counts nor gets repainted.
    for (drawingPasses in passesStartedInNest) {
      if (drawingPasses.releaseWhenPassEnds) {
        val largestOfLastTwoPasses =
          max(drawingPasses.previousPassOperations, drawingPasses.lastPassOperations)
        forget(drawingPasses = drawingPasses, heldOperations = largestOfLastTwoPasses)
      }
    }
    for (drawingPasses in passesStartedInNest) {
      val lastPassOperations = drawingPasses.lastPassOperations
      when {
        drawingPasses.releaseWhenPassEnds -> Unit
        lastPassOperations < drawingPasses.previousPassOperations ->
          noteCutShortDrawingsPaintedFrom(drawingPasses)
        lastPassOperations > drawingPasses.previousPassOperations &&
          operationsHeldByDrawings() > MAX_OP_COUNT -> noteHoldersPaintedAfter(drawingPasses)
      }
    }
    passesStartedInNest.clear()
    requestRepaintOfDrawingsToRedraw()
  }

  /** Stores [drawingPasses]' pass in progress as its last. */
  private fun endPass(drawingPasses: DrawingPasses) {
    lastTotalsVersion++
    drawingPasses.inProgress = false
    drawingPasses.previousPassOperations = drawingPasses.lastPassOperations
    drawingPasses.lastPassOperations = drawingPasses.currentPassOperations
    if (drawingPasses.currentPassCutShort) {
      cutShortDrawings += drawingPasses
    } else {
      cutShortDrawings -= drawingPasses
    }
  }

  /**
   * Drops [drawingPasses], noting the drawings cut short that can use the [heldOperations] it held.
   */
  private fun forget(
    drawingPasses: DrawingPasses,
    heldOperations: Int = drawingPasses.heldOperations,
  ) {
    drawings.remove(drawingPasses.drawingKey)
    lastTotalsVersion++
    cutShortDrawings -= drawingPasses
    if (heldOperations > 0) noteCutShortDrawingsPaintedFrom(drawingPasses)
  }

  /** Notes the drawings other than [drawingPasses], painted at or after it, that were cut short. */
  private fun noteCutShortDrawingsPaintedFrom(drawingPasses: DrawingPasses) {
    cutShortDrawings.forEach {
      if (it !== drawingPasses && it.paintRank >= drawingPasses.paintRank) {
        drawingsToRedraw += it.drawingKey
      }
    }
  }

  /** What every live drawing holds: O(k), only after a pass that grew. */
  private fun operationsHeldByDrawings(): Int = drawings.values.sumOf { it.heldOperations }

  /** Notes the drawings painted after [drawingPasses] that hold budget. */
  private fun noteHoldersPaintedAfter(drawingPasses: DrawingPasses) {
    drawings.values.forEach {
      if (it.paintRank > drawingPasses.paintRank && it.heldOperations > 0) {
        drawingsToRedraw += it.drawingKey
      }
    }
  }

  private fun requestRepaintOfDrawingsToRedraw() {
    if (drawingsToRedraw.isEmpty()) return
    val drawingKeys = drawingsToRedraw.toList()
    drawingsToRedraw.clear()
    requestRepaint(drawingKeys)
  }

  /**
   * The positions of [operations] by identity, searched outward from the last one found since
   * drawings come in paint order: O(d) for one d places away, hashing none (data classes hash
   * deeply). The last [RECENTLY_FOUND] are kept; after a miss (a macro expansion's operation) its
   * opcode is mapped once. An instance held at several places ranks at one of them.
   */
  private class DocumentPositionsByIdentity(
    private val operations: List<RcOperation>,
    /** Each of [operations]' document position; null when [operations] is the whole document. */
    private val documentPositions: List<Int>? = null,
  ) {
    /** Where the last search found its operation: the next one is usually near it. */
    private var lastFoundIndex = 0

    /** The operations found last, most recent first, and their indices. */
    private val recentlyFound = ArrayDeque<Pair<RcOperation, Int>>()

    /** Per opcode that missed once, the indices of its operations, equal ones under one key. */
    private val indicesOfEqualOperationsByOpcode = HashMap<Int, Map<RcOperation, List<Int>>>()

    fun positionOf(operation: RcOperation): Int {
      val foundIndex =
        recentlyFound.firstOrNull { it.first === operation }?.second ?: indexOf(operation)
      if (foundIndex != null) remember(operation = operation, index = foundIndex)
      return when {
        foundIndex == null -> UNRANKED
        documentPositions == null -> foundIndex
        else -> documentPositions[foundIndex]
      }
    }

    private fun indexOf(operation: RcOperation): Int? {
      val indicesOfEqualOperations = indicesOfEqualOperationsByOpcode[operation.opcode]
      return if (indicesOfEqualOperations != null) {
        indicesOfEqualOperations[operation]?.firstOrNull { operations[it] === operation }
      } else {
        indexNearestLastFound(operation = operation).also {
          if (it == null) indexEqualOperations(opcode = operation.opcode)
        }
      }
    }

    private fun remember(operation: RcOperation, index: Int) {
      lastFoundIndex = index
      recentlyFound.removeAll { it.first === operation }
      recentlyFound.addFirst(operation to index)
      if (recentlyFound.size > RECENTLY_FOUND) recentlyFound.removeLast()
    }

    /** The index of [operation] nearest [lastFoundIndex]; for one held twice, the nearer place. */
    private fun indexNearestLastFound(operation: RcOperation): Int? {
      val farthestDistance = max(lastFoundIndex, operations.lastIndex - lastFoundIndex)
      for (distance in 0..farthestDistance) {
        val after = lastFoundIndex + distance
        val before = lastFoundIndex - distance
        if (operations.getOrNull(after) === operation) return after
        if (operations.getOrNull(before) === operation) return before
      }
      return null
    }

    private fun indexEqualOperations(opcode: Int) {
      indicesOfEqualOperationsByOpcode[opcode] =
        HashMap<RcOperation, MutableList<Int>>().apply {
          operations.forEachIndexed { index, operation ->
            if (operation.opcode == opcode) getOrPut(operation) { ArrayList(1) } += index
          }
        }
    }
  }

  /** The key of an outermost loop run outside any drawing, at its [documentPosition]. */
  private data class LoopOutsideDrawingKey(val documentPosition: Int)

  private companion object {
    /** [PassEntry.heldByEarlierDrawings] before it is counted. */
    const val NOT_COUNTED = -1

    /** Drawings toggled or redrawn anew together, say an animated row: found again in O(1). */
    const val RECENTLY_FOUND = 16
  }
}

/**
 * Runs [block] as one pass of the top-level drawing keyed [drawingKey], painted at [paintedAt]: the
 * document operation (its first) that orders it among drawings. Unpainted (INVISIBLE), it is
 * released and runs no loop. Call it on the thread that composes and draws.
 */
public fun <T> RcPlayerState.inDrawingPass(
  drawingKey: Any,
  paintedAt: RcOperation?,
  painted: Boolean,
  block: () -> T,
): T =
  loopBudget.inPass(
    drawingKey = drawingKey,
    paintedAt = paintedAt,
    painted = painted,
    block = block,
  )

/**
 * Releases the loop budget of the drawing keyed [drawingKey] while it does not draw (it left the
 * composition, or its visibility function ended). Call it on the thread that composes and draws.
 */
public fun RcPlayerState.releaseDrawing(drawingKey: Any) {
  loopBudget.release(drawingKey)
}

/** Whether the document holds a loop: without one, a drawing needs no [inDrawingPass]. */
public val RcPlayerState.runsLoops: Boolean
  get() = loopBudget.documentHasLoops

/** Runs [block], whose loops outside any drawing share one loop budget. */
internal fun <T> RcPlayerState.inOneLoopBudget(block: () -> T): T = loopBudget.inOneNest(block)
