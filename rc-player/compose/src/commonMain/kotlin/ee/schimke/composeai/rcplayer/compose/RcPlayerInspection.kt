package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.ProvidableCompositionLocal
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.semantics.SemanticsPropertyKey
import androidx.compose.ui.semantics.SemanticsPropertyReceiver
import androidx.compose.ui.text.TextLayoutResult
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState

/**
 * Inspection of a running player — the laid-out component tree and the live document state —
 * published through Compose's **semantics** tree.
 *
 * ### Why this exists
 *
 * A player's pixels can be checked from outside: render a frame, compare it. Its layout cannot.
 * Component ids, resolved geometry and expression slots are interior state with no host-visible
 * name, so a harness measuring conformance has to report most of what the corpus asserts as
 * unobservable — which scores the player as failing for reasons that have nothing to do with the
 * player. `Modifier.trackComponentGeometry` already publishes geometry, but only for the components
 * a document binds a `ComponentValue` to, because that is all a *document* can read. That is a
 * small minority of nodes and deliberately so; it is not a tree.
 *
 * ### Why semantics rather than a bespoke channel
 *
 * Semantics is not an accessibility-only tree — it is Compose's general description of what the UI
 * *means*, read by accessibility services, by the testing framework (`fetchSemanticsNode`,
 * `SemanticsMatcher`) and by autofill, with custom [SemanticsPropertyKey]s as its documented
 * extension point. Putting player inspection there rather than in a private side-channel buys three
 * things:
 *
 * * **Geometry for free, pull-based.** `SemanticsNode.positionInRoot`, `size` and `boundsInRoot`
 *   read from the layout node on demand. There is no per-layout callback at all — no
 *   `onGloballyPositioned`, which runs after every layout pass of the whole tree and is the usual
 *   way an inspection seam becomes a performance problem.
 * * **Depth for free.** The semantics tree is a tree, so a reader derives nesting by walking it.
 *   Nothing has to be threaded down through the player's own recursion.
 * * **One reader, many consumers.** A Compose UI test, `ImageComposeScene.semanticsOwners`, and a
 *   standalone harness all read the same data the same way, with no type owned by this module in
 *   between.
 *
 * Custom keys are not mapped into platform accessibility node info, so a screen reader does not see
 * them.
 *
 * ### Cost
 *
 * Gated on [LocalRcInspection], which is false by default: with inspection off no semantics
 * modifier is added and the player behaves exactly as it did before this existed. What every
 * component still pays, always, is one static composition-local read — small, and unmeasured;
 * `:rc-player-profile` is the thing to measure it with before anyone calls it negligible on the
 * record.
 *
 * ### Reading it
 *
 * ```
 * CompositionLocalProvider(LocalRcInspection provides true) { RcComposePlayer(document) }
 * // …after a frame:
 * val root = scene.semanticsOwners.first().unmergedRootSemanticsNode
 * // walk `root.children`, keeping nodes whose config carries `RcComponentIdKey`
 * ```
 *
 * Walk the **unmerged** tree. The merged one folds a subtree's properties into its nearest merging
 * ancestor, which would collapse several components into one entry.
 */
public val LocalRcInspection: ProvidableCompositionLocal<Boolean> = staticCompositionLocalOf {
  false
}

/**
 * A host's view of where each component landed: told, after every layout pass that moves it, the
 * coordinates of each visible component's outer box (outside its padding, like [RcComponentIdKey]).
 *
 * For a host that has to read geometry from inside its own process, where the semantics tree is not
 * reachable: an editor drawing selection over a player, say. It is the one inspection channel with
 * a per-layout callback, so it is opt-in, null by default, and costs nothing when unset.
 */
@ExperimentalRcPlayerApi
public fun interface RcComponentCoordinatesListener {
  public fun onPositioned(componentId: Int, coordinates: LayoutCoordinates)

  /**
   * A text component's [layout], with the [content] box it is laid out in: the text's own box,
   * inside the component's padding, so `content.localToRoot(Offset(0f, layout.firstBaseline))` is
   * the first baseline in the root. Told after every layout pass that moves the box or re-lays the
   * text.
   */
  public fun onTextLaidOut(
    componentId: Int,
    content: LayoutCoordinates,
    layout: TextLayoutResult,
  ) {}

  /**
   * The component gained a [click] the host can run, as a tap on it would: its click and
   * single-click actions, in document order. Long and double clicks are not included; they have no
   * single-action equivalent. A [click] that fails does not throw: the player reports one
   * [RcPlayerEvent.PlaybackFailure] per player state (a child and its host report once each).
   *
   * Paired with [onClickActionRemoved] for the same [click]. A component can be composed more than
   * once at a time — while a new document replaces the old, say — so a component can hold several
   * clicks at once; the most recently added one that has not been removed is the current one.
   *
   * Like every click, [click] must be called on the main thread.
   */
  public fun onClickActionAdded(componentId: Int, click: () -> Unit) {}

  /**
   * A [click] told to [onClickActionAdded] is gone: its composition left, or its actions changed.
   */
  public fun onClickActionRemoved(componentId: Int, click: () -> Unit) {}
}

/** The [RcComponentCoordinatesListener] the player reports to; none by default. */
@ExperimentalRcPlayerApi
public val LocalRcComponentCoordinates:
  ProvidableCompositionLocal<RcComponentCoordinatesListener?> =
  staticCompositionLocalOf {
    null
  }

/** The Remote Compose component id this node draws — the document's own id, a negative integer. */
public val RcComponentIdKey: SemanticsPropertyKey<Int> = SemanticsPropertyKey("RcComponentId")

/**
 * The component's class in AndroidX's vocabulary — `BoxLayout`, `ColumnLayout`,
 * `RootLayoutComponent` — rather than this player's Kotlin type name.
 *
 * Deliberately the portable name: the wire format is AndroidX's, so a consumer comparing two
 * players should not have to know that this one spells its box `RcLayoutNode.Box`.
 */
public val RcComponentKindKey: SemanticsPropertyKey<String> =
  SemanticsPropertyKey("RcComponentKind")

/**
 * AndroidX visibility: 0 gone, 1 visible, 2 invisible but measured.
 *
 * A gone component still reports, at zero size. Dropping it would make "laid out at nothing" and
 * "not in the tree" the same observation, and they are not.
 */
public val RcComponentVisibilityKey: SemanticsPropertyKey<Int> =
  SemanticsPropertyKey("RcComponentVisibility")

/**
 * How far this component insets its children — its accumulated padding, in pixels.
 *
 * Published because AndroidX's tree encoding needs it and cannot derive it. `x`/`y` there are
 * **parent-relative and reflect only the layout manager's assignment**: modifier-induced
 * translation is applied at paint time and is not in them, so a padded child reports `x: 0` and the
 * padding shows up as the parent being *larger* (`CONFORMANCE_FORMAT.md` §2.7).
 *
 * Compose does not work that way — padding is a layout node, so the child really is placed at the
 * inset. A reader converting to the corpus's convention subtracts the parent's inset from the
 * child's position, which is exactly what this key is for. The component's own reported size stays
 * the outer, padded box, because the semantics node sits outside the padding in the modifier chain.
 */
public val RcContentInsetKey: SemanticsPropertyKey<Offset> = SemanticsPropertyKey("RcContentInset")

/**
 * How far this component has scrolled its content — the translation its children are drawn under.
 *
 * The sibling of [RcContentInsetKey] and published for the same reason. A scroll offset is
 * modifier-induced translation: Compose realises it by moving the children, so a child's
 * `positionInRoot` carries it, while the corpus's `x`/`y` are the layout manager's assignment only
 * and the offset belongs in `scroll_x`/`scroll_y` instead (`CONFORMANCE_FORMAT.md` §2.7 and §4.3).
 * A reader subtracts this from a descendant's position and reports it as the scroll keys.
 *
 * Negative in the direction of travel: scrolling down by 40 publishes `(0, -40)`, which is also
 * what `scroll_y` reports.
 */
public val RcScrollOffsetKey: SemanticsPropertyKey<Offset> = SemanticsPropertyKey("RcScrollOffset")

/**
 * The live document state, published once on the player's root.
 *
 * Float, integer, colour, text and matrix slots, named variables and particle arrays — the half of
 * the player's behaviour that never reaches the screen and so cannot be checked by rendering. It
 * rides the same channel as the tree so a reader needs one traversal and no second API.
 *
 * This is an **observation** handle. Nothing here changes what the player draws, and it is not the
 * way to drive a document: a host that wants to set values has `namedValues` and the document's own
 * action channels, which go through the invalidation path this deliberately does not.
 */
public val RcDocumentStateKey: SemanticsPropertyKey<RcPlayerState> =
  SemanticsPropertyKey("RcDocumentState")

/** Sets [RcComponentIdKey]. */
public var SemanticsPropertyReceiver.rcComponentId: Int by RcComponentIdKey

/** Sets [RcComponentKindKey]. */
public var SemanticsPropertyReceiver.rcComponentKind: String by RcComponentKindKey

/** Sets [RcComponentVisibilityKey]. */
public var SemanticsPropertyReceiver.rcComponentVisibility: Int by RcComponentVisibilityKey

/**
 * Selects the **closed-form Ahem text model** instead of the real text stack.
 *
 * The model AndroidX's conformance corpus measures its golds with (`CONFORMANCE_FORMAT.md` §2.3):
 * one em of advance per glyph, ascent `0.8em`, descent `0.2em`, greedy word wrap on character
 * counts. Deliberately naive, and not how you would lay out real text even in Ahem — so it is a
 * switch, off by default, for a harness replaying that corpus and nothing else.
 */
public val LocalRcAhemTextMetrics: ProvidableCompositionLocal<Boolean> = staticCompositionLocalOf {
  false
}

/** Sets [RcContentInsetKey]. */
public var SemanticsPropertyReceiver.rcContentInset: Offset by RcContentInsetKey

/** Sets [RcScrollOffsetKey]. */
public var SemanticsPropertyReceiver.rcScrollOffset: Offset by RcScrollOffsetKey

/**
 * Where this component's click and touch handlers take presses, in root coordinates.
 *
 * The handlers sit at their wire position in the modifier chain, as a Compose `clickable` does, so
 * a padding written before them is outside what they can be pressed in, and an offset written
 * before them moves it. The component's semantics node keeps its outer box under inspection, which
 * is what the tree reports, so a reader that asks whether a press lands on a handler reads this
 * instead of the node's bounds. Mapped as Compose's hit test maps a press: through every ancestor
 * transform (a scale or rotation layer) and cut by every clipping layer (a clip or scroll viewport)
 * between the handlers and the root. Published only when the handlers do not cover the whole
 * component.
 */
public val RcPressBoundsKey: SemanticsPropertyKey<Rect> = SemanticsPropertyKey("RcPressBounds")

/** Sets [RcPressBoundsKey]. */
public var SemanticsPropertyReceiver.rcPressBounds: Rect by RcPressBoundsKey

/**
 * Marks a click action that only accessibility services can trigger.
 *
 * A document can declare itself clickable to assistive technology without attaching a click
 * modifier. The player then publishes an `OnClick` action so the node is announced as clickable,
 * but installs no pointer handler, so a touch at that spot does nothing. A reader asking whether a
 * gesture lands on something that handles it must not count these.
 */
public val RcAccessibilityOnlyClickKey: SemanticsPropertyKey<Boolean> =
  SemanticsPropertyKey("RcAccessibilityOnlyClick")

/** Sets [RcAccessibilityOnlyClickKey]. */
public var SemanticsPropertyReceiver.rcAccessibilityOnlyClick: Boolean by
  RcAccessibilityOnlyClickKey

/** Sets [RcDocumentStateKey]. */
public var SemanticsPropertyReceiver.rcDocumentState: RcPlayerState by RcDocumentStateKey
