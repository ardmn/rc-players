package ee.schimke.composeai.rcplayer.compose

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.AnimatedVisibilityScope
import androidx.compose.animation.BoundsTransform
import androidx.compose.animation.EnterExitState
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.animation.SharedTransitionLayout
import androidx.compose.animation.SharedTransitionScope
import androidx.compose.animation.SharedTransitionScope.ResizeMode
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.core.FiniteAnimationSpec
import androidx.compose.animation.core.MutableTransitionState
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.MeasurePolicy
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.layoutId
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.constrainHeight
import androidx.compose.ui.unit.constrainWidth
import androidx.compose.ui.unit.round
import ee.schimke.composeai.rcplayer.protocol.RcAnimationSpec
import ee.schimke.composeai.rcplayer.protocol.RcLayoutAnimation
import ee.schimke.composeai.rcplayer.runtime.RcLayoutNode

/**
 * Shared-element transitions between the alternatives of a `StateLayout`.
 *
 * A `StateLayout` shows one child at a time, chosen by an integer state variable. Switching that
 * variable used to be an instantaneous swap here: the outgoing branch stopped being drawn on the
 * frame the index changed and the incoming one appeared in its place, however much the two branches
 * had in common. AndroidX's embedded player fixed that upstream by wrapping the switch in
 * [SharedTransitionLayout] + [AnimatedContent] and attaching `sharedBounds` to every component that
 * carries an animation id, so a component present in both branches *morphs* between its two
 * positions instead of disappearing and reappearing. This is that behaviour, ported.
 *
 * The wire model already carries everything it needs. `animationId` is the identity the creation
 * library assigns a component — the same id on either side of the switch means the same element —
 * and the component's `AnimationSpec` carries the duration and easing curve. The default when a
 * `StateLayout` declares no spec is [DefaultRcAnimationSpec]'s 300ms, which is what upstream
 * defaults to as well.
 *
 * The two scopes are published as composition locals rather than threaded through
 * `RenderLayoutNode`, because the components that take part in a transition are arbitrarily deep in
 * the branch and every node between them is an ordinary layout node. Both are null outside a
 * switcher, and [rcSharedElementModifier] returns null there — a document with no `StateLayout`
 * therefore composes exactly as it did before.
 */
@OptIn(ExperimentalSharedTransitionApi::class)
internal val LocalRcSharedTransitionScope = compositionLocalOf<SharedTransitionScope?> { null }

/** The [AnimatedContent] branch currently being composed, or null outside a switcher. */
internal val LocalRcAnimatedVisibilityScope = compositionLocalOf<AnimatedVisibilityScope?> { null }

/**
 * Whether [rcBranchEnterExitModifier] honours its spec's `AFTER` sequencing: true under a FitBox's
 * alternatives, each a visibility change of its own, and false under a state layout's switcher,
 * whose branches start together.
 */
internal val LocalRcBranchSequenced = compositionLocalOf { false }

/**
 * The component selected for each shared-element animation id in the branch being composed.
 *
 * AndroidX's `findAnimatedComponents` stores components by animation id while walking a state, so a
 * later component replaces an earlier one with the same id. That is observable for nested
 * components: only the innermost/last component participates in the transition. Passing the same
 * key to `sharedBounds` more than once in one branch is not merely a different interpretation --
 * Compose repeatedly relocates the nested layout nodes and never finishes measurement.
 */
internal val LocalRcSharedElementComponents = compositionLocalOf<Map<Int, Int>?> { null }

/**
 * Cross-fades between [target]'s alternatives, morphing the shared elements inside them.
 *
 * [content] is composed for the incoming index, and — while the transition runs — for the outgoing
 * one as well, which is what gives `sharedBounds` two sets of bounds to interpolate between.
 */
@OptIn(ExperimentalSharedTransitionApi::class)
@Composable
internal fun RcAnimatedAlternatives(
  target: Int,
  spec: RcAnimationSpec,
  alignment: Alignment,
  label: String,
  sharedElements: (Int) -> Map<Int, Int>,
  /**
   * Whether any alternative names a shared element. Without one there is nothing for a
   * `SharedTransitionLayout` to morph — [rcSharedElementModifier] returns null for every component
   * — so the cross-fade runs without one: it is a lookahead layout of its own around every state
   * layout, and composing it for each card was a measurable share of a dashboard's first frame.
   */
  sharesElements: Boolean = true,
  /**
   * Each alternative's own animation spec, for a switcher whose own [spec] does not animate. A
   * `FitBox` passes it: AndroidX's `FitBoxLayout` has no transition of its own, it marks the
   * alternative it gives up GONE and the one it takes VISIBLE, and each runs its own visibility
   * animation. Null for a switcher that does not fall back, which then swaps at once.
   */
  alternativeSpec: ((Int) -> RcAnimationSpec?)? = null,
  content: @Composable (Int) -> Unit,
) {
  // A host that turns layout animations off gets the new alternative at once, and so does a
  // document whose spec is disabled (`animationId == 0`, `RemoteModifier.animationSpec(enabled =
  // false)`): AndroidX `Component` checks `AnimationSpec.isAnimationEnabled` before animating, and
  // the embedded player's `StateLayout` / `FitBox` switchers have done the same since
  // androidx/androidx@cffb71595. Reading only the duration let a disabled spec cross-fade for its
  // default 300 ms.
  val layoutAnimations = LocalRcLayoutAnimations.current
  val duration = if (layoutAnimations && spec.isEnabled) spec.rcMotionDurationMillis() else 0
  if (duration <= 0 && layoutAnimations && alternativeSpec != null) {
    RcAlternativesOwnVisibility(target, alignment, label, sharedElements, alternativeSpec, content)
    return
  }
  if (duration <= 0) {
    // No transition to run, so no `AnimatedContent` or shared-transition scope around it either:
    // with nothing in flight there are no bounds for a shared element to morph between.
    Box(contentAlignment = alignment) {
      CompositionLocalProvider(LocalRcSharedElementComponents provides sharedElements(target)) {
        content(target)
      }
    }
    return
  }
  // Remembered: a sampled `Easing` has no equality, so a fresh one per composition would restart
  // anything keyed on it.
  val easing = remember(spec) { spec.rcMotionEasing() }
  if (!sharesElements) {
    AnimatedContent(
      targetState = target,
      contentAlignment = alignment,
      label = label,
      transitionSpec = {
        (fadeIn(animationSpec = tween(durationMillis = duration, easing = easing)) togetherWith
            fadeOut(animationSpec = tween(durationMillis = duration, easing = easing)))
          .using(SizeTransform(clip = false) { _, _ -> tween(duration, easing = easing) })
      },
    ) { index ->
      // Each alternative, entering or leaving, keeps the lookahead pass on while it fades.
      val transition = this@AnimatedContent.transition
      RegisterLayoutAnimation(transition) { transition.isRunning }
      CompositionLocalProvider(
        LocalRcAnimatedVisibilityScope provides this@AnimatedContent,
        LocalRcBranchSequenced provides false,
        // What is inside an alternative is this switcher's to animate, not a version's.
        LocalRcVersionScope provides null,
        LocalRcSharedElementComponents provides sharedElements(index),
      ) {
        content(index)
      }
    }
    return
  }
  SharedTransitionLayout {
    AnimatedContent(
      targetState = target,
      contentAlignment = alignment,
      label = label,
      transitionSpec = {
        (fadeIn(animationSpec = tween(durationMillis = duration, easing = easing)) togetherWith
            fadeOut(animationSpec = tween(durationMillis = duration, easing = easing)))
          // The container's size follows the document's motion curve and is not clipped to it,
          // as the embedded player's switchers do (androidx/androidx@cffb71595). Compose's default
          // is a clipping spring, which cuts off an alternative larger than the one leaving and
          // settles on a timeline the document never asked for.
          .using(SizeTransform(clip = false) { _, _ -> tween(duration, easing = easing) })
      },
    ) { index ->
      // Each alternative, entering or leaving, keeps the lookahead pass on while it fades and its
      // shared elements morph: both run on this transition.
      val transition = this@AnimatedContent.transition
      RegisterLayoutAnimation(transition) { transition.isRunning }
      CompositionLocalProvider(
        LocalRcSharedTransitionScope provides this@SharedTransitionLayout,
        LocalRcAnimatedVisibilityScope provides this@AnimatedContent,
        LocalRcBranchSequenced provides false,
        // What is inside an alternative is this switcher's to animate, not a version's.
        LocalRcVersionScope provides null,
        LocalRcSharedElementComponents provides sharedElements(index),
      ) {
        content(index)
      }
    }
  }
}

/**
 * Switches between [target]'s alternatives with no transition of the switcher's own: the one given
 * up plays its own visibility exit and the one taken its own enter, each by its own spec, and the
 * switcher takes the new alternative's size at once.
 *
 * That is remote-core's `FitBoxLayout`: choosing an alternative is a visibility change on each
 * child, which its `ComponentAnimation` animates like any other. Its `AnimateMeasure` keeps a
 * component going GONE at its original bounds — position, size, and the fade's layer — until the
 * exit has played, and brings the one arriving in at its target bounds, aligned in the box's new
 * size. Only the child chosen is measured for the box's size. An alternative with no visibility
 * animation leaves and arrives at once.
 *
 * So each alternative still present is its own `AnimatedVisibility`, and [RcAlternativesLayout]
 * places them: one `AnimatedContent` would put every alternative, and its fade layer, by one
 * alignment within one shared size.
 */
@Composable
private fun RcAlternativesOwnVisibility(
  target: Int,
  alignment: Alignment,
  label: String,
  sharedElements: (Int) -> Map<Int, Int>,
  alternativeSpec: (Int) -> RcAnimationSpec?,
  content: @Composable (Int) -> Unit,
) {
  // Only the alternative the switcher is first composed with is shown at once. Once it has
  // switched, every alternative composed, the first one again included, plays its own enter.
  val start = remember { RcAlternativeStart(target) }
  if (target != start.initial) start.initial = null
  val present = remember { mutableStateListOf(target) }
  if (target !in present) present += target
  val currentTarget by rememberUpdatedState(target)
  val placement = remember(alignment) { RcAlternativesLayout(alignment) }
  placement.target = target
  Layout(
    content = {
      // Drawn in declaration order, as remote-core paints a FitBox's children.
      present.sorted().forEach { index ->
        key(index) {
          val visible = remember { MutableTransitionState(index == start.initial) }
          visible.targetState = index == target
          RegisterLayoutAnimation(visible) { !visible.isIdle }
          if (visible.isIdle && !visible.currentState) {
            LaunchedEffect(Unit) { if (index != currentTarget) present -= index }
          }
          AnimatedVisibility(
            visibleState = visible,
            modifier = Modifier.layoutId(index),
            enter = rcAlternativeEnter(alternativeSpec(index)),
            exit = rcAlternativeExit(alternativeSpec(index)),
            label = label,
          ) {
            CompositionLocalProvider(
              LocalRcAnimatedVisibilityScope provides this,
              LocalRcBranchSequenced provides true,
              LocalRcVersionScope provides null,
              LocalRcSharedElementComponents provides sharedElements(index),
            ) {
              content(index)
            }
          }
        }
      }
    },
    measurePolicy = placement.policy,
  )
}

/**
 * The alternative a switcher was first composed with, until it first switches; null after. A plain
 * holder, not state: it is written and read in the same composition.
 */
private class RcAlternativeStart(var initial: Int?)

/**
 * Lays out a FitBox's alternatives as remote-core's `AnimateMeasure` bounds them. The alternative
 * shown is measured under the switcher's constraints, sizes the switcher, and is aligned in it. One
 * leaving keeps what it last had while shown: its constraints, so its size, and its place in the
 * switcher's parent, so a box that changes size or alignment offset under it does not move it, and
 * its fade's layer has its whole bounds.
 */
private class RcAlternativesLayout(private val alignment: Alignment) {
  var target: Int = -1

  /** What each alternative last had while shown. */
  private val held = HashMap<Int, Held>()

  private class Held(var constraints: Constraints, var inParent: IntOffset = IntOffset.Zero)

  val policy = MeasurePolicy { measurables, constraints ->
    val lookingAhead = isLookingAhead
    val shownIndex = target
    val placeables = measurables.map { measurable ->
      val index = measurable.layoutId as Int
      val given = if (index == shownIndex) constraints else held[index]?.constraints ?: constraints
      if (index == shownIndex && !lookingAhead) {
        held.getOrPut(index) { Held(constraints) }.constraints = constraints
      }
      index to measurable.measure(given)
    }
    held.keys.retainAll(placeables.map { it.first }.toSet())
    val shown = placeables.firstOrNull { it.first == shownIndex }?.second
    val width = constraints.constrainWidth(shown?.width ?: 0)
    val height = constraints.constrainHeight(shown?.height ?: 0)
    layout(width, height) {
      // Where the switcher is in its parent this pass, so one leaving stays where it was there.
      val self = coordinates?.positionInParent()?.round() ?: IntOffset.Zero
      placeables.forEach { (index, placeable) ->
        if (index == shownIndex) {
          val at =
            alignment.align(
              IntSize(placeable.width, placeable.height),
              IntSize(width, height),
              layoutDirection,
            )
          if (!lookingAhead) held[index]?.inParent = self + at
          placeable.place(at)
        } else {
          placeable.place(held[index]?.inParent?.minus(self) ?: IntOffset.Zero)
        }
      }
    }
  }
}

/*
 * An alternative's enter and exit have one owner each, split as a state layout's branches split
 * them: the switcher plays a plain `FADE_IN` / `FADE_OUT`, and [rcBranchEnterExitModifier] on the
 * alternative's root plays every other animation (slides, `ROTATE`'s fade, scale and turn, a
 * `PARTICLE` or custom exit), as it skips the plain fades. Playing the whole spec here as well
 * applied a slide twice, so it travelled twice its width.
 */

/** An alternative's own fade in, or none when its spec does not fade it in. */
private fun rcAlternativeEnter(spec: RcAnimationSpec?): EnterTransition {
  val duration = spec?.takeIf { it.isEnabled }?.rcVisibilityDurationMillis() ?: 0
  if (spec == null || duration <= 0) return EnterTransition.None
  if (spec.enterAnimation.androidXValue != RcLayoutAnimation.FadeIn.wireValue) {
    return EnterTransition.None
  }
  return spec.rcEnterTransition(
    duration,
    spec.rcVisibilityEasing(),
    spec.rcVisibilityDelayMillis(entering = true),
  )
}

/** An alternative's own fade out, or none when its spec does not fade it out. */
private fun rcAlternativeExit(spec: RcAnimationSpec?): ExitTransition {
  val duration = spec?.takeIf { it.isEnabled }?.rcVisibilityDurationMillis() ?: 0
  if (spec == null || duration <= 0) return ExitTransition.None
  if (spec.exitAnimation.androidXValue != RcLayoutAnimation.FadeOut.wireValue) {
    return ExitTransition.None
  }
  return spec.rcExitTransition(
    duration,
    spec.rcVisibilityEasing(),
    spec.rcVisibilityDelayMillis(entering = false),
  )
}

/**
 * The `sharedBounds` modifier for a component with [animationId], or null when there is nothing to
 * share — no enclosing switcher, or a component the document did not give an animation identity.
 *
 * Returning null rather than [Modifier] is deliberate: the caller uses it to decide whether the
 * node's bounds are already being driven by the shared transition, in which case it must not also
 * apply `animateRcBounds`. Two approach-layout animations racing for the same node is exactly the
 * jitter this is meant to remove.
 *
 * [resizeMode] is `ResizeMode.RemeasureToBounds` for a container, as upstream: a morphing container
 * is re-measured at each intermediate size rather than drawn scaled, so the text inside it stays
 * crisp and re-wraps the way it would at the destination size. A shared text itself is not: other
 * words on each side, re-measured at every width in between, were wrapped and cut at each and read
 * as neither, so it keeps its own layout and is placed in the moving bounds
 * ([RcLayoutNode.sharedResizeMode]).
 */
@OptIn(ExperimentalSharedTransitionApi::class)
@Composable
internal fun rcSharedElementModifier(
  componentId: Int,
  animationId: Int?,
  spec: RcAnimationSpec?,
  resizeMode: ResizeMode = ResizeMode.RemeasureToBounds,
): Modifier? {
  val sharedTransitionScope = LocalRcSharedTransitionScope.current ?: return null
  val animatedVisibilityScope = LocalRcAnimatedVisibilityScope.current ?: return null
  val selectedComponents = LocalRcSharedElementComponents.current ?: return null
  // 0 is "no animation" on the wire and -1 is the unset default; neither identifies a component.
  if (animationId == null || animationId == 0 || animationId == -1) return null
  if (selectedComponents[animationId] != componentId) return null
  val resolved = spec ?: DefaultRcAnimationSpec
  val duration = if (LocalRcLayoutAnimations.current) resolved.rcMotionDurationMillis() else 0
  val easing = remember(resolved) { resolved.rcMotionEasing() }
  val boundsTransform =
    remember(duration, easing) {
      BoundsTransform { _, _ ->
        if (duration <= 0) snap() else tween(durationMillis = duration, easing = easing)
      }
    }
  // The element's two copies fade over its own motion curve, as upstream's do. Compose's default is
  // a spring, which left the outgoing copy visible past the end of the move it was part of.
  val fadeSpec: FiniteAnimationSpec<Float> =
    remember(duration, easing) {
      if (duration <= 0) snap() else tween(durationMillis = duration, easing = easing)
    }
  with(sharedTransitionScope) {
    val state = rememberSharedContentState(key = animationId)
    if (resizeMode != ResizeMode.RemeasureToBounds) {
      return Modifier.sharedBounds(
          sharedContentState = state,
          animatedVisibilityScope = animatedVisibilityScope,
          enter = EnterTransition.None,
          exit = ExitTransition.None,
          boundsTransform = boundsTransform,
          resizeMode = resizeMode,
        )
        .then(animatedVisibilityScope.rcSharedFade(state, fadeSpec, fadeSpec))
    }
    return Modifier.sharedBounds(
      sharedContentState = state,
      animatedVisibilityScope = animatedVisibilityScope,
      enter = fadeIn(animationSpec = fadeSpec),
      exit = fadeOut(animationSpec = fadeSpec),
      boundsTransform = boundsTransform,
      resizeMode = resizeMode,
    )
  }
}

/**
 * The fade of a shared element that keeps its own size ([RcLayoutNode.sharedResizeMode]), played
 * over this side's enter or exit: [enter] coming in, [exit] going out. It goes inside
 * `sharedBounds`, after it in the chain.
 *
 * Not `sharedBounds`' own `fadeIn`/`fadeOut`. Those fade a graphics layer outside the element's
 * content, the size of the moving bounds, and a layer below full alpha draws into an offscreen
 * buffer its own size: a text drawn at its own size past the bounds was cut to them for as long as
 * it faded, the outgoing words of a switch cut at every width the box passed. Inside `sharedBounds`
 * the content is measured at its own size, and so is this layer's buffer.
 *
 * Only while [state] has found its match. A text the other side does not have never moves, so
 * `sharedBounds` leaves it to the fade of everything around it (the switcher's branch, the
 * version), and fading it here as well would multiply its alpha twice.
 */
@OptIn(ExperimentalSharedTransitionApi::class)
@Composable
internal fun AnimatedVisibilityScope.rcSharedFade(
  state: SharedTransitionScope.SharedContentState,
  enter: FiniteAnimationSpec<Float>,
  exit: FiniteAnimationSpec<Float>,
): Modifier {
  val alpha =
    transition.animateFloat(
      transitionSpec = { if (targetState == EnterExitState.Visible) enter else exit },
      label = "rcSharedFade",
    ) {
      if (it == EnterExitState.Visible) 1f else 0f
    }
  return Modifier.graphicsLayer { this.alpha = if (state.isMatchFound) alpha.value else 1f }
}

/**
 * The enter and exit a component's own spec names, played as its `StateLayout` branch comes in or
 * goes out — or null when it names nothing the branch's cross-fade does not already do.
 *
 * `RemoteModifier.animationSpec(…, enter, exit)` gives a component a way in and out: a slide, a
 * rotation, a custom function. When the component's visibility changes, [RcVisibilityTransition]
 * plays them. A switch between branches is the other way a component comes and goes, and here the
 * whole branch fades over the switcher's spec; a component that asked to slide in slid nowhere. It
 * now plays its own transition on the branch's clock, through Compose's `animateEnterExit`, and a
 * `CUSTOM` side runs its function on the same clock ([rcVisibilityDraw]). The branch's switch
 * orders the layout change, so a side's sequence is not applied here.
 *
 * Fades are left to the branch: the branch already fades every component in it, and fading a
 * component again on top would square its alpha. A shared element is left to `sharedBounds`, which
 * owns its way in and out.
 */
@Composable
internal fun rcBranchEnterExitModifier(
  spec: RcAnimationSpec?,
  shared: Boolean,
  componentId: Int,
): Modifier? {
  if (spec == null || shared || !spec.isEnabled) return null
  val animatedVisibilityScope = LocalRcAnimatedVisibilityScope.current ?: return null
  if (!LocalRcLayoutAnimations.current) return null
  val enters = spec.enterAnimation.androidXValue != RcLayoutAnimation.FadeIn.wireValue
  val exits = spec.exitAnimation.androidXValue != RcLayoutAnimation.FadeOut.wireValue
  if (!enters && !exits) return null
  val durationMillis = spec.rcVisibilityDurationMillis().takeIf { it > 0 } ?: return null
  val easing = remember(spec) { spec.rcVisibilityEasing() }
  // A FitBox's alternative is a visibility change of its own, so its `AFTER` sides wait the motion
  // duration as any visibility animation does (see [RcVisibilityTransition]); the fade the switcher
  // plays waits the same. A state layout's branches start together.
  val sequenced = LocalRcBranchSequenced.current
  val enterDelay = if (sequenced) spec.rcVisibilityDelayMillis(entering = true) else 0
  val exitDelay = if (sequenced) spec.rcVisibilityDelayMillis(entering = false) else 0
  val enter =
    if (enters) spec.rcEnterTransition(durationMillis, easing, enterDelay) else EnterTransition.None
  val exit =
    if (exits) spec.rcExitTransition(durationMillis, easing, exitDelay) else ExitTransition.None
  return with(animatedVisibilityScope) {
    // `ROTATE`'s turn rides the branch's own transition, as it rides the visibility one there.
    val rotation =
      if (spec.enterAnimation.androidXValue == RcLayoutAnimation.Rotate.wireValue) {
        rcEnterRotation(durationMillis, easing, enterDelay)
      } else Modifier
    val placed = remember { RcPlacement() }
    // With a delay, this also holds an `AFTER` enter unpainted until its delay is over, as
    // remote-core's `AnimateMeasure` paints nothing of it before then.
    val custom =
      rcVisibilityDraw(
        spec,
        durationMillis,
        easing,
        enterDelay,
        exitDelay,
        componentId,
        placed::position,
      )
    val placement =
      if (custom === Modifier) Modifier
      else Modifier.onPlaced { placed.position = it.positionInParent() }
    Modifier.animateEnterExit(enter = enter, exit = exit)
      .then(rotation)
      .then(placement)
      .then(custom)
  }
}

/** Where a component was last placed in its parent; read by a custom function's draw. */
private class RcPlacement {
  var position: Offset = Offset.Zero
}

/**
 * Reproduces AndroidX's last-component-wins collection for one StateLayout alternative.
 *
 * The linked tree preserves wire order. A depth-first walk therefore encounters an enclosing
 * component before the nested component that supersedes it for the same animation id.
 */
internal fun RcLayoutNode.sharedElementComponents(): Map<Int, Int> {
  val components = mutableMapOf<Int, Int>()

  fun collect(node: RcLayoutNode) {
    val animationId = node.sharedAnimationId
    if (animationId != null && animationId != 0 && animationId != -1) {
      components[animationId] = node.componentId
    }
    node.sharedElementChildren().forEach(::collect)
  }

  collect(this)
  return components
}

/**
 * The identity a component takes part in a shared transition under.
 *
 * AndroidX `LayoutComponent.inflate` overwrites a component's animation id with its `AnimationSpec`
 * modifier's, so the spec is what names the element whenever there is one. The creation library
 * writes it there — `RemoteModifier.animationSpec(id, true)` leaves the component's own id at -1 —
 * so reading only the component's id dropped every shared element a Kotlin-authored document
 * declares, and the switch fell back to a plain cross-fade.
 */
internal val RcLayoutNode.sharedAnimationId: Int?
  get() = modifiers.animationSpec?.animationId ?: animationId

private fun RcLayoutNode.sharedElementChildren(): List<RcLayoutNode> =
  when (this) {
    is RcLayoutNode.Root -> children
    is RcLayoutNode.Content -> children
    is RcLayoutNode.Canvas -> listOfNotNull(content)
    is RcLayoutNode.Box -> listOfNotNull(content)
    is RcLayoutNode.Row -> listOf(content)
    is RcLayoutNode.Column -> listOf(content)
    is RcLayoutNode.Flow -> listOf(content)
    is RcLayoutNode.State -> listOf(content)
    is RcLayoutNode.CollapsibleRow -> listOf(content)
    is RcLayoutNode.CollapsibleColumn -> listOf(content)
    is RcLayoutNode.FitBox -> listOf(content)
    is RcLayoutNode.Custom -> children
    is RcLayoutNode.CanvasContent,
    is RcLayoutNode.Image,
    is RcLayoutNode.EmbeddedDoc,
    is RcLayoutNode.Text,
    is RcLayoutNode.CoreText -> emptyList()
  }
