package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcAccessibilitySemantics
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCanvasContent
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcColorExpression
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcCustomLayout
import ee.schimke.composeai.rcplayer.protocol.RcCustomProperty
import ee.schimke.composeai.rcplayer.protocol.RcDimensionConstraintsModifier
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcDraw3
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcDraw6
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmap
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmapInt
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmapScaled
import ee.schimke.composeai.rcplayer.protocol.RcDrawText
import ee.schimke.composeai.rcplayer.protocol.RcDrawTextAnchored
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcFontData
import ee.schimke.composeai.rcplayer.protocol.RcHeightInModifier
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcHostNames
import ee.schimke.composeai.rcplayer.protocol.RcIdOperation
import ee.schimke.composeai.rcplayer.protocol.RcImageAttribute
import ee.schimke.composeai.rcplayer.protocol.RcImageLayout
import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcMarqueeModifier
import ee.schimke.composeai.rcplayer.protocol.RcMultiClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcMultiClickType
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcOperationInventory
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcPathCommands
import ee.schimke.composeai.rcplayer.protocol.RcPathData
import ee.schimke.composeai.rcplayer.protocol.RcRootContentBehavior
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcRoundedClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcStateLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextFromFloat
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextLength
import ee.schimke.composeai.rcplayer.protocol.RcTextLookup
import ee.schimke.composeai.rcplayer.protocol.RcTextLookupInt
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.protocol.RcTextStyle
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import ee.schimke.composeai.rcplayer.protocol.RcTextSubtext
import ee.schimke.composeai.rcplayer.protocol.RcTextTransform
import ee.schimke.composeai.rcplayer.protocol.RcTimeAttribute
import ee.schimke.composeai.rcplayer.protocol.RcTransform2
import ee.schimke.composeai.rcplayer.protocol.RcVisibilityModifier
import ee.schimke.composeai.rcplayer.protocol.RcWakeIn
import ee.schimke.composeai.rcplayer.protocol.RcWidthInModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.protocol.RcZIndexModifier
import ee.schimke.composeai.rcplayer.protocol.referencesMovingSystemVariable
import ee.schimke.composeai.rcplayer.runtime.RC_NORMAL_TEXT_WEIGHT
import ee.schimke.composeai.rcplayer.runtime.RcClickActionBlock
import ee.schimke.composeai.rcplayer.runtime.RcClickActionType
import ee.schimke.composeai.rcplayer.runtime.RcComponentGeometry
import ee.schimke.composeai.rcplayer.runtime.RcDocumentLinker
import ee.schimke.composeai.rcplayer.runtime.RcHostActionValue
import ee.schimke.composeai.rcplayer.runtime.RcHostValueType
import ee.schimke.composeai.rcplayer.runtime.RcLinkedDocument
import ee.schimke.composeai.rcplayer.runtime.RcLinkedNode
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEffect
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import ee.schimke.composeai.rcplayer.runtime.RcStateData
import ee.schimke.composeai.rcplayer.runtime.RcTimeSource

/**
 * Static, renderer-neutral snapshot used by the experimental native Apple player.
 *
 * This is intentionally a narrow bridge rather than a second wire decoder. Kotlin owns the mature
 * codec and expression runtime for the POC; Swift receives immutable values and owns every view and
 * drawing call. The bridge can disappear once a stable cross-language render IR is designed.
 */
public data class RcNativeDocumentSnapshot(
  public val width: Int,
  public val height: Int,
  public val root: RcNativeNodeSnapshot,
  public val unsupportedOpcodes: List<Int>,
  public val notes: List<String>,
  public val diagnostics: List<RcNativeDiagnostic> = emptyList(),
  public val rootSizing: Int = RcRootContentBehavior.SIZING_SCALE,
  public val rootMode: Int = RcRootContentBehavior.SCALE_FIT,
  public val rootAlignment: Int = RcRootContentBehavior.ALIGNMENT_CENTER,
  public val images: List<RcNativeImageResource> = emptyList(),
  public val fonts: List<RcNativeFontResource> = emptyList(),
  /** True when the document reads time continuously and needs display-paced snapshots. */
  public val needsContinuousFrames: Boolean = false,
  /** True when runtime work requested exactly one next display-paced snapshot. */
  public val requestsNextFrame: Boolean = false,
  /** Earliest runtime wake request, or a negative value when no delayed wake is pending. */
  public val wakeAfterSeconds: Float = -1f,
  /** Document pixels per density-independent UIKit point. */
  public val density: Float = 1f,
)

/** Encoded image bytes or an opaque host reference, copied from the document without decoding. */
public data class RcNativeImageResource(
  public val id: Int,
  public val width: Int,
  public val height: Int,
  public val type: Int,
  public val encoding: Int,
  public val data: ByteArray,
)

/** Embedded font bytes copied from the document for bounded registration by the Swift host. */
public data class RcNativeFontResource(
  public val id: Int,
  public val type: Int,
  public val data: ByteArray,
)

/** One structured compatibility issue found while producing a native render snapshot. */
public data class RcNativeDiagnostic(
  public val severity: Int,
  public val opcode: Int,
  public val operationName: String,
  public val componentId: Int,
  public val reason: String,
) {
  public companion object {
    /** The operation renders, but the native result is known to be approximate. */
    public const val WARNING: Int = 0

    /** The operation or one of its requested behaviors is not rendered. */
    public const val UNSUPPORTED: Int = 1
  }
}

/** A component in the native player's platform-neutral view tree. */
public data class RcNativeNodeSnapshot(
  public val kind: Int,
  public val componentId: Int,
  public val commands: List<RcNativeDrawCommand>,
  public val children: List<RcNativeNodeSnapshot>,
  public val semanticRole: Int = NONE,
  public val clickable: Boolean = false,
  public val enabled: Boolean = true,
  public val semanticLabel: String? = null,
  public val semanticText: String? = null,
  public val semanticStateDescription: String? = null,
  public val semanticMode: Int = RcAccessibilitySemantics.MODE_SET,
  public val hasSemantics: Boolean = false,
  /** Supported click gestures owned by this component. See [CLICK] and [SINGLE_CLICK]. */
  public val clickActionTypes: List<Int> = emptyList(),
  public val widthType: Int = RcDimensionType.WRAP,
  public val widthValue: Float = 0f,
  public val heightType: Int = RcDimensionType.WRAP,
  public val heightValue: Float = 0f,
  public val minimumHeight: Float = 0f,
  public val minimumWidth: Float = 0f,
  public val maximumWidth: Float = -1f,
  public val maximumHeight: Float = -1f,
  public val paddingLeft: Float = 0f,
  public val paddingTop: Float = 0f,
  public val paddingRight: Float = 0f,
  public val paddingBottom: Float = 0f,
  public val cornerRadius: Float = 0f,
  public val hasBackground: Boolean = false,
  public val backgroundColor: Int = 0,
  public val horizontalPositioning: Int = 1,
  public val verticalPositioning: Int = 4,
  public val spacing: Float = 0f,
  public val offsetX: Float = 0f,
  public val offsetY: Float = 0f,
  public val zIndex: Float = 0f,
  /** AndroidX visibility: 0 gone, 1 visible, 2 invisible but measured. */
  public val visibility: Int = 1,
  /** Resolved host-extension payload when [kind] is [CUSTOM]. */
  public val custom: RcNativeCustomComponentSnapshot? = null,
) {
  public companion object {
    public const val NONE: Int = -1
    public const val ROOT: Int = 0
    public const val CONTENT: Int = 1
    public const val CANVAS: Int = 2
    public const val GROUP: Int = 3
    public const val BOX: Int = 4
    public const val ROW: Int = 5
    public const val COLUMN: Int = 6
    public const val TEXT: Int = 7
    public const val IMAGE: Int = 8
    public const val CUSTOM: Int = 9

    public const val CLICK: Int = 0
    public const val SINGLE_CLICK: Int = 1
  }
}

/** A resolved custom component exported for a native host-owned view registry. */
public data class RcNativeCustomComponentSnapshot(
  public val config: String,
  public val properties: List<RcNativeCustomPropertySnapshot>,
)

/** One custom property resolved against the current runtime frame. */
public data class RcNativeCustomPropertySnapshot(
  public val type: Int,
  public val dataType: Int,
  public val floatValue: Float = 0f,
  public val integerValue: Int = 0,
  public val textValue: String? = null,
)

/** One Core Graphics-friendly command with resolved geometry and paint. */
public data class RcNativeDrawCommand(
  public val kind: Int,
  public val first: Float = 0f,
  public val second: Float = 0f,
  public val third: Float = 0f,
  public val fourth: Float = 0f,
  public val fifth: Float = 0f,
  public val sixth: Float = 0f,
  public val color: Int = 0xff000000.toInt(),
  public val alpha: Float = 1f,
  public val strokeWidth: Float = 1f,
  public val stroke: Boolean = false,
  public val strokeCap: Int = 0,
  public val strokeJoin: Int = 0,
  public val blendMode: Int = 3,
  public val textSize: Float = 16f,
  public val textWeight: Float = 400f,
  public val text: String? = null,
  public val path: List<RcNativePathCommand> = emptyList(),
  public val pathWinding: Int = 0,
  public val gradient: RcNativeGradient? = null,
  public val textStyle: RcNativeTextStyle? = null,
  public val image: RcNativeImageDraw? = null,
  public val textureImageId: Int = -1,
  public val textureTileModeX: Int = 0,
  public val textureTileModeY: Int = 0,
) {
  public companion object {
    public const val SAVE: Int = 0
    public const val RESTORE: Int = 1
    public const val TRANSLATE: Int = 2
    public const val SCALE: Int = 3
    public const val ROTATE: Int = 4
    public const val SKEW: Int = 5
    public const val CLIP_RECT: Int = 6
    public const val CLIP_PATH: Int = 7
    public const val RECT: Int = 10
    public const val OVAL: Int = 11
    public const val CIRCLE: Int = 12
    public const val LINE: Int = 13
    public const val ROUND_RECT: Int = 14
    public const val ARC: Int = 15
    public const val SECTOR: Int = 16
    public const val TEXT: Int = 17
    public const val PATH: Int = 18
    public const val IMAGE: Int = 19
  }
}

/** Resolved source/destination geometry for one ordered image draw. */
public data class RcNativeImageDraw(
  public val imageId: Int,
  public val sourceLeft: Float,
  public val sourceTop: Float,
  public val sourceRight: Float,
  public val sourceBottom: Float,
  public val destinationLeft: Float,
  public val destinationTop: Float,
  public val destinationRight: Float,
  public val destinationBottom: Float,
  public val scaleType: Int = 6,
  public val scaleFactor: Float = 1f,
  public val contentDescription: String? = null,
)

/** Resolved paragraph and font properties for native layout text or ordered Core Text drawing. */
public data class RcNativeTextStyle(
  public val fontStyle: Int = 0,
  public val fontFamilyId: Int = -1,
  public val fontFamilyName: String? = null,
  public val alignment: Int = RcTextLayout.ALIGN_LEFT,
  public val overflow: Int = RcTextLayout.OVERFLOW_CLIP,
  public val maxLines: Int = Int.MAX_VALUE,
  public val letterSpacing: Float = 0f,
  public val lineHeightAdd: Float = 0f,
  public val lineHeightMultiplier: Float = 1f,
  public val breakStrategy: Int = 0,
  public val hyphenation: Int = 0,
  public val justified: Boolean = false,
  public val underline: Boolean = false,
  public val strikeThrough: Boolean = false,
)

/** A validated inline gradient whose coordinates are resolved for Core Graphics. */
public data class RcNativeGradient(
  public val kind: Int,
  public val colors: List<Int>,
  public val stops: List<Float>,
  public val first: Float,
  public val second: Float,
  public val third: Float = 0f,
  public val fourth: Float = 0f,
  public val tileMode: Int = 0,
) {
  public companion object {
    public const val LINEAR: Int = 0
    public const val RADIAL: Int = 1
    public const val SWEEP: Int = 2
  }
}

/** One validated segment in an exported native path. */
public data class RcNativePathCommand(
  public val kind: Int,
  public val first: Float = 0f,
  public val second: Float = 0f,
  public val third: Float = 0f,
  public val fourth: Float = 0f,
  public val fifth: Float = 0f,
  public val sixth: Float = 0f,
)

/** One host-facing event emitted synchronously while the native session executes an action. */
public data class RcNativeEvent(
  public val kind: Int,
  public val actionId: Int = 0,
  public val name: String? = null,
  public val textValue: String? = null,
  public val floatValue: Float = 0f,
  public val integerValue: Int = 0,
  public val floatListValue: List<Float> = emptyList(),
) {
  public companion object {
    public const val ACTION: Int = 0
    public const val ACTION_WITH_METADATA: Int = 1
    public const val NAMED_NONE: Int = 2
    public const val NAMED_FLOAT: Int = 3
    public const val NAMED_INTEGER: Int = 4
    public const val NAMED_TEXT: Int = 5
    public const val NAMED_FLOAT_LIST: Int = 6
    public const val DEBUG: Int = 7
  }
}

/** Atomic result of applying input to a retained session and resolving its next frame. */
public data class RcNativeSessionUpdate(
  public val accepted: Boolean,
  public val snapshot: RcNativeDocumentSnapshot,
  public val events: List<RcNativeEvent> = emptyList(),
)

/** Retained native render session. Decode/link state survives immutable frame snapshots. */
public class RcNativeSnapshotSession
internal constructor(
  bytes: ByteArray,
  /**
   * The wall clock the document's time variables read; the public constructor uses the system's.
   */
  timeSource: RcTimeSource,
) {
  @Throws(IllegalArgumentException::class)
  public constructor(bytes: ByteArray) : this(bytes = bytes, timeSource = RcTimeSource.System)

  private val document: RcDocument = RcDocumentCodec.decode(bytes)
  private val linked: RcLinkedDocument = RcDocumentLinker.link(document)
  private val pendingEvents = mutableListOf<RcPlayerEvent>()
  private var requestsNextFrame: Boolean = false
  private var wakeAfterSeconds: Float? = null
  private val alwaysNeedsContinuousFrames: Boolean =
    document.operations.any {
      it is RcMarqueeModifier || (it is RcTimeAttribute && it.type.requiresContinuousFrames)
    } || document.referencesMovingSystemVariable()
  private val state: RcPlayerState =
    RcPlayerState(
      document,
      eventSink = pendingEvents::add,
      effectSink = ::recordEffect,
      timeSource = timeSource,
    )
  private val clickActions: Map<Int, List<RcClickActionBlock>> = nativeClickActions(linked)
  private val customComponents: Map<Int, RcCustomLayout> =
    document.operations.filterIsInstance<RcCustomLayout>().associateBy(RcCustomLayout::componentId)

  /**
   * Tells the document what density this host plays at, for a capture that deferred it.
   *
   * Defaults to 1.0, which is what a headless snapshot of a deferred-density document should
   * resolve at until a host says otherwise. A capture that folded its density into constants is
   * unaffected either way.
   */
  public fun setHostDensity(density: Float, fontScale: Float = 1f) {
    state.setHostDensity(density, fontScale)
  }

  /**
   * Resolve one immutable frame without rebuilding the document codec, linker, or runtime state.
   */
  @Throws(IllegalArgumentException::class)
  public fun snapshot(timeSeconds: Float = 0f): RcNativeDocumentSnapshot {
    beginScheduledWork()
    return scheduledSnapshot(timeSeconds)
  }

  /** Apply every ordinary/single-click action attached to [componentId], preserving wire order. */
  @Throws(IllegalArgumentException::class)
  public fun click(
    componentId: Int,
    timeSeconds: Float = state.animationTimeSeconds,
  ): RcNativeSessionUpdate {
    requireValidNativeTime(timeSeconds)
    state.beginFrame(timeSeconds = timeSeconds)
    pendingEvents.clear()
    beginScheduledWork()
    val actions =
      clickActions[componentId].orEmpty().filter {
        it.type == RcClickActionType.CLICK || it.type == RcClickActionType.SINGLE
      }
    actions.forEach(state::executeClick)
    return updateResult(actions.isNotEmpty(), timeSeconds, frameAlreadyBegun = true)
  }

  /**
   * Set a declared float named value, any float, as AndroidX's `overrideFloat` takes it
   * (RemoteComposeState.java:314). Unqualified names use the `USER:` namespace.
   */
  @Throws(IllegalArgumentException::class)
  public fun setFloat(
    name: String,
    value: Float,
    timeSeconds: Float = state.animationTimeSeconds,
  ): RcNativeSessionUpdate = setNamedValue(name, RcNamedValue.FloatValue(value), timeSeconds)

  /** Set a declared string named value. Unqualified names use the `USER:` namespace. */
  @Throws(IllegalArgumentException::class)
  public fun setString(
    name: String,
    value: String,
    timeSeconds: Float = state.animationTimeSeconds,
  ): RcNativeSessionUpdate = setNamedValue(name, RcNamedValue.Text(value), timeSeconds)

  /** Set a declared packed ARGB named value. Unqualified names use the `USER:` namespace. */
  @Throws(IllegalArgumentException::class)
  public fun setColor(
    name: String,
    argb: Int,
    timeSeconds: Float = state.animationTimeSeconds,
  ): RcNativeSessionUpdate = setNamedValue(name, RcNamedValue.Color(argb), timeSeconds)

  /**
   * Hands [name] back to the document as `RcPlayerState.clearNamedValue` does, naming it as this
   * session's setters do; refused for an undeclared or image name, and throws, value and pin
   * restored, on a refused snapshot.
   */
  @Throws(IllegalArgumentException::class)
  public fun clearNamedValue(
    name: String,
    timeSeconds: Float = state.animationTimeSeconds,
  ): RcNativeSessionUpdate {
    requireValidNativeTime(timeSeconds)
    pendingEvents.clear()
    beginScheduledWork()
    val qualifiedName = RcHostNames.qualified(name)
    val hostSuppliableVariable =
      state.namedVariable(qualifiedName)?.takeIf {
        RcHostValueType.ofWire(it.type)?.hostSuppliable == true
      }
    return if (hostSuppliableVariable != null) {
      updateOrRollBack(
        name = qualifiedName,
        variableId = hostSuppliableVariable.id,
        timeSeconds = timeSeconds,
      ) {
        state.clearNamedValue(qualifiedName)
      }
    } else {
      updateResult(accepted = false, timeSeconds = timeSeconds)
    }
  }

  private fun setNamedValue(
    name: String,
    value: RcNamedValue,
    timeSeconds: Float,
  ): RcNativeSessionUpdate {
    requireValidNativeTime(timeSeconds)
    pendingEvents.clear()
    beginScheduledWork()
    val qualifiedName = RcHostNames.qualified(name)
    val acceptingVariable =
      state.namedVariable(qualifiedName)?.takeIf { RcStateData.acceptsHostValue(it, value) }
    return if (acceptingVariable != null) {
      updateOrRollBack(
        name = qualifiedName,
        variableId = acceptingVariable.id,
        timeSeconds = timeSeconds,
      ) {
        state.setNamedValue(hostName = qualifiedName, value = value)
      }
    } else {
      updateResult(accepted = false, timeSeconds = timeSeconds)
    }
  }

  /**
   * Applies [change] to the named value [name] (id [variableId]) and snapshots; a refused snapshot
   * puts the old value and its pin back.
   */
  private inline fun updateOrRollBack(
    name: String,
    variableId: Int,
    timeSeconds: Float,
    change: () -> Unit,
  ): RcNativeSessionUpdate {
    val previousValue = state.namedValue(name)
    val wasPinned = state.isFloatOverridden(variableId)
    change()
    return try {
      updateResult(accepted = true, timeSeconds = timeSeconds)
    } catch (error: IllegalArgumentException) {
      state.setNamedValue(hostName = name, value = previousValue)
      // Restored directly: an equal value would not pin through `setNamedValue`'s rule.
      state.restoreFloatOverride(id = variableId, pinned = wasPinned)
      pendingEvents.clear()
      throw error
    }
  }

  private fun updateResult(
    accepted: Boolean,
    timeSeconds: Float,
    frameAlreadyBegun: Boolean = false,
  ): RcNativeSessionUpdate {
    val snapshot = scheduledSnapshot(timeSeconds, advanceFrame = !frameAlreadyBegun)
    val events = pendingEvents.map(::nativeEvent)
    pendingEvents.clear()
    return RcNativeSessionUpdate(accepted, snapshot, events)
  }

  private fun beginScheduledWork() {
    requestsNextFrame = false
    wakeAfterSeconds = null
  }

  private fun scheduledSnapshot(
    timeSeconds: Float,
    advanceFrame: Boolean = true,
  ): RcNativeDocumentSnapshot =
    RcNativeSnapshotBridge.snapshot(
        document,
        linked,
        state,
        timeSeconds,
        advanceFrame = advanceFrame,
      )
      .copy(
        needsContinuousFrames = alwaysNeedsContinuousFrames || state.hasActiveFloatAnimations,
        requestsNextFrame = requestsNextFrame,
        wakeAfterSeconds = wakeAfterSeconds ?: -1f,
      )

  /** Write any float, as [setFloat] takes it, through a custom component's return property. */
  @Throws(IllegalArgumentException::class)
  public fun returnCustomFloat(
    componentId: Int,
    propertyType: Int,
    value: Float,
    timeSeconds: Float = state.animationTimeSeconds,
  ): RcNativeSessionUpdate {
    requireValidNativeTime(timeSeconds)
    pendingEvents.clear()
    beginScheduledWork()
    val channel =
      customComponents[componentId]?.properties?.firstOrNull {
        it.type == propertyType && it.dataType == RcCustomProperty.FLOAT_RETURN
      }
    val target = channel?.floatValue?.referencedId
    if (target == null) return updateResult(false, timeSeconds)
    val previousValue = state.resolve(channel.floatValue)
    state.setFloat(target, value)
    return try {
      updateResult(true, timeSeconds)
    } catch (error: IllegalArgumentException) {
      state.setFloat(target, previousValue)
      pendingEvents.clear()
      throw error
    }
  }

  /** Write text through a return property declared by a custom component. */
  @Throws(IllegalArgumentException::class)
  public fun returnCustomText(
    componentId: Int,
    propertyType: Int,
    value: String,
    timeSeconds: Float = state.animationTimeSeconds,
  ): RcNativeSessionUpdate {
    requireValidNativeTime(timeSeconds)
    pendingEvents.clear()
    beginScheduledWork()
    val target =
      customComponents[componentId]
        ?.properties
        ?.firstOrNull { it.type == propertyType && it.dataType == RcCustomProperty.TEXT_RETURN }
        ?.intValue
    if (target == null) return updateResult(false, timeSeconds)
    val previousValue = state.text(target).orEmpty()
    state.setText(target, value)
    return try {
      updateResult(true, timeSeconds)
    } catch (error: IllegalArgumentException) {
      state.setText(target, previousValue)
      pendingEvents.clear()
      throw error
    }
  }

  private fun recordEffect(effect: RcPlayerEffect) {
    when (effect) {
      RcPlayerEffect.NextFrame -> requestsNextFrame = true
      is RcPlayerEffect.WakeIn -> {
        val seconds = effect.seconds
        if (seconds.isFinite() && seconds >= 0f) {
          wakeAfterSeconds = wakeAfterSeconds?.let { minOf(it, seconds) } ?: seconds
        }
      }
      else -> Unit
    }
  }
}

/**
 * AndroidX `ImageScaling.SCALE_FIXED_SCALE`: the last scale type, and the one that reads its scale
 * factor.
 */
private const val SCALE_TYPE_FIXED_SCALE = 7

private const val GRADIENT_TRUNCATED = "Paint command ${RcPaintBundleTags.GRADIENT} is truncated"

/** A style's own ids, its animation, flags and parent: not inherited by what uses the style. */
private val STYLE_ONLY_PROPERTIES =
  setOf(
    RcTextStylePropertyIds.P_ID,
    RcTextStylePropertyIds.P_ANIMATION_ID,
    RcTextStylePropertyIds.P_FLAGS,
    RcTextStylePropertyIds.P_PARENT_ID,
  )

/** A text's own ids and its style's parent: the text's style properties are merged without them. */
private val TEXT_IDENTITY_PROPERTIES =
  setOf(
    RcTextStylePropertyIds.P_ID,
    RcTextStylePropertyIds.P_ANIMATION_ID,
    RcTextStylePropertyIds.P_PARENT_ID,
  )

/** A radial gradient's coordinates are centre x, centre y and this radius. */
private const val RADIAL_GRADIENT_RADIUS = 2

/**
 * An alpha as a 0-1 fraction: AndroidX packs it with `(int) (a * 255 + 0.5f)` (Utils.toARGB), so
 * NaN is transparent and the infinities clamp.
 */
private fun rcAlphaFraction(alpha: Float): Float = if (alpha.isNaN()) 0f else alpha.coerceIn(0f, 1f)

/**
 * Gradient stops as Skia takes them: each pinned to [previous, 1] (`SkTPin` in
 * `SkGradientBaseShader`), which makes a NaN stop the previous one.
 */
private fun skiaPinnedStops(stops: List<Float>): List<Float> {
  var previous = 0f
  return stops.map { stop ->
    val pinned = if (stop.isNaN()) previous else stop.coerceIn(previous, 1f)
    previous = pinned
    pinned
  }
}

/** A `TextLayout`'s size in points: Android's default and cap are pixels, so normalise first. */
private fun nativeTextSize(
  operation: RcTextLayout,
  state: RcPlayerState,
  document: RcDocument,
): Float = rcTextSizePixels(state.resolve(operation.fontSize)) / document.header.density

private fun requireValidNativeTime(timeSeconds: Float) {
  require(timeSeconds.isFinite() && timeSeconds >= 0f) {
    "Native snapshot time must be finite and non-negative"
  }
}

private fun nativeClickActions(document: RcLinkedDocument): Map<Int, List<RcClickActionBlock>> {
  val result = mutableMapOf<Int, List<RcClickActionBlock>>()
  fun visit(container: RcLinkedNode.Container) {
    nativeComponentId(container.operation)?.let { componentId ->
      result[componentId] =
        container.children.filterIsInstance<RcLinkedNode.Container>().mapNotNull { child ->
          when (val operation = child.operation) {
            RcClickModifier -> RcClickActionBlock(child.children, RcClickActionType.CLICK)
            is RcMultiClickModifier ->
              RcClickActionBlock(
                child.children,
                when (operation.type) {
                  RcMultiClickType.SINGLE -> RcClickActionType.SINGLE
                  RcMultiClickType.LONG -> RcClickActionType.LONG
                  RcMultiClickType.DOUBLE -> RcClickActionType.DOUBLE
                },
              )
            else -> null
          }
        }
    }
    container.children.filterIsInstance<RcLinkedNode.Container>().forEach(::visit)
  }
  document.operations.filterIsInstance<RcLinkedNode.Container>().forEach(::visit)
  return result
}

private fun nativeComponentId(operation: RcOperation): Int? =
  when (operation) {
    is RcRootLayout -> operation.componentId
    is RcLayoutContent -> operation.componentId
    is RcCanvasLayout -> operation.componentId
    is RcCanvasContent -> operation.componentId
    is RcBoxLayout -> operation.componentId
    is RcRowLayout -> operation.componentId
    is RcColumnLayout -> operation.componentId
    is RcStateLayout -> operation.componentId
    is RcTextLayout -> operation.componentId
    is RcCoreText -> operation.componentId
    is RcImageLayout -> operation.componentId
    is RcCustomLayout -> operation.componentId
    else -> null
  }

private fun nativeEvent(event: RcPlayerEvent): RcNativeEvent =
  when (event) {
    is RcPlayerEvent.HostAction ->
      RcNativeEvent(kind = RcNativeEvent.ACTION, actionId = event.actionId)
    is RcPlayerEvent.HostActionMetadata ->
      RcNativeEvent(
        kind = RcNativeEvent.ACTION_WITH_METADATA,
        actionId = event.actionId,
        textValue = event.metadata,
      )
    is RcPlayerEvent.HostNamedAction ->
      when (val value = event.value) {
        RcHostActionValue.None -> RcNativeEvent(kind = RcNativeEvent.NAMED_NONE, name = event.name)
        is RcHostActionValue.FloatValue ->
          RcNativeEvent(
            kind = RcNativeEvent.NAMED_FLOAT,
            name = event.name,
            floatValue = value.value,
          )
        is RcHostActionValue.IntegerValue ->
          RcNativeEvent(
            kind = RcNativeEvent.NAMED_INTEGER,
            name = event.name,
            integerValue = value.value,
          )
        is RcHostActionValue.TextValue ->
          RcNativeEvent(
            kind = RcNativeEvent.NAMED_TEXT,
            name = event.name,
            textValue = value.value,
          )
        is RcHostActionValue.FloatListValue ->
          RcNativeEvent(
            kind = RcNativeEvent.NAMED_FLOAT_LIST,
            name = event.name,
            floatListValue = value.value,
          )
      }
    is RcPlayerEvent.DebugMessage ->
      RcNativeEvent(
        kind = RcNativeEvent.DEBUG,
        actionId = event.flags,
        textValue = event.message,
        floatValue = event.value,
      )
  }

/** Decode `.rc` bytes into the deliberately small immutable POC render model. */
public object RcNativeSnapshotBridge {
  /** Create a retained session for hosts that render more than one immutable frame. */
  @Throws(IllegalArgumentException::class)
  public fun createSession(bytes: ByteArray): RcNativeSnapshotSession =
    RcNativeSnapshotSession(bytes)

  @Throws(IllegalArgumentException::class)
  public fun decode(bytes: ByteArray): RcNativeDocumentSnapshot = createSession(bytes).snapshot()

  internal fun snapshot(
    document: RcDocument,
    linked: RcLinkedDocument,
    state: RcPlayerState,
    timeSeconds: Float,
    advanceFrame: Boolean = true,
  ): RcNativeDocumentSnapshot {
    requireValidNativeTime(timeSeconds)
    if (advanceFrame) state.beginFrame(timeSeconds = timeSeconds)
    state.applyLayoutContentStateOperations(linked.operations)
    val diagnostics = NativeDiagnosticCollector()
    var paint = NativePaint()
    val bitmaps =
      document.operations.filterIsInstance<RcBitmapData>().associateBy(RcBitmapData::imageId)
    val paths = document.operations.filterIsInstance<RcPathData>().associateBy(RcPathData::id)
    val styles =
      document.operations
        .filterIsInstance<RcTextStyle>()
        .mapNotNull { style -> style.styleId?.let { it to style } }
        .toMap()

    fun resolveStyle(styleId: Int, visiting: MutableSet<Int>): List<RcTextStyleProperty> {
      require(visiting.add(styleId)) { "Cyclic TextStyle parent at id $styleId" }
      val style = requireNotNull(styles[styleId]) { "Missing TextStyle id $styleId" }
      val merged = linkedMapOf<Int, RcTextStyleProperty>()
      style.parentStyleId
        ?.takeUnless { it == -1 }
        ?.let { resolveStyle(it, visiting).forEach { property -> merged[property.id] = property } }
      style.properties.filterNot { it.id in STYLE_ONLY_PROPERTIES }.forEach { merged[it.id] = it }
      visiting.remove(styleId)
      return merged.values.toList()
    }

    fun resolvedStyle(operation: RcCoreText): List<RcTextStyleProperty> {
      val merged = linkedMapOf<Int, RcTextStyleProperty>()
      operation.textStyleId?.let { styleId ->
        resolveStyle(styleId, linkedSetOf()).forEach { merged[it.id] = it }
      }
      operation.properties
        .filterNot { it.id in TEXT_IDENTITY_PROPERTIES }
        .forEach { merged[it.id] = it }
      return merged.values.toList()
    }

    fun descendantOperations(container: RcLinkedNode.Container): Sequence<RcOperation> =
      container.children.asSequence().flatMap { child ->
        when (child) {
          is RcLinkedNode.Container -> sequenceOf(child.operation) + descendantOperations(child)
          is RcLinkedNode.Operation -> sequenceOf(child.operation)
        }
      }

    val settledFloatExpressionIds = mutableSetOf<Int>()
    var settlingGeometryChanged = false

    fun consumeCanvasOperations(
      nodes: List<RcLinkedNode>,
      componentId: Int,
      commands: MutableList<RcNativeDrawCommand>,
    ) {
      nodes.forEach { node ->
        when (node) {
          is RcLinkedNode.Operation ->
            consume(
              node.operation,
              componentId,
              state,
              paint,
              commands,
              diagnostics,
              paths,
              bitmaps,
              settledFloatExpressionIds,
            )
          is RcLinkedNode.Container -> consumeCanvasOperations(node.children, componentId, commands)
        }
      }
    }

    fun ownedCanvasOperations(container: RcLinkedNode.Container): RcLinkedNode.Container? {
      if (container.operation is RcLayoutContent) return null
      return (container.children.filterIsInstance<RcLinkedNode.Container>() +
          container.children
            .filterIsInstance<RcLinkedNode.Container>()
            .filter { it.operation is RcLayoutContent }
            .flatMap { it.children.filterIsInstance<RcLinkedNode.Container>() })
        .lastOrNull { it.operation.opcode == RcOpcodes.CANVAS_OPERATIONS }
    }

    fun nodeFor(
      container: RcLinkedNode.Container,
      inheritedWidth: Float? = null,
      inheritedHeight: Float? = null,
      linearContentHorizontal: Boolean? = null,
      settlingGeometry: Boolean = false,
    ): RcNativeNodeSnapshot {
      val operation = container.operation
      val directOperations =
        container.children.filterIsInstance<RcLinkedNode.Operation>().map { it.operation }
      // This is the native bridge's settling pass for ComponentValue WIDTH/HEIGHT. Exact/fill
      // modifiers refine the parent's available content size before canvas expressions execute.
      val width = directOperations.filterIsInstance<RcWidthModifier>().firstOrNull()
      val height = directOperations.filterIsInstance<RcHeightModifier>().firstOrNull()
      fun fillFraction(value: RcFloatWord): Float =
        if (value.bits == Float.NaN.toRawBits()) 1f else state.resolve(value)
      fun resolvedAxis(modifier: RcOperation?, inherited: Float?): Float? =
        when (modifier) {
          is RcWidthModifier ->
            when (modifier.type) {
              RcDimensionType.EXACT -> state.resolve(modifier.value) / document.header.density
              RcDimensionType.EXACT_DP -> state.resolve(modifier.value)
              RcDimensionType.FILL -> inherited?.times(fillFraction(modifier.value))
              RcDimensionType.WEIGHT -> inherited
              RcDimensionType.FILL_PARENT_MAX_WIDTH ->
                inherited?.times(fillFraction(modifier.value))
              else -> null
            }
          is RcHeightModifier ->
            when (modifier.type) {
              RcDimensionType.EXACT -> state.resolve(modifier.value) / document.header.density
              RcDimensionType.EXACT_DP -> state.resolve(modifier.value)
              RcDimensionType.FILL -> inherited?.times(fillFraction(modifier.value))
              RcDimensionType.WEIGHT -> inherited
              RcDimensionType.FILL_PARENT_MAX_HEIGHT ->
                inherited?.times(fillFraction(modifier.value))
              else -> null
            }
          // Canvas content is represented by a structural LayoutContent child. Both inherit the
          // canvas bounds; other wrap-content nodes need a real measurement pass first.
          else ->
            if (
              operation is RcRootLayout ||
                operation is RcCanvasLayout ||
                operation is RcLayoutContent
            ) {
              inherited
            } else {
              null
            }
        }
      val resolvedWidth = resolvedAxis(width, inheritedWidth)
      val resolvedHeight = resolvedAxis(height, inheritedHeight)
      val componentId = nativeComponentId(operation) ?: 0
      // AndroidX fixes each axis at the first size modifier in wire order.
      var minimumWidth = 0f
      var maximumWidth = -1f
      var minimumHeight = 0f
      var maximumHeight = -1f
      fun mergeRange(horizontal: Boolean, minimum: Float, maximum: Float) {
        val scaledMinimum = if (minimum == -1f) -1f else minimum / document.header.density
        val scaledMaximum =
          if (maximum == -1f || maximum == Float.MAX_VALUE) -1f
          else maximum / document.header.density
        if (horizontal) {
          if (scaledMinimum != -1f) minimumWidth = maxOf(minimumWidth, scaledMinimum)
          if (scaledMaximum != -1f) {
            maximumWidth =
              if (maximumWidth == -1f) scaledMaximum else minOf(maximumWidth, scaledMaximum)
          }
        } else {
          if (scaledMinimum != -1f) minimumHeight = maxOf(minimumHeight, scaledMinimum)
          if (scaledMaximum != -1f) {
            maximumHeight =
              if (maximumHeight == -1f) scaledMaximum else minOf(maximumHeight, scaledMaximum)
          }
        }
      }
      directOperations.forEach { modifier ->
        when (modifier) {
          is RcWidthInModifier ->
            mergeRange(true, state.resolve(modifier.minimum), state.resolve(modifier.maximum))
          is RcHeightInModifier ->
            mergeRange(false, state.resolve(modifier.minimum), state.resolve(modifier.maximum))
          is RcDimensionConstraintsModifier -> {
            when (modifier.type) {
              RcDimensionConstraintsModifier.HORIZONTAL,
              RcDimensionConstraintsModifier.REQUIRED_HORIZONTAL ->
                mergeRange(
                  true,
                  state.resolve(modifier.minimum),
                  state.resolve(modifier.maximum),
                )
              RcDimensionConstraintsModifier.VERTICAL,
              RcDimensionConstraintsModifier.REQUIRED_VERTICAL ->
                mergeRange(
                  false,
                  state.resolve(modifier.minimum),
                  state.resolve(modifier.maximum),
                )
              else ->
                diagnostics.unsupportedLimitation(
                  modifier,
                  componentId,
                  "Dimension constraint type ${modifier.type} is invalid",
                )
            }
            if (
              modifier.type == RcDimensionConstraintsModifier.REQUIRED_HORIZONTAL ||
                modifier.type == RcDimensionConstraintsModifier.REQUIRED_VERTICAL
            ) {
              diagnostics.unsupportedLimitation(
                modifier,
                componentId,
                "Required constraints cannot overflow the native parent bounds",
              )
            }
          }
          else -> Unit
        }
      }
      fun measuredAxis(
        resolved: Float?,
        inherited: Float?,
        minimum: Float,
        maximum: Float,
      ): Float? = resolved?.let { proposed ->
        val upper =
          listOfNotNull(inherited, maximum.takeUnless { it == -1f }).minOrNull()
            ?: Float.POSITIVE_INFINITY
        minOf(maxOf(proposed, minimum), maxOf(upper, 0f))
      }
      val measuredWidth = measuredAxis(resolvedWidth, inheritedWidth, minimumWidth, maximumWidth)
      val measuredHeight =
        measuredAxis(resolvedHeight, inheritedHeight, minimumHeight, maximumHeight)
      val padding =
        directOperations.filterIsInstance<RcPaddingModifier>().fold(FloatArray(4)) {
          result,
          modifier ->
          result[0] += state.resolve(modifier.left) / document.header.density
          result[1] += state.resolve(modifier.top) / document.header.density
          result[2] += state.resolve(modifier.right) / document.header.density
          result[3] += state.resolve(modifier.bottom) / document.header.density
          result
        }
      val childWidth = measuredWidth?.let { maxOf(it - padding[0] - padding[2], 0f) }
      val childHeight = measuredHeight?.let { maxOf(it - padding[1] - padding[3], 0f) }
      val childContainers =
        container.children.filterIsInstance<RcLinkedNode.Container>().filterNot {
          it.operation.opcode == RcOpcodes.CANVAS_OPERATIONS
        }
      val visibleChildren = childContainers.map { child ->
        child.children
          .filterIsInstance<RcLinkedNode.Operation>()
          .map { it.operation }
          .filterIsInstance<RcVisibilityModifier>()
          .lastOrNull()
          ?.let { nativeVisibility(state.integer(it.visibilityId) ?: 0) != 0 } ?: true
      }
      val linearAllocations = linearContentHorizontal?.let { horizontal ->
        val available = if (horizontal) childWidth else childHeight
        val dimensions = childContainers.map { child ->
          child.children
            .filterIsInstance<RcLinkedNode.Operation>()
            .map { it.operation }
            .firstOrNull { if (horizontal) it is RcWidthModifier else it is RcHeightModifier }
        }
        val supported =
          dimensions.indices
            .filter { visibleChildren[it] }
            .all { index ->
              val dimension = dimensions[index]
              val type =
                when (dimension) {
                  is RcWidthModifier -> dimension.type
                  is RcHeightModifier -> dimension.type
                  else -> -1
                }
              dimension == null ||
                type == RcDimensionType.WEIGHT ||
                type == RcDimensionType.EXACT ||
                type == RcDimensionType.EXACT_DP ||
                type == RcDimensionType.FILL ||
                type == RcDimensionType.WRAP ||
                type == RcDimensionType.FILL_PARENT_MAX_WIDTH ||
                type == RcDimensionType.FILL_PARENT_MAX_HEIGHT
            }
        if (available == null || !supported) {
          null
        } else {
          val weights = dimensions.mapIndexed { index, dimension ->
            if (!visibleChildren[index]) return@mapIndexed null
            when (dimension) {
              is RcWidthModifier ->
                dimension.value.takeIf { dimension.type == RcDimensionType.WEIGHT }
              is RcHeightModifier ->
                dimension.value.takeIf { dimension.type == RcDimensionType.WEIGHT }
              else -> null
            }?.let(state::resolve)
          }
          fun constrainedFixedSize(index: Int, dimension: RcOperation?): Float {
            val operations =
              childContainers[index].children.filterIsInstance<RcLinkedNode.Operation>().map {
                it.operation
              }
            var minimum = 0f
            var maximum = Float.POSITIVE_INFINITY
            fun merge(minimumValue: Float, maximumValue: Float) {
              if (minimumValue != -1f) {
                minimum = maxOf(minimum, minimumValue / document.header.density)
              }
              if (maximumValue != -1f) {
                maximum = minOf(maximum, maximumValue / document.header.density)
              }
            }
            operations.forEach { modifier ->
              when {
                horizontal && modifier is RcWidthInModifier ->
                  merge(state.resolve(modifier.minimum), state.resolve(modifier.maximum))
                !horizontal && modifier is RcHeightInModifier ->
                  merge(state.resolve(modifier.minimum), state.resolve(modifier.maximum))
                modifier is RcDimensionConstraintsModifier &&
                  (horizontal &&
                    modifier.type in
                      setOf(
                        RcDimensionConstraintsModifier.HORIZONTAL,
                        RcDimensionConstraintsModifier.REQUIRED_HORIZONTAL,
                      ) ||
                    !horizontal &&
                      modifier.type in
                        setOf(
                          RcDimensionConstraintsModifier.VERTICAL,
                          RcDimensionConstraintsModifier.REQUIRED_VERTICAL,
                        )) ->
                  merge(state.resolve(modifier.minimum), state.resolve(modifier.maximum))
              }
            }
            val type =
              when (dimension) {
                is RcWidthModifier -> dimension.type
                is RcHeightModifier -> dimension.type
                else -> RcDimensionType.WRAP
              }
            fun naturalSize(): Float {
              val childOperation = childContainers[index].operation
              return when (childOperation) {
                is RcTextLayout -> {
                  val fontSize = nativeTextSize(childOperation, state, document)
                  val text = state.text(childOperation.textId).orEmpty()
                  if (horizontal) text.length * fontSize * 0.55f
                  else fontSize * 1.2f * childOperation.maxLines.coerceAtMost(2)
                }
                is RcImageLayout -> {
                  val bitmap = bitmaps[childOperation.bitmapId]
                  if (horizontal) bitmap?.width?.toFloat() ?: 0f
                  else bitmap?.height?.toFloat() ?: 0f
                }
                else -> 0f
              }
            }
            val scaled =
              when (type) {
                RcDimensionType.EXACT ->
                  state.resolve(
                    when (dimension) {
                      is RcWidthModifier -> dimension.value
                      is RcHeightModifier -> dimension.value
                      else -> RcFloatWord.literal(0f)
                    },
                  ) / document.header.density
                RcDimensionType.EXACT_DP ->
                  state.resolve(
                    when (dimension) {
                      is RcWidthModifier -> dimension.value
                      is RcHeightModifier -> dimension.value
                      else -> RcFloatWord.literal(0f)
                    },
                  )
                RcDimensionType.FILL ->
                  available *
                    fillFraction(
                      when (dimension) {
                        is RcWidthModifier -> dimension.value
                        is RcHeightModifier -> dimension.value
                        else -> RcFloatWord.literal(Float.NaN)
                      },
                    )
                RcDimensionType.FILL_PARENT_MAX_WIDTH,
                RcDimensionType.FILL_PARENT_MAX_HEIGHT ->
                  available *
                    fillFraction(
                      when (dimension) {
                        is RcWidthModifier -> dimension.value
                        is RcHeightModifier -> dimension.value
                        else -> RcFloatWord.literal(Float.NaN)
                      },
                    )
                else -> naturalSize()
              }
            return minOf(maxOf(scaled, minimum), maximum)
          }
          val fixed =
            dimensions.indices
              .sumOf { index ->
                if (!visibleChildren[index]) return@sumOf 0.0
                val dimension = dimensions[index]
                val weight = weights[index]
                if (weight != null) 0.0 else constrainedFixedSize(index, dimension).toDouble()
              }
              .toFloat()
          val normalizedWeights = weights.map { it?.coerceAtLeast(Float.MIN_VALUE) }
          val totalWeight = normalizedWeights.filterNotNull().sum()
          dimensions.indices.map { index ->
            if (!visibleChildren[index]) return@map null
            val weight = normalizedWeights[index]
            if (weight != null && totalWeight > 0f) {
              maxOf(available - fixed, 0f) * weight / totalWeight
            } else {
              constrainedFixedSize(index, dimensions[index])
            }
          }
        }
      }
      val accessibilityModifiers =
        container.children
          .filterIsInstance<RcLinkedNode.Operation>()
          .map { it.operation }
          .filterIsInstance<RcAccessibilitySemantics>()
      val semantics = accessibilityModifiers.lastOrNull()
      val clickModifiers =
        container.children.filterIsInstance<RcLinkedNode.Container>().filter {
          it.operation is RcClickModifier || it.operation is RcMultiClickModifier
        }
      val hasClickModifier = clickModifiers.isNotEmpty()
      val kind =
        when (operation) {
          is RcRootLayout -> RcNativeNodeSnapshot.ROOT
          is RcLayoutContent -> RcNativeNodeSnapshot.CONTENT
          is RcCanvasLayout,
          is RcCanvasContent -> RcNativeNodeSnapshot.CANVAS
          is RcBoxLayout,
          is RcStateLayout -> RcNativeNodeSnapshot.BOX
          is RcRowLayout -> RcNativeNodeSnapshot.ROW
          is RcColumnLayout -> RcNativeNodeSnapshot.COLUMN
          is RcTextLayout,
          is RcCoreText -> RcNativeNodeSnapshot.TEXT
          is RcImageLayout -> RcNativeNodeSnapshot.IMAGE
          is RcCustomLayout -> RcNativeNodeSnapshot.CUSTOM
          else -> RcNativeNodeSnapshot.GROUP
        }
      if (
        state.hasComponentValues(componentId) && (measuredWidth != null || measuredHeight != null)
      ) {
        settlingGeometryChanged =
          state.publishComponentGeometry(
            componentId,
            RcComponentGeometry(measuredWidth ?: 0f, measuredHeight ?: 0f, 0f, 0f, 0f, 0f),
            refreshExpressions = false,
          ) || settlingGeometryChanged
      }
      val commands = mutableListOf<RcNativeDrawCommand>()
      if (!settlingGeometry) {
        ownedCanvasOperations(container)?.let {
          consumeCanvasOperations(it.children, componentId, commands)
        }
      }
      semantics?.let {
        require(it.role in -1..RcAccessibilitySemantics.ROLE_UNKNOWN) {
          "Accessibility role ${it.role} is invalid"
        }
        require(it.mode in RcAccessibilitySemantics.MODE_SET..RcAccessibilitySemantics.MODE_MERGE) {
          "Accessibility mode ${it.mode} is invalid"
        }
      }
      if (accessibilityModifiers.size > 1) {
        diagnostics.unsupportedLimitation(
          requireNotNull(semantics),
          componentId,
          "Multiple accessibility modifiers collapse to the last modifier in the native player",
        )
      }
      if (operation is RcImageLayout) {
        val bitmap =
          requireNotNull(bitmaps[operation.bitmapId]) { "Missing bitmap ${operation.bitmapId}" }
        val image =
          drawableImage(
            RcNativeImageDraw(
              imageId = operation.bitmapId,
              sourceLeft = 0f,
              sourceTop = 0f,
              sourceRight = bitmap.width.toFloat(),
              sourceBottom = bitmap.height.toFloat(),
              destinationLeft = 0f,
              destinationTop = 0f,
              destinationRight = bitmap.width.toFloat(),
              destinationBottom = bitmap.height.toFloat(),
              scaleType = operation.scaleType,
            ),
            bitmaps,
          )
        val alpha = rcAlphaFraction(state.resolve(operation.alpha))
        if (image != null) {
          commands += NativePaint(alpha = alpha).command(RcNativeDrawCommand.IMAGE, image = image)
        }
      } else if (operation is RcTextLayout) {
        val size = nativeTextSize(operation, state, document)
        val weight = rcTextWeight(state.resolve(operation.fontWeight))
        require(operation.textAlign in 1..6) {
          "TextLayout alignment ${operation.textAlign} is invalid"
        }
        require(operation.overflow in 1..5) {
          "TextLayout overflow ${operation.overflow} is invalid"
        }
        require(operation.maxLines >= 1) { "TextLayout maxLines must be positive" }
        require(operation.fontStyle and 3 == operation.fontStyle) {
          "TextLayout font style ${operation.fontStyle} is invalid"
        }
        val familyName = state.text(operation.fontFamilyId)
        val color =
          if (operation.flags and RcTextLayout.FLAG_DYNAMIC_COLOR != 0) state.color(operation.color)
          else operation.color
        commands +=
          NativePaint(color = color, textSize = size)
            .command(
              RcNativeDrawCommand.TEXT,
              values = listOf(0f, size, -1f, -1f),
              text = state.text(operation.textId).orEmpty(),
              textWeight = weight,
              textStyle =
                RcNativeTextStyle(
                  fontStyle = operation.fontStyle,
                  fontFamilyId = operation.fontFamilyId,
                  fontFamilyName = familyName,
                  alignment = operation.textAlign,
                  overflow = operation.overflow,
                  maxLines = operation.maxLines,
                ),
            )
        if (
          familyName?.lowercase() !in setOf(null, "default", "sans-serif", "serif", "monospace")
        ) {
          diagnostics.warning(
            operation,
            componentId,
            "Font family $familyName uses deterministic system fallback until resource loading",
          )
        }
        diagnostics.warning(
          operation,
          componentId,
          "Text layout geometry and shaping are approximate in the native POC",
        )
      } else if (operation is RcCoreText) {
        val properties = resolvedStyle(operation)
        val size =
          properties
            .filterIsInstance<RcTextStyleProperty.FloatValue>()
            .lastOrNull { it.id == RcTextStylePropertyIds.P_FONT_SIZE }
            ?.value
            ?.let(state::resolve)
            ?.let(::rcTextSizePixels)
            ?.div(document.header.density) ?: 36f
        val weight =
          properties
            .filterIsInstance<RcTextStyleProperty.FloatValue>()
            .lastOrNull { it.id == RcTextStylePropertyIds.P_FONT_WEIGHT }
            ?.value
            ?.let(state::resolve)
            ?.let(::rcTextWeight) ?: RC_NORMAL_TEXT_WEIGHT.toFloat()
        fun intProperty(id: Int, default: Int): Int =
          properties
            .filterIsInstance<RcTextStyleProperty.IntValue>()
            .lastOrNull { it.id == id }
            ?.value ?: default
        fun floatProperty(id: Int, default: Float): Float =
          properties
            .filterIsInstance<RcTextStyleProperty.FloatValue>()
            .lastOrNull { it.id == id }
            ?.value
            ?.let(state::resolve) ?: default
        fun booleanProperty(id: Int): Boolean =
          properties
            .filterIsInstance<RcTextStyleProperty.BooleanValue>()
            .lastOrNull { it.id == id }
            ?.value ?: false
        val literalColor =
          properties
            .filterIsInstance<RcTextStyleProperty.IntValue>()
            .lastOrNull { it.id == RcTextStylePropertyIds.P_COLOR }
            ?.value ?: 0xff000000.toInt()
        val colorId =
          properties
            .filterIsInstance<RcTextStyleProperty.IntValue>()
            .lastOrNull { it.id == RcTextStylePropertyIds.P_COLOR_ID }
            ?.value ?: -1
        val fontStyle = intProperty(RcTextStylePropertyIds.P_FONT_STYLE, 0)
        val fontFamilyId = intProperty(RcTextStylePropertyIds.P_FONT_FAMILY, -1)
        val familyName = state.text(fontFamilyId)
        val alignment =
          RcTextLayout.alignmentOf(
            intProperty(RcTextStylePropertyIds.P_TEXT_ALIGN, RcTextLayout.ALIGN_LEFT),
          )
        val overflow = intProperty(RcTextStylePropertyIds.P_OVERFLOW, RcTextLayout.OVERFLOW_CLIP)
        val maxLines = intProperty(RcTextStylePropertyIds.P_MAX_LINES, Int.MAX_VALUE)
        // A non-finite spacing reads as unset, as the Compose renderer and AndroidX's embedded
        // player read it (androidx-main `300a543b2`).
        val letterSpacing = floatProperty(RcTextStylePropertyIds.P_LETTER_SPACING, 0f).finiteOr(0f)
        val lineHeightAdd = floatProperty(RcTextStylePropertyIds.P_LINE_HEIGHT_ADD, 0f).finiteOr(0f)
        val lineHeightMultiplier =
          floatProperty(RcTextStylePropertyIds.P_LINE_HEIGHT_MULTIPLIER, 1f).finiteOr(1f)
        require(alignment in 1..6) { "CoreText alignment $alignment is invalid" }
        require(overflow in 1..5) { "CoreText overflow $overflow is invalid" }
        require(maxLines >= 1) { "CoreText maxLines must be positive" }
        require(fontStyle and 3 == fontStyle) { "CoreText font style $fontStyle is invalid" }
        // A negative multiplier is 0, as UIKit reads it.
        commands +=
          NativePaint(
              color = if (colorId == -1) literalColor else state.color(colorId),
              textSize = size,
            )
            .command(
              RcNativeDrawCommand.TEXT,
              values = listOf(0f, size, -1f, -1f),
              text = state.text(operation.textId).orEmpty(),
              textWeight = weight,
              textStyle =
                RcNativeTextStyle(
                  fontStyle = fontStyle,
                  fontFamilyId = fontFamilyId,
                  fontFamilyName = familyName,
                  alignment = alignment,
                  overflow = overflow,
                  maxLines = maxLines,
                  letterSpacing = letterSpacing,
                  lineHeightAdd = lineHeightAdd,
                  lineHeightMultiplier = lineHeightMultiplier.coerceAtLeast(0f),
                  breakStrategy = intProperty(RcTextStylePropertyIds.P_BREAK_STRATEGY, 0),
                  hyphenation = intProperty(RcTextStylePropertyIds.P_HYPHENATION_FREQUENCY, 0),
                  justified = intProperty(RcTextStylePropertyIds.P_JUSTIFICATION_MODE, 0) == 1,
                  underline = booleanProperty(RcTextStylePropertyIds.P_UNDERLINE),
                  strikeThrough = booleanProperty(RcTextStylePropertyIds.P_STRIKETHROUGH),
                ),
            )
        if (booleanProperty(RcTextStylePropertyIds.P_AUTOSIZE)) {
          diagnostics.unsupportedLimitation(
            operation,
            componentId,
            "CoreText autosizing is not represented by the native player",
          )
        }
        if (
          properties.filterIsInstance<RcTextStyleProperty.IntArrayValue>().any {
            it.id == RcTextStylePropertyIds.P_FONT_AXIS
          } ||
            properties.filterIsInstance<RcTextStyleProperty.FloatArrayValue>().any {
              it.id == RcTextStylePropertyIds.P_FONT_AXIS_VALUES
            }
        ) {
          diagnostics.unsupportedLimitation(
            operation,
            componentId,
            "CoreText font variation axes are not represented by the native player",
          )
        }
        if (intProperty(RcTextStylePropertyIds.P_BREAK_STRATEGY, 0) != 0) {
          diagnostics.warning(
            operation,
            componentId,
            "CoreText break strategy uses the nearest UIKit paragraph behavior",
          )
        }
        if (
          familyName?.lowercase() !in setOf(null, "default", "sans-serif", "serif", "monospace")
        ) {
          diagnostics.warning(
            operation,
            componentId,
            "Font family $familyName uses deterministic system fallback until resource loading",
          )
        }
        diagnostics.warning(
          operation,
          componentId,
          "CoreText layout geometry and shaping are approximate in the native POC",
        )
      } else if (
        operation !is RcRootLayout &&
          operation !is RcLayoutContent &&
          operation !is RcCanvasLayout &&
          operation !is RcCanvasContent &&
          operation !is RcBoxLayout &&
          operation !is RcRowLayout &&
          operation !is RcColumnLayout &&
          operation !is RcStateLayout &&
          operation !is RcCustomLayout &&
          operation !is RcImageLayout &&
          operation !is RcClickModifier &&
          operation !is RcMultiClickModifier
      ) {
        diagnostics.unsupported(operation, componentId)
      }
      val children = mutableListOf<RcNativeNodeSnapshot>()
      var childContainerIndex = 0
      clickModifiers.forEach { modifier ->
        val multi = modifier.operation as? RcMultiClickModifier
        if (multi != null && multi.type != RcMultiClickType.SINGLE) {
          diagnostics.unsupported(
            multi,
            componentId,
            "${multi.type.name.lowercase()} click dispatch is not implemented by the native player",
          )
        }
        descendantOperations(modifier)
          .filter { it.opcode == RcOpcodes.HAPTIC_FEEDBACK || it.opcode == RcOpcodes.PLAY_SOUND }
          .forEach { effect ->
            diagnostics.unsupportedLimitation(
              effect,
              componentId,
              "Haptic and sound click effects are not implemented by the native player",
            )
          }
      }
      for (child in container.children) {
        when (child) {
          is RcLinkedNode.Operation ->
            if (!settlingGeometry)
              consume(
                child.operation,
                componentId,
                state,
                paint,
                commands,
                diagnostics,
                paths,
                bitmaps,
                settledFloatExpressionIds,
              )
          is RcLinkedNode.Container -> {
            if (child.operation.opcode == RcOpcodes.CANVAS_OPERATIONS) {
              continue
            }
            val linearAllocation = linearAllocations?.get(childContainerIndex)
            childContainerIndex++
            val allocatedChildWidth =
              if (linearContentHorizontal == true) linearAllocation else childWidth
            val allocatedChildHeight =
              if (linearContentHorizontal == false) linearAllocation else childHeight
            if (operation is RcStateLayout && child.operation is RcLayoutContent) {
              val contentComponentId = (child.operation as RcLayoutContent).componentId
              val contentVisibilityModifier =
                child.children
                  .filterIsInstance<RcLinkedNode.Operation>()
                  .map { it.operation }
                  .filterIsInstance<RcVisibilityModifier>()
                  .lastOrNull()
              val alternatives = child.children.filterIsInstance<RcLinkedNode.Container>()
              var alternativeIndex = 0
              for (contentChild in child.children) {
                when (contentChild) {
                  is RcLinkedNode.Operation ->
                    if (!settlingGeometry)
                      consume(
                        contentChild.operation,
                        contentComponentId,
                        state,
                        paint,
                        commands,
                        diagnostics,
                        paths,
                        bitmaps,
                        settledFloatExpressionIds,
                      )
                  is RcLinkedNode.Container -> {
                    val contentVisibility =
                      contentVisibilityModifier?.let {
                        nativeVisibility(state.integer(it.visibilityId) ?: 0)
                      } ?: 1
                    val selected =
                      (state.integer(operation.indexId) ?: 0).coerceIn(
                        0,
                        (alternatives.size - 1).coerceAtLeast(0),
                      )
                    if (
                      contentVisibility != 0 &&
                        alternativeIndex == selected &&
                        alternatives.isNotEmpty()
                    ) {
                      children +=
                        nodeFor(
                          contentChild,
                          childWidth,
                          childHeight,
                          settlingGeometry = settlingGeometry,
                        )
                    }
                    alternativeIndex++
                  }
                }
              }
            } else {
              children +=
                nodeFor(
                  child,
                  allocatedChildWidth,
                  allocatedChildHeight,
                  linearContentHorizontal =
                    when (operation) {
                      is RcRowLayout -> true
                      is RcColumnLayout -> false
                      else -> null
                    },
                  settlingGeometry = settlingGeometry,
                )
            }
          }
        }
      }
      val clickable = semantics?.clickable == true || hasClickModifier
      val label =
        semantics
          ?.contentDescriptionId
          ?.takeUnless { it == 0 }
          ?.let(state::text)
          ?.takeUnless(String::isBlank)
      val semanticText =
        semantics?.textId?.takeUnless { it == 0 }?.let(state::text)?.takeUnless(String::isBlank)
      val semanticStateDescription =
        semantics
          ?.stateDescriptionId
          ?.takeUnless { it == 0 }
          ?.let(state::text)
          ?.takeUnless(String::isBlank)
      val offset =
        directOperations.filterIsInstance<RcOffsetModifier>().fold(FloatArray(2)) { result, modifier
          ->
          result[0] += state.resolve(modifier.x) / document.header.density
          result[1] += state.resolve(modifier.y) / document.header.density
          result
        }
      val zIndex =
        directOperations
          .filterIsInstance<RcZIndexModifier>()
          .sumOf { state.resolve(it.value).toDouble() }
          .toFloat()
      val visibility =
        directOperations.filterIsInstance<RcVisibilityModifier>().lastOrNull()?.let {
          nativeVisibility(state.integer(it.visibilityId) ?: 0)
        } ?: 1
      val cornerRadius =
        directOperations.filterIsInstance<RcRoundedClipRectModifier>().lastOrNull()?.let { modifier
          ->
          maxOf(
            state.resolve(modifier.topStart) / document.header.density,
            state.resolve(modifier.topEnd) / document.header.density,
            state.resolve(modifier.bottomStart) / document.header.density,
            state.resolve(modifier.bottomEnd) / document.header.density,
          )
        } ?: 0f
      val custom =
        (operation as? RcCustomLayout)?.let { layout ->
          RcNativeCustomComponentSnapshot(
            config = state.text(layout.configId).orEmpty(),
            properties =
              layout.properties.map { property ->
                when (property.dataType) {
                  RcCustomProperty.FLOAT_PROP ->
                    RcNativeCustomPropertySnapshot(
                      type = property.type,
                      dataType = property.dataType,
                      floatValue = state.resolve(property.floatValue),
                    )
                  RcCustomProperty.INT_PROP,
                  RcCustomProperty.COLOR_PROP ->
                    RcNativeCustomPropertySnapshot(
                      type = property.type,
                      dataType = property.dataType,
                      integerValue = property.intValue,
                    )
                  RcCustomProperty.INT_ID_PROP ->
                    RcNativeCustomPropertySnapshot(
                      type = property.type,
                      dataType = property.dataType,
                      integerValue = state.integer(property.intValue) ?: 0,
                    )
                  RcCustomProperty.COLOR_ID_PROP ->
                    RcNativeCustomPropertySnapshot(
                      type = property.type,
                      dataType = property.dataType,
                      integerValue = state.color(property.intValue),
                    )
                  RcCustomProperty.STRING_PROP ->
                    RcNativeCustomPropertySnapshot(
                      type = property.type,
                      dataType = property.dataType,
                      textValue = state.text(property.intValue).orEmpty(),
                    )
                  else ->
                    RcNativeCustomPropertySnapshot(
                      type = property.type,
                      dataType = property.dataType,
                    )
                }
              },
          )
        }
      val hasDrawContent =
        directOperations.filterIsInstance<RcNoArg>().any {
          it.opcode == RcOpcodes.MODIFIER_DRAW_CONTENT
        }
      val backgroundPaint =
        if (hasDrawContent) {
          descendantOperations(container).filterIsInstance<RcPaintData>().firstOrNull()?.let {
            NativePaint().also { paint ->
              applyPaint(it, componentId, state, paint, diagnostics, bitmaps)
            }
          }
        } else null
      return RcNativeNodeSnapshot(
        kind = kind,
        componentId = componentId,
        commands = commands,
        children = children,
        semanticRole =
          semantics?.role
            ?: if (clickable) RcAccessibilitySemantics.ROLE_BUTTON else RcNativeNodeSnapshot.NONE,
        clickable = clickable,
        enabled = semantics?.enabled ?: true,
        semanticLabel = label,
        semanticText = semanticText,
        semanticStateDescription = semanticStateDescription,
        semanticMode = semantics?.mode ?: RcAccessibilitySemantics.MODE_SET,
        hasSemantics = semantics != null,
        clickActionTypes =
          clickModifiers.mapNotNull { modifier ->
            when (val click = modifier.operation) {
              RcClickModifier -> RcNativeNodeSnapshot.CLICK
              is RcMultiClickModifier ->
                if (click.type == RcMultiClickType.SINGLE) RcNativeNodeSnapshot.SINGLE_CLICK
                else null
              else -> null
            }
          },
        widthType = width?.type ?: RcDimensionType.WRAP,
        widthValue =
          width?.let {
            state.resolve(it.value) /
              if (it.type == RcDimensionType.EXACT) document.header.density else 1f
          } ?: 0f,
        heightType = height?.type ?: RcDimensionType.WRAP,
        heightValue =
          height?.let {
            state.resolve(it.value) /
              if (it.type == RcDimensionType.EXACT) document.header.density else 1f
          } ?: 0f,
        minimumHeight = minimumHeight,
        minimumWidth = minimumWidth,
        maximumWidth = maximumWidth,
        maximumHeight = maximumHeight,
        paddingLeft = padding[0],
        paddingTop = padding[1],
        paddingRight = padding[2],
        paddingBottom = padding[3],
        cornerRadius = cornerRadius,
        hasBackground = backgroundPaint != null,
        backgroundColor = backgroundPaint?.color ?: 0,
        horizontalPositioning =
          when (operation) {
            is RcBoxLayout -> operation.horizontalPositioning
            is RcRowLayout -> operation.horizontalPositioning
            is RcColumnLayout -> operation.horizontalPositioning
            is RcStateLayout -> operation.horizontalPositioning
            else -> 1
          },
        verticalPositioning =
          when (operation) {
            is RcBoxLayout -> operation.verticalPositioning
            is RcRowLayout -> operation.verticalPositioning
            is RcColumnLayout -> operation.verticalPositioning
            is RcStateLayout -> operation.verticalPositioning
            else -> 4
          },
        spacing =
          when (operation) {
            is RcRowLayout -> state.resolve(operation.spacedBy) / document.header.density
            is RcColumnLayout -> state.resolve(operation.spacedBy) / document.header.density
            else -> 0f
          },
        offsetX = offset[0],
        offsetY = offset[1],
        zIndex = zIndex,
        visibility = visibility,
        custom = custom,
      )
    }

    // Dimension modifiers may reference float expressions declared inside a later component. Settle
    // only those value-producing operations first; drawing and other stateful commands still run
    // exactly once during materialization below.
    fun settleGeometryExpressions(
      nodes: List<RcLinkedNode>,
      expressionIds: Set<Int>? = null,
    ) {
      nodes.forEach { node ->
        when (node) {
          is RcLinkedNode.Operation -> {
            val operation = node.operation
            if (
              operation is RcFloatExpression &&
                (expressionIds == null || operation.id in expressionIds)
            ) {
              state.applyFloatExpression(operation)
              settledFloatExpressionIds += operation.id
            }
          }
          is RcLinkedNode.Container -> settleGeometryExpressions(node.children, expressionIds)
        }
      }
    }
    settleGeometryExpressions(linked.operations)

    val componentValueIds =
      document.operations.filterIsInstance<RcComponentValue>().mapTo(mutableSetOf()) { it.valueId }
    val geometryExpressionIds = mutableSetOf<Int>()
    val geometryDependencies = componentValueIds.toMutableSet()
    var foundDependency: Boolean
    do {
      foundDependency = false
      document.operations.filterIsInstance<RcFloatExpression>().forEach { expression ->
        if (
          expression.id !in geometryExpressionIds &&
            expression.expression.any {
              it.referencedId?.let(geometryDependencies::contains) == true
            }
        ) {
          geometryExpressionIds += expression.id
          geometryDependencies += expression.id
          foundDependency = true
        }
      }
    } while (foundDependency)

    // Publish the complete component geometry tree before resolving any commands. A command may
    // reference a later sibling's ComponentValue, so a single depth-first materialization can
    // otherwise capture that sibling's previous-frame or initial-zero geometry permanently.
    for (iteration in 0 until 8) {
      settlingGeometryChanged = false
      linked.operations.filterIsInstance<RcLinkedNode.Container>().forEach {
        nodeFor(
          it,
          document.header.width / document.header.density,
          document.header.height / document.header.density,
          settlingGeometry = true,
        )
      }
      if (!settlingGeometryChanged || geometryExpressionIds.isEmpty()) break
      settleGeometryExpressions(linked.operations, geometryExpressionIds)
    }
    paint = NativePaint()

    val rootCommands = mutableListOf<RcNativeDrawCommand>()
    val rootChildren = mutableListOf<RcNativeNodeSnapshot>()
    for (node in linked.operations) {
      when (node) {
        is RcLinkedNode.Container ->
          rootChildren +=
            nodeFor(
              node,
              document.header.width / document.header.density,
              document.header.height / document.header.density,
            )
        is RcLinkedNode.Operation ->
          consume(
            node.operation,
            0,
            state,
            paint,
            rootCommands,
            diagnostics,
            paths,
            bitmaps,
            settledFloatExpressionIds,
          )
      }
    }
    val rootBehavior = state.rootContentBehavior
    return RcNativeDocumentSnapshot(
      width = document.header.width,
      height = document.header.height,
      density = document.header.density,
      root =
        RcNativeNodeSnapshot(
          RcNativeNodeSnapshot.ROOT,
          componentId = 0,
          commands = rootCommands,
          children = rootChildren,
        ),
      unsupportedOpcodes = diagnostics.unsupportedOpcodes.toList(),
      notes = diagnostics.notes.toList(),
      diagnostics = diagnostics.issues.toList(),
      rootSizing = rootBehavior?.sizing ?: RcRootContentBehavior.SIZING_SCALE,
      rootMode = rootBehavior?.mode ?: RcRootContentBehavior.SCALE_FIT,
      rootAlignment = rootBehavior?.alignment ?: RcRootContentBehavior.ALIGNMENT_CENTER,
      images =
        document.operations.filterIsInstance<RcBitmapData>().map {
          RcNativeImageResource(it.imageId, it.width, it.height, it.type, it.encoding, it.data)
        },
      fonts =
        document.operations.filterIsInstance<RcFontData>().map {
          RcNativeFontResource(it.fontId, it.type, it.data)
        },
    )
  }

  private fun nativeVisibility(value: Int): Int =
    when {
      value and 32 == 32 -> 1
      value and 16 == 16 -> 0
      value and 64 == 64 -> 2
      value == 1 -> 1
      value == 2 -> 2
      else -> 0
    }

  private fun consume(
    operation: RcOperation,
    componentId: Int,
    state: RcPlayerState,
    paint: NativePaint,
    commands: MutableList<RcNativeDrawCommand>,
    diagnostics: NativeDiagnosticCollector,
    paths: Map<Int, RcPathData>,
    bitmaps: Map<Int, RcBitmapData>,
    settledFloatExpressionIds: Set<Int>,
  ) {
    when (operation) {
      is RcAccessibilitySemantics,
      is RcBitmapData,
      is RcDimensionConstraintsModifier,
      is RcFontData,
      is RcHeightInModifier,
      is RcHeightModifier,
      is RcOffsetModifier,
      is RcPaddingModifier,
      is RcVisibilityModifier,
      is RcWidthInModifier,
      is RcWidthModifier,
      is RcZIndexModifier -> Unit
      is RcRootContentBehavior ->
        if (operation.scroll != RcRootContentBehavior.NONE) {
          diagnostics.unsupportedLimitation(
            operation,
            componentId,
            "Root scrolling is not implemented by the native player",
          )
        }
      is RcWakeIn -> state.requestWakeIn(operation)
      is RcPaintData -> applyPaint(operation, componentId, state, paint, diagnostics, bitmaps)
      is RcFloatExpression ->
        if (operation.id !in settledFloatExpressionIds) state.applyFloatExpression(operation)
      is RcIntegerExpression -> state.applyIntegerExpression(operation)
      is RcColorExpression -> state.applyColorExpression(operation)
      is RcImageAttribute -> state.applyImageAttribute(operation)
      is RcTextMerge,
      is RcTextLength,
      is RcTextSubtext,
      is RcTextTransform,
      is RcTextFromFloat,
      is RcTextLookup,
      is RcTextLookupInt -> state.applyTextOperation(operation)
      is RcDraw4 -> {
        val values =
          listOf(operation.first, operation.second, operation.third, operation.fourth)
            .map(state::resolve)
        val kind =
          when (operation.opcode) {
            RcOpcodes.DRAW_RECT -> RcNativeDrawCommand.RECT
            RcOpcodes.DRAW_OVAL -> RcNativeDrawCommand.OVAL
            RcOpcodes.DRAW_LINE -> RcNativeDrawCommand.LINE
            RcOpcodes.CLIP_RECT -> RcNativeDrawCommand.CLIP_RECT
            RcOpcodes.MATRIX_SCALE -> RcNativeDrawCommand.SCALE
            else -> null
          }
        if (kind == null) diagnostics.unsupported(operation, componentId)
        else commands += paint.command(kind, values)
      }
      is RcDraw3 -> {
        val values = listOf(operation.first, operation.second, operation.third).map(state::resolve)
        val kind =
          when (operation.opcode) {
            RcOpcodes.DRAW_CIRCLE -> RcNativeDrawCommand.CIRCLE
            RcOpcodes.MATRIX_ROTATE -> RcNativeDrawCommand.ROTATE
            else -> null
          }
        if (kind == null) diagnostics.unsupported(operation, componentId)
        else commands += paint.command(kind, values)
      }
      is RcDraw6 -> {
        val values =
          listOf(
              operation.first,
              operation.second,
              operation.third,
              operation.fourth,
              operation.fifth,
              operation.sixth,
            )
            .map(state::resolve)
        val kind =
          when (operation.opcode) {
            RcOpcodes.DRAW_ROUND_RECT -> RcNativeDrawCommand.ROUND_RECT
            RcOpcodes.DRAW_ARC -> RcNativeDrawCommand.ARC
            RcOpcodes.DRAW_SECTOR -> RcNativeDrawCommand.SECTOR
            else -> null
          }
        if (kind == null) diagnostics.unsupported(operation, componentId)
        else commands += paint.command(kind, values)
      }
      is RcTransform2 -> {
        val kind =
          when (operation.opcode) {
            RcOpcodes.MATRIX_TRANSLATE -> RcNativeDrawCommand.TRANSLATE
            RcOpcodes.MATRIX_SKEW -> RcNativeDrawCommand.SKEW
            else -> null
          }
        if (kind == null) diagnostics.unsupported(operation, componentId)
        else
          commands +=
            paint.command(
              kind,
              listOf(state.resolve(operation.first), state.resolve(operation.second)),
            )
      }
      is RcNoArg ->
        when (operation.opcode) {
          RcOpcodes.MATRIX_SAVE -> commands += paint.command(RcNativeDrawCommand.SAVE)
          RcOpcodes.MATRIX_RESTORE -> commands += paint.command(RcNativeDrawCommand.RESTORE)
        }
      is RcDrawText -> {
        if (paint.gradient != null) {
          diagnostics.unsupportedLimitation(
            operation,
            componentId,
            "Gradient canvas text falls back to the current solid color",
          )
        }
        val fullText = state.text(operation.textId).orEmpty()
        val start = operation.start.coerceIn(0, fullText.length)
        val end = operation.end.coerceIn(start, fullText.length)
        commands +=
          paint.command(
            RcNativeDrawCommand.TEXT,
            listOf(state.resolve(operation.x), state.resolve(operation.y), -1f, -1f),
            fullText.substring(start, end),
          )
      }
      is RcDrawTextAnchored -> {
        if (paint.gradient != null) {
          diagnostics.unsupportedLimitation(
            operation,
            componentId,
            "Gradient canvas text falls back to the current solid color",
          )
        }
        val text = state.text(operation.textId).orEmpty()
        commands +=
          paint.command(
            RcNativeDrawCommand.TEXT,
            listOf(
              state.resolve(operation.x),
              state.resolve(operation.y),
              state.resolve(operation.panX),
              state.resolve(operation.panY),
            ),
            text,
          )
      }
      is RcDrawBitmap -> {
        val imageId = state.drawId(operation.imageId)
        val bitmap = requireNotNull(bitmaps[imageId]) { "Missing bitmap $imageId" }
        drawableImage(
            RcNativeImageDraw(
              imageId = imageId,
              sourceLeft = 0f,
              sourceTop = 0f,
              sourceRight = bitmap.width.toFloat(),
              sourceBottom = bitmap.height.toFloat(),
              destinationLeft = state.resolve(operation.left),
              destinationTop = state.resolve(operation.top),
              destinationRight = state.resolve(operation.right),
              destinationBottom = state.resolve(operation.bottom),
              contentDescription =
                operation.contentDescriptionId.takeUnless { it == 0 }?.let(state::text),
            ),
            bitmaps,
          )
          ?.let { commands += paint.command(RcNativeDrawCommand.IMAGE, image = it) }
      }
      is RcDrawBitmapInt ->
        drawableImage(
            RcNativeImageDraw(
              imageId = state.drawId(operation.imageId),
              sourceLeft = operation.srcLeft.toFloat(),
              sourceTop = operation.srcTop.toFloat(),
              sourceRight = operation.srcRight.toFloat(),
              sourceBottom = operation.srcBottom.toFloat(),
              destinationLeft = operation.dstLeft.toFloat(),
              destinationTop = operation.dstTop.toFloat(),
              destinationRight = operation.dstRight.toFloat(),
              destinationBottom = operation.dstBottom.toFloat(),
              contentDescription =
                operation.contentDescriptionId.takeUnless { it == 0 }?.let(state::text),
            ),
            bitmaps,
          )
          ?.let { commands += paint.command(RcNativeDrawCommand.IMAGE, image = it) }
      is RcDrawBitmapScaled ->
        drawableImage(
            RcNativeImageDraw(
              imageId = state.drawId(operation.imageId),
              sourceLeft = state.resolve(operation.srcLeft),
              sourceTop = state.resolve(operation.srcTop),
              sourceRight = state.resolve(operation.srcRight),
              sourceBottom = state.resolve(operation.srcBottom),
              destinationLeft = state.resolve(operation.dstLeft),
              destinationTop = state.resolve(operation.dstTop),
              destinationRight = state.resolve(operation.dstRight),
              destinationBottom = state.resolve(operation.dstBottom),
              scaleType = operation.scaleType,
              scaleFactor = state.resolve(operation.scaleFactor),
              contentDescription =
                operation.contentDescriptionId.takeUnless { it == 0 }?.let(state::text),
            ),
            bitmaps,
          )
          ?.let { commands += paint.command(RcNativeDrawCommand.IMAGE, image = it) }
      is RcIdOperation ->
        if (operation.opcode == RcOpcodes.DRAW_PATH || operation.opcode == RcOpcodes.CLIP_PATH) {
          // DrawPath names its path like any paint operation, possibly through a variable; ClipPath
          // packs the path id in the low 20 bits and the region op in the high byte.
          val pathId =
            if (operation.opcode == RcOpcodes.DRAW_PATH) state.drawId(operation.id)
            else operation.id and 0x000fffff
          val data = requireNotNull(paths[pathId]) { "Missing path $pathId" }
          commands +=
            paint.command(
              if (operation.opcode == RcOpcodes.DRAW_PATH) RcNativeDrawCommand.PATH
              else RcNativeDrawCommand.CLIP_PATH,
              path = nativePath(data, componentId, state, diagnostics),
              pathWinding = data.winding,
            )
        } else {
          diagnostics.unsupported(operation, componentId)
        }
      else -> {
        // Data declarations and layout metadata are already represented in state or the node tree.
        if (operation.opcode in DRAWING_OR_BEHAVIOR_OPCODES) {
          diagnostics.unsupported(operation, componentId)
        }
      }
    }
  }

  /**
   * [draw], or null when its rectangles cannot draw: non-finite, empty, or outside the bitmap. Skia
   * draws nothing for them (`SkCanvas::quickReject`), and a host value can reach every one.
   */
  private fun drawableImage(
    draw: RcNativeImageDraw,
    bitmaps: Map<Int, RcBitmapData>,
  ): RcNativeImageDraw? {
    val bitmap = requireNotNull(bitmaps[draw.imageId]) { "Missing bitmap ${draw.imageId}" }
    require(draw.scaleType in 0..SCALE_TYPE_FIXED_SCALE) {
      "Bitmap ${draw.imageId} scale type is invalid"
    }
    val coordinates =
      listOf(
        draw.sourceLeft,
        draw.sourceTop,
        draw.sourceRight,
        draw.sourceBottom,
        draw.destinationLeft,
        draw.destinationTop,
        draw.destinationRight,
        draw.destinationBottom,
        draw.scaleFactor,
      )
    val sourceInBitmap =
      draw.sourceLeft >= 0f &&
        draw.sourceTop >= 0f &&
        draw.sourceRight > draw.sourceLeft &&
        draw.sourceBottom > draw.sourceTop &&
        draw.sourceRight <= bitmap.width.toFloat() &&
        draw.sourceBottom <= bitmap.height.toFloat()
    val destinationHasArea =
      draw.destinationRight > draw.destinationLeft && draw.destinationBottom > draw.destinationTop
    val scaleIsPositive = draw.scaleType != SCALE_TYPE_FIXED_SCALE || draw.scaleFactor > 0f
    val drawable =
      coordinates.all(Float::isFinite) && sourceInBitmap && destinationHasArea && scaleIsPositive
    return draw.takeIf { drawable }
  }

  private fun nativePath(
    data: RcPathData,
    componentId: Int,
    state: RcPlayerState,
    diagnostics: NativeDiagnosticCollector,
  ): List<RcNativePathCommand> {
    val result = mutableListOf<RcNativePathCommand>()
    var index = 0
    fun argument(): Float {
      require(index < data.words.size) { "Truncated PathData ${data.id} at word $index" }
      return state.resolve(data.words[index++])
    }
    fun skipLegacyPadding() {
      require(index + 2 <= data.words.size) { "Truncated PathData ${data.id} legacy padding" }
      index += 2
    }
    while (index < data.words.size) {
      val commandIndex = index
      val command =
        requireNotNull(data.words[index++].referencedId) {
          "PathData ${data.id} command at word $commandIndex is not NaN-encoded"
        }
      val values =
        when (command) {
          RcPathCommands.MOVE -> listOf(argument(), argument())
          RcPathCommands.LINE -> {
            skipLegacyPadding()
            listOf(argument(), argument())
          }
          RcPathCommands.QUADRATIC -> {
            skipLegacyPadding()
            List(4) { argument() }
          }
          RcPathCommands.CONIC -> {
            skipLegacyPadding()
            diagnostics.unsupportedLimitation(
              data,
              componentId,
              "Rational conic path segments are approximated as quadratic curves",
            )
            List(5) { argument() }
          }
          RcPathCommands.CUBIC -> {
            skipLegacyPadding()
            List(6) { argument() }
          }
          RcPathCommands.CLOSE -> emptyList()
          RcPathCommands.DONE -> return result
          else -> throw IllegalArgumentException("PathData ${data.id} has unknown command $command")
        }
      result +=
        RcNativePathCommand(
          kind = command,
          first = values.getOrElse(0) { 0f },
          second = values.getOrElse(1) { 0f },
          third = values.getOrElse(2) { 0f },
          fourth = values.getOrElse(3) { 0f },
          fifth = values.getOrElse(4) { 0f },
          sixth = values.getOrElse(5) { 0f },
        )
    }
    return result
  }

  private fun applyPaint(
    operation: RcPaintData,
    componentId: Int,
    state: RcPlayerState,
    paint: NativePaint,
    diagnostics: NativeDiagnosticCollector,
    bitmaps: Map<Int, RcBitmapData>,
  ) {
    var index = 0
    while (index < operation.words.size) {
      val command = operation.words[index++]
      val type = command and 0xffff
      if (type == RcPaintBundleTags.GRADIENT) {
        val gradientType = command ushr 16
        require(gradientType in 0..2) { "Gradient type $gradientType is invalid" }
        require(index < operation.words.size) { GRADIENT_TRUNCATED }
        val meta = operation.words[index++]
        val colorCount = meta and 0xff
        require(colorCount in 1..MAX_GRADIENT_COLORS) {
          "Gradient color count $colorCount is invalid"
        }
        require(index + colorCount < operation.words.size) {
          GRADIENT_TRUNCATED
        }
        val register = (meta ushr 16) and 0xffff
        val colors =
          List(colorCount) { colorIndex ->
            val word = operation.words[index++]
            if (isGradientColorId(register, colorIndex)) state.color(word) else word
          }
        val stopCount = operation.words[index++]
        require(stopCount == 0 || stopCount == colorCount) {
          "Gradient stop count $stopCount does not match $colorCount colors"
        }
        require(index + stopCount <= operation.words.size) {
          GRADIENT_TRUNCATED
        }
        val stops = skiaPinnedStops(List(stopCount) { state.resolveWord(operation.words[index++]) })
        val coordinateCount = if (gradientType == RcNativeGradient.LINEAR) 4 else 3
        // Sweep gradients encode only their center; radial gradients add radius.
        val actualCoordinateCount =
          if (gradientType == RcNativeGradient.SWEEP) 2 else coordinateCount
        val trailingWords =
          actualCoordinateCount + if (gradientType == RcNativeGradient.SWEEP) 0 else 1
        require(index + trailingWords <= operation.words.size) {
          GRADIENT_TRUNCATED
        }
        val coordinateWords = List(actualCoordinateCount) { operation.words[index++] }
        val coordinates = coordinateWords.map { state.resolveWord(it) }
        // Skia makes no shader for a non-finite point or a radius that is not positive
        // (SkGradientShader::MakeLinear / MakeRadial), and Android then paints the plain colour.
        val shaderIsDrawable =
          coordinates.all(Float::isFinite) &&
            (gradientType != RcNativeGradient.RADIAL || coordinates[RADIAL_GRADIENT_RADIUS] > 0f)
        val tileMode = if (gradientType == RcNativeGradient.SWEEP) 0 else operation.words[index++]
        require(tileMode in 0..3) { "Gradient tile mode $tileMode is invalid" }
        if (tileMode != 0) {
          diagnostics.unsupportedLimitation(
            operation,
            componentId,
            "Gradient tile mode $tileMode is approximated with clamp",
          )
        }
        paint.gradient =
          if (!shaderIsDrawable) null
          else
            RcNativeGradient(
              kind = gradientType,
              colors = colors,
              stops = stops,
              first = coordinates[0],
              second = coordinates[1],
              third = coordinates.getOrElse(2) { 0f },
              fourth = coordinates.getOrElse(3) { 0f },
              tileMode = tileMode,
            )
        paint.textureImageId = -1
        continue
      }
      val argumentCount =
        when (type) {
          RcPaintBundleTags.TEXT_SIZE,
          RcPaintBundleTags.COLOR,
          RcPaintBundleTags.STROKE_WIDTH,
          RcPaintBundleTags.SHADER,
          RcPaintBundleTags.ALPHA,
          RcPaintBundleTags.COLOR_FILTER,
          RcPaintBundleTags.TYPEFACE,
          RcPaintBundleTags.COLOR_ID,
          RcPaintBundleTags.COLOR_FILTER_ID,
          RcPaintBundleTags.SHADER_MATRIX -> 1
          RcPaintBundleTags.TEXTURE -> 3
          RcPaintBundleTags.STROKE_CAP,
          RcPaintBundleTags.STYLE,
          RcPaintBundleTags.IMAGE_FILTER_QUALITY,
          RcPaintBundleTags.ANTI_ALIAS,
          RcPaintBundleTags.STROKE_JOIN,
          RcPaintBundleTags.FILTER_BITMAP,
          RcPaintBundleTags.BLEND_MODE,
          RcPaintBundleTags.CLEAR_COLOR_FILTER -> 0
          RcPaintBundleTags.FONT_AXIS -> (command ushr 16) * 2
          else -> {
            diagnostics.unsupportedLimitation(
              operation,
              componentId,
              "Paint command $type is not represented by the native POC",
            )
            return
          }
        }
      require(index + argumentCount <= operation.words.size) { "Paint command $type is truncated" }
      when (type) {
        RcPaintBundleTags.TEXT_SIZE -> paint.textSize = state.resolveWord(operation.words[index++])
        RcPaintBundleTags.COLOR -> paint.color = operation.words[index++]
        RcPaintBundleTags.STROKE_WIDTH ->
          paint.strokeWidth = state.resolveWord(operation.words[index++])
        RcPaintBundleTags.STYLE -> paint.stroke = command ushr 16 == 1
        RcPaintBundleTags.ALPHA ->
          paint.alpha = rcAlphaFraction(state.resolveWord(operation.words[index++]))
        RcPaintBundleTags.COLOR_ID -> paint.color = state.color(operation.words[index++])
        RcPaintBundleTags.TEXTURE -> {
          val bitmapId = operation.words[index++]
          require(bitmapId in bitmaps) { "Missing bitmap $bitmapId" }
          val tileModes = operation.words[index++]
          val tileX = tileModes and 0xf
          val tileY = (tileModes ushr 16) and 0xf
          require(tileX in 0..3 && tileY in 0..3) { "Texture tile modes are invalid" }
          index++ // Filtering/max-anisotropy is delegated to UIKit for the POC.
          if (tileX != 1 || tileY != 1) {
            diagnostics.unsupportedLimitation(
              operation,
              componentId,
              "Texture tile modes $tileX/$tileY use Core Graphics pattern repetition",
            )
          }
          paint.gradient = null
          paint.textureImageId = bitmapId
          paint.textureTileModeX = tileX
          paint.textureTileModeY = tileY
        }
        RcPaintBundleTags.SHADER -> {
          val shaderId = operation.words[index++]
          if (shaderId == 0) {
            paint.gradient = null
            paint.textureImageId = -1
          } else
            diagnostics.unsupportedLimitation(
              operation,
              componentId,
              "Shader id $shaderId is not represented by the native player",
            )
        }
        RcPaintBundleTags.IMAGE_FILTER_QUALITY,
        RcPaintBundleTags.ANTI_ALIAS,
        RcPaintBundleTags.FILTER_BITMAP,
        RcPaintBundleTags.CLEAR_COLOR_FILTER -> Unit
        RcPaintBundleTags.SHADER_MATRIX -> {
          index++
          diagnostics.unsupportedLimitation(
            operation,
            componentId,
            "Texture shader matrices are not represented by the native POC",
          )
        }
        RcPaintBundleTags.STROKE_CAP -> {
          val cap = command ushr 16
          if (cap in 0..2) paint.strokeCap = cap
          else
            diagnostics.unsupportedLimitation(
              operation,
              componentId,
              "Stroke cap $cap is invalid",
            )
        }
        RcPaintBundleTags.STROKE_JOIN -> {
          val join = command ushr 16
          if (join in 0..2) paint.strokeJoin = join
          else
            diagnostics.unsupportedLimitation(
              operation,
              componentId,
              "Stroke join $join is invalid",
            )
        }
        RcPaintBundleTags.BLEND_MODE -> {
          val blendMode = command ushr 16
          if (blendMode in 0..28) paint.blendMode = blendMode
          else
            diagnostics.unsupportedLimitation(
              operation,
              componentId,
              "Blend mode $blendMode is invalid",
            )
        }
        RcPaintBundleTags.TYPEFACE -> {
          val style = command ushr 16
          paint.textWeight = (style and 0x3ff).takeIf { it > 0 }?.toFloat() ?: 400f
          paint.fontStyle = if (style shr 10 > 0) 2 else 0
          paint.fontType = operation.words[index++]
        }
        RcPaintBundleTags.FONT_AXIS -> {
          if (argumentCount > 0) {
            diagnostics.unsupportedLimitation(
              operation,
              componentId,
              "Font axes are not represented by the native POC",
            )
          }
          index += argumentCount
        }
        else -> {
          diagnostics.unsupportedLimitation(
            operation,
            componentId,
            "Paint command $type is not represented by the native POC",
          )
          index += argumentCount
        }
      }
    }
  }

  private fun RcPlayerState.resolveWord(bits: Int): Float =
    resolve(ee.schimke.composeai.rcplayer.protocol.RcFloatWord(bits))

  private data class NativePaint(
    var color: Int = 0xff000000.toInt(),
    var alpha: Float = 1f,
    var strokeWidth: Float = 1f,
    var stroke: Boolean = false,
    var strokeCap: Int = 0,
    var strokeJoin: Int = 0,
    var blendMode: Int = 3,
    var textSize: Float = 16f,
    var fontType: Int = 0,
    var fontStyle: Int = 0,
    var textWeight: Float = 400f,
    var gradient: RcNativeGradient? = null,
    var textureImageId: Int = -1,
    var textureTileModeX: Int = 0,
    var textureTileModeY: Int = 0,
  ) {
    fun command(
      kind: Int,
      values: List<Float> = emptyList(),
      text: String? = null,
      textWeight: Float = this.textWeight,
      path: List<RcNativePathCommand> = emptyList(),
      pathWinding: Int = 0,
      textStyle: RcNativeTextStyle? = null,
      image: RcNativeImageDraw? = null,
    ) =
      RcNativeDrawCommand(
        kind = kind,
        first = values.getOrElse(0) { 0f },
        second = values.getOrElse(1) { 0f },
        third = values.getOrElse(2) { 0f },
        fourth = values.getOrElse(3) { 0f },
        fifth = values.getOrElse(4) { 0f },
        sixth = values.getOrElse(5) { 0f },
        color = color,
        alpha = alpha,
        strokeWidth = strokeWidth,
        stroke = stroke,
        strokeCap = strokeCap,
        strokeJoin = strokeJoin,
        blendMode = blendMode,
        textSize = textSize,
        textWeight = textWeight,
        text = text,
        path = path,
        pathWinding = pathWinding,
        gradient = gradient,
        textStyle =
          textStyle
            ?: if (kind == RcNativeDrawCommand.TEXT) {
              RcNativeTextStyle(
                fontStyle = fontStyle,
                fontFamilyId = fontType,
                fontFamilyName =
                  when (fontType) {
                    1 -> "sans-serif"
                    2 -> "serif"
                    3 -> "monospace"
                    else -> "default"
                  },
              )
            } else null,
        image = image,
        textureImageId = textureImageId,
        textureTileModeX = textureTileModeX,
        textureTileModeY = textureTileModeY,
      )
  }

  private class NativeDiagnosticCollector {
    val unsupportedOpcodes = linkedSetOf<Int>()
    val notes = linkedSetOf<String>()
    val issues = linkedSetOf<RcNativeDiagnostic>()

    fun warning(operation: RcOperation, componentId: Int, reason: String) {
      notes += reason
      add(RcNativeDiagnostic.WARNING, operation, componentId, reason)
    }

    fun unsupported(
      operation: RcOperation,
      componentId: Int,
      reason: String = "Operation is not represented by the native player",
    ) {
      unsupportedOpcodes += operation.opcode
      add(RcNativeDiagnostic.UNSUPPORTED, operation, componentId, reason)
    }

    fun unsupportedLimitation(operation: RcOperation, componentId: Int, reason: String) {
      notes += reason
      add(RcNativeDiagnostic.UNSUPPORTED, operation, componentId, reason)
    }

    private fun add(severity: Int, operation: RcOperation, componentId: Int, reason: String) {
      issues +=
        RcNativeDiagnostic(
          severity = severity,
          opcode = operation.opcode,
          operationName =
            RcOperationInventory.byOpcode[operation.opcode]?.stableName
              ?: "Opcode ${operation.opcode}",
          componentId = componentId,
          reason = reason,
        )
    }
  }

  private val DRAWING_OR_BEHAVIOR_OPCODES: Set<Int> =
    setOf(
      RcOpcodes.DRAW_BITMAP,
      RcOpcodes.DRAW_BITMAP_INT,
      RcOpcodes.DRAW_BITMAP_SCALED,
      RcOpcodes.DRAW_PATH,
      RcOpcodes.DRAW_TWEEN_PATH,
      RcOpcodes.DRAW_TEXT_ON_PATH,
      RcOpcodes.DRAW_TEXT_ON_CIRCLE,
      RcOpcodes.CLICK_AREA,
      RcOpcodes.MODIFIER_CLICK,
      RcOpcodes.MODIFIER_MULTI_CLICK,
    )
}
