package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.unit.toSize
import ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.runtime.RcLayoutNode
import ee.schimke.composeai.rcplayer.runtime.RcLinkedNode

/** The extension operations one component holds, by the id their drawing is reported with. */
private typealias RcHeldOperations = Map<Int, List<RcExtensionOperation>>

/** Tells the sessions that ask where [node] is, when it holds operations of theirs. */
@Composable
internal fun reportExtensionPlacement(
  node: RcLayoutNode,
  sessions: RcExtensionSessions,
  collapse: RcCollapse?,
  shownVisibility: Int,
): Modifier {
  if (sessions.tracking.isEmpty()) return Modifier
  val held = remember(node) { node.heldOperations() }
  if (held.isEmpty()) return Modifier
  // Placed once is not placed now: see `reportClickAction`.
  val dropped = LocalRcPlacementGate.current?.hidden == true || collapse?.collapsed == true
  return reportExtensionPlacement(
    held,
    sessions,
    dropped,
    invisible = shownVisibility == 2 || LocalRcClicksDeclined.current,
  )
}

/** As the other, for a document with no layout, which is one drawing with no component. */
@Composable
internal fun reportExtensionPlacement(
  operations: List<RcLinkedNode>,
  sessions: RcExtensionSessions,
): Modifier {
  if (sessions.tracking.isEmpty()) return Modifier
  val held = remember(operations) { buildMap { hold(-1, operations) } }
  if (held.isEmpty()) return Modifier
  return reportExtensionPlacement(held, sessions, dropped = false, invisible = false)
}

@Composable
private fun reportExtensionPlacement(
  held: RcHeldOperations,
  sessions: RcExtensionSessions,
  dropped: Boolean,
  invisible: Boolean,
): Modifier {
  val window = LocalWindowInfo.current.containerSize.toSize()
  val placements = remember { RcExtensionPlacements() }
  // Before the effect below, which places a new version's component where the last one's was.
  SideEffect { placements.shown(window, dropped, invisible) }
  DisposableEffect(sessions, held) {
    placements.start(sessions, held)
    onDispose { placements.stop() }
  }
  return Modifier.onGloballyPositioned(placements::positioned)
}

/** One composition of a component, and where each session that follows it was last told it is. */
@OptIn(ExperimentalRcWireExtension::class)
private class RcExtensionPlacements {
  private class Placement(
    val session: RcExtensionSession,
    override val componentId: Int,
    override val operations: List<RcExtensionOperation>,
  ) : RcExtensionPlacement {
    override var bounds = Rect.Zero
    override var visible = Rect.Zero
    override var window = Size.Zero

    /** Whether the session was told of it, and not yet that it is gone. */
    var told = false
  }

  private var placements = emptyList<Placement>()
  private var coordinates: LayoutCoordinates? = null
  private var window = Size.Zero
  private var dropped = false
  private var invisible = false

  fun start(sessions: RcExtensionSessions, held: RcHeldOperations) {
    placements = held.flatMap { (componentId, operations) ->
      operations
        .groupBy { it.extensionId }
        .mapNotNull { (id, own) -> sessions.tracking[id]?.let { Placement(it, componentId, own) } }
    }
    update()
  }

  fun stop() {
    placements.forEach(::remove)
    placements = emptyList()
  }

  fun shown(window: Size, dropped: Boolean, invisible: Boolean) {
    if (window == this.window && dropped == this.dropped && invisible == this.invisible) return
    this.window = window
    this.dropped = dropped
    this.invisible = invisible
    update()
  }

  fun positioned(coordinates: LayoutCoordinates) {
    this.coordinates = coordinates
    update()
  }

  private fun update() {
    if (dropped) return placements.forEach(::remove)
    val at = coordinates?.takeIf { it.isAttached } ?: return
    if (placements.isEmpty()) return
    val bounds = at.boundsInWindow(clipBounds = false)
    val visible = if (invisible) Rect.Zero else at.boundsInWindow().within(window)
    for (placement in placements) {
      if (
        placement.told &&
          placement.bounds == bounds &&
          placement.visible == visible &&
          placement.window == window
      ) {
        continue
      }
      placement.bounds = bounds
      placement.visible = visible
      placement.window = window
      placement.told = true
      placement.session.placed(placement)
    }
  }

  private fun remove(placement: Placement) {
    if (!placement.told) return
    placement.told = false
    placement.session.removed(placement)
  }
}

/**
 * What of this is in a window of [size]. The root a component is in can be larger than its window,
 * or partly outside it, as a `ComposeView` in a scrolling Android list is.
 */
private fun Rect.within(size: Size): Rect {
  // A host that knows no size of its window clips by the root alone.
  val inside = if (size.isEmpty()) this else intersect(Rect(0f, 0f, size.width, size.height))
  return if (inside.isEmpty) Rect.Zero else inside
}

/** The operations of extensions this component holds itself, not those of its children. */
private fun RcLayoutNode.heldOperations(): RcHeldOperations = buildMap {
  val own = componentId
  // A component's canvas stream can repeat its modifiers (`RcLayoutTree.canvasOperations`).
  val modified = modifiers.ordered.filterIsInstance<RcExtensionOperation>()
  if (modified.isNotEmpty()) put(own, modified)
  val drawn = canvasStream()
  if (drawn != null) {
    val stream = buildMap { hold(own, drawn) }[own].orEmpty()
    val added = stream.filter { operation -> modified.none { it === operation } }
    if (added.isNotEmpty()) put(own, modified + added)
  }
  when (this@heldOperations) {
    is RcLayoutNode.CanvasContent -> hold(own, operations)
    // Drawn as its content component, where that has an id: see the renderer's `RcActiveComponent`.
    is RcLayoutNode.Canvas ->
      content?.let { hold(it.componentId.takeIf { id -> id > 0 } ?: own, it.operations) }
    else -> Unit
  }
}

private fun RcLayoutNode.canvasStream(): List<RcLinkedNode>? =
  when (this) {
    is RcLayoutNode.Root -> canvasOperations
    is RcLayoutNode.Canvas -> canvasOperations
    is RcLayoutNode.Box -> canvasOperations
    is RcLayoutNode.Row -> canvasOperations
    is RcLayoutNode.Column -> canvasOperations
    is RcLayoutNode.Flow -> canvasOperations
    is RcLayoutNode.CollapsibleRow -> canvasOperations
    is RcLayoutNode.CollapsibleColumn -> canvasOperations
    is RcLayoutNode.FitBox -> canvasOperations
    else -> null
  }

private fun MutableMap<Int, List<RcExtensionOperation>>.hold(id: Int, nodes: List<RcLinkedNode>) {
  val found = ArrayList<RcExtensionOperation>()
  fun visit(node: RcLinkedNode) {
    when (node) {
      is RcLinkedNode.Operation -> (node.operation as? RcExtensionOperation)?.let(found::add)
      is RcLinkedNode.Container -> node.children.forEach(::visit)
    }
  }
  nodes.forEach(::visit)
  if (found.isNotEmpty()) put(id, get(id).orEmpty() + found)
}
