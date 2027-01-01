package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.IntState
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.snapshots.SnapshotStateMap
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.hapticfeedback.HapticFeedback
import androidx.compose.ui.layout.LookaheadScope
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.IntSize
import ee.schimke.composeai.rcplayer.protocol.RcDebugMessage
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.runtime.RcLinkedNode
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEffect
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import ee.schimke.composeai.rcplayer.trace.RcFrameReason
import ee.schimke.composeai.rcplayer.trace.RcFrameStats
import ee.schimke.composeai.rcplayer.trace.RcTraceCategory
import ee.schimke.composeai.rcplayer.trace.rcTrace
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.time.TimeSource

@Composable
public fun RcComposePlayer(
  bytes: ByteArray,
  modifier: Modifier = Modifier,
  theme: RcPlayerTheme = RcPlayerTheme.System,
  namedValues: SnapshotStateMap<String, RcNamedValue> = rememberRcNamedValues(),
  onEvent: (RcPlayerEvent) -> Unit = {},
  typefaces: RcTypefaceLoader = RcTypefaceLoader.Default,
  systemColors: (name: String) -> Color? = rememberRcPlatformSystemColors(),
) {
  RcComposePlayer(
    bytes = bytes,
    modifier = modifier,
    theme = theme,
    namedValues = namedValues,
    onEvent = onEvent,
    typefaces = typefaces,
    systemColors = systemColors,
    customComponents = RcCustomComponentRegistry.Empty,
  )
}

@Composable
public fun RcComposePlayer(
  bytes: ByteArray,
  modifier: Modifier = Modifier,
  theme: RcPlayerTheme = RcPlayerTheme.System,
  namedValues: SnapshotStateMap<String, RcNamedValue> = rememberRcNamedValues(),
  onEvent: (RcPlayerEvent) -> Unit = {},
  typefaces: RcTypefaceLoader = RcTypefaceLoader.Default,
  systemColors: (name: String) -> Color? = rememberRcPlatformSystemColors(),
  customComponents: RcCustomComponentRegistry,
) {
  // As [LocalRcPreparation] says: here, or in the background with an empty frame until it is ready.
  val prepared =
    rememberRcPreparedDocument(bytes) ?: return androidx.compose.foundation.layout.Spacer(modifier)
  RcComposePlayer(
    prepared,
    modifier,
    theme,
    namedValues,
    onEvent,
    typefaces,
    systemColors,
    customComponents,
  )
}

/** Plays encoded bytes with a host image loader. */
@Composable
public fun RcComposePlayer(
  bytes: ByteArray,
  imageLoader: RcImageLoader,
  modifier: Modifier = Modifier,
  theme: RcPlayerTheme = RcPlayerTheme.System,
  namedValues: SnapshotStateMap<String, RcNamedValue> = rememberRcNamedValues(),
  onEvent: (RcPlayerEvent) -> Unit = {},
  typefaces: RcTypefaceLoader = RcTypefaceLoader.Default,
  systemColors: (name: String) -> Color? = rememberRcPlatformSystemColors(),
  customComponents: RcCustomComponentRegistry = RcCustomComponentRegistry.Empty,
) {
  val prepared =
    rememberRcPreparedDocument(bytes) ?: return androidx.compose.foundation.layout.Spacer(modifier)
  RcComposePlayer(
    prepared,
    imageLoader,
    modifier,
    theme,
    namedValues,
    onEvent,
    typefaces,
    systemColors,
    customComponents,
  )
}

/** Plays a document with a host image loader, also inherited by nested players. */
@Composable
public fun RcComposePlayer(
  document: RcDocument,
  imageLoader: RcImageLoader,
  modifier: Modifier = Modifier,
  theme: RcPlayerTheme = RcPlayerTheme.System,
  namedValues: SnapshotStateMap<String, RcNamedValue> = rememberRcNamedValues(),
  onEvent: (RcPlayerEvent) -> Unit = {},
  typefaces: RcTypefaceLoader = RcTypefaceLoader.Default,
  systemColors: (name: String) -> Color? = rememberRcPlatformSystemColors(),
  customComponents: RcCustomComponentRegistry = RcCustomComponentRegistry.Empty,
) {
  CompositionLocalProvider(LocalRcImageLoader provides imageLoader) {
    RcComposePlayer(
      document,
      modifier,
      theme,
      namedValues,
      onEvent,
      typefaces,
      systemColors,
      customComponents,
    )
  }
}

/** Plays a [prepared] document with a host image loader, also inherited by nested players. */
@Composable
public fun RcComposePlayer(
  prepared: RcPreparedDocument,
  imageLoader: RcImageLoader,
  modifier: Modifier = Modifier,
  theme: RcPlayerTheme = RcPlayerTheme.System,
  namedValues: SnapshotStateMap<String, RcNamedValue> = rememberRcNamedValues(),
  onEvent: (RcPlayerEvent) -> Unit = {},
  typefaces: RcTypefaceLoader = RcTypefaceLoader.Default,
  systemColors: (name: String) -> Color? = rememberRcPlatformSystemColors(),
  customComponents: RcCustomComponentRegistry = RcCustomComponentRegistry.Empty,
) {
  CompositionLocalProvider(LocalRcImageLoader provides imageLoader) {
    RcComposePlayer(
      prepared,
      modifier,
      theme,
      namedValues,
      onEvent,
      typefaces,
      systemColors,
      customComponents,
    )
  }
}

/** CMP implements the opt-in operation family, so `Skip` must observe the experimental bit. */
internal fun decodeCmpDocument(bytes: ByteArray): RcDocument = RcDocumentCodec.decode(bytes)

/** As [decodeCmpDocument], also decoding the operations of the installed [extensions]. */
internal fun decodeCmpDocument(bytes: ByteArray, extensions: RcPlayerExtensions): RcDocument =
  if (extensions.extensions.isEmpty()) decodeCmpDocument(bytes)
  else RcDocumentCodec.decode(bytes, extensions.wire)

@Composable
public fun RcComposePlayer(
  document: RcDocument,
  modifier: Modifier = Modifier,
  theme: RcPlayerTheme = RcPlayerTheme.System,
  namedValues: SnapshotStateMap<String, RcNamedValue> = rememberRcNamedValues(),
  onEvent: (RcPlayerEvent) -> Unit = {},
  typefaces: RcTypefaceLoader = RcTypefaceLoader.Default,
  systemColors: (name: String) -> Color? = rememberRcPlatformSystemColors(),
) {
  RcComposePlayer(
    document = document,
    modifier = modifier,
    theme = theme,
    namedValues = namedValues,
    onEvent = onEvent,
    typefaces = typefaces,
    systemColors = systemColors,
    customComponents = RcCustomComponentRegistry.Empty,
  )
}

@Composable
public fun RcComposePlayer(
  document: RcDocument,
  modifier: Modifier = Modifier,
  theme: RcPlayerTheme = RcPlayerTheme.System,
  namedValues: SnapshotStateMap<String, RcNamedValue> = rememberRcNamedValues(),
  onEvent: (RcPlayerEvent) -> Unit = {},
  typefaces: RcTypefaceLoader = RcTypefaceLoader.Default,
  systemColors: (name: String) -> Color? = rememberRcPlatformSystemColors(),
  customComponents: RcCustomComponentRegistry,
) {
  val prepared = remember(document) { RcPreparedDocument(document) }
  RcComposePlayer(
    prepared,
    modifier,
    theme,
    namedValues,
    onEvent,
    typefaces,
    systemColors,
    customComponents,
  )
}

/**
 * Plays a [prepared] document. Players that share one [RcPreparedDocument] share its decoding,
 * linking and layout tree, and each still keeps its own state, seeded from its own [namedValues]
 * before its first frame: the way to play many cards of one template (see [RcPreparedDocument]).
 */
@Composable
public fun RcComposePlayer(
  prepared: RcPreparedDocument,
  modifier: Modifier = Modifier,
  theme: RcPlayerTheme = RcPlayerTheme.System,
  namedValues: SnapshotStateMap<String, RcNamedValue> = rememberRcNamedValues(),
  onEvent: (RcPlayerEvent) -> Unit = {},
  typefaces: RcTypefaceLoader = RcTypefaceLoader.Default,
  systemColors: (name: String) -> Color? = rememberRcPlatformSystemColors(),
  customComponents: RcCustomComponentRegistry = RcCustomComponentRegistry.Empty,
) {
  // Resolve once, at the only place that can: `RcPlayerTheme.System` is a question for the host,
  // and everything below this point — section gating, and every `ColorTheme` selection — needs a
  // concrete answer. See [rcResolveSystemTheme] for why leaving it unresolved is not a neutral
  // default.
  RcComposePlayerResolved(
    prepared,
    modifier,
    theme.resolve(),
    namedValues,
    onEvent,
    typefaces,
    systemColors,
    customComponents,
    RcPlayerExtensions.None,
  )
}

@Composable
internal fun RcComposePlayerResolved(
  prepared: RcPreparedDocument,
  modifier: Modifier,
  theme: Int,
  namedValues: SnapshotStateMap<String, RcNamedValue>,
  onEvent: (RcPlayerEvent) -> Unit,
  typefaces: RcTypefaceLoader,
  systemColors: (name: String) -> Color?,
  customComponents: RcCustomComponentRegistry,
  extensions: RcPlayerExtensions,
  onStateChanged: ((RcPlayerState) -> Unit)? = null,
  observeNamedValues: Boolean = true,
  drawOperationLimit: IntState? = null,
  valueChanges: RcValueChanges? = null,
) {
  val document = prepared.document
  // The version the player state belongs to: what the state, and everything built over it, is
  // remembered on. A stream's next version that changed only layout and plain values keeps it, and
  // the state takes the version in place below ([RcPreparedDocument.stateBase]).
  val base = prepared.stateBase
  val latestEventSink by rememberUpdatedState(onEvent)
  val latestSystemColors by rememberUpdatedState(systemColors)
  val latestOnStateChanged by rememberUpdatedState(onStateChanged)
  val latestTimeSource by rememberUpdatedState(LocalRcTimeSource.current)
  // Why the player wakes and draws, for a trace (RC_IDLE_BENCHMARKS.md §2). Free when nothing
  // listens.
  val scheduleTrace = remember(prepared.lineage) { RcFrameScheduleTrace() }
  val latestHapticFeedback by rememberUpdatedState(LocalHapticFeedback.current)
  val soundHost = LocalRcSoundHost.current
  val soundDispatcher = remember(base) { RcSoundHostDispatcher(soundHost) }
  SideEffect { soundDispatcher.updateHost(soundHost) }
  var invalidationVersion by remember { mutableIntStateOf(0) }
  // Per-value invalidation (see [RcValueVersions]): a document laid out as a tree recomposes,
  // measures and draws only what read a value that moved. A canvas document invalidates the whole
  // player, as before.
  val perValueInvalidation = RcValueVersions.enabled && prepared.layout != null
  val valueVersions = remember(base) { RcValueVersions() }
  val frameRequests =
    remember(base) {
      RcFrameRequests(
        (latestTimeSource as? RcWakeClockProvider)?.wakeClock ?: TimeSource.Monotonic,
      )
    }
  // Keyed on the document alone. `namedValues` is deliberately *not* in the key: a host rebuilding
  // an equal map in a parent recomposition would otherwise construct a fresh `RcPlayerState` and
  // discard running animation timelines, mid-drag touch state and every variable a document action
  // had changed — the same hazard the `systemColors` comment below describes, on the one API a host
  // uses to drive a live document. Changes are applied incrementally instead; see the
  // `LaunchedEffect` under this block.
  // The exact map handed to the constructor, kept so the bridge below knows what the state
  // actually holds rather than re-reading the holder. Computed in its own `remember` immediately
  // before the state's, so both see the same snapshot of `namedValues`.
  val seededNamedValues = remember(base) { namedValues.toMap() }
  // The state of the version last shown, unkeyed, for the next version of a stream to carry from.
  val keptState = remember { arrayOfNulls<Pair<Any, RcPlayerState>>(1) }
  val state =
    remember(base) {
      RcPlayerState(
          // Copied from what the prepared document scanned once, rather than scanned per player.
          base.stateSeed,
          // Seeded once, from whatever the map holds when this document is first composed.
          seededNamedValues,
          eventSink = { latestEventSink(it) },
          // A value the top level's own evaluation moved reaches what read it through
          // [RcValueVersions.publish], and geometry through `onValuesChanged`: the whole player is
          // invalidated only for a change outside both (an action).
          onInvalidated = {
            if (!(perValueInvalidation && valueVersions.suppressed)) invalidationVersion += 1
          },
          effectSink = { effect ->
            when (effect) {
              is RcPlayerEffect.HapticFeedback ->
                latestHapticFeedback.performAndroidXHaptic(effect.type)
              is RcPlayerEffect.WakeIn -> frameRequests.wakeIn(effect.seconds)
              RcPlayerEffect.NextFrame -> frameRequests.nextFrame()
            }
          },
          // Read through `latestTimeSource` for the reason `systemColorLookup` is below: a host
          // that
          // provides a new source must not discard the running document's state.
          timeSource = RcForwardingTimeSource { latestTimeSource },
          soundSink = soundDispatcher::dispatch,
          // Read through `latestSystemColors`, never captured directly: a host's lookup is usually
          // a
          // capturing lambda, so a parent recomposition hands us a fresh instance. Keying the state
          // on it would rebuild `RcPlayerState` — discarding variables an action changed,
          // touch-expression state and running animation timelines — because a colour callback that
          // resolves the same palette happened to be reallocated.
          //
          // The `Color` -> ARGB conversion happens here, at the module boundary: `RcPlayerState`
          // lives in `:rc-player-runtime`, which has no Compose UI dependency, and packed ARGB
          // really
          // is the wire value there. See [toRcArgb].
          systemColorLookup = { name -> latestSystemColors(name)?.toRcArgb() },
        )
        .also { next ->
          // The next version of a stream's document keeps what the last one's actions changed.
          // Several updates can land before a composition, so the remap runs from the base that
          // state belongs to. There is none from an unrelated state.
          keptState[0]?.let { (identity, previous) ->
            base.stateRemapFrom(identity)?.let { next.carryFrom(previous, it) }
          }
        }
    }
  val retained = remember(state) { base.stateIdentity to state }
  SideEffect { keptState[0] = retained }
  // A later version with the same state base: the state takes it in place, before anything reads
  // it below, and keeps everything it holds. What reads a value the version changed is invalidated
  // in this composition, as for [valueChanges].
  val absorbed = remember(state) { arrayOf(base) }
  if (absorbed[0] !== prepared) {
    check(state.absorb(prepared.stateSeed)) { "Not a version the state can take in place" }
    absorbed[0] = prepared
    if (!perValueInvalidation) SideEffect { invalidationVersion += 1 }
  }
  // Versions of a stream that changed only values ([RcLiveDocument.values]): written into this
  // state as the document's own declarations, before the top level evaluates below, so what reads
  // them is invalidated in this same composition and nothing else is rebuilt.
  val appliedValues = remember(state) { arrayOfNulls<RcValueChanges>(1) }
  if (valueChanges !== appliedValues[0]) {
    val before = appliedValues[0]?.declarations.orEmpty()
    val changed =
      valueChanges?.declarations.orEmpty().filter { (key, operation) -> before[key] !== operation }
    appliedValues[0] = valueChanges
    if (changed.isNotEmpty()) {
      check(state.redeclare(changed.values.toList())) { "Not only values: ${changed.values}" }
      if (!perValueInvalidation) SideEffect { invalidationVersion += 1 }
    }
  }
  var hostValueVersion by remember(state) { mutableIntStateOf(0) }
  remember(state) {
    valueVersions.state = state
    if (perValueInvalidation) {
      state.valueReadObserver = valueVersions::observe
      // Geometry a component published moved a value: the same as a host value landing. The top
      // level evaluates the derived values again and publishes what moved; while it is already
      // evaluating, its own publish covers it.
      state.onValuesChanged = { if (!valueVersions.suppressed) hostValueVersion += 1 }
    }
  }
  // Reads from here to the tree are the top level evaluating the document; see
  // [RcValueVersions.suppressed].
  valueVersions.suppressed = true
  // What the host is actually playing at, for a capture that deferred its density instead of
  // folding it in. Handed to the state as soon as it is built, before anything is laid out: pushed
  // only from a `SideEffect`, it arrived after the first frame had already resolved every deferred
  // size against the 1.0 placeholder, and a still taken on that frame drew a `RemoteDensity.Host`
  // document at `1 / density`.
  //
  // `state` is remembered on the document alone, so a rotation or an accessibility text change
  // arrives as a recomposition around the same state rather than a new one. Whatever the document
  // already laid out against the old values has to be redone, so a later change invalidates.
  val hostDensity = androidx.compose.ui.platform.LocalDensity.current
  val appliedHostDensity =
    remember(state) {
      state.setHostDensity(hostDensity.density, hostDensity.fontScale)
      arrayOf(hostDensity)
    }
  SideEffect {
    if (appliedHostDensity[0] != hostDensity) {
      appliedHostDensity[0] = hostDensity
      state.setHostDensity(hostDensity.density, hostDensity.fontScale)
      invalidationVersion += 1
    }
  }
  // Apply host edits to the live state instead of rebuilding it. `setNamedValue` already applied a
  // single value incrementally against `variableNames`, type-checked against the AndroidX variable
  // type; nothing on the public path called it. A removal means "stop overriding this", which needs
  // the pre-override value, so `clearNamedValue` is its inverse (see `RcPlayerState`).
  //
  // A name the document does not declare is ignored by the state, as AndroidX ignores it, so one
  // host map can drive several documents. A type mismatch on a declared name still throws.
  //
  // `appliedNamedValues` tracks what the *state* holds, not what the holder holds, and is
  // remembered on `state` so it survives the effect restarting. Two things need that:
  //
  //  * It is seeded from `seededNamedValues` — the map the constructor actually received — rather
  //    than from a fresh read of the holder. A host that writes between the state's construction
  //    and this effect starting would otherwise make the first emission compare equal to a value
  //    the state never saw, and the player would stay stale until that entry moved again.
  //  * The effect is keyed on the holder's identity as well as `state`, so a parent that swaps in a
  //    *different* `SnapshotStateMap` for the same document is followed instead of leaving the
  //    collector subscribed to the detached old one. Restarting the collector does not rebuild
  //    `RcPlayerState`, which is the whole point of this bridge; because `appliedNamedValues`
  //    outlives the restart, the new holder is diffed against what the state really has, so
  //    entries the old holder had and the new one does not are cleared rather than left applied.
  val appliedNamedValues = remember(state) { seededNamedValues.toMutableMap() }
  // AndroidX animates every component to its new bounds, which takes a lookahead pass over the
  // whole tree on every frame the player is placed: in a scrolling list, every frame. Where the
  // host
  // allows it ([LocalRcDeferLayoutAnimations]), a document whose layout only changes when its host
  // hands it a value defers that pass until the first one, and plays that change a frame later, so
  // it still animates. Once that change's animations have ended it defers the pass again, until the
  // next.
  val deferLayoutAnimations = LocalRcDeferLayoutAnimations.current
  // A document every component of which has animation turned off (`animationSpec(enabled = false)`,
  // what rc-player-edit's `withoutDefaultAnimations` writes) has no bounds to animate, and never
  // takes the pass, so has nothing to defer.
  val animatesBounds = prepared.animatesLayout
  val defersLookahead = animatesBounds && deferLayoutAnimations && !prepared.changesLayoutOnItsOwn
  var lookahead by remember(state) { mutableStateOf(animatesBounds && !defersLookahead) }
  var hostChanges by remember(state) { mutableIntStateOf(0) }
  val layoutAnimationActivity = remember(state) { RcLayoutAnimationActivity() }
  val applyHostValues: (Map<String, RcNamedValue>) -> Unit =
    remember(state) {
      { current ->
        scheduleTrace.namedValueApplied()
        RcFrameStats.counting(scheduleTrace.workStats()) {
          state.applyHostValueChanges(applied = appliedNamedValues, current = current)
        }
        appliedNamedValues.clear()
        appliedNamedValues.putAll(current)
      }
    }
  // Set while the collector below lays the tree out under the pass at the old values, before it
  // applies a change: the composition must not apply it first.
  val switchingOnLookahead = remember(state) { booleanArrayOf(false) }
  if (observeNamedValues) {
    LaunchedEffect(state, namedValues) {
      snapshotFlow { namedValues.toMap() }
        .collect { current ->
          if (current == appliedNamedValues) return@collect
          scheduleTrace.namedValueObserved()
          if (!lookahead && animatesBounds) {
            // Lay the tree out under the lookahead pass at the old values first, so the change has
            // bounds to animate from.
            switchingOnLookahead[0] = true
            lookahead = true
            try {
              withFrameNanos {}
              withFrameNanos {}
            } finally {
              switchingOnLookahead[0] = false
            }
            if (namedValues.toMap() == appliedNamedValues) {
              // Reverted while the pass settled: nothing to apply, and nothing still in flight.
              scheduleTrace.namedValueAbandoned()
              return@collect
            }
          }
          applyHostValues(current)
          // `setNamedValue` writes into the state's maps without going through the action path, so
          // nothing else tells the draw layer a value moved. Per value, only the top level
          // recomposes
          // and publishes what moved; otherwise the whole player does.
          if (perValueInvalidation) hostValueVersion += 1 else invalidationVersion += 1
          hostChanges += 1
        }
    }
  }
  // Per value, a host change lands in the composition that sees it, rather than a frame later
  // through the collector above: a host that writes its values as it composes (before this player)
  // has them drawn on that frame, as a composable given new parameters would be. The top level then
  // evaluates and publishes them below, in this same composition. A change that first switches the
  // lookahead pass on still goes through the collector (or the on-demand deferred effect below for
  // embedded players), which waits for the pass.
  var pendingDeferredNamedValues by
    remember(state) { mutableStateOf<Map<String, RcNamedValue>?>(null) }
  if (!observeNamedValues && namedValues.isNotEmpty() && !switchingOnLookahead[0]) {
    val current = namedValues.toMap()
    if (current != appliedNamedValues) {
      if (!lookahead && animatesBounds) {
        scheduleTrace.namedValueObserved()
        if (pendingDeferredNamedValues != current) pendingDeferredNamedValues = current
      } else {
        applyHostValues(current)
        if (defersLookahead && hostChanges < LOOKAHEAD_LIVE_HOST_CHANGES) {
          SideEffect { hostChanges += 1 }
        }
      }
    }
  } else if (
    observeNamedValues &&
      perValueInvalidation &&
      !switchingOnLookahead[0] &&
      (lookahead || !animatesBounds)
  ) {
    val current = namedValues.toMap()
    if (current != appliedNamedValues) {
      applyHostValues(current)
      // Counted after the composition, as the collector counts: written here, the count would
      // recompose this top level again on the next frame.
      if (defersLookahead && hostChanges < LOOKAHEAD_LIVE_HOST_CHANGES)
        SideEffect { hostChanges += 1 }
    }
  }
  val deferredChange = pendingDeferredNamedValues
  if (!observeNamedValues && deferredChange != null) {
    LaunchedEffect(state, deferredChange) {
      if (!lookahead && animatesBounds) {
        switchingOnLookahead[0] = true
        lookahead = true
        try {
          withFrameNanos {}
          withFrameNanos {}
        } finally {
          switchingOnLookahead[0] = false
        }
      }
      val latest = namedValues.toMap()
      if (latest != appliedNamedValues) {
        applyHostValues(latest)
        if (perValueInvalidation) hostValueVersion += 1 else invalidationVersion += 1
        hostChanges += 1
      } else {
        scheduleTrace.namedValueAbandoned()
      }
      pendingDeferredNamedValues = null
    }
  }
  if (defersLookahead) {
    // Restarted by every change, so the pass stays on until the last one's animations have run:
    // watched rather than predicted, since one component's visibility can hold another's motion
    // back, and the platform's animation duration scale stretches them all.
    LaunchedEffect(state, hostChanges) {
      if (!lookahead) return@LaunchedEffect
      // A document its host keeps changing is live (a chart, a score, a poll's numbers): it keeps
      // the
      // pass from its second change on. Dropping it again rebuilt the tree twice for every change —
      // composed with the pass's wrappers as the change landed, without them once it settled —
      // which
      // costs a live card more than the pass does on the frames between its changes.
      if (hostChanges >= LOOKAHEAD_LIVE_HOST_CHANGES) return@LaunchedEffect
      var frames = 0
      var quiet = 0
      while (frames < LOOKAHEAD_SETTLE_MIN_FRAMES || quiet < LOOKAHEAD_SETTLE_QUIET_FRAMES) {
        withFrameNanos {}
        frames++
        quiet = if (layoutAnimationActivity.isIdle) quiet + 1 else 0
      }
      // Every animation has ended, so the tree without the pass lays out and draws the same; it
      // is composed again without the pass's wrappers, and flattened again where it can be.
      lookahead = false
    }
  }
  val documentDeclaresFloatAnimation = prepared.declaresFloatAnimation
  val animationClock = LocalRcAnimationClock.current
  val frameNanos = remember { mutableLongStateOf(0L) }
  val frameTime = remember { mutableFloatStateOf(0f) }
  val paintVersion =
    remember(state) {
      mutableIntStateOf(0).also { version ->
        state.onRepaint = {
          scheduleTrace.wake(RcFrameReason.REPAINT)
          version.intValue += 1
        }
      }
    }
  // Kept for as long as a stream plays (`prepared.lineage`): its next version carries on at the
  // time the last one reached, as its state does (`carryFrom`).
  val frameClock =
    remember(prepared.lineage) { RcFrameClock(frameNanos, scheduleTrace) { latestTimeSource } }
  // A stream can keep its clock across a remap while replacing the player state: the loops restart,
  // so they inspect the new state's reads and animations.
  val frames =
    remember(frameClock, state, animationClock, documentDeclaresFloatAnimation) {
      RcFrameScheduler(
        clock = frameClock,
        state = state,
        hostDrivesClock = animationClock != null,
        declaresFloatAnimation = documentDeclaresFloatAnimation,
        invalidate = { invalidationVersion += 1 },
      )
    }
  LaunchedEffect(prepared.lineage) { frameClock.traceClockReads() }
  LaunchedEffect(document) { withFrameNanos(frameClock::record) }
  // A host can scope a policy to this player (`LocalRcInfiniteAnimationPolicy`): a preview held at
  // a fixed time pauses the never-ending loops, and idles on its first frame.
  val infiniteAnimationPolicy = LocalRcInfiniteAnimationPolicy.current
  val infiniteAnimationContext = infiniteAnimationPolicy ?: EmptyCoroutineContext
  LaunchedEffect(frames, infiniteAnimationPolicy) {
    frames.runContinuousFrames(infiniteAnimationContext)
  }
  LaunchedEffect(frames, frameClock.floatAnimationWake) { frames.runFloatAnimations() }
  SideEffect { frames.noteWork() }
  LaunchedEffect(frames, infiniteAnimationPolicy) {
    frames.runClockTicks(infiniteAnimationContext)
  }
  LaunchedEffect(frameRequests) { frames.runNextFrames(frameRequests) }
  LaunchedEffect(frameRequests) { frames.runWakes(frameRequests) }
  val linkedDocument = prepared.linked
  val layout = prepared.layout
  LaunchedEffect(linkedDocument, layout) {
    // Layout rendering consumes paint operations through component content rather than walking
    // the document root. AndroidX still applies root-level diagnostics during document execution.
    if (layout != null) {
      linkedDocument.operations.forEach { node ->
        ((node as? RcLinkedNode.Operation)?.operation as? RcDebugMessage)?.let(
          state::emitDebugMessage,
        )
      }
    }
  }
  // A version taken in place declares the same images as its state base (they are among what
  // [RcPlayerStateSeed.continuesInPlace] compares), so it keeps the base's: the same map, which
  // every component is composed with.
  val inlineImages = remember(base) { base.inlineImagesForPlayer() }
  val loadedImages =
    rememberRcImages(base.document, base.linked, inlineImages, base.externalBitmaps) {
      invalidationVersion += 1
    }
  // A bitmap a host set by name draws in place of the document's.
  val images = remember(loadedImages, state) { RcHostImages(loadedImages, state) }
  val touchExpressions = prepared.touchExpressions
  val offscreenTargets =
    remember(base, drawOperationLimit) {
      RcOffscreenTargetPool(
        componentBuffers = base.componentOffscreenBuffers,
        drawOperationLimit = drawOperationLimit,
      )
    }
  DisposableEffect(offscreenTargets) { onDispose { offscreenTargets.dispose() } }
  val extensionSessions =
    // Extensions may read anything in the document, so a version taken in place keeps its
    // sessions only when there are none.
    remember(
      if (extensions.extensions.isEmpty()) base else prepared,
      state,
      extensions,
    ) {
      RcExtensionSessions.create(extensions, document, base.linked, state).also {
        state.extensionHandler = it
      }
    }
  DisposableEffect(extensionSessions) { onDispose { extensionSessions?.dispose() } }
  val fonts = prepared.fonts
  val textMeasurer = rememberTextMeasurer()
  val drawObserver = LocalRcDrawObserver.current
  // Subscribe *composition* to invalidations, not just the draw layer below.
  //
  // `rootContentDescription` and the legacy click areas are read here, during composition, and both
  // can be backed by a named text — so a host write, or a document action, changes what a screen
  // reader should announce. Every such mutation raises `invalidationVersion`, but until this read
  // existed the only composition that observed it was the `layout != null` branch further down; on
  // a legacy canvas document `invalidationVersion` was read solely inside a `drawWithContent`
  // lambda, which redraws without recomposing. The label went stale while the pixels were right —
  // invisible to a pixel test, which is why `RcNamedValueSemanticsTest` asserts through the
  // semantics tree.
  //
  // It also fixes an ordering hazard that has nothing to do with accessibility: when the *host*
  // swaps in a different named-value holder, the recomposition that swap triggers runs before the
  // bridge below has applied the new values, so a composition-time read of player state would
  // otherwise show the previous holder's overrides and never be revisited.
  //
  // Cheap, because `invalidationVersion` is event-driven — actions, wake-ins, next-frame requests,
  // host writes — and not bumped per frame; continuous animation drives `frameNanos` instead.
  invalidationVersion
  hostValueVersion
  val semanticsModifier =
    state.rootContentDescription?.let { description ->
      modifier.semantics { contentDescription = description }
    } ?: modifier
  val textInputSession = rcTextInputSession(prepared, state) { invalidationVersion += 1 }
  val textInputModifier =
    // An embedded document's inputs share the focus of the player they are in, whose touches end
    // their editing too.
    if (textInputSession == null || LocalRcEmbeddedDepth.current > 0) Modifier
    else Modifier.rcTextInputDismiss(textInputSession.focus, LocalFocusManager.current)
  val interactiveModifier =
    semanticsModifier
      .then(textInputModifier)
      .then(
        RcTouchPositionElement(
          state = state,
          documentWidth = document.header.width.coerceAtLeast(1).toFloat(),
          documentHeight = document.header.height.coerceAtLeast(1).toFloat(),
          onRepaint = { invalidationVersion += 1 },
        ),
      )
      .applyAndroidXClickAreas(
        areas = state.clickAreas,
        state = state,
        documentWidth = document.header.width.coerceAtLeast(1).toFloat(),
        documentHeight = document.header.height.coerceAtLeast(1).toFloat(),
        rootContentBehavior = state.rootContentBehavior,
      )
      .rcTouchExpressions(
        touchExpressions[null].orEmpty(),
        state,
        { invalidationVersion += 1 },
        root = true,
      )
  val playerRoot = remember { RcPlayerRoot() }
  val redrawModifier =
    interactiveModifier
      .drawWithContent {
        invalidationVersion // Subscribe the draw layer to action and WakeIn invalidations.
        drawObserver?.onFrame()
        // Counted as this player's work, and whatever was counting before resumes after it.
        RcFrameStats.counting(scheduleTrace.workStats()) {
          drawContent()
          // A canvas document evaluates its expressions here rather than in composition.
          frames.noteWork()
        }
        // The frame's work is done: composition, layout and every component's draw.
        scheduleTrace.endFrame()
      }
      // The root components' `ROOT_X` / `ROOT_Y` are measured from (see [RcPlayerRoot]).
      .onPlaced { playerRoot.coordinates = it }
      // Published here rather than on the root layout component, because a canvas-only document has
      // no layout tree at all — it takes the `Canvas` branch below — and hanging the state off a
      // component that does not exist made every expression, colour and text probe on such a
      // document report "not implemented" while the document itself was perfectly observable.
      .inspectDocument(state, LocalRcInspection.current)
  if (layout != null) {
    // Layout variables (visibility, dimensions, offsets, and constraints) are read during
    // composition/measurement rather than painting, so action mutations must invalidate this
    // branch as well as the draw layer.
    invalidationVersion
    val frameSeconds = animationClock?.seconds() ?: (frameNanos.longValue / 1_000_000_000f)
    scheduleTrace.frame(frameClock.epochMillis)
    state.beginFrame(frameSeconds, frameClock.epochMillis)
    // Written, never read, here — after `beginFrame`, so a draw or layer block reading it redraws
    // with this frame's values. See [LocalRcFrameTime].
    frameTime.floatValue = frameSeconds
    // beginFrame resets derived text to the document's literals, so the ids the layout's own data
    // operations publish must be recomputed before this same composition measures and draws.
    state.applyLayoutContentStateOperations(linkedDocument.operations, theme)
    // The derived values are this frame's: whatever read one that moved is invalidated, in this
    // same composition.
    if (perValueInvalidation) valueVersions.publish()
    val version = invalidationVersion
    // Only a document whose own geometry reaches layout pays for settling; one that reads it only
    // at paint time publishes sizes from the kept tree's measure pass instead (see
    // [RcPreparedDocument.settlesFirstLayout]).
    val settles = prepared.settlesFirstLayout
    val captures =
      remember(document, linkedDocument, layout) {
        if (prepared.capturesComponents) {
          RcComponentCaptures.of(document, linkedDocument.operations, layout)
        } else null
      }
    val visibilityFunctions =
      remember(
        base,
        state,
        textMeasurer,
        images,
        theme,
        typefaces,
        drawObserver,
        captures,
        fonts,
        extensionSessions,
      ) {
        RcVisibilityFunctions(
          linkedDocument.operations,
          state,
          textMeasurer,
          images,
          theme,
          typefaces,
          drawObserver,
          offscreenTargets,
          captures,
          fonts,
          extensionSessions,
        )
      }
    // Kept across versions taken in place: the functions are looked up in the version shown.
    visibilityFunctions.retarget(linkedDocument.operations)
    val invalidate: () -> Unit = remember(state) { { invalidationVersion += 1 } }
    // Embedded documents are binary data, the same in every version taken in place.
    val embeddedHost =
      remember(base, drawOperationLimit) {
        RcEmbeddedHostContext(
          prepared = base,
          systemColors = { latestSystemColors(it) },
          onEvent = { latestEventSink(it) },
          drawOperationLimit = drawOperationLimit,
        )
      }
    // What a component reads of the version through a composition local, through one object kept
    // across the versions taken in place: a new value would compose every component again. A
    // component the version did not change reads the same answers from either version.
    val versionView = remember(base) { RcVersionView() }
    versionView.prepared = prepared
    if (latestOnStateChanged != null) {
      SideEffect { latestOnStateChanged?.invoke(state) }
    }
    val hostMinimum = remember { RcHostMinimum() }
    val content: @Composable (scope: LookaheadScope?, probe: RcGeometryProbe?) -> Unit =
      { scope, probe ->
        CompositionLocalProvider(
          LocalRcLookaheadScope provides scope,
          LocalRcPlainComponents provides versionView.plainComponents,
          LocalRcLayoutVersion provides version,
          LocalRcFrameTime provides frameTime,
          LocalRcLayoutAnimationActivity provides layoutAnimationActivity,
          LocalRcGateClockDraws provides !prepared.changesLayoutOnItsOwn,
          LocalRcPaintVersion provides paintVersion,
          LocalRcGeometryProbe provides probe,
          LocalRcPublishSizeOnMeasure provides !settles,
          LocalRcPlayerRoot provides playerRoot,
          LocalRcFonts provides fonts,
          LocalRcTypefaces provides typefaces,
          LocalRcCustomComponents provides customComponents,
          LocalRcPlayerExtensions provides extensions,
          LocalRcInvalidate provides invalidate,
          LocalRcReadScrollVariables provides prepared.readScrollVariables,
          LocalRcOffscreenTargets provides offscreenTargets,
          LocalRcTouchExpressions provides touchExpressions,
          LocalRcVisibilityFunctions provides visibilityFunctions,
          LocalRcStableKeys provides versionView.stableKey,
          LocalRcComponentCaptures provides captures,
          LocalRcExtensionSessions provides extensionSessions,
          LocalRcEmbeddedHost provides embeddedHost,
          LocalRcHostMinimum provides hostMinimum,
          LocalRcTextInputSession provides textInputSession,
          LocalRcTextInputFocus provides textInputSession?.focus,
          // A document embedded in an input is not part of it.
          LocalRcTextInputScope provides null,
        ) {
          // The root sits at the window's origin at its own size. A root smaller than the window's
          // minimum — one still animating toward a resize, or one the document sizes below the
          // host — would otherwise be coerced up and centred in the difference. The minimum is
          // handed to the root instead, which takes it back inside its bounds animation (see
          // [RcHostMinimum]).
          RcRootHost(if (settles) Modifier else redrawModifier, hostMinimum) {
            RenderLayoutNode(
              node = layout,
              // When the tree settles, the host's modifier and the player's own hooks sit on the
              // settling layout instead — the node the host's parent actually sees, so parent data
              // like `weight` still reaches it, and host padding or sizing shapes the constraints
              // the probes measure under as well as the kept tree's.
              modifier = Modifier,
              state = state,
              textMeasurer = textMeasurer,
              images = images,
              theme = theme,
            )
          }
        }
      }
    val parentLookaheadScope = LocalRcLookaheadScope.current
    val tree: @Composable (probe: RcGeometryProbe?) -> Unit = { probe ->
      // A new tree when the pass switches on: what the old one held of its own (nothing a document
      // that defers the pass keeps; see [RcPreparedDocument.changesLayoutOnItsOwn]) is rebuilt.
      key(lookahead, parentLookaheadScope) {
        if (lookahead && parentLookaheadScope == null) LookaheadScope { content(this, probe) }
        else content(if (lookahead) parentLookaheadScope else null, probe)
      }
    }
    valueVersions.suppressed = false
    if (settles) {
      RcSettledLayout(
        modifier = redrawModifier,
        documentSize = IntSize(document.header.width, document.header.height),
        settle = remember(state) { RcFirstLayoutSettle() },
        onSettled = { state.applyLayoutContentStateOperations(linkedDocument.operations, theme) },
        tree = tree,
      )
    } else {
      tree(null)
    }
  } else {
    // A host that sizes nothing gets the document's own size, as the View player's wrap-content
    // does. A 0x0 scope draws its colours (nothing clips them) but no brush: a `ShaderBrush` makes
    // no shader for an empty size, so every gradient and runtime shader would vanish.
    val documentSize =
      with(androidx.compose.ui.platform.LocalDensity.current) {
        DpSize(
          document.header.width.coerceAtLeast(0).toDp(),
          document.header.height.coerceAtLeast(0).toDp(),
        )
      }
    if (latestOnStateChanged != null) {
      SideEffect { latestOnStateChanged?.invoke(state) }
    }
    val placementModifier =
      extensionSessions?.let { reportExtensionPlacement(linkedDocument.operations, it) } ?: Modifier
    Canvas(
      redrawModifier
        .defaultMinSize(documentSize.width, documentSize.height)
        .then(placementModifier),
    ) {
      val width = document.header.width.coerceAtLeast(1)
      val height = document.header.height.coerceAtLeast(1)
      val rootTransform =
        computeRootTransform(
          documentWidth = width.toFloat(),
          documentHeight = height.toFloat(),
          viewportWidth = size.width,
          viewportHeight = size.height,
          behavior = state.rootContentBehavior,
        )
      withTransform({
        translate(rootTransform.translateX, rootTransform.translateY)
        scale(rootTransform.scaleX, rootTransform.scaleY, Offset.Zero)
      }) {
        scheduleTrace.frame(frameClock.epochMillis)
        state.beginFrame(
          animationClock?.seconds() ?: (frameNanos.longValue / 1_000_000_000f),
          frameClock.epochMillis,
        )
        rcTrace(RcTraceCategory.FRAME, "rc:drawRoot") {
          drawOperations(
            linkedDocument.operations,
            state,
            RcPaintState(
              typefaces,
              drawObserver,
              fonts,
              extensionSessions,
              rootTransform.scaleX,
              rootTransform.scaleY,
            ),
            mutableMapOf(),
            textMeasurer,
            images,
            RcFloatFunctionRuntime(),
            theme,
            filterTheme = true,
            offscreenTargets = offscreenTargets,
          )
        }
        latestOnStateChanged?.invoke(state)
      }
    }
  }
}

/**
 * Whether players below may defer the lookahead pass behind AndroidX's bounds animations until a
 * document's layout can first change. False by default: the player then animates exactly as
 * AndroidX does from its first frame.
 *
 * True suits a feed: cards whose data rarely changes after they arrive, scrolled past by the dozen,
 * where that pass runs over every card on every frame of a scroll. A document that can change its
 * layout on its own (it animates, reads the clock, scrolls, takes input, writes its own state)
 * keeps the pass from its first frame. Any other document lays out without it until its host first
 * hands it a changed value; that change then lands one frame later than it otherwise would, and
 * animates as before. Once every animation that change started has ended, the document defers the
 * pass again until its next change; a document its host changes a second time keeps the pass from
 * then on, as one updated on a schedule pays more to drop and rebuild it on every change than to
 * keep it.
 */
public val LocalRcDeferLayoutAnimations:
  androidx.compose.runtime.ProvidableCompositionLocal<Boolean> =
  androidx.compose.runtime.staticCompositionLocalOf { false }

/**
 * Whether players below lay out and draw the plain parts of a layout container in one node
 * ([RcFlatContainer]) rather than one composable per component. Experimental and off by default: a
 * prototype for feeds of cards, measured against the per-component path.
 */
@ExperimentalRcPlayerApi
public val LocalRcFlattenLayout: androidx.compose.runtime.ProvidableCompositionLocal<Boolean> =
  androidx.compose.runtime.staticCompositionLocalOf { false }
