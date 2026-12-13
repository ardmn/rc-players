package ee.schimke.composeai.rcplayer.compose

import androidx.compose.animation.AnimatedContent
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
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.layout.positionInParent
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
  content: @Composable (Int) -> Unit,
) {
  // A host that turns layout animations off gets the new alternative at once, and so does a
  // document whose spec is disabled (`animationId == 0`, `RemoteModifier.animationSpec(enabled =
  // false)`): AndroidX `Component` checks `AnimationSpec.isAnimationEnabled` before animating, and
  // the embedded player's `StateLayout` / `FitBox` switchers have done the same since
  // androidx/androidx@cffb71595. Reading only the duration let a disabled spec cross-fade for its
  // default 300 ms.
  val duration =
    if (LocalRcLayoutAnimations.current && spec.isEnabled) spec.rcMotionDurationMillis() else 0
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
  val enter = if (enters) spec.rcEnterTransition(durationMillis, easing) else EnterTransition.None
  val exit = if (exits) spec.rcExitTransition(durationMillis, easing) else ExitTransition.None
  return with(animatedVisibilityScope) {
    // `ROTATE`'s turn rides the branch's own transition, as it rides the visibility one there.
    val rotation =
      if (spec.enterAnimation.androidXValue == RcLayoutAnimation.Rotate.wireValue) {
        rcEnterRotation(durationMillis, easing)
      } else Modifier
    val placed = remember { RcPlacement() }
    val custom = rcVisibilityDraw(spec, durationMillis, easing, 0, 0, componentId, placed::position)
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
