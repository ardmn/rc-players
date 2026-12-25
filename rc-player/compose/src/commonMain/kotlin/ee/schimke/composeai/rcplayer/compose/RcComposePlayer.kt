package ee.schimke.composeai.rcplayer.compose

import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.animation.SharedTransitionScope
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.FiniteAnimationSpec
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.IndicationNodeFactory
import androidx.compose.foundation.MarqueeAnimationMode
import androidx.compose.foundation.MarqueeSpacing
import androidx.compose.foundation.basicMarquee
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.ScrollableDefaults
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.snapping.SnapLayoutInfoProvider
import androidx.compose.foundation.gestures.snapping.rememberSnapFlingBehavior
import androidx.compose.foundation.gestures.waitForUpOrCancellation
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.indication
import androidx.compose.foundation.interaction.DragInteraction
import androidx.compose.foundation.interaction.InteractionSource
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.PressInteraction
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredHeightIn
import androidx.compose.foundation.layout.requiredWidthIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.CornerSize
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.foundation.text.modifiers.TextAutoSizeLayoutScope
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.FloatState
import androidx.compose.runtime.IntState
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.ProvidedValue
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.referentialEqualityPolicy
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.runtime.snapshots.SnapshotStateMap
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.AbsoluteAlignment
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.paint
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.center
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.BlurEffect
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.ClipOp
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.ImageShader
import androidx.compose.ui.graphics.Matrix
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.PathMeasure
import androidx.compose.ui.graphics.PathOperation
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.Shader
import androidx.compose.ui.graphics.ShaderBrush
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.VertexMode
import androidx.compose.ui.graphics.Vertices
import androidx.compose.ui.graphics.addOutline
import androidx.compose.ui.graphics.drawscope.ContentDrawScope
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Fill
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.inset
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.painter.BitmapPainter
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.hapticfeedback.HapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.input.pointer.PointerEvent
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.PointerId
import androidx.compose.ui.input.pointer.PointerInputChange
import androidx.compose.ui.input.pointer.changedToDownIgnoreConsumed
import androidx.compose.ui.input.pointer.changedToUpIgnoreConsumed
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.AlignmentLine
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.FirstBaseline
import androidx.compose.ui.layout.IntrinsicMeasurable
import androidx.compose.ui.layout.IntrinsicMeasureScope
import androidx.compose.ui.layout.LastBaseline
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.LookaheadScope
import androidx.compose.ui.layout.Measurable
import androidx.compose.ui.layout.MeasurePolicy
import androidx.compose.ui.layout.MeasureResult
import androidx.compose.ui.layout.MeasureScope
import androidx.compose.ui.layout.Placeable
import androidx.compose.ui.layout.SubcomposeLayout
import androidx.compose.ui.layout.findRootCoordinates
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.layoutId
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.node.CompositionLocalConsumerModifierNode
import androidx.compose.ui.node.DelegatableNode
import androidx.compose.ui.node.DrawModifierNode
import androidx.compose.ui.node.LayoutModifierNode
import androidx.compose.ui.node.ModifierNodeElement
import androidx.compose.ui.node.PointerInputModifierNode
import androidx.compose.ui.node.SemanticsModifierNode
import androidx.compose.ui.node.currentValueOf
import androidx.compose.ui.node.invalidatePlacement
import androidx.compose.ui.node.invalidateSemantics
import androidx.compose.ui.node.requireLayoutCoordinates
import androidx.compose.ui.platform.InfiniteAnimationPolicy
import androidx.compose.ui.platform.InspectorInfo
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalViewConfiguration
import androidx.compose.ui.relocation.BringIntoViewModifierNode
import androidx.compose.ui.relocation.bringIntoView
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsPropertyReceiver
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.disabled
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.onLongClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.semantics.text
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.Hyphens
import androidx.compose.ui.text.style.LineBreak
import androidx.compose.ui.text.style.LineHeightStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.Velocity
import androidx.compose.ui.unit.constrainHeight
import androidx.compose.ui.unit.constrainWidth
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.offset
import androidx.compose.ui.unit.toSize
import androidx.compose.ui.zIndex
import ee.schimke.composeai.rcplayer.protocol.RcAccessibilitySemantics
import ee.schimke.composeai.rcplayer.protocol.RcAddMesh2D
import ee.schimke.composeai.rcplayer.protocol.RcAlignByModifier
import ee.schimke.composeai.rcplayer.protocol.RcAnimationSpec
import ee.schimke.composeai.rcplayer.protocol.RcBackgroundModifier
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcBitmapTextMeasure
import ee.schimke.composeai.rcplayer.protocol.RcBorderModifier
import ee.schimke.composeai.rcplayer.protocol.RcClickArea
import ee.schimke.composeai.rcplayer.protocol.RcClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcCollapsiblePriorityModifier
import ee.schimke.composeai.rcplayer.protocol.RcColorAttribute
import ee.schimke.composeai.rcplayer.protocol.RcColorExpression
import ee.schimke.composeai.rcplayer.protocol.RcColorTheme
import ee.schimke.composeai.rcplayer.protocol.RcConditionalOperations
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcDataMapLookup
import ee.schimke.composeai.rcplayer.protocol.RcDebugMessage
import ee.schimke.composeai.rcplayer.protocol.RcDimensionConstraintsModifier
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcDraw3
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcDraw6
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmap
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmapFontTextRun
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmapFontTextRunOnPath
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmapInt
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmapScaled
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmapTextAnchored
import ee.schimke.composeai.rcplayer.protocol.RcDrawMesh2D
import ee.schimke.composeai.rcplayer.protocol.RcDrawText
import ee.schimke.composeai.rcplayer.protocol.RcDrawTextAnchored
import ee.schimke.composeai.rcplayer.protocol.RcDrawTextOnCircle
import ee.schimke.composeai.rcplayer.protocol.RcDrawTextOnPath
import ee.schimke.composeai.rcplayer.protocol.RcDrawToBitmap
import ee.schimke.composeai.rcplayer.protocol.RcDrawTweenPath
import ee.schimke.composeai.rcplayer.protocol.RcDynamicFloatList
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatFunctionCall
import ee.schimke.composeai.rcplayer.protocol.RcFloatFunctionDefine
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerAttribute
import ee.schimke.composeai.rcplayer.protocol.RcGraphicsLayerModifier
import ee.schimke.composeai.rcplayer.protocol.RcHapticFeedback
import ee.schimke.composeai.rcplayer.protocol.RcHapticType
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightInModifier
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcIdLookup
import ee.schimke.composeai.rcplayer.protocol.RcIdOperation
import ee.schimke.composeai.rcplayer.protocol.RcImageAttribute
import ee.schimke.composeai.rcplayer.protocol.RcImageLayout
import ee.schimke.composeai.rcplayer.protocol.RcImpulseProcess
import ee.schimke.composeai.rcplayer.protocol.RcImpulseStart
import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression
import ee.schimke.composeai.rcplayer.protocol.RcLayoutAnimation
import ee.schimke.composeai.rcplayer.protocol.RcLayoutCompute
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcLoopOperation
import ee.schimke.composeai.rcplayer.protocol.RcMarqueeModifier
import ee.schimke.composeai.rcplayer.protocol.RcMatrixExpression
import ee.schimke.composeai.rcplayer.protocol.RcMatrixFromMesh2D
import ee.schimke.composeai.rcplayer.protocol.RcMatrixFromPath
import ee.schimke.composeai.rcplayer.protocol.RcMatrixVectorMath
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcParticleCompare
import ee.schimke.composeai.rcplayer.protocol.RcParticleDefine
import ee.schimke.composeai.rcplayer.protocol.RcParticleLoop
import ee.schimke.composeai.rcplayer.protocol.RcPathAppend
import ee.schimke.composeai.rcplayer.protocol.RcPathCombine
import ee.schimke.composeai.rcplayer.protocol.RcPathCommands
import ee.schimke.composeai.rcplayer.protocol.RcPathCreate
import ee.schimke.composeai.rcplayer.protocol.RcPathData
import ee.schimke.composeai.rcplayer.protocol.RcPathExpression
import ee.schimke.composeai.rcplayer.protocol.RcPathTween
import ee.schimke.composeai.rcplayer.protocol.RcPlaySound
import ee.schimke.composeai.rcplayer.protocol.RcPropertyBundleLookup
import ee.schimke.composeai.rcplayer.protocol.RcRippleModifier
import ee.schimke.composeai.rcplayer.protocol.RcRootContentBehavior
import ee.schimke.composeai.rcplayer.protocol.RcRoundedClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcScrollModifier
import ee.schimke.composeai.rcplayer.protocol.RcShaderData
import ee.schimke.composeai.rcplayer.protocol.RcTextAttribute
import ee.schimke.composeai.rcplayer.protocol.RcTextFromFloat
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextLength
import ee.schimke.composeai.rcplayer.protocol.RcTextLookup
import ee.schimke.composeai.rcplayer.protocol.RcTextLookupInt
import ee.schimke.composeai.rcplayer.protocol.RcTextMeasure
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import ee.schimke.composeai.rcplayer.protocol.RcTextSubtext
import ee.schimke.composeai.rcplayer.protocol.RcTextTransform
import ee.schimke.composeai.rcplayer.protocol.RcTheme
import ee.schimke.composeai.rcplayer.protocol.RcTimeAttribute
import ee.schimke.composeai.rcplayer.protocol.RcTransform2
import ee.schimke.composeai.rcplayer.protocol.RcUpdateDynamicFloatList
import ee.schimke.composeai.rcplayer.protocol.RcVisibilityModifier
import ee.schimke.composeai.rcplayer.protocol.RcWakeIn
import ee.schimke.composeai.rcplayer.protocol.RcWidthInModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.protocol.RcZIndexModifier
import ee.schimke.composeai.rcplayer.runtime.RC_NORMAL_TEXT_WEIGHT
import ee.schimke.composeai.rcplayer.runtime.RcClickActionBlock
import ee.schimke.composeai.rcplayer.runtime.RcClickActionType
import ee.schimke.composeai.rcplayer.runtime.RcComponentGeometry
import ee.schimke.composeai.rcplayer.runtime.RcImpulsePhase
import ee.schimke.composeai.rcplayer.runtime.RcLayoutModifiers
import ee.schimke.composeai.rcplayer.runtime.RcLayoutNode
import ee.schimke.composeai.rcplayer.runtime.RcLinkedNode
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEffect
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import ee.schimke.composeai.rcplayer.runtime.RcScrollBlock
import ee.schimke.composeai.rcplayer.runtime.RcTouchActionBlock
import ee.schimke.composeai.rcplayer.runtime.RcTouchActionType
import ee.schimke.composeai.rcplayer.runtime.RcTouchExpressionRuntime
import ee.schimke.composeai.rcplayer.runtime.rcFontWeight
import ee.schimke.composeai.rcplayer.runtime.roundHalfUpToInt
import ee.schimke.composeai.rcplayer.trace.RcFrameReason
import ee.schimke.composeai.rcplayer.trace.RcFrameStats
import ee.schimke.composeai.rcplayer.trace.RcTraceCategory
import ee.schimke.composeai.rcplayer.trace.rcTrace
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sign
import kotlin.time.ComparableTimeMark
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.TimeSource
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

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
  // A draw's requests for a later frame, read only by the loops that schedule it, never by
  // composition: held in snapshot state, a request made while drawing recomposed the player and
  // drew the frame a second time.
  val wakeClock =
    remember(base) {
      (latestTimeSource as? RcWakeClockProvider)?.wakeClock ?: TimeSource.Monotonic
    }
  val wakeRequests = remember(base) { MutableStateFlow<RcWakeRequest?>(null) }
  val nextFrameRequests = remember(base) { Channel<Unit>(Channel.CONFLATED) }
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
              is RcPlayerEffect.WakeIn -> {
                val seconds = effect.seconds
                if (!seconds.isNaN()) {
                  val millis =
                    if (!seconds.isFinite()) Int.MAX_VALUE.toLong()
                    else (seconds * 1_000f).toLong().coerceIn(0L, Int.MAX_VALUE.toLong())
                  val deadline = wakeClock.markNow() + millis.milliseconds
                  val current = wakeRequests.value
                  if (current == null || deadline < current.deadline) {
                    wakeRequests.value = RcWakeRequest(deadline)
                  }
                }
              }
              RcPlayerEffect.NextFrame -> nextFrameRequests.trySend(Unit)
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
          // Several updates can land before a composition. Never apply a remap to an unrelated
          // state or across a skipped base. In-place edits share their base's original remap.
          val continues = base.continues
          val last = keptState[0]
          if (continues != null && last != null && base.previousStateIdentity === last.first) {
            next.carryFrom(last.second, continues::map)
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
  // What the document's reads of the clock ask of the player: nothing, a frame each minute, a frame
  // each second, or a frame on every vsync for as long as it is shown (as opposed to a float tween
  // or spring, which needs frames only while it is moving). The state records every clock read as
  // the player evaluates the document, so this is what the document does rather than what it
  // might: a `remote-m3` indeterminate progress sweeps over `CONTINUOUS_SEC` with no animation
  // attached (#4264), a digital watch face reads only whole seconds, which AndroidX sleeps to the
  // next second and so does this, and an HH:MM face reads only minutes and hours, which change on
  // the minute.
  //
  // It rises with any read, and falls once the document stops reading: the loops below lower it
  // after [QUIET_FRAMES_BEFORE_IDLE] frames, or [QUIET_TICKS_BEFORE_IDLE] ticks, in which nothing
  // drawn read the clock at that rate. An animation that has ended (a "live" badge that is gone)
  // then stops
  // asking for frames, and a branch that shows again reads the clock again and raises it.
  var clockReads by remember(prepared.lineage) { mutableIntStateOf(CLOCK_READS_NONE) }
  // What the reads since the state last forgot them ask for.
  val recentClockReads: () -> Int = {
    when {
      state.readContinuousClockRecently -> CLOCK_READS_CONTINUOUS
      state.readSecondsClockRecently -> CLOCK_READS_EVERY_SECOND
      state.readClockRecently -> CLOCK_READS_EVERY_MINUTE
      else -> CLOCK_READS_NONE
    }
  }
  // Called from the root draw too, so it reads the level unobserved: a draw that read it would
  // be drawn again by the write that raises it, at the same frame time.
  val noteClockReads: () -> Unit = {
    val reads = recentClockReads()
    if (reads > Snapshot.withoutReadObservation { clockReads }) clockReads = reads
  }
  // The loops below follow `clockReads` through `snapshotFlow`; composition never reads it. The
  // first draw raises it from none, and a composition that read it would then recompose the player
  // and draw the same frame again before the first tick. A stream can keep its clock across a remap
  // while replacing the player state. Restart the loops so they inspect the new state's reads
  // and animations while preserving the stream's time origin.
  val documentReadsContinuousClock: () -> Boolean = { clockReads == CLOCK_READS_CONTINUOUS }
  LaunchedEffect(prepared.lineage) {
    snapshotFlow { clockReads }.collect(scheduleTrace::clockReads)
  }
  // The period of the clock tick the reads ask for, or 0 for none.
  val tickMillisNow: () -> Long = {
    when (clockReads) {
      CLOCK_READS_EVERY_SECOND -> MILLIS_PER_SECOND
      CLOCK_READS_EVERY_MINUTE -> MILLIS_PER_MINUTE
      else -> 0L
    }
  }
  // An implicit graphics-layer tween needs no document frames: it runs on Compose's own frame clock
  // and updates only its layer (see `applyGraphicsLayer`).
  //
  // A host that drives the animation clock itself (`LocalRcAnimationClock`) owns time, so a
  // document
  // that declares any animation keeps redrawing for it as before: the player cannot tell from its
  // own state when such a host will next move the clock.
  val animationClock = LocalRcAnimationClock.current
  val needsContinuousFrames: () -> Boolean = {
    documentReadsContinuousClock() || (animationClock != null && documentDeclaresFloatAnimation)
  }
  var frameNanos by remember { mutableLongStateOf(0L) }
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
  // The clock's holders are kept for as long as a stream plays (`prepared.lineage`): its next
  // version carries on at the time the last one reached, as its state does (`carryFrom`).
  var frameOriginNanos by remember(prepared.lineage) { mutableLongStateOf(Long.MIN_VALUE) }
  // The latest frame time any loop below was handed, un-rebased, so a restarted animation loop can
  // tell how long the player sat idle.
  val lastFrameNanos = remember(prepared.lineage) { longArrayOf(Long.MIN_VALUE) }
  // The wall clock as of the last frame the player was granted, as Compose samples time once per
  // frame: every pass over the document reads this one value, rather than the clock again. A pass
  // that is not a frame (a host value landing, a component's geometry) then moves nothing the clock
  // drives, and a document held by its animation policy (`LocalRcInfiniteAnimationPolicy`), which
  // is granted no frames, stays exactly where it is.
  val frameEpochMillis =
    remember(prepared.lineage) { longArrayOf(latestTimeSource.currentTimeMillis()) }
  val recordFrame: (Long) -> Unit = { nanos ->
    if (frameOriginNanos == Long.MIN_VALUE) frameOriginNanos = nanos
    lastFrameNanos[0] = nanos
    frameEpochMillis[0] = latestTimeSource.currentTimeMillis()
    frameNanos = nanos - frameOriginNanos
  }
  LaunchedEffect(document) { withFrameNanos(recordFrame) }
  // A frame every frame for as long as the document is shown is an infinite animation, and asked
  // for as one (see [withInfiniteFrameNanos]): a host's `InfiniteAnimationPolicy` may pause or
  // refuse it. A Compose UI test with `autoAdvance` refuses it, so a continuously animating
  // document lets the test go idle instead of keeping `setContent`'s wait for idle busy forever.
  // A host can scope that policy to this player (`LocalRcInfiniteAnimationPolicy`): a preview held
  // at a fixed time pauses these loops, and idles on its first frame.
  val infiniteAnimationPolicy = LocalRcInfiniteAnimationPolicy.current
  val infiniteAnimationContext = infiniteAnimationPolicy ?: EmptyCoroutineContext
  LaunchedEffect(
    state,
    infiniteAnimationPolicy,
    animationClock,
    documentDeclaresFloatAnimation,
  ) {
    snapshotFlow { needsContinuousFrames() }
      .collectLatest { needs ->
        if (!needs) return@collectLatest
        withContext(infiniteAnimationContext) {
          state.forgetRecentClockReads()
          var quietFrames = 0
          val onFrame: (Long) -> Unit = { nanos ->
            scheduleTrace.wake(RcFrameReason.CONTINUOUS)
            recordFrame(nanos)
          }
          while (true) {
            withInfiniteFrameNanos(onFrame)
            // A host that drives the clock keeps every frame; see `needsContinuousFrames`.
            if (animationClock != null || !documentReadsContinuousClock()) continue
            // Between two frame callbacks the player composed, laid out and drew a whole frame.
            if (state.readContinuousClockRecently) {
              quietFrames = 0
              state.forgetRecentClockReads()
            } else if (++quietFrames >= QUIET_FRAMES_BEFORE_IDLE) {
              clockReads = recentClockReads()
              state.forgetRecentClockReads()
            }
          }
        }
      }
  }
  // Float tweens and springs get frames only while one is moving, as AndroidX's `FloatExpression`
  // requests a repaint only until its animation settles. Looping for as long as the document merely
  // *declared* one kept every such document — every `remote-m3` button carries a press spring —
  // scheduling frames forever: a static still never let a Compose test idle, and a capture paid for
  // a recomposition per vsync.
  //
  // The loop runs one frame after each (re)start and stops at the first frame on which no
  // animation is running. Whatever moves a target later — an action, a host value, a clock tick —
  // re-evaluates the expression during composition or draw, and [wakeFloatAnimations] restarts the
  // loop from there.
  val floatAnimationLoop = remember(prepared.lineage) { RcFloatAnimationLoop() }
  val wakeFloatAnimations: () -> Unit = {
    if (
      documentDeclaresFloatAnimation &&
        !Snapshot.withoutReadObservation { needsContinuousFrames() } &&
        !floatAnimationLoop.running &&
        state.hasActiveFloatAnimations
    ) {
      floatAnimationLoop.wake += 1
    }
  }
  LaunchedEffect(
    state,
    floatAnimationLoop.wake,
    animationClock,
    documentDeclaresFloatAnimation,
  ) {
    if (!documentDeclaresFloatAnimation) return@LaunchedEffect
    // Restarted when continuous frames stop, as a key change did, and stopped when they start.
    snapshotFlow { needsContinuousFrames() }
      .collectLatest { continuous ->
        if (continuous) return@collectLatest
        floatAnimationLoop.running = true
        try {
          var first = true
          while (true) {
            withFrameNanos { nanos ->
              scheduleTrace.wake(RcFrameReason.FLOAT_ANIMATION)
              // The target moved while the loop was asleep, so it was stamped with the last frame
              // time the player had — possibly seconds ago. Resume the animation clock from there
              // instead of jumping it across the idle gap, or a tween would start already finished.
              // Nothing else reads this clock while the document is idle: a document that reads it
              // directly is `needsContinuousFrames` and never sleeps.
              if (first && floatAnimationLoop.wake > 0 && lastFrameNanos[0] != Long.MIN_VALUE) {
                frameOriginNanos += nanos - lastFrameNanos[0]
              }
              recordFrame(nanos)
            }
            first = false
            if (!state.hasActiveFloatAnimations) break
          }
        } finally {
          floatAnimationLoop.running = false
        }
      }
  }
  SideEffect {
    noteClockReads()
    wakeFloatAnimations()
  }
  LaunchedEffect(
    state,
    infiniteAnimationPolicy,
    animationClock,
    documentDeclaresFloatAnimation,
  ) {
    snapshotFlow { if (needsContinuousFrames()) 0L else tickMillisNow() }
      .collectLatest { tickMillis ->
        if (tickMillis > 0L) {
          // The tick's own level of reads, and what it reports: a second or a minute.
          val tickReads =
            if (tickMillis == MILLIS_PER_SECOND) CLOCK_READS_EVERY_SECOND
            else CLOCK_READS_EVERY_MINUTE
          val reason =
            if (tickMillis == MILLIS_PER_SECOND) RcFrameReason.SECOND_TICK
            else RcFrameReason.MINUTE_TICK
          withContext(infiniteAnimationContext) {
            state.forgetRecentClockReads()
            var quietTicks = 0
            try {
              while (true) {
                val now = latestTimeSource.currentTimeMillis()
                val untilNextTick = tickMillis - now.mod(tickMillis)
                scheduleTrace.nextWake(RcFrameScheduleTrace.CLOCK_TICK, now + untilNextTick)
                delay(untilNextTick)
                // Before the early exit below: a tick that stops the loop still woke the CPU.
                scheduleTrace.wake(reason)
                // What the last ticks drew: a clock nothing shown reads at this rate any more needs
                // slower ticks (a face that stopped showing seconds), or none.
                val reads = recentClockReads()
                if (reads >= tickReads) {
                  quietTicks = 0
                  state.forgetRecentClockReads()
                } else if (++quietTicks >= QUIET_TICKS_BEFORE_IDLE) {
                  clockReads = reads
                  break
                }
                // A tick a second or a minute, forever: infinite too. The invalidation is written
                // inside the frame's own callback, so this frame's composition and draw apply it:
                // written after the frame returned, it asked for a second frame that drew the same
                // tick again.
                withInfiniteFrameNanos { nanos ->
                  recordFrame(nanos)
                  invalidationVersion += 1
                }
              }
            } finally {
              // Stopped or cancelled: this loop no longer means to wake.
              scheduleTrace.nextWake(RcFrameScheduleTrace.CLOCK_TICK, Long.MAX_VALUE)
            }
          }
        }
      }
  }
  LaunchedEffect(nextFrameRequests) {
    for (request in nextFrameRequests) {
      // Invalidated inside the frame's callback, as the seconds tick is: this frame draws it.
      withFrameNanos { nanos ->
        scheduleTrace.wake(RcFrameReason.NEXT_FRAME)
        recordFrame(nanos)
        invalidationVersion += 1
      }
    }
  }
  // Only an earlier deadline can replace a pending wake. Count time already spent dispatching.
  LaunchedEffect(wakeRequests) {
    wakeRequests.collectLatest { request ->
      val deadline = request?.deadline ?: return@collectLatest
      val delayMillis =
        ceil((-deadline.elapsedNow()).toDouble(kotlin.time.DurationUnit.MILLISECONDS)).toLong()
      if (delayMillis > 0L) {
        scheduleTrace.nextWake(
          RcFrameScheduleTrace.WAKE_INTERVAL,
          latestTimeSource.currentTimeMillis() + delayMillis,
        )
        try {
          delay(delayMillis)
        } finally {
          scheduleTrace.nextWake(RcFrameScheduleTrace.WAKE_INTERVAL, Long.MAX_VALUE)
        }
      }
      scheduleTrace.wake(RcFrameReason.WAKE_INTERVAL)
      // Invalidated inside the frame's callback, as the seconds tick is: this frame draws the wake,
      // and that draw's [RcWakeIn] arms the next one. Written after the frame returned, the
      // invalidation asked for a second frame at the same time.
      withFrameNanos { nanos ->
        recordFrame(nanos)
        wakeRequests.value = null
        invalidationVersion += 1
      }
    }
  }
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
  val playerExtensions = LocalRcPlayerExtensions.current
  val extensionSessions =
    // Extensions may read anything in the document, so a version taken in place keeps its
    // sessions only when there are none.
    remember(
      if (playerExtensions.extensions.isEmpty()) base else prepared,
      state,
      playerExtensions,
    ) {
      RcExtensionSessions.create(playerExtensions, document, state)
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
          noteClockReads()
          wakeFloatAnimations()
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
    val frameSeconds = animationClock?.seconds() ?: (frameNanos / 1_000_000_000f)
    scheduleTrace.frame(frameEpochMillis[0])
    state.beginFrame(frameSeconds, frameEpochMillis[0])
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
    Canvas(redrawModifier.defaultMinSize(documentSize.width, documentSize.height)) {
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
        scheduleTrace.frame(frameEpochMillis[0])
        state.beginFrame(
          animationClock?.seconds() ?: (frameNanos / 1_000_000_000f),
          frameEpochMillis[0],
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

/** The on-demand frame loop behind a document's float tweens and springs. */
private class RcFloatAnimationLoop {
  /** Bumped to restart the loop once it has stopped. */
  var wake by mutableIntStateOf(0)
  /** Read and written on the composition's thread only: effects, composition and draw. */
  var running = false
}

/**
 * [RenderLayoutNodeContent], with [LocalRcModulateAlphaLayer] set to what the node's children are
 * drawn into: the node's own [RcModulateAlphaLayer] when its graphics layer is `ModulateAlpha` on a
 * platform whose child layers miss that alpha (see [rcChildLayersMissModulatedAlpha]), none when it
 * has a graphics layer of another strategy or clips its children (`RcClipRectModifier` /
 * `RcRoundedClipRectModifier`), and the enclosing layer otherwise.
 *
 * A layer the player inserts around the whole node (a component offscreen capture, a `MEASURE`
 * layout-compute clip, or a visibility transition that places in a graphics layer) starts the node
 * with no enclosing `ModulateAlpha` layer.
 */
@Composable
private fun RenderLayoutNode(
  node: RcLayoutNode,
  modifier: Modifier = Modifier,
  forceGone: Boolean = false,
  ignoreOwnVisibility: Boolean = false,
  state: RcPlayerState,
  textMeasurer: TextMeasurer,
  images: MutableMap<Int, ImageBitmap>,
  theme: Int,
) {
  val layer = node.modifiers.graphicsLayer
  val captures = LocalRcComponentCaptures.current
  val lookaheadScope = LocalRcLookaheadScope.current
  val visibilityFixed =
    forceGone || ignoreOwnVisibility || node.modifiers.visibility == null || lookaheadScope == null
  val wrappedInChildLayer =
    captures?.records(node.componentId) == true ||
      node.modifiers.layoutComputes.any { it.operation.type == RcLayoutCompute.MEASURE } ||
      (node !is RcLayoutNode.Content && !visibilityFixed)
  val enclosing = if (wrappedInChildLayer) null else LocalRcModulateAlphaLayer.current
  val nodeDrawnInto =
    when {
      layer == null || !rcChildLayersMissModulatedAlpha -> enclosing
      layer.compositingStrategy() == CompositingStrategy.ModulateAlpha ->
        remember(layer, enclosing) { RcModulateAlphaLayer(layer, enclosing) }
      else -> null
    }
  val hasChildLayerModifier =
    node.modifiers.scrolls.isNotEmpty() ||
      node.modifiers.ordered.any { it is RcClipRectModifier || it is RcRoundedClipRectModifier }
  val childDrawnInto = if (hasChildLayerModifier) null else nodeDrawnInto
  val content: @Composable () -> Unit = {
    RenderLayoutNodeContent(
      node,
      modifier,
      forceGone,
      ignoreOwnVisibility,
      state,
      textMeasurer,
      images,
      theme,
      nodeModulateAlphaLayer = nodeDrawnInto,
    )
  }
  // One call site for `content`: composing it from different branches would put it in different
  // groups, so a document swap that changes this node's layer strategy, clip or capture, or gives
  // it an enclosing ModulateAlpha layer, would dispose the subtree and drop its remembered state.
  CompositionLocalProvider(LocalRcModulateAlphaLayer provides childDrawnInto, content)
}

/**
 * The `ModulateAlpha` graphics layer what is being composed is drawn into, on a platform whose
 * child layers miss that alpha; null outside one, and inside any child graphics layer the player
 * inserts (an embedded document's `clipToBounds`, a component clip, a component capture, or a
 * layered visibility transition). See [RcModulateAlphaLayer].
 */
internal val LocalRcModulateAlphaLayer = staticCompositionLocalOf<RcModulateAlphaLayer?> { null }

/**
 * A component's `ModulateAlpha` graphics layer [operation], as the offsets drawn into it see it, on
 * a platform where a child layer misses that alpha ([rcChildLayersMissModulatedAlpha]).
 *
 * Skiko fades such a layer in two ways (`SkiaGraphicsLayer`): `record` multiplies the alpha into
 * each of the layer's own draw calls, and a layer that needs a paint of its own (`requiresLayer`:
 * here, a blur) composites the whole recording through a paint that carries the alpha as well. A
 * child layer is drawn into the recording unmultiplied, so it misses the alpha when there is no
 * paint, and gets it once when there is; a child's draw calls placed without a layer get it once
 * without the paint and twice with it. So an offset is placed without a layer only while
 * [childLayersMissAlpha] holds.
 *
 * The layer's alpha and blur ease and can follow a clock, so this reads the same eased values the
 * layer block does ([bind], from `applyGraphicsLayer`), and is read where an offset is placed: a
 * change re-places the offset without recomposing anything. Until it is bound it fades nothing.
 */
internal class RcModulateAlphaLayer(
  val operation: RcGraphicsLayerModifier,
  /** The `ModulateAlpha` layer this one is drawn into, if any. */
  val enclosing: RcModulateAlphaLayer?,
) {
  // Snapshot state, so that an offset placed with the readers a component bound before is placed
  // again when it binds new ones, even if the offset's own component skipped recomposition.
  private var alpha by mutableStateOf<() -> Float>({ 1f }, referentialEqualityPolicy())
  private var blurX by mutableStateOf<() -> Float>({ 0f }, referentialEqualityPolicy())
  private var blurY by mutableStateOf<() -> Float>({ 0f }, referentialEqualityPolicy())

  fun bind(alpha: () -> Float, blurX: () -> Float, blurY: () -> Float) {
    this.alpha = alpha
    this.blurX = blurX
    this.blurY = blurY
  }

  // Derived, so that an alpha or blur that moves each frame (a clock, a tween) re-places the
  // offsets only when the answer flips, not on every frame.
  private val missAlpha = derivedStateOf { alpha() < 1f && !rcLayerBlurs(blurX(), blurY()) }

  /** Whether a child layer drawn into this layer now misses its alpha. Reads snapshot state. */
  val childLayersMissAlpha: Boolean
    get() = missAlpha.value
}

/**
 * The component's own `ModulateAlpha` layer when [this], the provided [LocalRcModulateAlphaLayer],
 * is the one `RenderLayoutNode` made for the component whose graphics layer is [layer]; null
 * otherwise.
 */
internal fun RcModulateAlphaLayer?.ownedBy(layer: RcGraphicsLayerModifier?): RcModulateAlphaLayer? =
  // `==`, as `RenderLayoutNode`'s `remember` compares: a new document with an equal layer keeps the
  // holder made for the last one. Every chain is its own node's (`node.modifiers`), so an equal
  // layer here is that node's.
  this?.takeIf { it.operation == layer }

/**
 * The `ModulateAlpha` layer an offset is drawn into, given [this], the provided
 * [LocalRcModulateAlphaLayer], and the component's graphics [layer]: before that layer
 * ([afterLayer] false) the enclosing one, after it the component's own, or none when it has another
 * strategy.
 */
internal fun RcModulateAlphaLayer?.drawnIntoOffset(
  layer: RcGraphicsLayerModifier?,
  afterLayer: Boolean,
): RcModulateAlphaLayer? {
  val own = ownedBy(layer)
  return when {
    afterLayer -> own
    own != null -> own.enclosing
    else -> this
  }
}

/**
 * The compositing strategy [this] asks for, mapped onto Compose's as AndroidX's embedded player
 * maps it (androidx-main `28fb38004`). When the attribute is written twice the last one wins, as it
 * does in `applyGraphicsLayer`'s attribute map; an absent or unknown value is `Auto`.
 */
private fun RcGraphicsLayerModifier.compositingStrategy(): CompositingStrategy =
  when (
    (attributes.lastOrNull { it.index == RcGraphicsLayerModifier.COMPOSITING_STRATEGY }
        as? RcGraphicsLayerAttribute.IntValue)
      ?.value
  ) {
    RcGraphicsLayerModifier.COMPOSITING_STRATEGY_OFFSCREEN -> CompositingStrategy.Offscreen
    RcGraphicsLayerModifier.COMPOSITING_STRATEGY_MODULATE_ALPHA -> CompositingStrategy.ModulateAlpha
    else -> CompositingStrategy.Auto
  }

/** Whether a graphics layer with these blur radii has a blur render effect. */
private fun rcLayerBlurs(radiusX: Float, radiusY: Float): Boolean = radiusX > 0f || radiusY > 0f

@Composable
private fun RenderLayoutNodeContent(
  node: RcLayoutNode,
  modifier: Modifier = Modifier,
  forceGone: Boolean = false,
  /**
   * Ignore the node's own visibility modifier, for the branch of a layout that owns its children's
   * visibility — a `StateLayout`, or a measure version 4 `FitBox`.
   *
   * AndroidX does the same: its inspector resolves a `StateLayout` child's visibility from the
   * component itself rather than from the modifier, because the layout is what marks a branch GONE
   * when it declines to show it. Honouring the modifier there instead made
   * `state_layout_child_visibility` report a `visibility: "visible"` child as gone — the modifier's
   * id names a *text* slot, which resolves to no integer, and the fallback for an unresolvable id
   * is GONE. A measure version 5 `FitBox` is the exception: remote-core's
   * `measureInnerCompositional` keeps its alternatives' own visibility, so that same child is GONE
   * there, and so is the FitBox with nothing else to show (`fitbox_child_visibility`).
   */
  ignoreOwnVisibility: Boolean = false,
  state: RcPlayerState,
  textMeasurer: TextMeasurer,
  images: MutableMap<Int, ImageBitmap>,
  theme: Int,
  nodeModulateAlphaLayer: RcModulateAlphaLayer?,
) {
  val layoutVersion = LocalRcLayoutVersion.current
  val frameTime = LocalRcFrameTime.current
  val paintVersion = LocalRcPaintVersion.current
  val lookaheadScope = LocalRcLookaheadScope.current
  val geometryProbe = LocalRcGeometryProbe.current
  val publishSizeOnMeasure = LocalRcPublishSizeOnMeasure.current
  val playerRoot = LocalRcPlayerRoot.current
  val fontFamilies = LocalRcFonts.current
  val typefaces = LocalRcTypefaces.current
  val drawObserver = LocalRcDrawObserver.current
  val extensionSessions = LocalRcExtensionSessions.current
  val customComponents = LocalRcCustomComponents.current
  val invalidate = LocalRcInvalidate.current
  val offscreenTargets = LocalRcOffscreenTargets.current
  val captures = LocalRcComponentCaptures.current
  val density = androidx.compose.ui.platform.LocalDensity.current
  // Measure version 5 or later: declared by the document, or the host's default when it is not.
  val compositionalMeasure = state.compositionalMeasure()
  val visibility =
    if (forceGone) {
      0
    } else if (layoutVersion == Int.MIN_VALUE) {
      error("unreachable layout invalidation version")
    } else if (ignoreOwnVisibility) {
      1
    } else {
      node.modifiers.visibility?.let { androidXVisibility(state.integer(it.visibilityId) ?: 0) }
        ?: 1
    }
  // Inside a `StateLayout` switcher a component that carries an animation id is a shared element:
  // its bounds are interpolated between the outgoing and incoming branch by the shared transition,
  // so it must not also drive `animateRcBounds` — two approach-layout animations chasing the same
  // node fight each other. Outside a switcher this is null and nothing changes.
  val layoutAnimations = LocalRcLayoutAnimations.current
  val switcherShared =
    if (node is RcLayoutNode.Content) null
    else
      rcSharedElementModifier(
        node.componentId,
        node.sharedAnimationId,
        node.modifiers.animationSpec,
        node.sharedResizeMode(),
      )
  // Outside a switcher, a live document's version transition shares the component instead (see
  // [RcVersionTransition]); the same rule holds while one runs: it then drives the node's bounds.
  // Settled, its modifier measures as if absent and the node's own bounds animation is back.
  val versionShared =
    if (node is RcLayoutNode.Content || switcherShared != null) null
    else rcVersionSharedModifier(node.componentId, node.sharedResizeMode())
  val versionSettled = versionShared != null && !rcVersionTransitionRunning()
  val sharedElementModifier = switcherShared ?: versionShared
  val branchEnterExit =
    if (node is RcLayoutNode.Content) null
    else
      rcBranchEnterExitModifier(
        node.modifiers.animationSpec,
        sharedElementModifier != null,
        node.componentId,
      )
  val outerModifier = if (branchEnterExit != null) modifier.then(branchEnterExit) else modifier
  val boundsModifier =
    if (sharedElementModifier != null && !versionSettled) {
      outerModifier.then(sharedElementModifier)
    } else {
      // A settled version keeps its shared modifier attached, so that it already has bounds on the
      // frame a transition away from it starts.
      val kept = if (versionSettled) outerModifier.then(versionShared!!) else outerModifier
      if (node is RcLayoutNode.Content || lookaheadScope == null) {
        kept
      } else {
        // AndroidX animates every component but layout content to its new measure, over the
        // component's spec or the 300 ms default (`Component.layout`). A resize lands at once only
        // because the host turns animation off for it, which is what `LocalRcLayoutAnimations` is.
        val spec = node.modifiers.animationSpec ?: DefaultRcAnimationSpec
        if (layoutAnimations) kept.animateRcBounds(lookaheadScope, spec) else kept
      }
    }
  val geometryIds = node.geometryComponentIds()
  val inspecting = LocalRcInspection.current
  // Under inspection, whether an enclosing component is INVISIBLE: see [LocalRcInvisibleAncestor].
  val invisibleAncestor = inspecting && LocalRcInvisibleAncestor.current
  val clicksDeclinedAbove = LocalRcClicksDeclined.current
  // The values the enclosing component provides, which this one's body replaces only where it
  // differs from them (see `body`).
  val invisibleAncestorAbove = LocalRcInvisibleAncestor.current
  val insetProbeAbove = LocalRcContentInsetProbe.current
  val pressProbeAbove = LocalRcPressProbe.current
  val componentCoordinates = LocalRcComponentCoordinates.current
  // The modifiers a `StateLayout` actually applies — it drops its own fill and padding, see its
  // branch below. Derived here rather than in the branch so the reported content inset describes
  // the chain that was built: an inset left over from dropped padding subtracts 20 from every
  // child's position, which is what `state_layout_padding_container` was reporting as `x: -20`.
  val layoutModifiers =
    if (node is RcLayoutNode.State) node.modifiers.withoutDimensions().withoutPadding()
    else node.modifiers
  val contentInset =
    if (inspecting) rcContentInsetPixels(layoutModifiers, state, density) else Offset.Zero
  // Measure version 5 moves a component's content by more than its padding: a `required*`
  // constraint or a content larger than its constraints is centred (Compose's placeable
  // coercion), and the reference reports children against that moved origin. Measured rather than
  // summed: where the innermost modifier was placed, against the outermost. A scrolled container
  // keeps the padding sum, its translation being reported apart (see `rcScrollOffset`).
  val parentViewport = LocalRcViewport.current
  val ownViewport =
    if (compositionalMeasure && node.modifiers.scrolls.isNotEmpty())
      remember(node.modifiers, parentViewport) { RcViewport(node.modifiers, parentViewport) }
    else null
  val insetProbe =
    if (inspecting && compositionalMeasure && layoutModifiers.scrolls.isEmpty())
      remember(layoutModifiers) { RcContentInsetProbe(layoutModifiers) }
    else null
  val pressProbe =
    if (
      inspecting &&
        (layoutModifiers.clicks.isNotEmpty() || layoutModifiers.touchActions.isNotEmpty())
    )
      remember(layoutModifiers) { RcPressProbe(layoutModifiers) }
    else null
  val goneReport: @Composable () -> Unit = {
    if (inspecting) {
      // A gone component still reports, at zero size, and so does every component inside it
      // ([RcGoneDescendantsReport]). Dropping it would make "laid out at nothing" and "not in the
      // tree" the same observation, and they are not: the corpus asserts `isGone` on nodes it still
      // expects to find. The node is a child of its parent like any other, so
      // under inspection a spaced `Column` or `Row` counts it; production does not report this way.
      Layout(
        modifier =
          Modifier.trackComponentGeometry(
              geometryIds,
              state,
              geometryProbe,
              playerRoot,
              publishSizeOnMeasure,
            )
            .inspectComponent(node, visibility, inspecting, contentInset, insetProbe, pressProbe),
        content = { RcGoneDescendantsReport(node) },
      ) { measurables, _ ->
        val placeables = measurables.map { it.measure(Constraints.fixed(0, 0)) }
        layout(0, 0) { placeables.forEach { it.place(0, 0) } }
      }
    } else if (geometryIds.any(state::hasComponentValues)) {
      // What the document reads of a gone component (a `ComponentValue` its own clip, size or
      // text asks of it) is zero, as it is in AndroidX, where a GONE component measures nothing.
      // It is published, not laid out: a zero-size child of the parent is still a child, and a
      // parent that spaces its children (`spacedBy`) would leave a gap for it. AndroidX's layouts
      // skip a GONE child altogether. A document gets a `ComponentValue` in every component that
      // has a rounded clip, so this is not rare.
      SideEffect {
        geometryIds.distinct().filter(state::hasComponentValues).forEach {
          state.publishComponentGeometry(it, RcComponentGeometry(0f, 0f, 0f, 0f, 0f, 0f))
        }
      }
    }
  }
  val bodyContent: @Composable (Modifier, Int) -> Unit = { visibleModifier, shownVisibility ->
    // A collapsible layout that keeps none of its children is GONE itself (AndroidX
    // `computeVisibleChildren`), and so is a `FitBox` none of whose alternatives fits (remote-core
    // `FitBoxLayout`): only their measure pass can know.
    val collapse =
      if (
        node is RcLayoutNode.CollapsibleRow ||
          node is RcLayoutNode.CollapsibleColumn ||
          node is RcLayoutNode.FitBox
      ) {
        remember(node) { RcCollapse() }
      } else null
    val effectiveModifier =
      (collapse?.let { Modifier.goneWhenCollapsed(it).then(visibleModifier) } ?: visibleModifier)
        // Inside the visibility animation, outside everything the component draws itself: what a
        // component offscreen buffer captures of it by id.
        .rcComponentCapture(node.componentId, captures)
        .rcTouchExpressions(
          LocalRcTouchExpressions.current[node.componentId].orEmpty(),
          state,
          invalidate,
          owner = node.componentId,
        )
        .trackComponentGeometry(
          geometryIds,
          state,
          geometryProbe,
          playerRoot,
          publishSizeOnMeasure,
          invalidate,
        )
        .inspectComponent(
          node,
          when {
            collapse?.collapsed == true -> 0
            invisibleAncestor && shownVisibility == 1 -> 2
            else -> shownVisibility
          },
          inspecting,
          contentInset,
          insetProbe,
          pressProbe,
        )
        .reportComponentCoordinates(node.componentId, componentCoordinates)
        .then(reportClickAction(node, state, componentCoordinates, collapse))
    val flatChildren = node.flatContainerChildren()
    val plainComponents = LocalRcPlainComponents.current
    val flatten =
      flatChildren != null &&
        LocalRcFlattenLayout.current &&
        lookaheadScope == null &&
        !inspecting &&
        geometryProbe == null &&
        componentCoordinates == null &&
        !LocalRcAhemTextMetrics.current &&
        !node.drawsCanvasOperations(node.flatCanvasOperations()) &&
        rcFlattens(node, plainComponents) &&
        flatChildren.any { it.componentId in plainComponents }
    if (flatten) {
      RcFlatContainer(
        node,
        effectiveModifier.applyComponentModifiers(
          node.modifiers,
          state,
          geometryIds,
          fillMissingDimensions = false,
          null,
          textMeasurer,
          images,
          theme,
          nodeModulateAlphaLayer,
        ),
        state,
        plainComponents,
        textMeasurer,
      ) { child, childModifier ->
        RenderLayoutNode(
          child,
          modifier = childModifier,
          state = state,
          textMeasurer = textMeasurer,
          images = images,
          theme = theme,
        )
      }
    } else
      when (node) {
        is RcLayoutNode.Root ->
          Box(
            effectiveModifier
              // AndroidX's root is the size of its view: a root that sizes neither axis itself
              // fills a host that pins it, whatever its content measures — a pass-through
              // `StateLayout`'s active state, or a collapsible layout that kept nothing.
              .fillRcHostMinimum(
                LocalRcHostMinimum.current,
                fillWidth = node.modifiers.width == null,
                fillHeight = node.modifiers.height == null,
              )
              .applyComponentModifiers(
                node.modifiers,
                state,
                geometryIds,
                // A root with no size of its own wraps its content within the host's constraints,
                // as
                // the View player does under `wrap_content`; a host that pins a dimension (`min ==
                // max`, e.g. `fillMaxSize()`) still gets it filled, through `fillRcHostMinimum`
                // above. Filling here made a player in a `Column`, a `Row` or a lazy list item take
                // every pixel it was offered, so wrapping needed the host to measure it with
                // unbounded constraints.
                fillMissingDimensions = false,
                node.canvasOperations,
                textMeasurer,
                images,
                theme,
                nodeModulateAlphaLayer,
              ),
          ) {
            node.children.forEach {
              key(rcStableKey(it.componentId)) {
                RenderLayoutNode(
                  it,
                  state = state,
                  textMeasurer = textMeasurer,
                  images = images,
                  theme = theme,
                )
              }
            }
          }
        is RcLayoutNode.Content -> {
          val content: @Composable () -> Unit = {
            node.children.forEach {
              key(rcStableKey(it.componentId)) {
                RenderLayoutNode(
                  it,
                  state = state,
                  textMeasurer = textMeasurer,
                  images = images,
                  theme = theme,
                )
              }
            }
          }
          if (shownVisibility == 2) Box(effectiveModifier) { content() } else content()
        }
        is RcLayoutNode.Canvas ->
          Box(
            effectiveModifier.applyComponentModifiers(
              node.modifiers,
              state,
              geometryIds,
              fillMissingDimensions = true,
              node.canvasOperations,
              textMeasurer,
              images,
              theme,
              nodeModulateAlphaLayer,
            ),
          ) {
            val documentFunctions = LocalRcVisibilityFunctions.current?.definitions.orEmpty()
            node.content
              ?.operations
              ?.takeIf { it.isNotEmpty() }
              ?.let { operations ->
                val clockGate = RcClockDrawGate(LocalRcGateClockDraws.current)
                Canvas(Modifier.fillMaxSize()) {
                  clockGate.follow(frameTime) // Redraw with the clock; see [RcClockDrawGate].
                  paintVersion?.intValue // And with repainted geometry; see [LocalRcPaintVersion].
                  clockGate.observe(state) {
                    rcTrace(RcTraceCategory.FRAME, "rc:drawCanvas") {
                      drawOperations(
                        operations,
                        state,
                        RcPaintState(typefaces, drawObserver, fontFamilies, extensionSessions),
                        mutableMapOf(),
                        textMeasurer,
                        images,
                        RcFloatFunctionRuntime(documentFunctions),
                        theme,
                        filterTheme = true,
                        offscreenTargets = offscreenTargets,
                        // Core paints a canvas's operations as its content component.
                        active =
                          RcActiveComponent(
                            node.content?.componentId?.takeIf { it > 0 } ?: node.componentId,
                            size,
                            drawSelf = null,
                          ),
                        captures = captures,
                      )
                    }
                  }
                }
              }
            node.content?.let {
              RenderLayoutNode(
                it,
                state = state,
                textMeasurer = textMeasurer,
                images = images,
                theme = theme,
              )
            }
          }
        is RcLayoutNode.CanvasContent -> {
          val canvasDocumentFunctions = LocalRcVisibilityFunctions.current?.definitions.orEmpty()
          // `effectiveModifier` carries [trackComponentGeometry]: a document that binds a
          // `ComponentValue` to the canvas content's own id (the AndroidX `RemoteCanvas` writer
          // does) reads its width and height back, and drawing with `Modifier.fillMaxSize()` alone
          // never published them, so every coordinate derived from them collapsed to the origin.
          val clockGate = RcClockDrawGate(LocalRcGateClockDraws.current)
          Canvas(effectiveModifier.fillMaxSize()) {
            clockGate.follow(frameTime) // Redraw with the clock; see [RcClockDrawGate].
            paintVersion?.intValue // And with repainted geometry; see [LocalRcPaintVersion].
            clockGate.observe(state) {
              rcTrace(RcTraceCategory.FRAME, "rc:drawCanvas") {
                drawOperations(
                  node.operations,
                  state,
                  RcPaintState(typefaces, drawObserver, fontFamilies, extensionSessions),
                  mutableMapOf(),
                  textMeasurer,
                  images,
                  RcFloatFunctionRuntime(canvasDocumentFunctions),
                  theme,
                  filterTheme = true,
                  offscreenTargets = offscreenTargets,
                  active = RcActiveComponent(node.componentId, size, drawSelf = null),
                  captures = captures,
                )
              }
            }
          }
        }
        is RcLayoutNode.Custom -> {
          val customModifier =
            effectiveModifier.applyComponentModifiers(
              node.modifiers,
              state,
              geometryIds,
              fillMissingDimensions = false,
              canvasOperations = null,
              textMeasurer,
              images,
              theme,
              nodeModulateAlphaLayer,
            )
          Box(customModifier) {
            val config = state.text(node.operation.configId).orEmpty()
            fun component(child: RcLayoutNode.Custom): RcCustomComponent =
              RcCustomComponent(
                state.text(child.operation.configId).orEmpty(),
                child.componentId,
                child.operation.properties,
                state,
                invalidate,
                child.children.map { (it as? RcLayoutNode.Custom)?.let(::component) },
              ) { index, childModifier ->
                RenderLayoutNode(
                  child.children[index],
                  state = state,
                  textMeasurer = textMeasurer,
                  images = images,
                  theme = theme,
                  modifier = childModifier,
                )
              }
            customComponents
              .content(config)
              ?.invoke(
                component(node),
                Modifier.fillMaxSize(),
              )
          }
        }
        is RcLayoutNode.Box -> {
          val textInput =
            rcTextInputScope(
              node.componentId,
              node.modifiers.accessibility,
              declined = LocalRcClicksDeclined.current,
            )
          val boxModifier =
            if (textInput == null) effectiveModifier
            else effectiveModifier.rcTextInputTarget(textInput)
          Box(
            boxModifier.applyComponentModifiers(
              node.modifiers,
              state,
              geometryIds,
              fillMissingDimensions = false,
              node.canvasOperations,
              textMeasurer,
              images,
              theme,
              nodeModulateAlphaLayer,
              appliesSemantics = textInput == null,
            ),
            contentAlignment =
              boxAlignment(
                node.operation.horizontalPositioning,
                node.operation.verticalPositioning,
              ),
          ) {
            @Composable
            fun BoxContent() {
              node.content?.let { content ->
                RenderLayoutNode(
                  content,
                  state = state,
                  textMeasurer = textMeasurer,
                  images = images,
                  theme = theme,
                )
              }
            }
            if (textInput == null) BoxContent()
            else CompositionLocalProvider(LocalRcTextInputScope provides textInput) { BoxContent() }
          }
        }
        is RcLayoutNode.Row ->
          if (compositionalMeasure) {
            RcCompositionalLinearLayout(
              node.content.children,
              horizontal = true,
              mainPositioning = androidXRowMainPosition(node.operation.horizontalPositioning),
              crossPositioning = androidXVerticalPosition(node.operation.verticalPositioning),
              spacedBy = node.operation.spacedBy,
              modifier =
                effectiveModifier.applyComponentModifiers(
                  node.modifiers,
                  state,
                  geometryIds,
                  fillMissingDimensions = false,
                  node.canvasOperations,
                  textMeasurer,
                  images,
                  theme,
                  nodeModulateAlphaLayer,
                ),
              state = state,
              textMeasurer = textMeasurer,
              images = images,
              theme = theme,
            )
          } else {
            val density = androidx.compose.ui.platform.LocalDensity.current
            val spacingDp = state.dpTypedDp(state.resolve(node.operation.spacedBy), density)
            val rowModifier =
              effectiveModifier.applyComponentModifiers(
                node.modifiers,
                state,
                geometryIds,
                fillMissingDimensions = false,
                node.canvasOperations,
                textMeasurer,
                images,
                theme,
                nodeModulateAlphaLayer,
              )
            val alignedRow = rememberRcAlignedRow(node.content.children, state)
            val hasWeightedChildren =
              node.content.children.any { child ->
                rcChildWeight(child.modifiers.width?.type, child.modifiers.width?.value, state) !=
                  null &&
                  child.modifiers.visibility?.let {
                    androidXVisibility(state.integer(it.visibilityId) ?: 0) != 0
                  } != false
              }
            Row(
              // Compose's Row places an alignment-line-aligned group at the top of the row and
              // ignores
              // `verticalAlignment` for it; AndroidX offsets the group by the row's vertical
              // positioning against the tallest child. See [rcAlignedRowPositioning].
              if (alignedRow != null) {
                rowModifier.rcAlignedRowPositioning(
                  alignedRow,
                  rowAlignment(node.operation.verticalPositioning),
                )
              } else {
                rowModifier
              },
              horizontalArrangement =
                RcHorizontalArrangement(
                  androidXRowMainPosition(node.operation.horizontalPositioning),
                  visualSpacing = spacingDp,
                  // AndroidX measures weighted children from all remaining row space, then adds the
                  // configured gaps while positioning. Compose normally reserves those gaps before
                  // distributing weight, which makes every weighted child too narrow.
                  spacing = if (hasWeightedChildren) 0.dp else spacingDp,
                ),
              verticalAlignment = rowAlignment(node.operation.verticalPositioning),
            ) {
              node.content.children.forEachIndexed { index, child ->
                key(rcStableKey(child.componentId)) {
                  RenderLayoutNode(
                    child,
                    modifier =
                      rowWeightModifier(child, state).let { weight ->
                        alignedRow?.let { weight.then(rcRowAnchorModifier(it, index)) } ?: weight
                      },
                    state = state,
                    textMeasurer = textMeasurer,
                    images = images,
                    theme = theme,
                  )
                }
              }
            }
          }
        is RcLayoutNode.Column ->
          if (compositionalMeasure) {
            RcCompositionalLinearLayout(
              node.content.children,
              horizontal = false,
              mainPositioning = androidXColumnMainPosition(node.operation.verticalPositioning),
              crossPositioning = androidXHorizontalPosition(node.operation.horizontalPositioning),
              spacedBy = node.operation.spacedBy,
              modifier =
                effectiveModifier.applyComponentModifiers(
                  node.modifiers,
                  state,
                  geometryIds,
                  fillMissingDimensions = false,
                  node.canvasOperations,
                  textMeasurer,
                  images,
                  theme,
                  nodeModulateAlphaLayer,
                ),
              state = state,
              textMeasurer = textMeasurer,
              images = images,
              theme = theme,
            )
          } else {
            val density = androidx.compose.ui.platform.LocalDensity.current
            val spacing = state.dpTypedDp(state.resolve(node.operation.spacedBy), density)
            Column(
              effectiveModifier.applyComponentModifiers(
                node.modifiers,
                state,
                geometryIds,
                fillMissingDimensions = false,
                node.canvasOperations,
                textMeasurer,
                images,
                theme,
                nodeModulateAlphaLayer,
              ),
              verticalArrangement =
                RcVerticalArrangement(
                  androidXColumnMainPosition(node.operation.verticalPositioning),
                  spacing,
                ),
              horizontalAlignment = columnAlignment(node.operation.horizontalPositioning),
            ) {
              node.content.children.forEach { child ->
                key(rcStableKey(child.componentId)) {
                  RenderLayoutNode(
                    child,
                    modifier = columnWeightModifier(child, state),
                    state = state,
                    textMeasurer = textMeasurer,
                    images = images,
                    theme = theme,
                  )
                }
              }
            }
          }
        is RcLayoutNode.Flow ->
          if (compositionalMeasure) {
            RcCompositionalFlowLayout(
              node,
              modifier =
                effectiveModifier.applyComponentModifiers(
                  node.modifiers,
                  state,
                  geometryIds,
                  fillMissingDimensions = false,
                  node.canvasOperations,
                  textMeasurer,
                  images,
                  theme,
                  nodeModulateAlphaLayer,
                ),
              state = state,
              textMeasurer = textMeasurer,
              images = images,
              theme = theme,
            )
          } else {
            val density = androidx.compose.ui.platform.LocalDensity.current
            val spacing = state.dpTypedDp(state.resolve(node.operation.spacedBy), density)
            @OptIn(ExperimentalLayoutApi::class)
            FlowRow(
              effectiveModifier.applyComponentModifiers(
                node.modifiers,
                state,
                geometryIds,
                fillMissingDimensions = false,
                node.canvasOperations,
                textMeasurer,
                images,
                theme,
                nodeModulateAlphaLayer,
              ),
              horizontalArrangement =
                RcHorizontalArrangement(
                  androidXRowMainPosition(node.operation.horizontalPositioning),
                  spacing,
                ),
              verticalArrangement =
                RcVerticalArrangement(
                  androidXVerticalPosition(node.operation.verticalPositioning),
                  0.dp,
                ),
              itemVerticalAlignment = rowAlignment(node.operation.verticalPositioning),
              maxItemsInEachRow = node.operation.maxItemsInEachRow,
              maxLines = node.operation.maxLines,
            ) {
              RenderLayoutNode(
                node.content,
                state = state,
                textMeasurer = textMeasurer,
                images = images,
                theme = theme,
              )
            }
          }
        is RcLayoutNode.State -> {
          val indexId = node.operation.indexId
          // An index the document computes from the clock — refract's baked switch,
          // `min(floor(animTime * 6), 1)` — is evaluated again each frame by the top level, but
          // holds its value for many frames at a time, so nothing recomposed this node to read
          // it: the clock read went unnoted, the player idled after a few frames, and the index
          // never reached its next value. AndroidX evaluates every expression each frame and
          // mirrors the float into the integer the layout reads (`updateFloat`). Following the
          // frame time here, as a clock-bound graphics layer does, re-reads the index on every
          // frame while the layout is shown.
          if (state.isContinuouslyDriven(indexId)) frameTime?.floatValue
          val selected = state.integer(indexId) ?: 0
          // AndroidX sizes a state container to whichever branch is showing and ignores fill
          // modifiers
          // on it — `state_layout_basic` declares `fillMaxSize` and the reference still reports the
          // container at its active child's 120x80. Honouring the fill, as Compose naturally does,
          // stretches the container to the viewport and paints its background across everything the
          // reference leaves clear: 50,400 differing pixels on a 300x200 canvas.
          // The padding goes the same way as the fill: `state_layout_padding_container` declares
          // `fillMaxSize` + `padding: 20` around an 80x80 child, and the reference reports the
          // container at the child's own 80x80 with the child at (0, 0) — neither the container's
          // padding nor the fill reaches its geometry.
          val stateModifiers = layoutModifiers
          val contentVisibility =
            node.content.modifiers.visibility?.let {
              androidXVisibility(state.integer(it.visibilityId) ?: 0)
            } ?: 1
          Box(
            effectiveModifier.applyComponentModifiers(
              stateModifiers,
              state,
              geometryIds,
              fillMissingDimensions = false,
              canvasOperations = null,
              textMeasurer,
              images,
              theme,
              nodeModulateAlphaLayer,
            ),
          ) {
            val children = node.content.children
            val target = selected.coerceIn(0, (children.size - 1).coerceAtLeast(0))
            // The branches the switcher is composing right now: the target, and while a switch
            // runs, the outgoing branch as it fades out. Each registers itself for as long as it is
            // composed there.
            val switcherBranches = remember { mutableStateMapOf<Int, Int>() }
            val renderChildren: @Composable () -> Unit = {
              // Every branch the switch is not showing still publishes its (zero) geometry: a
              // component-value expression reads those ids whether or not its branch is on screen,
              // and that was true before the switch animated too.
              //
              // A branch the switcher is still drawing gets no placeholder. At the instant of a
              // switch the outgoing branch is on screen at full opacity, laid out where it was, as
              // AndroidX's outgoing pane stays VISIBLE at its box. A second, gone copy of the same
              // components published zeros under the same ids, so a reader of either the tree or a
              // component value saw the branch vanish on the frame it was still drawn.
              children.forEachIndexed { index, child ->
                key(rcStableKey(child.componentId)) {
                  val drawnBySwitcher = contentVisibility != 0 && index in switcherBranches
                  if ((index != target || contentVisibility == 0) && !drawnBySwitcher) {
                    RenderLayoutNode(
                      child,
                      forceGone = true,
                      state = state,
                      textMeasurer = textMeasurer,
                      images = images,
                      theme = theme,
                    )
                  }
                }
              }
              if (contentVisibility != 0 && children.isNotEmpty()) {
                // Alignment stays TopStart, which is where this player has always placed a state
                // branch — upstream centres it, and matching that is a layout change rather than
                // the
                // transition this ports.
                RcAnimatedAlternatives(
                  target = target,
                  spec = node.modifiers.animationSpec ?: DefaultRcAnimationSpec,
                  alignment = Alignment.TopStart,
                  label = "RcStateLayout",
                  sharedElements = { index -> children[index].sharedElementComponents() },
                  sharesElements =
                    remember(children) {
                      children.any { it.sharedElementComponents().isNotEmpty() }
                    },
                ) { index ->
                  DisposableEffect(index) {
                    switcherBranches[index] = (switcherBranches[index] ?: 0) + 1
                    onDispose {
                      val remaining = (switcherBranches[index] ?: 1) - 1
                      if (remaining <= 0) switcherBranches.remove(index)
                      else switcherBranches[index] = remaining
                    }
                  }
                  val child = children[index]
                  key(rcStableKey(child.componentId)) {
                    RenderLayoutNode(
                      child,
                      ignoreOwnVisibility = true,
                      state = state,
                      textMeasurer = textMeasurer,
                      images = images,
                      theme = theme,
                    )
                  }
                }
              }
            }
            if (contentVisibility == 0) {
              Layout(
                Modifier.trackComponentGeometry(
                  listOf(node.content.componentId),
                  state,
                  geometryProbe,
                  playerRoot,
                  publishSizeOnMeasure,
                  invalidate,
                ),
              ) { _, _ ->
                layout(0, 0) {}
              }
              renderChildren()
            } else {
              Box(
                Modifier.trackComponentGeometry(
                  listOf(node.content.componentId),
                  state,
                  geometryProbe,
                  playerRoot,
                  publishSizeOnMeasure,
                  invalidate,
                ),
              ) {
                renderChildren()
              }
            }
          }
        }
        is RcLayoutNode.CollapsibleRow -> {
          RcCollapsibleLayout(
            children = node.content.children,
            orientation = RcCollapseOrientation.Horizontal,
            collapse = requireNotNull(collapse),
            mainPositioning = androidXRowMainPosition(node.operation.horizontalPositioning),
            crossPositioning = androidXVerticalPosition(node.operation.verticalPositioning),
            spacing =
              state
                .dpTypedPixels(state.resolve(node.operation.spacedBy), density)
                .roundHalfUpToInt(),
            modifier =
              effectiveModifier.applyComponentModifiers(
                node.modifiers,
                state,
                geometryIds,
                fillMissingDimensions = false,
                node.canvasOperations,
                textMeasurer,
                images,
                theme,
                nodeModulateAlphaLayer,
              ),
            state = state,
            textMeasurer = textMeasurer,
            images = images,
            theme = theme,
          )
        }
        is RcLayoutNode.CollapsibleColumn -> {
          RcCollapsibleLayout(
            children = node.content.children,
            orientation = RcCollapseOrientation.Vertical,
            collapse = requireNotNull(collapse),
            mainPositioning = androidXColumnMainPosition(node.operation.verticalPositioning),
            crossPositioning = androidXHorizontalPosition(node.operation.horizontalPositioning),
            spacing =
              state
                .dpTypedPixels(state.resolve(node.operation.spacedBy), density)
                .roundHalfUpToInt(),
            modifier =
              effectiveModifier.applyComponentModifiers(
                node.modifiers,
                state,
                geometryIds,
                fillMissingDimensions = false,
                node.canvasOperations,
                textMeasurer,
                images,
                theme,
                nodeModulateAlphaLayer,
              ),
            state = state,
            textMeasurer = textMeasurer,
            images = images,
            theme = theme,
          )
        }
        is RcLayoutNode.Image -> {
          val image = images[node.operation.bitmapId]
          val density = androidx.compose.ui.platform.LocalDensity.current
          var imageModifier =
            effectiveModifier.applyComponentModifiers(
              node.modifiers,
              state,
              geometryIds,
              fillMissingDimensions = false,
              canvasOperations = null,
              textMeasurer,
              images,
              theme,
              nodeModulateAlphaLayer,
            )
          // A wrap-content image sizes to its bitmap's intrinsic dimensions. `applyWidth` treats
          // WRAP
          // as the absence of a size modifier — Compose would size the Canvas to its (empty)
          // content,
          // which is 0×0 — so the intrinsic size has to be applied here, as it is when no dimension
          // is
          // declared at all. `image_layout_sizing_options` asserts exactly that: its wrap-content
          // ImageLayout is 60×40, the bitmap's own size.
          val wrapsWidth = node.modifiers.width?.type == RcDimensionType.WRAP
          val wrapsHeight = node.modifiers.height?.type == RcDimensionType.WRAP
          if (image != null && (node.modifiers.width == null || wrapsWidth)) {
            imageModifier = imageModifier.width(with(density) { image.width.toDp() })
          }
          if (image != null && (node.modifiers.height == null || wrapsHeight)) {
            imageModifier = imageModifier.height(with(density) { image.height.toDp() })
          }
          // Drawn through Compose's painter pipeline (`Modifier.paint` + `ContentScale`, the
          // mapping
          // AndroidX's embedded player uses) rather than a hand-computed scaled rect.
          // `sizeToIntrinsics = false` keeps the sizing above authoritative — a `Spacer` measures
          // to its modifiers exactly as a `Canvas` does — and the clip matches `Image`'s.
          val painter = remember(image) { image?.let(::BitmapPainter) }
          var drawModifier = imageModifier
          if (painter != null) {
            drawModifier =
              drawModifier
                .clipToBounds()
                .paint(
                  painter,
                  sizeToIntrinsics = false,
                  alignment = Alignment.Center,
                  contentScale = imageLayoutContentScale(node.operation.scaleType),
                  alpha = state.resolve(node.operation.alpha),
                )
          }
          Spacer(drawModifier)
        }
        is RcLayoutNode.EmbeddedDoc -> {
          val docModifier =
            effectiveModifier.applyComponentModifiers(
              node.modifiers,
              state,
              geometryIds,
              fillMissingDimensions = false,
              canvasOperations = null,
              textMeasurer,
              images,
              theme,
              nodeModulateAlphaLayer,
            )
          RenderEmbeddedDoc(
            node = node,
            docModifier = docModifier,
            state = state,
            theme = theme,
            typefaces = typefaces,
            customComponents = customComponents,
            invalidate = invalidate,
          )
        }
        is RcLayoutNode.Text -> {
          val density = androidx.compose.ui.platform.LocalDensity.current
          val operation = node.operation
          val fontWeight = rcFontWeight(state.resolve(operation.fontWeight))
          val italic = isWireItalic(operation.fontStyle)
          val textInput = rcTextInputOf(operation.textId)
          // A field lays its text out by itself: the lines of the text it took over from are over.
          val lines = remember(textInput == null) { RcTextLines() }
          RcTextOrInput(
            textInput,
            text = state.text(operation.textId).orEmpty(),
            modifier =
              effectiveModifier
                .applyComponentModifiers(
                  node.modifiers,
                  state,
                  geometryIds,
                  fillMissingDimensions = false,
                  canvasOperations = null,
                  textMeasurer,
                  images,
                  theme,
                  nodeModulateAlphaLayer,
                )
                .reportTextLayout(node.componentId, componentCoordinates, lines),
            onTextLayout = { lines.result = it },
            style =
              TextStyle(
                color =
                  Color(
                    if (operation.flags and RcTextLayout.FLAG_DYNAMIC_COLOR != 0)
                      state.color(operation.color)
                    else operation.color,
                  ),
                // `toSp()`, not `/ density.density`: Compose rasterizes `x.sp` at
                // `x * density * fontScale`, so returning the wire's pixels needs BOTH divided out.
                // Dividing by density alone left the host's font scale applied a second time, which
                // was
                // invisible at `fontScale = 1` and doubled this operation's text at 2.0 while
                // `CoreText` below held still. Worse than a doubling on a `RemoteDensity.Host`
                // document, whose sizes already carry Android's damped sp curve: a 44sp headline is
                // 50.4px at fontScale 2.0, and scaling that again gives 100.8.
                fontSize =
                  with(density) { state.textFontSizePixels(operation.fontSize, density).toSp() },
                fontWeight = FontWeight(fontWeight),
                fontStyle = if (italic) FontStyle.Italic else FontStyle.Normal,
                fontFamily =
                  resolveFontFamily(
                    operation.fontFamilyId,
                    state,
                    fontFamilies,
                    typefaces,
                    weight = fontWeight,
                    italic = italic,
                  ),
                textAlign = operation.composeTextAlign(),
              ),
            overflow = operation.composeTextOverflow(),
            maxLines = androidXMaxLines(operation.overflow, operation.maxLines),
          )
        }
        is RcLayoutNode.CoreText -> {
          val density = androidx.compose.ui.platform.LocalDensity.current
          val properties = node.resolvedStyle
          val fontSize = state.textFontSizePixels(properties.floatProperty(5, 36f), density)
          // Letter spacing and line height may be variables — `RemoteText` writes them as a ratio
          // to
          // the font size, a variable when the font size is — and a variable can fail to resolve to
          // a
          // number. AndroidX's embedded player reads such a value as unset (androidx-main
          // `300a543b2`) rather than handing NaN to text layout, and so does this one.
          val letterSpacing = state.resolve(properties.floatProperty(12, 0f)).finiteOr(0f)
          val lineHeightAdd = state.resolve(properties.floatProperty(13, 0f)).finiteOr(0f)
          val lineHeightMultiplier = state.resolve(properties.floatProperty(14, 1f)).finiteOr(1f)
          val italic = isWireItalic(properties.intProperty(6, 0))
          val fontWeight =
            rcFontWeight(
              state.resolve(properties.floatProperty(7, RC_NORMAL_TEXT_WEIGHT.toFloat())),
            )
          val colorId = properties.intProperty(4, -1)
          val autosize = properties.booleanProperty(22, false)
          val minFontSize = properties.floatProperty(25, -1f).let(state::resolve)
          val maxFontSize = properties.floatProperty(26, -1f).let(state::resolve)
          val resolvedMaxFontSize = if (maxFontSize > 0f) maxFontSize else 400f
          val resolvedMinFontSize =
            minOf(if (minFontSize > 0f) minFontSize else 4f, resolvedMaxFontSize)
          // Font-variation axes (properties 20/21) — a variable font's `wght` / `wdth` / …
          // instance.
          // The tags arrive as text ids and the values may be document floats, so both are resolved
          // through the player state before they are paired up.
          //
          // The same list carries the style's OpenType *features*: Remote Compose's
          // `RemoteTextStyle`
          // writes `fontFeatureSettings` into it beside the axes (`tnum` = 1 next to `wght` = 650).
          // Those are split back out and applied as the style's `fontFeatureSettings`; handed to
          // the
          // font as variation axes they were silently ignored.
          val fontSettings =
            fontVariationSettings(
              axisTags =
                properties.intArrayProperty(CORE_TEXT_FONT_AXIS_TAGS).map { state.text(it) },
              axisValues =
                properties.floatArrayProperty(CORE_TEXT_FONT_AXIS_VALUES).map { state.resolve(it) },
            )
          val variations = fontSettings.withoutFeatures()
          val fontFeatures = fontFeatureSettings(fontSettings)
          val textInput = rcTextInputOf(node.operation.textId)
          val lines = remember(textInput == null) { RcTextLines() }
          val text = state.text(node.operation.textId).orEmpty()
          val overflow = properties.intProperty(10, RcTextLayout.OVERFLOW_CLIP)
          val maxLines = androidXMaxLines(overflow, properties.intProperty(11, Int.MAX_VALUE))
          // Under the closed-form Ahem model a truncated run is sized as the model sizes it (§2.3):
          // its kept lines, the last one ellipsized. Without the model it keeps the full width.
          // The model keeps `maxLines` lines whatever the overflow, one font size each.
          val truncatedBlock: ((Float, Float) -> Size)? =
            if (
              LocalRcAhemTextMetrics.current && lineHeightAdd == 0f && lineHeightMultiplier == 1f
            ) {
              { maxWidth, laidOutFontSize ->
                rcAhemTruncatedBlock(
                  text,
                  maxWidth,
                  laidOutFontSize,
                  properties.intProperty(11, Int.MAX_VALUE),
                  ellipsis = overflow == RcTextLayout.OVERFLOW_ELLIPSIS,
                )
              }
            } else null
          RcTextOrInput(
            textInput,
            text = text,
            modifier =
              effectiveModifier
                .applyComponentModifiers(
                  node.modifiers,
                  state,
                  geometryIds,
                  fillMissingDimensions = false,
                  canvasOperations = null,
                  textMeasurer,
                  images,
                  theme,
                  nodeModulateAlphaLayer,
                )
                .fitToLines(lines, truncatedBlock)
                .reportTextLayout(node.componentId, componentCoordinates, lines),
            onTextLayout = { lines.result = it },
            style =
              TextStyle(
                color =
                  Color(
                    if (colorId == -1) properties.intProperty(3, 0xff000000.toInt())
                    else state.color(colorId),
                  ),
                fontSize = with(density) { fontSize.toSp() },
                // **Ems, not pixels.** Property 12 carries what
                // `android.graphics.Paint.setLetterSpacing`
                // takes, which is a multiple of the font size — the vendored AndroidX player spells
                // the
                // same value `data.letterSpacing.em`. Converting it as a pixel length made every
                // document's spacing effectively zero: the `remote-m3` body style asks for 0.02857
                // em,
                // and `0.02857.toSp()` at density 2 is 0.014 sp. Text then measured about 5%
                // narrow,
                // which is invisible on one line and re-breaks every paragraph that wraps.
                letterSpacing = letterSpacing.em,
                lineHeight =
                  if (lineHeightAdd == 0f && lineHeightMultiplier == 1f) TextUnit.Unspecified
                  else if (autosize)
                    (lineHeightMultiplier + lineHeightAdd / fontSize.coerceAtLeast(0.0001f)).em
                  else with(density) { (fontSize * lineHeightMultiplier + lineHeightAdd).toSp() },
                // Half-leading above and below each line, trimmed at the paragraph's first and last
                // line. The default style left the first baseline about 2px lower than the AndroidX
                // frames for a 1.125 multiplier at 32px, in every remote-m3 card. Measured over the
                // 703-document catalog against the baked frames: card 2.47% -> 1.72% mismatch,
                // appcard 2.33% -> 1.76%, titlecard 2.45% -> 2.10%, with nothing else moving.
                lineHeightStyle =
                  LineHeightStyle(LineHeightStyle.Alignment.Center, LineHeightStyle.Trim.Both),
                fontWeight = FontWeight(fontWeight),
                fontStyle = if (italic) FontStyle.Italic else FontStyle.Normal,
                fontFeatureSettings = fontFeatures,
                fontFamily =
                  resolveFontFamily(
                    properties.intProperty(8, -1),
                    state,
                    fontFamilies,
                    typefaces,
                    withWeightAxis(withItalicAxis(variations, italic), fontWeight),
                    fontWeight,
                    italic,
                  ),
                textAlign =
                  if (properties.intProperty(17, 0) == 1) TextAlign.Justify
                  else androidXTextAlign(properties.intProperty(9, RcTextLayout.ALIGN_LEFT)),
                lineBreak =
                  when (properties.intProperty(15, 0)) {
                    1 -> LineBreak.Paragraph
                    2 -> LineBreak.Heading
                    else -> LineBreak.Simple
                  },
                hyphens = if (properties.intProperty(16, 0) > 0) Hyphens.Auto else Hyphens.None,
                textDecoration =
                  when {
                    properties.booleanProperty(18, false) &&
                      properties.booleanProperty(19, false) ->
                      TextDecoration.combine(
                        listOf(TextDecoration.Underline, TextDecoration.LineThrough),
                      )
                    properties.booleanProperty(18, false) -> TextDecoration.Underline
                    properties.booleanProperty(19, false) -> TextDecoration.LineThrough
                    else -> TextDecoration.None
                  },
              ),
            overflow = androidXTextOverflow(properties.intProperty(10, RcTextLayout.OVERFLOW_CLIP)),
            maxLines =
              androidXMaxLines(
                properties.intProperty(10, RcTextLayout.OVERFLOW_CLIP),
                properties.intProperty(11, Int.MAX_VALUE),
              ),
            autoSize =
              if (autosize && LocalRcAhemTextMetrics.current)
                RcAhemAutoSize(
                  minPx = resolvedMinFontSize,
                  maxPx = resolvedMaxFontSize,
                  // The declared cap, whatever the overflow: the model keeps `maxLines` lines.
                  maxLines = properties.intProperty(11, Int.MAX_VALUE),
                )
              else if (autosize)
                TextAutoSize.StepBased(
                  minFontSize = with(density) { resolvedMinFontSize.toSp() },
                  maxFontSize = with(density) { resolvedMaxFontSize.toSp() },
                  stepSize = with(density) { 0.5f.toSp() },
                )
              else null,
          )
        }
        is RcLayoutNode.FitBox -> {
          // Two phases, ported from AndroidX's embedded player ("Add FitBox shared element
          // transitions
          // using Compose Intrinsics", androidx-main `6fb763d3fe4`). The probe pass asks each
          // alternative for its intrinsic size — no placeables, and nothing is placed, so none of
          // the
          // probe subtree's `onGloballyPositioned` geometry ever reaches the document's component
          // values. The content pass then composes the winner alone, inside the same switcher a
          // `StateLayout` uses, so an alternative that gives way to another as the box resizes
          // cross-fades into it and the components the two share morph between their two sizes
          // rather
          // than jumping.
          val alignment =
            boxAlignment(node.operation.horizontalPositioning, node.operation.verticalPositioning)
          val children = node.content.children
          val contentVisibility =
            node.content.modifiers.visibility?.let {
              androidXVisibility(state.integer(it.visibilityId) ?: 0)
            } ?: 1
          // Measure version 5 leaves an alternative its own visibility: one its modifier makes GONE
          // is no candidate, and an INVISIBLE one keeps its space but draws nothing
          // (remote-core's `FitBoxLayout.measureInnerCompositional`). Measure version 4 overrides
          // it:
          // the alternative chosen is VISIBLE, the rest GONE (`computeSizePriorityFix`).
          val ownVisibility = compositionalMeasure
          val candidates = children.map { child ->
            !ownVisibility ||
              child.modifiers.visibility?.let {
                androidXVisibility(state.integer(it.visibilityId) ?: 0) != 0
              } ?: true
          }
          // The switcher, hoisted out of the measure pass so it reads as ordinary composition: it
          // is
          // called from `subcompose` with the alternative the probe chose.
          val alternatives: @Composable (Int) -> Unit = { chosenIndex ->
            RcAnimatedAlternatives(
              target = chosenIndex,
              spec = node.modifiers.animationSpec ?: DefaultRcAnimationSpec,
              alignment = alignment,
              label = "RcFitBox",
              sharedElements = { index -> children[index].sharedElementComponents() },
              sharesElements =
                remember(children) { children.any { it.sharedElementComponents().isNotEmpty() } },
              alternativeSpec = { index -> children[index].modifiers.animationSpec },
            ) { index ->
              val child = children[index]
              key(rcStableKey(child.componentId)) {
                RenderLayoutNode(
                  child,
                  ignoreOwnVisibility = !ownVisibility,
                  state = state,
                  textMeasurer = textMeasurer,
                  images = images,
                  theme = theme,
                )
              }
            }
          }
          SubcomposeLayout(
            modifier =
              effectiveModifier.applyComponentModifiers(
                node.modifiers,
                state,
                geometryIds,
                fillMissingDimensions = false,
                node.canvasOperations,
                textMeasurer,
                images,
                theme,
                nodeModulateAlphaLayer,
              ),
          ) { constraints ->
            val maxWidth = if (constraints.hasBoundedWidth) constraints.maxWidth else Int.MAX_VALUE
            val maxHeight =
              if (constraints.hasBoundedHeight) constraints.maxHeight else Int.MAX_VALUE
            val probes =
              subcompose(RcFitBoxSlot.Probe) {
                children.forEach { child ->
                  Box(Modifier.clearAndSetSemantics {}) {
                    RenderLayoutNode(
                      child,
                      // The same override the content pass applies, or the two disagree about what
                      // an
                      // alternative measures: a visibility-decorated child would probe as 0x0,
                      // always
                      // "fit", and be selected — then be rendered visible at its real size,
                      // displacing
                      // a later alternative that actually fits.
                      ignoreOwnVisibility = true,
                      state = state,
                      textMeasurer = textMeasurer,
                      images = images,
                      theme = theme,
                    )
                  }
                }
              }
            val fits =
              probes.indices.firstOrNull { index ->
                candidates[index] &&
                  probes[index].maxIntrinsicWidth(maxHeight) <= maxWidth &&
                  probes[index].maxIntrinsicHeight(maxWidth) <= maxHeight
              }
            // Nothing fits: the box is GONE, and so is every alternative, as remote-core's
            // `FitBoxLayout` and the `fitbox_fit` gold have it. (AndroidX's embedded Compose player
            // shows the smallest alternative clipped instead; this player no longer follows it
            // there.) The verdict is the measure pass's, so it goes through the same [RcCollapse]
            // a collapsible that kept nothing uses: [goneWhenCollapsed], outside the whole
            // modifier chain, then declines to place the box, so neither its background nor any
            // alternative is drawn, and the tree reports it and its children GONE.
            requireNotNull(collapse).collapse(this, fits == null)
            val chosen = fits
            // Loose, and the FitBox places the result itself: the switcher wraps the winner, and
            // the
            // box aligns that against its own size the way it always has. Letting the switcher fill
            // and
            // align internally would work too, but only for a FitBox that has a size of its own — a
            // wrap-content one has to keep measuring at the winner's size.
            val loose = constraints.copy(minWidth = 0, minHeight = 0)
            val placeables =
              if (chosen == null || contentVisibility == 0) emptyList()
              else
                subcompose(RcFitBoxSlot.Content) {
                    if (contentVisibility == 2) {
                      Box(Modifier.alpha(0f)) { alternatives(chosen) }
                    } else {
                      alternatives(chosen)
                    }
                  }
                  .map { it.measure(loose) }
            val width = constraints.constrainWidth(placeables.maxOfOrNull { it.width } ?: 0)
            val height = constraints.constrainHeight(placeables.maxOfOrNull { it.height } ?: 0)
            layout(width, height) {
              placeables.forEach { placeable ->
                val offset =
                  alignment.align(
                    IntSize(placeable.width, placeable.height),
                    IntSize(width, height),
                    layoutDirection,
                  )
                placeable.place(offset.x, offset.y)
              }
            }
          }
        }
      }
  }
  // `shownVisibility` is what the component is shown as, which an exit animation holds at VISIBLE
  // until it has played (see [RcVisibilityTransition]); `visibility` is where it is going.
  //
  // The body provides only the locals whose value differs from the one it would replace: providing
  // an equal value changes nothing a reader sees, but each provided value costs every component a
  // composition-local map of its own. Outside inspection, and for a component that is shown and has
  // no scroll of its own, that is none of them. The provider itself stays, so the content's group
  // does not move when a value starts or stops differing: a component turning INVISIBLE keeps its
  // subtree's state, as it did when all five were provided.
  val body: @Composable (Modifier, Int) -> Unit = { visibleModifier, shownVisibility ->
    CompositionLocalProvider(
      values =
        rcChangedLocals(
          insetProbe = insetProbe,
          insetProbeAbove = insetProbeAbove,
          pressProbe = pressProbe,
          pressProbeAbove = pressProbeAbove,
          viewport = ownViewport,
          viewportAbove = parentViewport,
          invisibleAncestor = inspecting && (invisibleAncestor || shownVisibility == 2),
          invisibleAncestorAbove = invisibleAncestorAbove,
          clicksDeclined = clicksDeclinedAbove || shownVisibility == 2,
          clicksDeclinedAbove = clicksDeclinedAbove,
        ),
    ) {
      bodyContent(visibleModifier, shownVisibility)
    }
  }
  // A component's visibility can only change when it carries a visibility modifier, which reads a
  // document variable. Without one (or at a call site that fixes it) the component is shown, or
  // gone, for good: an `AnimatedVisibility` around it would never animate, but its transition still
  // updates its state on every recomposition, for every component of every document on screen.
  //
  // The same holds for every component while its document has deferred the lookahead pass
  // ([LocalRcDeferLayoutAnimations]): only a document that cannot change on its own defers it, and
  // a
  // host value reaches it only after the pass has switched on, which rebuilds this tree with the
  // wrappers. A wrapper starts at the visibility it is composed with, so nothing is drawn
  // differently: the tree is just one `AnimatedVisibility` per conditional component lighter.
  val visibilityFixed =
    forceGone || ignoreOwnVisibility || node.modifiers.visibility == null || lookaheadScope == null
  if (node is RcLayoutNode.Content) {
    if (visibility == 0) goneReport()
    else body(if (visibility == 2) modifier.alpha(0f) else modifier, visibility)
  } else {
    if (visibilityFixed) {
      // No wrapper: the component itself is the child its parent orders, and it already carries
      // its own `zIndex` from its modifier chain. Adding it here as well would sum the two.
      if (visibility == 0) goneReport()
      else body(if (visibility == 2) boundsModifier.alpha(0f) else boundsModifier, visibility)
    } else {
      RcVisibilityTransition(
        visibility = visibility,
        spec = node.modifiers.animationSpec,
        componentId = node.componentId,
        enabled = layoutAnimations,
        // The parent orders its children by `zIndex`, and the child it orders is the visibility
        // wrapper, so that is where the component's own `zIndex` has to be.
        modifier =
          (node.modifiers.ordered.lastOrNull { it is RcZIndexModifier } as RcZIndexModifier?)?.let {
            boundsModifier.zIndex(state.resolve(it.value))
          } ?: boundsModifier,
        gone = goneReport,
        content = body,
      )
    }
  }
}

/** The two subcompositions [RcLayoutNode.FitBox] measures in: intrinsics probe, then the winner. */
private enum class RcFitBoxSlot {
  Probe,
  Content,
}

private val LocalRcLookaheadScope = compositionLocalOf<LookaheadScope?> { null }

/**
 * Frames a deferring player waits after a host change before it looks for its animations to end:
 * the change lands, and its bounds and visibility animations start, over the first of them.
 */
private const val LOOKAHEAD_SETTLE_MIN_FRAMES = 3

/**
 * Frames in a row with nothing moving before a deferring player drops the pass again: one animation
 * can end on the frame another, held back by it, starts.
 */
private const val LOOKAHEAD_SETTLE_QUIET_FRAMES = 2

/**
 * Host changes after which a deferring player keeps the lookahead pass for good: a document changed
 * once (a card that arrived with stale data) defers again, one changed twice is updated on a
 * schedule.
 */
private const val LOOKAHEAD_LIVE_HOST_CHANGES = 2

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

/** Whether components publish their size from the measure pass; see `trackComponentGeometry`. */
// A value fixed for a document (its state's callbacks, its offscreen pool, its fonts, this one)
// is provided through a static local: it changes only when the player shows another document, and
// then everything under it composes anyway. A dynamic local holds each in a state, and a lazy list
// that reuses a card's slot for another card writes those states during the very composition that
// reads them, which invalidates every reader again: the whole card composed a second time, in the
// recomposer's next frame (`RcSlotReuseTest`). The layout version and the lookahead scope change
// while a document plays, so they stay dynamic and recompose only their readers.
private val LocalRcPublishSizeOnMeasure = staticCompositionLocalOf { false }
private val LocalRcLayoutVersion = compositionLocalOf { 0 }

/**
 * The frame time the layout branch last handed to `RcPlayerState.beginFrame`, published as state
 * for readers that follow the document's clock without recomposing. Layout components are skipped
 * when their parameters do not change, so a canvas drawing `ANIMATION_TIME` or a graphics layer
 * bound to it reads this in its own draw or layer block, and that one block re-runs each frame. It
 * is written after `beginFrame`, so the block runs once the state holds the frame's values rather
 * than the previous frame's. A document that never reads the clock never moves it.
 */
// Internal, not private, only so `RcLayerFloatTest` can provide a frame clock.
internal val LocalRcFrameTime = staticCompositionLocalOf<FloatState?> { null }

/**
 * Whether draws below may stop following [LocalRcFrameTime] while they read no clock (see
 * [RcClockDrawGate]): true for a document that cannot change on its own, whose only way to move
 * with time is a read of the clock. A document that animates a value, runs particles or impulses,
 * or takes touch moves without one, and its draws follow the clock as before.
 */
private val LocalRcGateClockDraws = staticCompositionLocalOf { false }

/**
 * Lets a draw block follow the clock only while it reads it. A draw that reads [LocalRcFrameTime]
 * runs again on every frame the document's clock moves, so in a card whose "live" badge pulses,
 * every container and canvas in the card was drawn again each frame, however little of it moved.
 * This one records whether its last run read the clock ([RcPlayerState.clockReadCount]), and
 * follows the frame time on its next run only if so. Anything else that changes what it draws (a
 * host value, a recomposition, repainted geometry) runs it again, and that run looks afresh. Made
 * per composition, so every recomposition starts by following the clock.
 */
internal class RcClockDrawGate(private val enabled: Boolean) {
  private var readClock = true

  /** Subscribes the running draw to [frameTime] unless its last run read no clock. */
  fun follow(frameTime: FloatState?) {
    if (!enabled || readClock) frameTime?.floatValue
  }

  /** Runs [draw], noting whether it read the clock. */
  inline fun observe(state: RcPlayerState, draw: () -> Unit) {
    val before = state.clockReadCount
    draw()
    noteRead(state.clockReadCount != before)
  }

  fun noteRead(read: Boolean) {
    readClock = read
  }
}

/**
 * Bumped when published geometry changed values only drawing reads (`RcPlayerState.onRepaint`):
 * every canvas draw block reads it, so those blocks draw again with the new values while nothing
 * recomposes. A component animating its bounds publishes geometry every frame, as AndroidX does.
 */
private val LocalRcPaintVersion = staticCompositionLocalOf<IntState?> { null }
private val LocalRcGeometryProbe = staticCompositionLocalOf<RcGeometryProbe?> { null }

/**
 * Where the player's own root is laid out, so a component's `ROOT_X` / `ROOT_Y` are measured from
 * the document's root, as AndroidX does, rather than from the host window's.
 */
internal class RcPlayerRoot {
  /** Written when the root is placed; not state, since only placement callbacks read it. */
  var coordinates: LayoutCoordinates? = null
}

private val LocalRcPlayerRoot = staticCompositionLocalOf<RcPlayerRoot?> { null }
private val LocalRcFonts = staticCompositionLocalOf { RcDocumentFonts.Empty }
private val LocalRcTypefaces = staticCompositionLocalOf<RcTypefaceLoader> { RcTypefaceLoader.Empty }
private val LocalRcCustomComponents = staticCompositionLocalOf { RcCustomComponentRegistry.Empty }
private val LocalRcInvalidate = staticCompositionLocalOf<() -> Unit> { {} }

/**
 * Scroll variables the document reads, at least one per read scroll
 * ([RcPreparedDocument.readScrollVariables]). Null, outside a prepared player, counts all as read.
 */
private val LocalRcReadScrollVariables = staticCompositionLocalOf<Set<Int>?> { null }
private val LocalRcOffscreenTargets =
  staticCompositionLocalOf<RcOffscreenTargetPool> {
    error("No document-scoped offscreen target pool")
  }

internal val DefaultRcAnimationSpec =
  RcAnimationSpec(
    animationId = -1,
    motionDurationMillis = RcFloatWord.literal(300f),
    motionEasingType = 1,
    visibilityDurationMillis = RcFloatWord.literal(300f),
    visibilityEasingType = 1,
    enterAnimation = RcLayoutAnimation.FadeIn,
    exitAnimation = RcLayoutAnimation.FadeOut,
  )

@Composable
private fun RcLayoutChild(
  child: RcLayoutNode,
  state: RcPlayerState,
  textMeasurer: TextMeasurer,
  images: MutableMap<Int, ImageBitmap>,
  theme: Int,
  modifier: Modifier = Modifier,
) {
  Layout(
    modifier = modifier,
    content = {
      RenderLayoutNode(
        child,
        state = state,
        textMeasurer = textMeasurer,
        images = images,
        theme = theme,
      )
    },
  ) { measurables, constraints ->
    // Measured with the incoming constraints rather than a relaxed copy: the collapsible layout's
    // weight pass hands a weighted child exact constraints on the main axis, and the child's own
    // measure is what turns those into its painted size. Callers that want a preferred-size
    // measurement already pass relaxed constraints (`loose` / `childConstraints`).
    val placeable = measurables.singleOrNull()?.measure(constraints)
    val alignmentLines =
      buildMap<AlignmentLine, Int> {
        placeable
          ?.get(FirstBaseline)
          ?.takeUnless { it == AlignmentLine.Unspecified }
          ?.let { put(FirstBaseline, it) }
        placeable
          ?.get(LastBaseline)
          ?.takeUnless { it == AlignmentLine.Unspecified }
          ?.let { put(LastBaseline, it) }
      }
    layout(placeable?.width ?: 0, placeable?.height ?: 0, alignmentLines = alignmentLines) {
      placeable?.place(0, 0)
    }
  }
}

/**
 * A measure version 5 row or column: see [rcCompositionalLinear]. Each child is marked with its
 * wire index, so the zero-size node a GONE child publishes under inspection is no child of the
 * layout.
 */
@Composable
private fun RcCompositionalLinearLayout(
  children: List<RcLayoutNode>,
  horizontal: Boolean,
  mainPositioning: Int,
  crossPositioning: Int,
  spacedBy: RcFloatWord,
  modifier: Modifier,
  state: RcPlayerState,
  textMeasurer: TextMeasurer,
  images: MutableMap<Int, ImageBitmap>,
  theme: Int,
) {
  val density = androidx.compose.ui.platform.LocalDensity.current
  val spacing = state.dpTypedPixels(state.resolve(spacedBy), density).finiteOr(0f)
  // A child's GONE is left to whether it is composed: one leaving through its visibility
  // transition still holds its place until it has gone.
  val specs = children.map { it.linearChild(horizontal, state, density, ownVisibility = false) }
  Layout(
    content = {
      children.forEachIndexed { index, child ->
        key(rcStableKey(child.componentId)) {
          RenderLayoutNode(
            child,
            modifier = Modifier.rcLinearChild(child.componentId),
            state = state,
            textMeasurer = textMeasurer,
            images = images,
            theme = theme,
          )
        }
      }
    },
    modifier = modifier,
    measurePolicy =
      object : MeasurePolicy {
        override fun MeasureScope.measure(
          measurables: List<Measurable>,
          constraints: Constraints,
        ): MeasureResult =
          rcCompositionalLinear(
            measurables,
            constraints,
            horizontal,
            mainPositioning,
            crossPositioning,
            spacing.roundHalfUpToInt(),
            specs,
            alignLine = { alignBy, placeable -> rcAlignByLine(alignBy, state) { placeable[it] } },
          )

        // Compose's default intrinsics measure every child at its own intrinsic size, which adds
        // weighted children up rather than sizing them by their shares.
        private fun intrinsic(
          measurables: List<IntrinsicMeasurable>,
          queryHorizontal: Boolean,
          max: Boolean,
          cross: Int,
        ): Int =
          rcCompositionalLinearIntrinsic(
            measurables,
            specs,
            horizontal,
            mainPositioning,
            spacing.roundHalfUpToInt(),
            queryHorizontal,
            max,
            cross,
          )

        override fun IntrinsicMeasureScope.minIntrinsicWidth(
          measurables: List<IntrinsicMeasurable>,
          height: Int,
        ): Int = intrinsic(measurables, queryHorizontal = true, max = false, cross = height)

        override fun IntrinsicMeasureScope.maxIntrinsicWidth(
          measurables: List<IntrinsicMeasurable>,
          height: Int,
        ): Int = intrinsic(measurables, queryHorizontal = true, max = true, cross = height)

        override fun IntrinsicMeasureScope.minIntrinsicHeight(
          measurables: List<IntrinsicMeasurable>,
          width: Int,
        ): Int = intrinsic(measurables, queryHorizontal = false, max = false, cross = width)

        override fun IntrinsicMeasureScope.maxIntrinsicHeight(
          measurables: List<IntrinsicMeasurable>,
          width: Int,
        ): Int = intrinsic(measurables, queryHorizontal = false, max = true, cross = width)
      },
  )
}

/**
 * A measure version 5 flow: see [rcCompositionalFlow]. Each child is marked with its component id,
 * as in [RcCompositionalLinearLayout], and sits behind a placement gate the flow's measure shuts
 * when the child overflows its last line, so a child that is not placed also takes no taps.
 */
@Composable
private fun RcCompositionalFlowLayout(
  node: RcLayoutNode.Flow,
  modifier: Modifier,
  state: RcPlayerState,
  textMeasurer: TextMeasurer,
  images: MutableMap<Int, ImageBitmap>,
  theme: Int,
) {
  val children = node.content.children
  val density = androidx.compose.ui.platform.LocalDensity.current
  val spacing = state.dpTypedPixels(state.resolve(node.operation.spacedBy), density).finiteOr(0f)
  val specs = children.map { it.linearChild(true, state, density, ownVisibility = false) }
  val parentGate = LocalRcPlacementGate.current
  val gates =
    remember(children.size, parentGate) { List(children.size) { RcPlacementGate(parentGate) } }
  Layout(
    content = {
      children.forEachIndexed { index, child ->
        key(rcStableKey(child.componentId)) {
          CompositionLocalProvider(LocalRcPlacementGate provides gates[index]) {
            RenderLayoutNode(
              child,
              modifier = Modifier.rcLinearChild(child.componentId),
              state = state,
              textMeasurer = textMeasurer,
              images = images,
              theme = theme,
            )
          }
        }
      }
    },
    modifier = modifier,
  ) { measurables, constraints ->
    rcCompositionalFlow(
      measurables,
      constraints,
      mainPositioning = androidXRowMainPosition(node.operation.horizontalPositioning),
      crossPositioning = androidXVerticalPosition(node.operation.verticalPositioning),
      spacing = spacing.roundHalfUpToInt(),
      maxItemsInEachRow = node.operation.maxItemsInEachRow,
      maxLines = node.operation.maxLines,
      children = specs,
      alignLine = { alignBy, placeable -> rcAlignByLine(alignBy, state) { placeable[it] } },
      overflowed = { index, overflowed -> gates.getOrNull(index)?.drop(this, overflowed) },
    )
  }
}

/** What a measure version 5 linear layout needs to know of its child [this]. */
private fun RcLayoutNode.linearChild(
  horizontal: Boolean,
  state: RcPlayerState,
  density: Density,
  ownVisibility: Boolean,
): RcLinearChild {
  val type = if (horizontal) modifiers.width?.type else modifiers.height?.type
  val value = if (horizontal) modifiers.width?.value else modifiers.height?.value
  val weight =
    if (type == RcDimensionType.WEIGHT && value != null) {
      state.resolve(value).let { if (it > 0f && it.isFinite()) it else 0f }
    } else 0f
  val priority =
    modifiers.collapsiblePriority
      ?.takeIf {
        it.orientation ==
          if (horizontal) RcCollapsiblePriorityModifier.HORIZONTAL
          else RcCollapsiblePriorityModifier.VERTICAL
      }
      ?.let { state.resolve(it.priority) } ?: Float.MAX_VALUE
  val gone =
    ownVisibility &&
      modifiers.visibility?.let { androidXVisibility(state.integer(it.visibilityId) ?: 0) == 0 } ==
        true
  return RcLinearChild(
    key = componentId,
    weight = weight,
    alignBy = modifiers.alignBy,
    priority = priority,
    minimumCost = if (weight > 0f) explicitMinimumCost(horizontal, state, density) else 0f,
    sameAxisCollapsible =
      if (horizontal) this is RcLayoutNode.CollapsibleRow
      else this is RcLayoutNode.CollapsibleColumn,
    gone = gone,
  )
}

/**
 * `CompositionalLinearMeasure.computeExplicitMinCost`: the main-axis space a weighted child asks
 * for outright, its paddings plus its largest `widthIn`/`heightIn`/`required*` minimum.
 */
private fun RcLayoutNode.explicitMinimumCost(
  horizontal: Boolean,
  state: RcPlayerState,
  density: Density,
): Float {
  fun constraintPixels(word: RcFloatWord): Float {
    val value = state.resolve(word)
    if (!(value >= 0f) || !value.isFinite()) return 0f
    return rcDimensionConstraintDp(value, density.density, state.document.header.densityBehavior) *
      density.density
  }
  var minimum = 0f
  modifiers.ordered.asReversed().forEach { operation ->
    when (operation) {
      is RcPaddingModifier -> {
        val (first, second) =
          if (horizontal) operation.left to operation.right else operation.top to operation.bottom
        minimum +=
          state.dpTypedPixels(state.resolve(first), density).coerceAtLeast(0f) +
            state.dpTypedPixels(state.resolve(second), density).coerceAtLeast(0f)
      }
      is RcWidthInModifier ->
        if (horizontal) minimum = maxOf(minimum, constraintPixels(operation.minimum))
      is RcHeightInModifier ->
        if (!horizontal) minimum = maxOf(minimum, constraintPixels(operation.minimum))
      is RcDimensionConstraintsModifier -> {
        val matches =
          if (horizontal)
            operation.type == RcDimensionConstraintsModifier.HORIZONTAL ||
              operation.type == RcDimensionConstraintsModifier.REQUIRED_HORIZONTAL
          else
            operation.type == RcDimensionConstraintsModifier.VERTICAL ||
              operation.type == RcDimensionConstraintsModifier.REQUIRED_VERTICAL
        if (matches) minimum = maxOf(minimum, constraintPixels(operation.minimum))
      }
      else -> Unit
    }
  }
  return minimum
}

private fun resolveAlignByAnchor(
  modifier: RcAlignByModifier?,
  placeable: androidx.compose.ui.layout.Placeable,
  state: RcPlayerState,
): Float =
  when (modifier?.line?.referencedId) {
    null -> modifier?.line?.value ?: 0f
    RcAlignByModifier.FIRST_BASELINE_ID ->
      placeable[FirstBaseline].takeUnless { it == AlignmentLine.Unspecified }?.toFloat() ?: 0f
    RcAlignByModifier.LAST_BASELINE_ID ->
      placeable[LastBaseline].takeUnless { it == AlignmentLine.Unspecified }?.toFloat() ?: 0f
    else -> state.resolve(modifier.line)
  }

/** AndroidX RowLayout aligns all children, including unanchored ones, to the maximum anchor. */
internal fun alignByCrossPositions(
  totalSize: Int,
  maximumChildSize: Int,
  verticalPositioning: Int,
  anchors: List<Float>,
): IntArray {
  val maximumAnchor = anchors.maxOrNull() ?: 0f
  val base =
    when (androidXVerticalPosition(verticalPositioning)) {
      2 -> (totalSize - maximumChildSize) / 2f
      5 -> (totalSize - maximumChildSize).toFloat()
      else -> 0f
    }
  return IntArray(anchors.size) { index ->
    (base + maximumAnchor - anchors[index]).roundHalfUpToInt()
  }
}

private enum class RcCollapseOrientation {
  Horizontal,
  Vertical,
}

@Composable
private fun RcCollapsibleLayout(
  children: List<RcLayoutNode>,
  orientation: RcCollapseOrientation,
  collapse: RcCollapse,
  mainPositioning: Int,
  crossPositioning: Int,
  spacing: Int,
  modifier: Modifier,
  state: RcPlayerState,
  textMeasurer: TextMeasurer,
  images: MutableMap<Int, ImageBitmap>,
  theme: Int,
) {
  // One gate per child, which this layout's measure opens or shuts: a child it drops stays
  // composed (and measured) but is not placed.
  val parentGate = LocalRcPlacementGate.current
  val gates =
    remember(children.size, parentGate) { List(children.size) { RcPlacementGate(parentGate) } }
  // Measure version 5: `CompositionalLinearMeasure.measureCollapsible`.
  val compositional = state.compositionalMeasure()
  val density = androidx.compose.ui.platform.LocalDensity.current
  val specs =
    if (compositional) {
      children.map {
        it.linearChild(
          orientation == RcCollapseOrientation.Horizontal,
          state,
          density,
          ownVisibility = true,
        )
      }
    } else emptyList()
  Layout(
    content = {
      children.forEachIndexed { index, child ->
        key(rcStableKey(child.componentId)) {
          CompositionLocalProvider(LocalRcPlacementGate provides gates[index]) {
            // Keep one measurable per wire child even when its visibility modifier resolves to
            // gone.
            RcLayoutChild(
              child,
              state,
              textMeasurer,
              images,
              theme,
              modifier = if (compositional) Modifier.rcLinearChild(child.componentId) else Modifier,
            )
          }
        }
      }
    },
    modifier = modifier,
  ) { measurables, constraints ->
    if (compositional) {
      return@Layout rcCompositionalCollapsible(
        measurables,
        constraints,
        horizontal = orientation == RcCollapseOrientation.Horizontal,
        mainPositioning,
        crossPositioning,
        spacing,
        specs,
        alignLine = { alignBy, placeable -> rcAlignByLine(alignBy, state) { placeable[it] } },
        dropped = { index, dropped -> gates.getOrNull(index)?.drop(this, dropped) },
        collapsed = { collapse.collapse(this, it) },
      )
    }
    val childConstraints = constraints.copy(minWidth = 0, minHeight = 0)
    val weights = children.map { child ->
      val weightWord =
        if (orientation == RcCollapseOrientation.Horizontal) {
          child.modifiers.width?.takeIf { it.type == RcDimensionType.WEIGHT }?.value
        } else {
          child.modifiers.height?.takeIf { it.type == RcDimensionType.WEIGHT }?.value
        }
      // A weight that does not resolve to a number leaves the child unweighted (0 here), as in
      // a row or column; see [rcChildWeight].
      weightWord?.let { state.resolve(it).finiteOr(0f).coerceAtLeast(0f) } ?: 0f
    }
    // AndroidX measures an unweighted child before the fit test and leaves a weighted one
    // unmeasured — zero on the main axis — until the leftover space is distributed, so a weight
    // can never push an unweighted sibling out of the container.
    //
    // The fit test is against the child's *natural* size, so it measures with the main axis
    // unbounded — `computeVisibleChildren` passes `Float.MAX_VALUE` there. Measuring within the
    // container instead clamps an oversized child to exactly the space available, so it always
    // "fits": a 100 px child in a 60 px row was kept and drawn squeezed to 60 rather than dropped.
    // A kept child fits by construction, so its unbounded measurement is also its final one.
    val fitConstraints =
      if (orientation == RcCollapseOrientation.Horizontal) {
        childConstraints.copy(maxWidth = Constraints.Infinity)
      } else {
        childConstraints.copy(maxHeight = Constraints.Infinity)
      }
    val placeables = arrayOfNulls<Placeable>(measurables.size)
    measurables.forEachIndexed { index, measurable ->
      if (weights[index] <= 0f) placeables[index] = measurable.measure(fitConstraints)
    }
    val mainSizes = placeables.map {
      when {
        it == null -> 0
        orientation == RcCollapseOrientation.Horizontal -> it.width
        else -> it.height
      }
    }
    val priorities = children.map { child ->
      val priority = child.modifiers.collapsiblePriority
      val expectedOrientation =
        if (orientation == RcCollapseOrientation.Horizontal) {
          RcCollapsiblePriorityModifier.HORIZONTAL
        } else {
          RcCollapsiblePriorityModifier.VERTICAL
        }
      if (priority?.orientation == expectedOrientation) state.resolve(priority.priority)
      else Float.MAX_VALUE
    }
    val maximumMain =
      if (orientation == RcCollapseOrientation.Horizontal) constraints.maxWidth
      else constraints.maxHeight
    val retained = selectCollapsibleChildren(mainSizes, priorities, maximumMain)
    gates.forEachIndexed { index, gate -> gate.drop(this, !retained[index]) }
    val retainedIndices = retained.indices.filter { retained[it] }
    // A GONE child measures zero on the main axis, so it always "fits" and is always retained; it
    // still shows nothing. The container collapses when nothing it kept is visible.
    collapse.collapse(
      this,
      retainedIndices.none { index ->
        val visibility = children[index].modifiers.visibility
        visibility == null || androidXVisibility(state.integer(visibility.visibilityId) ?: 0) != 0
      },
    )
    // Distribute the main-axis space the retained unweighted children left, in proportion to each
    // retained weighted child's weight, and measure those children at their share.
    val totalWeight =
      retainedIndices.fold(0f) { total, index ->
        if (weights[index] > 0f) total + weights[index] else total
      }
    if (totalWeight > 0f) {
      // The gaps are laid out between the retained children, so they come out of the space the
      // weights divide — the vendored reference charges `neededSpacing` into `usedUnweighted` the
      // same way. Without this the shares fill the whole axis, the container constrains the result,
      // and the last child is clipped by exactly the total gap.
      val gaps = spacing * (retainedIndices.size - 1).coerceAtLeast(0)
      val usedUnweighted =
        retainedIndices.fold(gaps) { used, index ->
          if (weights[index] <= 0f) used + mainSizes[index] else used
        }
      val remaining = (maximumMain - usedUnweighted).coerceAtLeast(0)
      retainedIndices.forEach { index ->
        if (weights[index] <= 0f) return@forEach
        val share = (remaining * (weights[index] / totalWeight)).toInt().coerceAtLeast(0)
        placeables[index] =
          measurables[index].measure(
            if (orientation == RcCollapseOrientation.Horizontal) {
              childConstraints.copy(minWidth = share, maxWidth = share)
            } else {
              childConstraints.copy(minHeight = share, maxHeight = share)
            },
          )
      }
    }
    val retainedMainSizes =
      retainedIndices
        .map { index ->
          val placeable = requireNotNull(placeables[index])
          if (orientation == RcCollapseOrientation.Horizontal) placeable.width else placeable.height
        }
        .toIntArray()
    val retainedCrossSize =
      retainedIndices.maxOfOrNull { index ->
        val placeable = requireNotNull(placeables[index])
        if (orientation == RcCollapseOrientation.Horizontal) placeable.height else placeable.width
      } ?: 0
    val naturalMain =
      retainedMainSizes.sum() + spacing * (retainedMainSizes.size - 1).coerceAtLeast(0)
    val width =
      constraints.constrainWidth(
        if (orientation == RcCollapseOrientation.Horizontal) naturalMain else retainedCrossSize,
      )
    val height =
      constraints.constrainHeight(
        if (orientation == RcCollapseOrientation.Horizontal) retainedCrossSize else naturalMain,
      )
    val mainAvailable = if (orientation == RcCollapseOrientation.Horizontal) width else height
    val mainPositions =
      arrangeLinear(
        mainAvailable,
        retainedMainSizes,
        mainPositioning,
        spacing,
        reverse =
          orientation == RcCollapseOrientation.Horizontal && layoutDirection == LayoutDirection.Rtl,
      )
    val alignedCrossPositions =
      if (
        orientation == RcCollapseOrientation.Horizontal &&
          retainedIndices.any { children[it].modifiers.alignBy != null }
      ) {
        val retainedAnchors = retainedIndices.map { index ->
          resolveAlignByAnchor(
            children[index].modifiers.alignBy,
            requireNotNull(placeables[index]),
            state,
          )
        }
        alignByCrossPositions(height, retainedCrossSize, crossPositioning, retainedAnchors)
      } else {
        null
      }
    layout(width, height) {
      retainedIndices.forEachIndexed { retainedIndex, childIndex ->
        val placeable = requireNotNull(placeables[childIndex])
        val crossAvailable = if (orientation == RcCollapseOrientation.Horizontal) height else width
        val crossSize =
          if (orientation == RcCollapseOrientation.Horizontal) placeable.height else placeable.width
        val crossPosition =
          alignedCrossPositions?.get(retainedIndex)
            ?: arrangeLinear(
              crossAvailable,
              intArrayOf(crossSize),
              crossPositioning,
              spacing = 0,
              reverse =
                orientation == RcCollapseOrientation.Vertical &&
                  layoutDirection == LayoutDirection.Rtl,
            )[0]
        if (orientation == RcCollapseOrientation.Horizontal) {
          placeable.place(mainPositions[retainedIndex], crossPosition)
        } else {
          placeable.place(crossPosition, mainPositions[retainedIndex])
        }
      }
    }
  }
}

/** Whether a collapsible layout kept none of its children on its last measure. */
private class RcCollapse {
  /** The verdict of the last measure pass that was not a lookahead: what composition reads. */
  var collapsed by mutableStateOf(false)
    private set

  /**
   * The verdict of the last lookahead measure. A plain field: only the lookahead pass of
   * [goneWhenCollapsed] reads it, straight after the measure that writes it.
   */
  var lookaheadCollapsed = false
    private set

  /**
   * Records the verdict of a measure in [scope]'s pass. The lookahead and the approach pass measure
   * at different sizes while the bounds animate, and can disagree: writing both into one state
   * invalidated each pass from the other, and the two re-measured each other without end.
   */
  fun collapse(scope: androidx.compose.ui.layout.IntrinsicMeasureScope, collapsed: Boolean) {
    if (scope.isLookingAhead) lookaheadCollapsed = collapsed else this.collapsed = collapsed
  }

  /** The verdict for a measure in [scope]'s pass. */
  fun collapsedIn(scope: androidx.compose.ui.layout.IntrinsicMeasureScope): Boolean =
    if (scope.isLookingAhead) lookaheadCollapsed else collapsed
}

/**
 * Whether a collapsible layout's child is dropped: still composed and measured, but not placed, so
 * nothing in it can be tapped. Written by that layout's measure, read where a click is reported.
 */
private class RcPlacementGate(private val parent: RcPlacementGate?) {
  var dropped by mutableStateOf(false)
    private set

  /**
   * Records whether a measure in [scope]'s pass dropped the child. Only a pass that is not a
   * lookahead counts: it is what is placed, and so what can be tapped (see [RcCollapse.collapse]).
   */
  fun drop(scope: androidx.compose.ui.layout.IntrinsicMeasureScope, dropped: Boolean) {
    if (!scope.isLookingAhead) this.dropped = dropped
  }

  /** Dropped here or by an enclosing collapsible layout. */
  val hidden: Boolean
    get() = dropped || parent?.hidden == true
}

private val LocalRcPlacementGate = compositionLocalOf<RcPlacementGate?> { null }

/**
 * Makes a collapsible layout that kept nothing GONE: no space in its parent and nothing drawn,
 * background included.
 *
 * AndroidX's `computeVisibleChildren` marks the container itself GONE when no child fits, so it
 * contributes nothing to its parent and paints nothing. Only the collapsible's own measure knows
 * that, and it runs *inside* the size and decoration modifiers — an exact `width(60)` outside it
 * would still claim 60 px and the background would still paint across them. This sits outside the
 * whole chain: it measures the component, which is where the verdict is written, and then declines
 * to place it at all.
 */
private fun Modifier.goneWhenCollapsed(collapse: RcCollapse): Modifier =
  layout { measurable, constraints ->
    val placeable = measurable.measure(constraints)
    if (collapse.collapsedIn(this)) layout(0, 0) {}
    else layout(placeable.width, placeable.height) { placeable.place(0, 0) }
  }

/** AndroidX alpha18 priority sort and first-overflow cutoff; spacing is deliberately excluded. */
internal fun selectCollapsibleChildren(
  mainSizes: List<Int>,
  priorities: List<Float>,
  maximumMain: Int,
): BooleanArray {
  require(mainSizes.size == priorities.size)
  val retained = BooleanArray(mainSizes.size)
  val ranked =
    mainSizes.indices.sortedWith { left, right -> (priorities[right] - priorities[left]).toInt() }
  var used = 0
  for (index in ranked) {
    if (used + mainSizes[index] > maximumMain) break
    retained[index] = true
    used += mainSizes[index]
  }
  return retained
}

private fun RcTextLayout.composeTextAlign(): TextAlign = androidXTextAlign(textAlign)

internal fun androidXTextAlign(alignmentAndFlags: Int): TextAlign =
  when (val alignment = RcTextLayout.alignmentOf(alignmentAndFlags)) {
    RcTextLayout.ALIGN_LEFT -> TextAlign.Left
    RcTextLayout.ALIGN_RIGHT -> TextAlign.Right
    RcTextLayout.ALIGN_CENTER -> TextAlign.Center
    // AndroidPaintContext maps this alignment field to ALIGN_NORMAL. CoreText's property 17 is
    // the independent switch that enables inter-word/inter-character justification.
    RcTextLayout.ALIGN_JUSTIFY -> TextAlign.Start
    RcTextLayout.ALIGN_END -> TextAlign.End
    // ALIGN_START, and any value AndroidX does not name (the Lean oracle golds write 0): CoreText's
    // alignment switch falls through to its default, which places the run at the start.
    else -> TextAlign.Start
  }

private fun RcTextLayout.composeTextOverflow(): TextOverflow = androidXTextOverflow(overflow)

internal fun androidXTextOverflow(value: Int): TextOverflow =
  when (value) {
    RcTextLayout.OVERFLOW_VISIBLE -> TextOverflow.Visible
    RcTextLayout.OVERFLOW_ELLIPSIS -> TextOverflow.Ellipsis
    RcTextLayout.OVERFLOW_START_ELLIPSIS -> TextOverflow.StartEllipsis
    RcTextLayout.OVERFLOW_MIDDLE_ELLIPSIS -> TextOverflow.MiddleEllipsis
    // OVERFLOW_CLIP, and any value AndroidX does not name (the Lean oracle golds write 0):
    // CoreText clips whatever is not VISIBLE or an ellipsis.
    else -> TextOverflow.Clip
  }

internal fun androidXMaxLines(overflow: Int, maxLines: Int): Int =
  if (
    maxLines > 1 &&
      (overflow == RcTextLayout.OVERFLOW_CLIP || overflow == RcTextLayout.OVERFLOW_VISIBLE)
  ) {
    Int.MAX_VALUE
  } else {
    maxLines
  }

// A `CoreText` composes and measures through a couple of dozen of these lookups. Each scans the
// style list from the end in place: `filterIsInstance` first would allocate a filtered copy of the
// list per lookup, on every recomposition and measure of every text.
private inline fun <reified T : RcTextStyleProperty> List<RcTextStyleProperty>.lastProperty(
  id: Int,
): T? = lastOrNull { it is T && it.id == id } as T?

/**
 * How a shared element's copies fit its moving bounds while a version transition morphs it. A
 * container is laid out again at each size in between, so what it holds reflows. A text keeps its
 * own size, anchored as it is aligned: laid out again in between, a text whose words differ in the
 * two versions (a slide's title, a counter) wraps or clips at each width it passes and reads as
 * neither.
 */
@OptIn(ExperimentalSharedTransitionApi::class)
internal fun RcLayoutNode.sharedResizeMode(): SharedTransitionScope.ResizeMode {
  val align =
    when (this) {
      is RcLayoutNode.Text -> androidXTextAlign(operation.textAlign)
      is RcLayoutNode.CoreText ->
        androidXTextAlign(resolvedStyle.intProperty(9, RcTextLayout.ALIGN_LEFT))
      else -> return SharedTransitionScope.ResizeMode.RemeasureToBounds
    }
  val alignment =
    when (align) {
      TextAlign.Center -> Alignment.Center
      TextAlign.Right -> AbsoluteAlignment.CenterRight
      TextAlign.Left -> AbsoluteAlignment.CenterLeft
      TextAlign.End -> Alignment.CenterEnd
      else -> Alignment.CenterStart
    }
  return SharedTransitionScope.ResizeMode.scaleToBounds(ContentScale.None, alignment)
}

private fun List<RcTextStyleProperty>.intProperty(id: Int, default: Int): Int =
  lastProperty<RcTextStyleProperty.IntValue>(id)?.value ?: default

private fun List<RcTextStyleProperty>.floatProperty(id: Int, default: Float): RcFloatWord =
  lastProperty<RcTextStyleProperty.FloatValue>(id)?.value ?: RcFloatWord.literal(default)

internal fun List<RcTextStyleProperty>.booleanProperty(id: Int, default: Boolean): Boolean =
  lastProperty<RcTextStyleProperty.BooleanValue>(id)?.value ?: default

private fun List<RcTextStyleProperty>.intArrayProperty(id: Int): List<Int> =
  lastProperty<RcTextStyleProperty.IntArrayValue>(id)?.values.orEmpty()

private fun List<RcTextStyleProperty>.floatArrayProperty(id: Int): List<RcFloatWord> =
  lastProperty<RcTextStyleProperty.FloatArrayValue>(id)?.values.orEmpty()

/** Mirrors Component.Visibility, including the override-bit precedence used by AndroidX. */
internal fun androidXVisibility(value: Int): Int =
  when {
    value and 32 == 32 -> 1
    value and 16 == 16 -> 0
    value and 64 == 64 -> 2
    value == 1 -> 1
    value == 2 -> 2
    else -> 0
  }

/**
 * AndroidX's horizontal cross-axis switch: `BoxLayout`, `FitBoxLayout` and `ColumnLayout` handle
 * START (1), CENTER (2) and END (3), and every other value — 0 for "unset", or anything a newer or
 * odder producer writes — falls to the switch's default, which leaves the child at x = 0. The
 * player resolves those to START rather than refusing the document.
 */
internal fun androidXHorizontalPosition(value: Int): Int = if (value in 1..3) value else 1

/**
 * AndroidX's vertical cross-axis switch: `BoxLayout`, `FitBoxLayout`, `RowLayout` and `FlowLayout`
 * handle TOP (4), CENTER (2) and BOTTOM (5); every other value — including 0 and END (3), which is
 * a horizontal constant — falls to the default, y = 0. Resolved to TOP.
 */
internal fun androidXVerticalPosition(value: Int): Int =
  if (value == 2 || value == 4 || value == 5) value else 4

/**
 * `RowLayout`'s main-axis switch handles START, CENTER, END and the three SPACE_ values; TOP (4),
 * BOTTOM (5) and anything else fall to the default, tx = 0, which is START.
 */
internal fun androidXRowMainPosition(value: Int): Int =
  if (value in 1..3 || value in 6..8) value else 1

/**
 * `ColumnLayout`'s main-axis switch handles TOP, CENTER, BOTTOM and the three SPACE_ values; START
 * (1), END (3) and anything else fall to the default, ty = 0, which is TOP.
 */
internal fun androidXColumnMainPosition(value: Int): Int =
  if (value == 2 || value in 4..8) value else 4

internal fun boxAlignment(horizontal: Int, vertical: Int): Alignment =
  // Out-of-table values, 0 ("unset") included, resolve to the start/top that AndroidX's
  // `BoxLayout.internalLayoutMeasure` switch defaults leave a child at. See
  // [androidXHorizontalPosition] and [androidXVerticalPosition].
  when (androidXHorizontalPosition(horizontal) to androidXVerticalPosition(vertical)) {
    1 to 4 -> Alignment.TopStart
    2 to 4 -> Alignment.TopCenter
    3 to 4 -> Alignment.TopEnd
    1 to 2 -> Alignment.CenterStart
    2 to 2 -> Alignment.Center
    3 to 2 -> Alignment.CenterEnd
    1 to 5 -> Alignment.BottomStart
    2 to 5 -> Alignment.BottomCenter
    else -> Alignment.BottomEnd
  }

internal fun rowAlignment(vertical: Int): Alignment.Vertical =
  when (androidXVerticalPosition(vertical)) {
    2 -> Alignment.CenterVertically
    5 -> Alignment.Bottom
    else -> Alignment.Top
  }

internal fun columnAlignment(horizontal: Int): Alignment.Horizontal =
  when (androidXHorizontalPosition(horizontal)) {
    2 -> Alignment.CenterHorizontally
    3 -> Alignment.End
    else -> Alignment.Start
  }

private class RcHorizontalArrangement(
  private val positioning: Int,
  private val visualSpacing: Dp,
  override val spacing: Dp = visualSpacing,
) : Arrangement.Horizontal {
  override fun Density.arrange(
    totalSize: Int,
    sizes: IntArray,
    layoutDirection: LayoutDirection,
    outPositions: IntArray,
  ) {
    arrangeLinear(
      totalSize,
      sizes,
      positioning,
      visualSpacing.roundToPx(),
      reverse = layoutDirection == LayoutDirection.Rtl,
      outPositions = outPositions,
    )
  }
}

private class RcVerticalArrangement(private val positioning: Int, override val spacing: Dp) :
  Arrangement.Vertical {
  override fun Density.arrange(totalSize: Int, sizes: IntArray, outPositions: IntArray) {
    arrangeLinear(
      totalSize,
      sizes,
      positioning,
      spacing.roundToPx(),
      reverse = false,
      outPositions = outPositions,
    )
  }
}

/** Whether [positioning] is AndroidX's SPACE_BETWEEN, SPACE_EVENLY or SPACE_AROUND. */
internal fun isSpaceArrangement(positioning: Int): Boolean = positioning in 6..8

/**
 * The spacing a measure version 5 row or column measures and places with: `spacedBy`, except under
 * a SPACE_* arrangement, which distributes the free space instead (`CompositionalLinearMeasure
 * .effectiveMeasureSpacing`).
 */
internal fun compositionalSpacing(positioning: Int, spacing: Dp): Dp =
  if (isSpaceArrangement(positioning) || !(spacing.value > 0f)) 0.dp else spacing

/**
 * AndroidX `CompositionalLinearMeasure.placeLinear` main-axis positions, which follow Compose's
 * `Arrangement`: [spacing] is the measured gap (none under SPACE_*), SPACE_BETWEEN with one child
 * starts it, and the SPACE_* gaps never go negative.
 */
internal fun arrangeCompositional(
  totalSize: Int,
  sizes: IntArray,
  positioning: Int,
  spacing: Int,
  reverse: Boolean,
  outPositions: IntArray = IntArray(sizes.size),
): IntArray {
  require(outPositions.size >= sizes.size)
  if (sizes.isEmpty()) return outPositions
  val count = sizes.size
  val sum = sizes.sum().toFloat()
  val gap = if (isSpaceArrangement(positioning)) 0f else spacing.coerceAtLeast(0).toFloat()
  val gaps = gap * (count - 1)
  val free = (totalSize - sum).coerceAtLeast(0f)
  var step = gap
  val start =
    when (positioning) {
      2 -> (totalSize - (sum + gaps)) / 2f
      3,
      5 -> totalSize - (sum + gaps)
      6 -> {
        step = if (count > 1) free / (count - 1) else 0f
        0f
      }
      7 -> {
        step = free / (count + 1)
        step
      }
      8 -> {
        step = free / count
        step / 2f
      }
      else -> 0f
    }
  var current = start
  sizes.forEachIndexed { index, size ->
    val position = current.roundHalfUpToInt()
    outPositions[index] = if (reverse) totalSize - position - size else position
    current += size + step
  }
  return outPositions
}

/** AndroidX fields that are pixels in LEGACY/PIXELS documents and dp in DP documents. */
internal fun rcDpTypedPixels(value: Float, density: Float, densityBehavior: Int): Float =
  if (densityBehavior == RcHeader.DENSITY_BEHAVIOR_DP) value * density else value

/**
 * A `CoreText` / `TextLayout` font size, as remote-core's `updateVariables` resolves it: a literal
 * is dp-typed in a DP document and scaled by the host density, while a variable is taken as the
 * pixels it evaluates to. A size `Paint` ignores is Android's default ([rcTextSizePixels]).
 */
internal fun rcTextFontSizePixels(
  word: RcFloatWord,
  resolved: Float,
  density: Float,
  densityBehavior: Int,
): Float {
  val pixels =
    if (word.isNaNEncoded) resolved else rcDpTypedPixels(resolved, density, densityBehavior)
  return rcTextSizePixels(pixels)
}

private fun RcPlayerState.textFontSizePixels(word: RcFloatWord, density: Density): Float =
  rcTextFontSizePixels(word, resolve(word), density.density, document.header.densityBehavior)

private fun RcPlayerState.dpTypedPixels(value: Float, density: Density): Float =
  rcDpTypedPixels(value, density.density, document.header.densityBehavior)

private fun RcPlayerState.dpTypedDp(value: Float, density: Density): Dp =
  with(density) { dpTypedPixels(value, density).toDp() }

/** DimensionIn is the exception: AndroidX treats LEGACY and DP as dp, PIXELS as pixels. */
internal fun rcDimensionConstraintDp(value: Float, density: Float, densityBehavior: Int): Float =
  if (densityBehavior == RcHeader.DENSITY_BEHAVIOR_PIXELS) value / density else value

/** AndroidX RowLayout/ColumnLayout positioning, including its additive spacedBy behaviour. */
internal fun arrangeLinear(
  totalSize: Int,
  sizes: IntArray,
  positioning: Int,
  spacing: Int,
  reverse: Boolean,
  outPositions: IntArray = IntArray(sizes.size),
): IntArray {
  require(outPositions.size >= sizes.size)
  if (sizes.isEmpty()) return outPositions
  val childSize = sizes.sum().toFloat()
  val contentSize = childSize + spacing * (sizes.size - 1)
  var distributedGap = 0f
  var current =
    when (positioning) {
      // 0 is "unset": a container that states no positioning preference arranges from the start,
      // the same as the explicit start value (1 horizontally, 4 vertically).
      0,
      1,
      4 -> 0f
      2 -> (totalSize - contentSize) / 2f
      3,
      5 -> totalSize - contentSize
      6 -> {
        if (sizes.size > 1) distributedGap = (totalSize - childSize) / (sizes.size - 1)
        if (sizes.size == 1) (totalSize - contentSize) / 2f else 0f
      }
      7 -> {
        distributedGap = (totalSize - childSize) / (sizes.size + 1)
        distributedGap
      }
      8 -> {
        distributedGap = (totalSize - childSize) / sizes.size
        distributedGap / 2f
      }
      // Callers resolve out-of-table values per axis first (see [androidXRowMainPosition] and
      // [androidXColumnMainPosition]); anything still unknown starts at the origin, as AndroidX's
      // switch default does.
      else -> 0f
    }
  sizes.forEachIndexed { index, size ->
    val position = current.roundHalfUpToInt()
    outPositions[index] = if (reverse) totalSize - position - size else position
    current += size + spacing
    if (positioning in 6..8) current += distributedGap
  }
  return outPositions
}

@Composable
private fun Modifier.applyComponentModifiers(
  modifiers: RcLayoutModifiers,
  state: RcPlayerState,
  geometryComponentIds: List<Int>,
  fillMissingDimensions: Boolean,
  canvasOperations: List<RcLinkedNode>?,
  textMeasurer: TextMeasurer,
  images: MutableMap<Int, ImageBitmap>,
  theme: Int,
  modulateAlphaLayer: RcModulateAlphaLayer?,
  appliesSemantics: Boolean = true,
): Modifier {
  val density = androidx.compose.ui.platform.LocalDensity.current
  val offscreenTargets = LocalRcOffscreenTargets.current
  val captures = LocalRcComponentCaptures.current
  val typefaces = LocalRcTypefaces.current
  val documentFonts = LocalRcFonts.current
  val drawObserver = LocalRcDrawObserver.current
  val extensionSessions = LocalRcExtensionSessions.current
  val frameTime = LocalRcFrameTime.current
  val paintVersion = LocalRcPaintVersion.current
  // A `RippleModifier` is an `Indication` at its wire position, driven by the presses of the
  // component's clickable through this shared source (see `applyAndroidXRipple`).
  val rippleInteractions =
    if (modifiers.ordered.any { it is RcRippleModifier }) remember { MutableInteractionSource() }
    else null
  // The press handlers sit outside the component's padding and inside the offsets written before
  // them (see `applyPressHandlers`); the ripple is inside whatever padding and offset precede it.
  val pressInteractions =
    rcInsetPresses(
      rippleInteractions,
      if (rippleInteractions == null) Offset.Zero
      else rcRippleInset(modifiers, state, density, LocalLayoutDirection.current),
    )
  var result =
    if (modifiers.layoutComputes.isEmpty()) this
    else {
      val computeBase =
        if (modifiers.layoutComputes.any { it.operation.type == RcLayoutCompute.MEASURE }) {
          this.clipToBounds()
        } else {
          this
        }
      computeBase.applyLayoutComputes(modifiers, state)
    }
  // Measure version 5 evaluates the whole chain in declaration order, as Compose does: a
  // `widthIn` after a `width` narrows nothing the width has already fixed, and a second `width`
  // intersects with the first. Earlier versions apply the constraints first and the first
  // dimension of each axis only.
  val compositional = state.compositionalMeasure()
  // The viewport a `fillParentMax*` reads (measure version 5): the one the nearest scroll above
  // set, less the paddings applied since. Kept per chain position, as AndroidX's
  // `CompositionalMeasurePolicy` passes `vpW` and `vpH` down the chain: each scroll has a viewport
  // of
  // its own, which sets its axis to the incoming maximum when that is bounded and otherwise keeps
  // the one before it, and keeps the one before it on the other axis. A scroll's viewport is
  // written only in its own measure, before anything that reads it, so no two writers alternate and
  // no reader measures what it depends on: `verticalScroll -> fillParentMaxWidth ->
  // horizontalScroll` reads the width above, and `height(40) -> verticalScroll -> height(20) ->
  // verticalScroll` gives what is inside the 20px. The component's last scroll's viewport is the
  // one its children read.
  val viewportLocal = if (compositional) LocalRcViewport.current else null
  val ownViewport = viewportLocal?.takeIf { it.modifiers === modifiers }
  val scrollViewports =
    if (ownViewport == null) emptyList()
    else
      remember(ownViewport, modifiers.scrolls.size) {
        List(modifiers.scrolls.size) { index ->
          if (index == modifiers.scrolls.lastIndex) ownViewport
          else RcViewport(modifiers, ownViewport.parent)
        }
      }
  var chainViewport = if (ownViewport != null) ownViewport.parent else viewportLocal
  var viewportPaddingWidth = 0f
  var viewportPaddingHeight = 0f
  fun Modifier.applyViewport(index: Int): Modifier {
    val own = scrollViewports.getOrNull(index) ?: return this
    val vertical = modifiers.scrolls[index].operation.direction == RcScrollModifier.VERTICAL
    val before = chainViewport
    val paddingWidth = viewportPaddingWidth
    val paddingHeight = viewportPaddingHeight
    chainViewport = own
    viewportPaddingWidth = 0f
    viewportPaddingHeight = 0f
    fun kept(value: Int?, padding: Float): Int =
      if (value == null || value < 0) -1 else (value - padding).roundHalfUpToInt().coerceAtLeast(0)
    return layout { measurable, constraints ->
      own.set(
        this,
        width =
          if (!vertical && constraints.hasBoundedWidth) constraints.maxWidth
          else kept(before?.width(this), paddingWidth),
        height =
          if (vertical && constraints.hasBoundedHeight) constraints.maxHeight
          else kept(before?.height(this), paddingHeight),
      )
      val placeable = measurable.measure(constraints)
      layout(placeable.width, placeable.height) { placeable.place(0, 0) }
    }
  }
  if (!compositional) {
    modifiers.dimensionConstraints.forEach { constraint ->
      result = result.applyDimensionConstraint(constraint, state, density)
    }
  }
  if (fillMissingDimensions && modifiers.width == null) result = result.fillMaxWidth()
  if (fillMissingDimensions && modifiers.height == null) result = result.fillMaxHeight()
  var appliedWidth = false
  var appliedHeight = false
  var appliedCanvasOperations = false
  var graphicsLayerApplied = false
  var clipLayerApplied = false
  // The `ModulateAlpha` layer an offset is drawn into depends on where it is in the chain: before
  // the component's own graphics layer it is the enclosing one, after it the component's own, or
  // none once a clip layer (`RcClipRectModifier` / `RcRoundedClipRectModifier`) has been applied
  // or when the component's own layer has another strategy (see [RcModulateAlphaLayer]).
  val ownModulateAlphaLayer = modulateAlphaLayer.ownedBy(modifiers.graphicsLayer)
  // The paddings applied so far, in the whole pixels the chain applies them in: the canvas stream
  // undoes them (see [applyCanvasOperations]).
  var insetStart = 0
  var insetTop = 0
  var insetEnd = 0
  var insetBottom = 0

  /**
   * Appends the component's graphics layer the first time something that draws asks for it.
   *
   * Wire order puts the layer after the component's size and background modifiers, and a layer
   * appended there composites nothing: the background's `drawBehind` has already painted to the
   * parent canvas. Deferring it to just before the first drawing modifier puts the background, the
   * border and the canvas stream *inside* the layer, which is what the reference does — its layer
   * covers the component as a whole.
   */
  @Composable
  fun applyPendingGraphicsLayer(modifier: Modifier): Modifier {
    val layer = modifiers.graphicsLayer ?: return modifier
    if (graphicsLayerApplied) return modifier
    graphicsLayerApplied = true
    return modifier.applyGraphicsLayer(layer, state, ownModulateAlphaLayer)
  }

  val documentFunctions = LocalRcVisibilityFunctions.current?.definitions.orEmpty()

  val gateClockDraws = LocalRcGateClockDraws.current

  fun DrawScope.drawCanvasOperations(
    operations: List<RcLinkedNode>,
    clockGate: RcClockDrawGate,
    drawContent: DrawScope.() -> Unit,
  ) {
    run {
      clockGate.follow(frameTime) // Redraw with the clock; see [RcClockDrawGate].
      paintVersion?.intValue // And with repainted geometry; see [LocalRcPaintVersion].
      clockGate.observe(state) {
        rcTrace(RcTraceCategory.FRAME, "rc:drawCanvas") {
          drawOperations(
            operations,
            state,
            RcPaintState(typefaces, drawObserver, documentFonts, extensionSessions),
            mutableMapOf(),
            textMeasurer,
            images,
            RcFloatFunctionRuntime(documentFunctions),
            theme,
            filterTheme = true,
            offscreenTargets = offscreenTargets,
            drawContent = { drawContent() },
            active =
              geometryComponentIds.firstOrNull()?.let {
                RcActiveComponent(it, size, drawSelf = { drawContent() })
              },
            captures = captures,
          )
        }
      }
    }
  }
  fun Modifier.drawCanvas(operations: List<RcLinkedNode>, clockGate: RcClockDrawGate): Modifier =
    drawWithContent {
      val content = this
      drawCanvasOperations(operations, clockGate) { content.drawContent() }
    }

  /**
   * The component's canvas stream, as the reference paints `CanvasOperations`: after every modifier
   * decoration (backgrounds, borders, clips), so above them and inside the clips, and at the
   * component's full bounds, every padding undone. Applied last in the chain, it undoes the
   * paddings with a negative inset, and puts them back around the content it draws.
   */
  fun applyCanvasOperations(modifier: Modifier): Modifier {
    val operations = canvasOperations ?: return modifier
    appliedCanvasOperations = true
    val clockGate = RcClockDrawGate(gateClockDraws)
    val start = insetStart
    val top = insetTop
    val end = insetEnd
    val bottom = insetBottom
    if (start == 0 && top == 0 && end == 0 && bottom == 0)
      return modifier.drawCanvas(operations, clockGate)
    return modifier.drawWithContent {
      val ltr = layoutDirection == LayoutDirection.Ltr
      val left = (if (ltr) start else end).toFloat()
      val right = (if (ltr) end else start).toFloat()
      val content = this
      inset(-left, -top.toFloat(), -right, -bottom.toFloat()) {
        drawCanvasOperations(operations, clockGate) {
          inset(left, top.toFloat(), right, bottom.toFloat()) { content.drawContent() }
        }
      }
    }
  }

  val nestedClicks = modifiers.nestedClicks()
  val pressedClick = if (modifiers.clicks.isEmpty()) null else remember { RcPressedClick() }
  var pressHandlersApplied = false
  val pressProbe = LocalRcPressProbe.current?.takeIf { it.modifiers === modifiers }
  val clicksDeclined = LocalRcClicksDeclined.current

  /**
   * Appends the component's click and touch-action handlers, once, where the first of them is
   * written ([RcLayoutModifiers.pressHandlerPosition]), as Compose applies a `clickable` or
   * `pointerInput`: its hit area is the box of the chain at that point. A padding written before
   * the handler is outside it and takes no presses, one written after it is inside it and does; an
   * offset written before it moves where it is pressed and one written after it does not; a clip
   * written before it cuts it.
   *
   * `remote-core` differs on padding: it hit-tests the component's whole box whatever the order
   * (`Component.onClick` / `onTouchDown` test `contains(x, y)` against the layout box), and hands
   * the handler coordinates that leave out only the padding preceding it. This player does what
   * Compose UI does instead (`RC_CONFORMANCE_PUSHBACK.md` §27).
   *
   * The caller puts the graphics layer on first, so a press is transformed as the component is
   * drawn.
   */
  @Composable
  fun applyPressHandlers(modifier: Modifier): Modifier {
    if (pressHandlersApplied) return modifier
    pressHandlersApplied = true
    var handled =
      pressProbe?.let { probe -> modifier.onGloballyPositioned { probe.press = it } } ?: modifier
    // No indication on the clickable itself: AndroidX draws no press feedback unless the document
    // asks for a ripple, and Compose's default indication would wash the component on press, hover
    // and focus. When it does ask, the clickable's presses reach the ripple's `Indication` through
    // `pressInteractions`.
    if (clicksDeclined) {
      // Not visible, itself or through an ancestor: AndroidX's click modifiers decline the press
      // (`ClickModifierOperation.onClick` returns false unless `component.isVisible()`), and it
      // falls through to whatever is below. No handler at all, so Compose's hit test passes the
      // press on to the next sibling down rather than stopping at a disabled one.
    } else if (modifiers.clicks.any { it.type != RcClickActionType.CLICK }) {
      handled = handled.applyAndroidXMultiClick(modifiers.clicks, state, pressInteractions)
    } else if (pressedClick != null) {
      // One click is observed too: a new document may give it an inner one under the finger.
      handled =
        handled.then(RcPressedClickElement(modifiers.clicks, pressedClick)).clickable(
          interactionSource = pressInteractions,
          indication = null,
        ) {
          pressedClick.clicksToRun(modifiers.clicks).forEach(state::executeClick)
        }
    }
    if (modifiers.touchActions.isNotEmpty()) {
      handled = handled.applyAndroidXTouchActions(modifiers, state, geometryComponentIds)
    }
    return handled
  }

  // The first click's box is the `clickable`'s.
  var nestedClicksPlaced = 1
  var scrollsApplied = 0

  val rtl = nestedClicks.isNotEmpty() && LocalLayoutDirection.current == LayoutDirection.Rtl

  /** Whether the next inner click is written at [position] and before the next scroll. */
  fun nestedClickAt(position: Int): Boolean =
    nestedClicks.getOrNull(nestedClicksPlaced)?.let {
      it.position == position && it.scrollsBefore <= scrollsApplied
    } ?: false

  /**
   * Marks the box of each inner click at [position], [inset] from what is laid out here: a click
   * between two paddings is inside a run of them that is laid out as one.
   */
  fun placeNestedClicksAt(position: Int, inset: IntRect = IntRect.Zero) {
    if (clicksDeclined || pressedClick == null) return
    while (nestedClickAt(position)) {
      result = result.then(RcInnerClickElement(nestedClicksPlaced++, inset, pressedClick))
    }
  }

  /** The `ModulateAlpha` layer an offset appended now is drawn into, if any. */
  fun offsetDrawnInto(): RcModulateAlphaLayer? =
    if (clipLayerApplied) null
    else
      modulateAlphaLayer.drawnIntoOffset(modifiers.graphicsLayer, afterLayer = graphicsLayerApplied)

  // Every scroll at its place in the chain, as AndroidX's compositional measure applies each:
  // `verticalScroll -> horizontalScroll` scrolls both axes. Under inspection each reports the
  // offset it draws its content under, and the component publishes their sum.
  val scrollOffsets = if (LocalRcInspection.current) mutableListOf<State<Offset>>() else null
  fun scrollsAt(position: Int): Boolean =
    scrollsApplied < modifiers.scrolls.size &&
      modifiers.scrollPositions.getOrElse(scrollsApplied) { position } <= position

  @Composable
  fun applyScrollsAt(position: Int) {
    while (scrollsAt(position)) {
      // A layer still to come goes inside the scroll, and these boxes inside the layer.
      if (graphicsLayerApplied || modifiers.graphicsLayer == null) placeNestedClicksAt(position)
      val index = scrollsApplied++
      val scroll = modifiers.scrolls[index]
      result =
        result
          .applyViewport(index)
          .applyAndroidXScroll(scroll, state, geometryComponentIds, scrollOffsets)
      clipLayerApplied = true
      // Published once, where the first scroll sits; read when the semantics are, by which time
      // every later scroll has added its own offset.
      if (scrollsApplied == 1 && scrollOffsets != null) {
        result = result.semantics {
          rcScrollOffset = scrollOffsets.map { it.value }.reduce { sum, offset -> sum + offset }
        }
      }
    }
  }
  var operationIndex = 0
  while (operationIndex < modifiers.ordered.size) {
    if (scrollsAt(operationIndex)) applyScrollsAt(operationIndex)
    // The handlers at their wire position (see `applyPressHandlers`). Written at the same place as
    // a scroll, they go inside it, where the chain has always put them.
    if (modifiers.pressHandlerPosition == operationIndex) {
      result = applyPressHandlers(applyPendingGraphicsLayer(result))
    }
    placeNestedClicksAt(operationIndex)
    val operation = modifiers.ordered[operationIndex]
    if (operation is RcPaddingModifier && modifiers.pressHandlerPosition != null) {
      // The layer goes on outside the component's first padding when it has handlers, where it
      // went while the handlers did: a padding written before them must not move it inside.
      result = applyPendingGraphicsLayer(result)
    }
    result =
      when (operation) {
        is RcWidthModifier ->
          if (appliedWidth && !compositional) result
          else {
            appliedWidth = true
            if (compositional && operation.type == RcDimensionType.FILL_PARENT_MAX_WIDTH) {
              result.rcFillParentMax(
                horizontal = true,
                state.fillFraction(operation.value),
                chainViewport,
                viewportPaddingWidth,
              )
            } else if (compositional && operation.type == RcDimensionType.INTRINSIC_MIN) {
              // Measure version 5 fixes the width at what the rest of the chain asks for: Compose's
              // own intrinsic width (`CompositionalMeasurePolicy.evalIntrinsicChain`).
              result.rcIntrinsicSize(horizontal = true, max = false)
            } else if (compositional && operation.type == RcDimensionType.INTRINSIC_MAX) {
              result.rcIntrinsicSize(horizontal = true, max = true)
            } else result.applyWidth(operation, state, density)
          }
        is RcHeightModifier ->
          if (appliedHeight && !compositional) result
          else {
            appliedHeight = true
            if (compositional && operation.type == RcDimensionType.FILL_PARENT_MAX_HEIGHT) {
              result.rcFillParentMax(
                horizontal = false,
                state.fillFraction(operation.value),
                chainViewport,
                viewportPaddingHeight,
              )
            } else if (compositional && operation.type == RcDimensionType.INTRINSIC_MIN) {
              result.rcIntrinsicSize(horizontal = false, max = false)
            } else if (compositional && operation.type == RcDimensionType.INTRINSIC_MAX) {
              result.rcIntrinsicSize(horizontal = false, max = true)
            } else result.applyHeight(operation, state, density)
          }
        is RcWidthInModifier,
        is RcHeightInModifier,
        is RcDimensionConstraintsModifier ->
          if (compositional) result.applyDimensionConstraint(operation, state, density) else result
        is RcPaddingModifier -> {
          var left = 0f
          var top = 0f
          var right = 0f
          var bottom = 0f
          var next = operationIndex
          while (next < modifiers.ordered.size) {
            if (next > operationIndex && modifiers.breaksPaddingRunAt(next)) break
            val padding = modifiers.ordered[next] as? RcPaddingModifier ?: break
            if (next > operationIndex && nestedClickAt(next)) {
              placeNestedClicksAt(next, rcPaddingInset(left, top, right, bottom, rtl))
            }
            left += state.dpTypedPixels(state.resolve(padding.left), density)
            top += state.dpTypedPixels(state.resolve(padding.top), density)
            right += state.dpTypedPixels(state.resolve(padding.right), density)
            bottom += state.dpTypedPixels(state.resolve(padding.bottom), density)
            next++
          }
          operationIndex = next - 1
          viewportPaddingWidth += left.coerceAtLeast(0f) + right.coerceAtLeast(0f)
          viewportPaddingHeight += top.coerceAtLeast(0f) + bottom.coerceAtLeast(0f)
          insetStart += rcPaddingStartPixels(left)
          insetTop += rcPaddingStartPixels(top)
          insetEnd += rcPaddingEndPixels(left, right)
          insetBottom += rcPaddingEndPixels(top, bottom)
          result.rcPaddingPixels(left = left, top = top, right = right, bottom = bottom, density)
        }
        is RcOffsetModifier ->
          result.rcOffset(offsetDrawnInto()) { rcOffsetPixels(listOf(operation), state, density) }
        is RcZIndexModifier -> result.zIndex(state.resolve(operation.value))
        is RcBackgroundModifier,
        is RcBorderModifier ->
          applyPendingGraphicsLayer(result).applyPaintDecorator(operation, state)
        is RcClipRectModifier,
        is RcRoundedClipRectModifier -> {
          clipLayerApplied = true
          applyPendingGraphicsLayer(result).applyPaintDecorator(operation, state)
        }
        is RcRippleModifier ->
          applyPendingGraphicsLayer(result)
            .applyAndroidXRipple(
              interactions = checkNotNull(rippleInteractions),
              emitOwnPresses = modifiers.clicks.isEmpty(),
            )
        is RcGraphicsLayerModifier -> result
        is RcMarqueeModifier -> result.applyAndroidXMarquee(operation, state)
        is RcNoArg ->
          // The stream draws after every modifier (see [applyCanvasOperations]), not here.
          result
        else -> result
      }
    operationIndex++
  }
  if (scrollsAt(modifiers.ordered.size)) applyScrollsAt(modifiers.ordered.size)
  if (!appliedCanvasOperations) {
    // The layer goes on first so the canvas stream is drawn *inside* it: a component whose paint
    // arrives as canvas operations — `modifier_graphics_layer`'s scaled rect, the translation
    // tween's block — has nothing else for the layer to transform, and a layer applied after the
    // stream leaves the drawing untransformed.
    result = applyCanvasOperations(applyPendingGraphicsLayer(result))
  }
  // Handlers written after every modifier: around the content, inside the whole chain.
  if (
    !pressHandlersApplied && (modifiers.clicks.isNotEmpty() || modifiers.touchActions.isNotEmpty())
  ) {
    result = applyPressHandlers(applyPendingGraphicsLayer(result))
  }
  placeNestedClicksAt(modifiers.ordered.size)
  LocalRcContentInsetProbe.current
    ?.takeIf { it.modifiers === modifiers }
    ?.let { probe -> result = result.onPlaced { probe.inner = it } }
  if (appliesSemantics)
    modifiers.accessibility.forEach { semantics ->
      result =
        result.applyAccessibilitySemantics(
          semantics,
          state,
          hasClickAction = modifiers.clicks.isNotEmpty(),
        )
    }
  return result
}

/**
 * Compose's lambda `Modifier.offset`, placing its content with a layer of its own as that does,
 * except while [drawnInto] is a `ModulateAlpha` layer whose child layers miss its alpha
 * ([RcModulateAlphaLayer.childLayersMissAlpha]): then the content is placed without one, so the
 * alpha reaches it. That is decided each time the content is placed, so a layer whose alpha or blur
 * changes re-places it.
 *
 * The layer is what lets an animated offset move, or the content redraw, without redrawing what is
 * around it. Without it, a child that redraws often (a clock-driven canvas, say) records the whole
 * `ModulateAlpha` layer again each time; that is the price of fading it.
 *
 * [offset] is read when the content is placed, so a change re-places it without recomposing or
 * measuring; a new lambda instance only invalidates placement, as `OffsetPxNode`'s does. The start
 * edge mirrors in RTL either way.
 */
private fun Modifier.rcOffset(
  drawnInto: RcModulateAlphaLayer?,
  offset: Density.() -> IntOffset,
): Modifier = this then RcOffsetElement(offset, drawnInto)

private class RcOffsetElement(
  val offset: Density.() -> IntOffset,
  val drawnInto: RcModulateAlphaLayer?,
) : ModifierNodeElement<RcOffsetNode>() {
  override fun create(): RcOffsetNode = RcOffsetNode(offset, drawnInto)

  override fun update(node: RcOffsetNode) = node.update(offset, drawnInto)

  override fun equals(other: Any?): Boolean =
    other is RcOffsetElement && offset === other.offset && drawnInto === other.drawnInto

  override fun hashCode(): Int = 31 * offset.hashCode() + drawnInto.hashCode()

  override fun InspectorInfo.inspectableProperties() {
    name = "rcOffset"
    properties["insideModulateAlphaLayer"] = drawnInto != null
  }
}

private class RcOffsetNode(
  var offset: Density.() -> IntOffset,
  var drawnInto: RcModulateAlphaLayer?,
) : LayoutModifierNode, Modifier.Node() {
  override val shouldAutoInvalidate: Boolean = false

  fun update(offset: Density.() -> IntOffset, drawnInto: RcModulateAlphaLayer?) {
    if (this.offset !== offset || this.drawnInto !== drawnInto) invalidatePlacement()
    this.offset = offset
    this.drawnInto = drawnInto
  }

  override fun MeasureScope.measure(
    measurable: Measurable,
    constraints: Constraints,
  ): MeasureResult {
    val placeable = measurable.measure(constraints)
    return layout(placeable.width, placeable.height) {
      val value = offset()
      if (drawnInto?.childLayersMissAlpha == true) placeable.placeRelative(value.x, value.y)
      else placeable.placeRelativeWithLayer(value.x, value.y)
    }
  }
}

/** The whole pixels [offsets] move a component by, each rounded as its own modifier rounds it. */
private fun rcOffsetPixels(
  offsets: List<RcOffsetModifier>,
  state: RcPlayerState,
  density: Density,
): IntOffset {
  var x = 0
  var y = 0
  for (offset in offsets) {
    x += state.dpTypedPixels(state.resolve(offset.x), density).roundHalfUpToInt()
    y += state.dpTypedPixels(state.resolve(offset.y), density).roundHalfUpToInt()
  }
  return IntOffset(x, y)
}

/**
 * How far the component's ripple sits from its press handlers, which is what a press has to be
 * moved by to land in the ripple's own space.
 *
 * Both sit at their wire positions in the chain ([applyComponentModifiers]'s `applyPressHandlers`),
 * so this is where the chain puts the ripple less where it puts the handlers ([rcChainOrigin]): in
 * by the padding between them and moved by the offsets between them, either way round. Zero when
 * the component has no handler, and the ripple takes its own presses.
 */
private fun rcRippleInset(
  modifiers: RcLayoutModifiers,
  state: RcPlayerState,
  density: Density,
  layoutDirection: LayoutDirection,
): Offset {
  val ripple = modifiers.ordered.indexOfFirst { it is RcRippleModifier }
  val handler = modifiers.pressHandlerPosition
  if (ripple < 0 || handler == null) return Offset.Zero
  val rippleAt = rcChainOrigin(modifiers, ripple, state, density, layoutDirection)
  val handlerAt = rcChainOrigin(modifiers, handler, state, density, layoutDirection)
  return Offset((rippleAt.x - handlerAt.x).toFloat(), (rippleAt.y - handlerAt.y).toFloat())
}

/**
 * Where the chain of [modifiers] puts what it applies after its first [end] operations, from the
 * component's top left corner, in physical whole pixels: the start and top of each run of padding
 * before it and each offset before it, summed and rounded as the chain applies them.
 *
 * A press is physical and the chain is not: it applies the wire's left and right padding as start
 * and end, and `Modifier.offset` runs its x from the start edge. So under [LayoutDirection.Rtl] the
 * padding on the left is each run's *end*, and an offset moves the other way. [end] is a place a
 * run of padding ends at: an operation that is not padding, or where the chain breaks the run
 * ([breaksPaddingRunAt]).
 */
private fun rcChainOrigin(
  modifiers: RcLayoutModifiers,
  end: Int,
  state: RcPlayerState,
  density: Density,
  layoutDirection: LayoutDirection,
): IntOffset {
  val rtl = layoutDirection == LayoutDirection.Rtl
  var x = 0
  var y = 0
  var index = 0
  while (index < end) {
    val operation = modifiers.ordered[index]
    if (operation is RcPaddingModifier) {
      var left = 0f
      var top = 0f
      var right = 0f
      var next = index
      while (next < end) {
        if (next > index && modifiers.breaksPaddingRunAt(next)) break
        val padding = modifiers.ordered[next] as? RcPaddingModifier ?: break
        left += state.dpTypedPixels(state.resolve(padding.left), density)
        top += state.dpTypedPixels(state.resolve(padding.top), density)
        right += state.dpTypedPixels(state.resolve(padding.right), density)
        next++
      }
      x += if (rtl) rcPaddingEndPixels(left, right) else rcPaddingStartPixels(left)
      y += rcPaddingStartPixels(top)
      index = next
      continue
    }
    if (operation is RcOffsetModifier) {
      val shift = rcOffsetPixels(listOf(operation), state, density)
      x += if (rtl) -shift.x else shift.x
      y += shift.y
    }
    index++
  }
  return IntOffset(x, y)
}

/**
 * Whether the chain ends a run of padding before operation [index]: where the scroll or the press
 * handlers go on, which sit between the paddings on either side of them.
 */
internal fun RcLayoutModifiers.breaksPaddingRunAt(index: Int): Boolean =
  index in scrollPositions || pressHandlerPosition == index

/**
 * An interaction source whose presses reach [target] moved by [inset]: the presses of a handler in
 * the component's space, for an indication [inset] inside it. [target] itself when there is nothing
 * to move.
 */
@Composable
private fun rcInsetPresses(
  target: MutableInteractionSource?,
  inset: Offset,
): MutableInteractionSource? {
  if (target == null || inset == Offset.Zero) return target
  val source = remember(target) { MutableInteractionSource() }
  val currentInset by rememberUpdatedState(inset)
  LaunchedEffect(source, target) {
    val presses = mutableMapOf<PressInteraction.Press, PressInteraction.Press>()
    source.interactions.collect { interaction ->
      when (interaction) {
        is PressInteraction.Press -> {
          val moved = PressInteraction.Press(interaction.pressPosition - currentInset)
          presses[interaction] = moved
          target.emit(moved)
        }
        is PressInteraction.Release ->
          presses.remove(interaction.press)?.let { target.emit(PressInteraction.Release(it)) }
        is PressInteraction.Cancel ->
          presses.remove(interaction.press)?.let { target.emit(PressInteraction.Cancel(it)) }
        else -> target.emit(interaction)
      }
    }
  }
  return source
}

/**
 * Compose's `padding`, fed whole-pixel edges.
 *
 * AndroidX keeps padding in physical pixels until measure, then rounds the combined inset on each
 * axis. Compose's Dp padding rounds each edge independently, which adds a pixel whenever both wire
 * edges end in .5 (for example 31.5px + 31.5px must occupy 63px, not 64px). So the start edge is
 * rounded on its own and the end edge takes the rest of the rounded total. Whole pixels survive the
 * Dp round trip exactly, and the combined inset matches AndroidX.
 */
private fun Modifier.rcPaddingPixels(
  left: Float,
  top: Float,
  right: Float,
  bottom: Float,
  density: Density,
): Modifier {
  val start = rcPaddingStartPixels(left)
  val topEdge = rcPaddingStartPixels(top)
  val end = rcPaddingEndPixels(left, right)
  val bottomEdge = rcPaddingEndPixels(top, bottom)
  return with(density) {
    this@rcPaddingPixels.padding(
      start = start.toDp(),
      top = topEdge.toDp(),
      end = end.toDp(),
      bottom = bottomEdge.toDp(),
    )
  }
}

/**
 * The whole pixels [rcPaddingPixels] insets each side by, the left and right ones as drawn: the
 * wire's left is the start, so in right-to-left layout it is the physical right.
 */
private fun rcPaddingInset(
  left: Float,
  top: Float,
  right: Float,
  bottom: Float,
  rtl: Boolean,
): IntRect {
  val start = rcPaddingStartPixels(left)
  val end = rcPaddingEndPixels(left, right)
  return IntRect(
    left = if (rtl) end else start,
    top = rcPaddingStartPixels(top),
    right = if (rtl) start else end,
    bottom = rcPaddingEndPixels(top, bottom),
  )
}

/** The leading edge (start, or top) of a padding run, in the whole pixels the chain applies. */
private fun rcPaddingStartPixels(first: Float): Int = rcPaddingEdge(first).roundHalfUpToInt()

/** The trailing edge (end, or bottom): what the rounded total leaves after the leading edge. */
private fun rcPaddingEndPixels(first: Float, second: Float): Int =
  rcCombinedPaddingPixels(first, second) - rcPaddingStartPixels(first)

internal fun rcCombinedPaddingPixels(first: Float, second: Float): Int =
  (rcPaddingEdge(first) + rcPaddingEdge(second)).roundHalfUpToInt()

/** A padding edge in pixels, a negative or NaN one as none: Compose rounds a NaN `Dp` to 0 px. */
private fun rcPaddingEdge(pixels: Float): Float = if (pixels > 0f) pixels else 0f

/** Publishes the pointer position to the document, as AndroidX does on every touch event. */
private data class RcTouchPositionElement(
  val state: RcPlayerState,
  val documentWidth: Float,
  val documentHeight: Float,
  val onRepaint: () -> Unit,
) : ModifierNodeElement<RcTouchPositionNode>() {
  override fun create(): RcTouchPositionNode =
    RcTouchPositionNode(state, documentWidth, documentHeight, onRepaint)

  override fun update(node: RcTouchPositionNode) {
    node.state = state
    node.documentWidth = documentWidth
    node.documentHeight = documentHeight
    node.onRepaint = onRepaint
  }

  override fun InspectorInfo.inspectableProperties() {
    name = "androidXTouchPosition"
  }
}

/**
 * Observes, and never consumes: runs on the initial pass so a component that handles the same
 * pointer still sees it, and the position is already published when its actions read it.
 *
 * Stops for the rest of a gesture once something outside the player takes it — a scrolling list the
 * player sits in, dragging it, whether it consumes the moves on its own initial pass (before the
 * player sees them) or on the main pass (after the document has). AndroidX's View player gets
 * `ACTION_CANCEL` at that point and no further events, so the document keeps the last position it
 * saw; publishing on would recompose the player on every frame of the scroll.
 */
private class RcTouchPositionNode(
  var state: RcPlayerState,
  var documentWidth: Float,
  var documentHeight: Float,
  var onRepaint: () -> Unit,
) : Modifier.Node(), PointerInputModifierNode {
  /** An ancestor consumed a move of the current gesture. */
  private var cancelled = false

  /** Whether the event was already consumed when the initial pass reached the player. */
  private var consumedAbove = false

  /**
   * Whether the document's own components consumed the event: they see it on the main pass before
   * the player does, and after every ancestor's initial pass.
   */
  private var consumedWithin = false

  override fun onPointerEvent(pointerEvent: PointerEvent, pass: PointerEventPass, bounds: IntSize) {
    when (pass) {
      PointerEventPass.Initial -> {
        // Every pointer down for the first time: a new gesture.
        if (pointerEvent.changes.none { it.previousPressed }) cancelled = false
        // An ancestor can take the gesture on its own initial pass, as a scrolling list does once
        // it is dragging: every move then reaches the player already consumed.
        consumedAbove = pointerEvent.changes.any { it.isConsumed }
        if (pointerEvent.changes.any { it.movedAndConsumed() }) cancelled = true
        if (!cancelled) publish(pointerEvent, bounds)
      }
      PointerEventPass.Main ->
        consumedWithin = !consumedAbove && pointerEvent.changes.any { it.isConsumed }
      PointerEventPass.Final ->
        if (!consumedWithin && pointerEvent.changes.any { it.movedAndConsumed() }) {
          cancelled = true
        }
    }
  }

  private fun PointerInputChange.movedAndConsumed(): Boolean =
    pressed && isConsumed && position != previousPosition

  private fun publish(pointerEvent: PointerEvent, bounds: IntSize) {
    val change =
      pointerEvent.changes.firstOrNull { it.pressed || it.changedToUpIgnoreConsumed() } ?: return
    val transform =
      computeRootTransform(
        documentWidth = documentWidth,
        documentHeight = documentHeight,
        viewportWidth = bounds.width.toFloat(),
        viewportHeight = bounds.height.toFloat(),
        behavior = state.rootContentBehavior,
      )
    val x = (change.position.x - transform.translateX) / transform.scaleX
    val y = (change.position.y - transform.translateY) / transform.scaleY
    if (state.publishTouchPosition(x, y)) onRepaint()
  }

  override fun onCancelPointerInput() = Unit
}

private fun Modifier.applyAndroidXClickAreas(
  areas: List<RcClickArea>,
  state: RcPlayerState,
  documentWidth: Float,
  documentHeight: Float,
  rootContentBehavior: RcRootContentBehavior?,
): Modifier =
  if (areas.isEmpty()) this
  else then(RcClickAreasElement(areas, state, documentWidth, documentHeight, rootContentBehavior))

private data class RcClickAreasElement(
  val areas: List<RcClickArea>,
  val state: RcPlayerState,
  val documentWidth: Float,
  val documentHeight: Float,
  val rootContentBehavior: RcRootContentBehavior?,
) : ModifierNodeElement<RcClickAreasNode>() {
  override fun create(): RcClickAreasNode =
    RcClickAreasNode(areas, state, documentWidth, documentHeight, rootContentBehavior)

  override fun update(node: RcClickAreasNode) {
    node.areas = areas
    node.state = state
    node.documentWidth = documentWidth
    node.documentHeight = documentHeight
    node.rootContentBehavior = rootContentBehavior
    node.invalidateSemantics()
  }

  override fun InspectorInfo.inspectableProperties() {
    name = "androidXClickAreas"
  }
}

private class RcClickAreasNode(
  var areas: List<RcClickArea>,
  var state: RcPlayerState,
  var documentWidth: Float,
  var documentHeight: Float,
  var rootContentBehavior: RcRootContentBehavior?,
) :
  Modifier.Node(),
  PointerInputModifierNode,
  SemanticsModifierNode,
  CompositionLocalConsumerModifierNode {
  private var pressed = false
  private var longPressed = false
  private var downPosition = Offset.Zero
  private var pendingClickPosition = Offset.Zero
  private var waitingForSecondClick = false
  private var longPressJob: Job? = null
  private var singleClickJob: Job? = null

  override fun onPointerEvent(pointerEvent: PointerEvent, pass: PointerEventPass, bounds: IntSize) {
    if (pass != PointerEventPass.Main) return
    val down = pointerEvent.changes.firstOrNull { it.changedToDownIgnoreConsumed() }
    if (!pressed && down != null) {
      pressed = true
      longPressed = false
      downPosition = down.position
      longPressJob?.cancel()
      longPressJob = coroutineScope.launch {
        delay(currentValueOf(LocalViewConfiguration).longPressTimeoutMillis)
        if (pressed) {
          pressed = false
          longPressed = true
          waitingForSecondClick = false
          singleClickJob?.cancel()
        }
      }
    }
    if (
      pressed &&
        pointerEvent.changes.any {
          it.pressed &&
            (it.position - downPosition).getDistance() >
              currentValueOf(LocalViewConfiguration).touchSlop
        }
    ) {
      pressed = false
      longPressJob?.cancel()
    }
    if (pressed && pointerEvent.changes.isNotEmpty() && pointerEvent.changes.all { !it.pressed }) {
      pressed = false
      longPressJob?.cancel()
      val up = pointerEvent.changes.firstOrNull { it.changedToUpIgnoreConsumed() }
      if (!longPressed && up != null) completeClick(up.position, bounds)
    }
  }

  override fun onCancelPointerInput() {
    pressed = false
    longPressJob?.cancel()
  }

  override fun onDetach() {
    pressed = false
    waitingForSecondClick = false
    longPressJob?.cancel()
    singleClickJob?.cancel()
  }

  override fun SemanticsPropertyReceiver.applySemantics() {
    val descriptions = areas.mapNotNull { state.text(it.contentDescriptionId) }
    if (descriptions.isNotEmpty()) contentDescription = descriptions.joinToString(", ")
    role = Role.Button
    areas.firstOrNull()?.let { first ->
      onClick {
        state.executeClickArea(first)
        true
      }
    }
    customActions = areas.map { area ->
      CustomAccessibilityAction(
        label = state.text(area.contentDescriptionId).orEmpty(),
        action = {
          state.executeClickArea(area)
          true
        },
      )
    }
  }

  private fun completeClick(position: Offset, bounds: IntSize) {
    if (waitingForSecondClick) {
      waitingForSecondClick = false
      singleClickJob?.cancel()
      return
    }
    waitingForSecondClick = true
    val transform =
      computeRootTransform(
        documentWidth = documentWidth,
        documentHeight = documentHeight,
        viewportWidth = bounds.width.toFloat(),
        viewportHeight = bounds.height.toFloat(),
        behavior = rootContentBehavior,
      )
    pendingClickPosition =
      Offset(
        (position.x - transform.translateX) / transform.scaleX,
        (position.y - transform.translateY) / transform.scaleY,
      )
    singleClickJob = coroutineScope.launch {
      delay(currentValueOf(LocalViewConfiguration).doubleTapTimeoutMillis)
      if (waitingForSecondClick) {
        waitingForSecondClick = false
        state.executeClickAreasAt(pendingClickPosition.x, pendingClickPosition.y)
      }
    }
  }
}

/** AndroidX player-view's 21-entry haptic table mapped to the portable CMP vocabulary. */
internal fun HapticFeedback.performAndroidXHaptic(type: RcHapticType) {
  val composeType =
    when (type.wireValue % 21) {
      0 -> null
      1 -> HapticFeedbackType.LongPress
      2 -> HapticFeedbackType.VirtualKey
      3 -> HapticFeedbackType.KeyboardTap
      4 -> HapticFeedbackType.SegmentTick
      5 -> HapticFeedbackType.ContextClick
      6,
      7 -> HapticFeedbackType.KeyboardTap
      8 -> HapticFeedbackType.VirtualKey
      9 -> HapticFeedbackType.TextHandleMove
      10 -> HapticFeedbackType.GestureThresholdActivate
      11 -> HapticFeedbackType.GestureEnd
      12 -> HapticFeedbackType.Confirm
      13 -> HapticFeedbackType.Reject
      14 -> HapticFeedbackType.ToggleOn
      15 -> HapticFeedbackType.ToggleOff
      16 -> HapticFeedbackType.GestureThresholdActivate
      17 -> HapticFeedbackType.GestureEnd
      18 -> HapticFeedbackType.GestureThresholdActivate
      19 -> HapticFeedbackType.SegmentTick
      20 -> HapticFeedbackType.SegmentFrequentTick
      else -> error("Negative AndroidX haptic type ${type.wireValue}")
    }
  if (composeType != null) performHapticFeedback(composeType)
}

/**
 * `MultiClickModifier`s: one recogniser for every block of a component, so single, long and double
 * clicks cannot compete, with `CLICK` blocks running as the single click.
 *
 * This stays hand-rolled rather than `combinedClickable`, which was tried and broke two binding
 * conformance checks (`interactivity_multi_click_types`): `combinedClickable` ignores a second tap
 * that lands within `doubleTapMinTimeMillis` of the first, and treats a press that starts inside
 * the double-tap window as a second-tap candidate that can no longer long-press. The reference
 * player has neither rule. Press feedback still goes through Compose: presses are emitted into
 * [interactionSource], which drives the ripple `Indication` when the document asks for one.
 */
@Composable
private fun Modifier.applyAndroidXMultiClick(
  blocks: List<RcClickActionBlock>,
  state: RcPlayerState,
  interactionSource: MutableInteractionSource?,
): Modifier {
  val hapticFeedback = LocalHapticFeedback.current
  return then(RcMultiClickElement(blocks, state, hapticFeedback, interactionSource))
}

private data class RcMultiClickElement(
  val blocks: List<RcClickActionBlock>,
  val state: RcPlayerState,
  val hapticFeedback: HapticFeedback,
  val interactionSource: MutableInteractionSource?,
) : ModifierNodeElement<RcMultiClickNode>() {
  override fun create(): RcMultiClickNode =
    RcMultiClickNode(blocks, state, hapticFeedback, interactionSource)

  override fun update(node: RcMultiClickNode) {
    node.blocks = blocks
    node.state = state
    node.hapticFeedback = hapticFeedback
    if (node.interactionSource != interactionSource) {
      node.cancelPress()
      node.interactionSource = interactionSource
    }
    node.invalidateSemantics()
  }

  override fun InspectorInfo.inspectableProperties() {
    name = "androidXMultiClick"
  }
}

private class RcMultiClickNode(
  var blocks: List<RcClickActionBlock>,
  var state: RcPlayerState,
  var hapticFeedback: HapticFeedback,
  var interactionSource: MutableInteractionSource?,
) :
  Modifier.Node(),
  PointerInputModifierNode,
  SemanticsModifierNode,
  CompositionLocalConsumerModifierNode {
  private var pressed = false
  private var longPressDispatched = false
  private var downPosition = Offset.Zero
  private var waitingForSecondClick = false
  private var longPressJob: Job? = null
  private var singleClickJob: Job? = null
  private var press: PressInteraction.Press? = null

  override fun onPointerEvent(pointerEvent: PointerEvent, pass: PointerEventPass, bounds: IntSize) {
    if (pass != PointerEventPass.Main) return
    val down = pointerEvent.changes.firstOrNull { it.changedToDownIgnoreConsumed() }
    if (!pressed && down != null) {
      pressed = true
      longPressDispatched = false
      downPosition = down.position
      startPress(down.position)
      longPressJob?.cancel()
      if (longActions.isNotEmpty()) {
        longPressJob = coroutineScope.launch {
          delay(currentValueOf(LocalViewConfiguration).longPressTimeoutMillis)
          if (pressed) {
            pressed = false
            longPressDispatched = true
            waitingForSecondClick = false
            singleClickJob?.cancel()
            endPress()
            dispatch(longActions)
            hapticFeedback.performHapticFeedback(HapticFeedbackType.LongPress)
          }
        }
      }
    }
    if (
      pressed &&
        pointerEvent.changes.any {
          it.pressed &&
            (it.position - downPosition).getDistance() >
              currentValueOf(LocalViewConfiguration).touchSlop
        }
    ) {
      pressed = false
      longPressJob?.cancel()
      cancelPress()
    }
    if (pressed && pointerEvent.changes.isNotEmpty() && pointerEvent.changes.all { !it.pressed }) {
      pressed = false
      longPressJob?.cancel()
      endPress()
      if (!longPressDispatched && pointerEvent.changes.all { it.changedToUpIgnoreConsumed() }) {
        completeClick()
      }
    }
  }

  override fun onCancelPointerInput() {
    pressed = false
    longPressJob?.cancel()
    cancelPress()
  }

  override fun onDetach() {
    longPressJob?.cancel()
    singleClickJob?.cancel()
    pressed = false
    waitingForSecondClick = false
    cancelPress()
  }

  private fun startPress(position: Offset) {
    cancelPress()
    val source = interactionSource ?: return
    press = PressInteraction.Press(position).also(source::tryEmit)
  }

  private fun endPress() {
    press?.let { interactionSource?.tryEmit(PressInteraction.Release(it)) }
    press = null
  }

  fun cancelPress() {
    press?.let { interactionSource?.tryEmit(PressInteraction.Cancel(it)) }
    press = null
  }

  override fun SemanticsPropertyReceiver.applySemantics() {
    role = Role.Button
    onClick {
      dispatch(singleActions)
      performSingleHaptic()
      true
    }
    if (longActions.isNotEmpty()) {
      onLongClick {
        dispatch(longActions)
        hapticFeedback.performHapticFeedback(HapticFeedbackType.LongPress)
        true
      }
    }
  }

  private fun completeClick() {
    if (doubleActions.isEmpty()) {
      dispatch(singleActions)
      performSingleHaptic()
    } else if (waitingForSecondClick) {
      waitingForSecondClick = false
      singleClickJob?.cancel()
      dispatch(doubleActions)
      hapticFeedback.performHapticFeedback(HapticFeedbackType.KeyboardTap)
    } else {
      waitingForSecondClick = true
      singleClickJob = coroutineScope.launch {
        delay(currentValueOf(LocalViewConfiguration).doubleTapTimeoutMillis)
        if (waitingForSecondClick) {
          waitingForSecondClick = false
          dispatch(singleActions)
          performSingleHaptic()
        }
      }
    }
  }

  private fun dispatch(actions: List<RcClickActionBlock>) {
    actions.forEach(state::executeClick)
  }

  private fun performSingleHaptic() {
    if (singleActions.any { it.type == RcClickActionType.SINGLE }) {
      hapticFeedback.performHapticFeedback(HapticFeedbackType.KeyboardTap)
    }
  }

  private val singleActions: List<RcClickActionBlock>
    get() = blocks.filter {
      it.type == RcClickActionType.CLICK || it.type == RcClickActionType.SINGLE
    }

  private val longActions: List<RcClickActionBlock>
    get() = blocks.filter { it.type == RcClickActionType.LONG }

  private val doubleActions: List<RcClickActionBlock>
    get() = blocks.filter { it.type == RcClickActionType.DOUBLE }
}

private fun Modifier.applyAndroidXTouchActions(
  modifiers: RcLayoutModifiers,
  state: RcPlayerState,
  componentIds: List<Int>,
): Modifier = then(RcTouchActionsElement(modifiers.touchActions, state, componentIds))

private data class RcTouchActionsElement(
  val actions: List<RcTouchActionBlock>,
  val state: RcPlayerState,
  val componentIds: List<Int>,
) : ModifierNodeElement<RcTouchActionsNode>() {
  override fun create(): RcTouchActionsNode = RcTouchActionsNode(actions, state, componentIds)

  override fun update(node: RcTouchActionsNode) {
    if (node.actions != actions || node.state !== state) node.onCancelPointerInput()
    node.actions = actions
    node.state = state
    node.componentIds = componentIds
  }

  override fun InspectorInfo.inspectableProperties() {
    name = "androidXTouchActions"
  }
}

private class RcTouchActionsNode(
  var actions: List<RcTouchActionBlock>,
  var state: RcPlayerState,
  var componentIds: List<Int>,
) : Modifier.Node(), PointerInputModifierNode {
  private var pointer: PointerId? = null

  override fun onPointerEvent(pointerEvent: PointerEvent, pass: PointerEventPass, bounds: IntSize) {
    if (pass == PointerEventPass.Initial && pointer == null) {
      pointerEvent.changes
        .firstOrNull { it.changedToDownIgnoreConsumed() }
        ?.let {
          pointer = it.id
          dispatch(RcTouchActionType.DOWN)
        }
    }
    if (pass != PointerEventPass.Final) return
    val change = pointerEvent.changes.firstOrNull { it.id == pointer } ?: return
    when {
      change.changedToUpIgnoreConsumed() -> finish(RcTouchActionType.UP)
      !change.pressed -> finish(RcTouchActionType.CANCEL)
      // A drag a child or a scroll took cancels; one the component's own touch expression took (a
      // slider) is still this component's touch, and releases with UP as in AndroidX.
      change.isConsumed &&
        change.position != change.previousPosition &&
        !isOwnTouchExpressionDrag(change.id, componentIds) -> finish(RcTouchActionType.CANCEL)
    }
  }

  override fun onCancelPointerInput() {
    finish(RcTouchActionType.CANCEL)
  }

  override fun onDetach() {
    finish(RcTouchActionType.CANCEL)
  }

  private fun finish(type: RcTouchActionType) {
    if (pointer == null) return
    pointer = null
    dispatch(type)
  }

  private fun dispatch(type: RcTouchActionType) {
    actions.filter { it.type == type }.forEach(state::executeTouch)
  }
}

/**
 * `MarqueeModifierOperation` carries exactly `basicMarquee`'s parameters, and AndroidX's embedded
 * Compose player maps it onto `basicMarquee` unconditionally; so does this. Spacing is a dp-typed
 * field (pixels in LEGACY/PIXELS documents) that may be a variable; velocity is dp per second.
 */
@Composable
private fun Modifier.applyAndroidXMarquee(
  operation: RcMarqueeModifier,
  state: RcPlayerState,
): Modifier {
  val density = androidx.compose.ui.platform.LocalDensity.current
  val spacing = state.dpTypedDp(state.resolve(operation.spacing), density)
  // The sign stays: basicMarquee runs a negative velocity backwards, as AndroidX's Compose player
  // does. NaN, an infinity or 0 hold still; basicMarquee would loop 0 ms tweens on the first two.
  val velocity = state.resolve(operation.velocity)
  val sweeps = velocity.isFinite() && velocity != 0f
  val iterations = if (operation.iterations == -1) Int.MAX_VALUE else operation.iterations
  return basicMarquee(
    iterations = if (sweeps) iterations else 0,
    animationMode =
      if (operation.animationMode == 0) MarqueeAnimationMode.Immediately
      else MarqueeAnimationMode.WhileFocused,
    repeatDelayMillis = state.resolve(operation.repeatDelayMillis).toInt().coerceAtLeast(0),
    initialDelayMillis = state.resolve(operation.initialDelayMillis).toInt().coerceAtLeast(0),
    spacing = MarqueeSpacing(spacing),
    velocity = if (sweeps) velocity.dp else 0.dp,
  )
}

@Composable
private fun Modifier.applyAndroidXScroll(
  block: RcScrollBlock,
  state: RcPlayerState,
  geometryComponentIds: List<Int> = emptyList(),
  scrollOffsets: MutableList<State<Offset>>? = null,
): Modifier {
  val operation = block.operation
  val touch =
    block.children
      .filterIsInstance<RcLinkedNode.Operation>()
      .mapNotNull { it.operation as? ee.schimke.composeai.rcplayer.protocol.RcTouchExpression }
      .singleOrNull()
  val initialPosition =
    state.resolve(operation.position).takeIf(Float::isFinite)?.roundHalfUpToInt() ?: 0
  val scrollState = rememberScrollState(initialPosition.coerceAtLeast(0))
  val touchRuntime = touch?.let { remember(it) { RcTouchExpressionRuntime(it) } }
  val invalidate = LocalRcInvalidate.current
  val readScrollVariables = LocalRcReadScrollVariables.current
  // Whether anything reads what a range change moves (the range, and the position it clamps).
  val variablesRead =
    remember(operation, readScrollVariables) {
      readScrollVariables == null || operation.variableIds().any { it in readScrollVariables }
    }

  LaunchedEffect(scrollState, operation, state, variablesRead) {
    // The first position is where the scroll starts, not a move across a stop; and a change to
    // the range alone (a layout change, the position unmoved) is not a move either.
    var lastPosition: Int? = null
    // The range and viewport last published, so only a change to them re-evaluates their readers.
    var publishedExtents: Pair<Int, Int>? = null
    // The viewport is watched too: content that fits can change it with the range unmoved.
    snapshotFlow { Triple(scrollState.value, scrollState.maxValue, scrollState.viewportSize) }
      .collect { (position, maximum, viewport) ->
        val moved = lastPosition != null && lastPosition != position
        val firstPosition = lastPosition == null
        operation.position.referencedId?.let { positionId ->
          if (moved && scrollState.isScrollInProgress) {
            state.adoptFloat(id = positionId, value = position.toFloat())
          } else {
            state.updateFloat(id = positionId, value = position.toFloat())
          }
        }
        operation.max.referencedId?.let { state.updateFloat(id = it, value = maximum.toFloat()) }
        // The scroll's touch expression asks for a haptic as the position crosses its stops.
        lastPosition = position
        if (moved || firstPosition)
          touchRuntime
            ?.touchEffect(
              position.toFloat(),
              0f,
              maximum.toFloat(),
              state::resolve,
              state::integer,
            )
            ?.takeIf { moved }
            ?.let { state.performHapticFeedback(RcHapticFeedback(it)) }
        operation.notchMax.referencedId?.let {
          state.updateFloat(id = it, value = (maximum + viewport).toFloat())
        }
        val contentExtent = (maximum + viewport).toFloat()
        geometryComponentIds.forEach { componentId ->
          if (operation.direction == RcScrollModifier.VERTICAL) {
            state.publishComponentContentSize(componentId, height = contentExtent)
          } else {
            state.publishComponentContentSize(componentId, width = contentExtent)
          }
        }
        // Per value, as a host write: only readers of a moved id update (AndroidX marks only an
        // id's listeners dirty); the whole player only with per-value invalidation off.
        val extents = maximum to viewport
        if (variablesRead && extents != publishedExtents) {
          publishedExtents = extents
          (state.onValuesChanged ?: invalidate)()
        }
      }
  }
  // A snapping stop mode settles the fling on the stop the touch expression picks, through
  // Compose's own snap fling rather than a second animation launched once the scroll goes idle.
  // AndroidX's embedded player maps the scroll's even-notch stop the same way
  // (third_party/rc-embedded-player `ScrollModifier.kt`); the stop itself stays the runtime's, so
  // ends, percent, absolute and single-notch stops keep their wire semantics.
  val snaps = touch != null && touch.stopMode in SnappingStopModes
  if (snaps && touchRuntime != null) {
    // A single-notch stop is bounded by the value the gesture started from.
    LaunchedEffect(scrollState, touchRuntime, state) {
      scrollState.interactionSource.interactions.collect { interaction ->
        if (interaction is DragInteraction.Start) {
          touchRuntime.onDown(scrollState.value.toFloat(), 0f, 0f, state::resolve)
        }
      }
    }
  }
  val flingBehavior =
    if (snaps && touchRuntime != null) {
      val snapProvider =
        remember(scrollState, touchRuntime, state) {
          object : SnapLayoutInfoProvider {
            override fun calculateSnapOffset(velocity: Float): Float {
              val current = scrollState.value.toFloat()
              val target =
                touchRuntime
                  .stopTarget(
                    currentValue = current,
                    minimum = 0f,
                    maximum = scrollState.maxValue.toFloat(),
                    resolve = state::resolve,
                  )
                  .roundHalfUpToInt()
                  .coerceIn(0, scrollState.maxValue)
              return target - current
            }
          }
        }
      rememberSnapFlingBehavior(snapProvider)
    } else {
      ScrollableDefaults.flingBehavior()
    }

  val canScroll = remember(scrollState) { { scrollState.maxValue in 1 until Int.MAX_VALUE } }
  val connection =
    remember(canScroll, operation.direction) {
      RcScrollBoundaryConnection(operation.direction, canScroll)
    }
  val isVertical = operation.direction == RcScrollModifier.VERTICAL
  val boundary = nestedScroll(connection).boundInfiniteScrollAxis(isVertical)
  val content = RcScrollContentElement(canScroll)
  val scrolled =
    if (isVertical) {
      boundary.verticalScroll(scrollState, flingBehavior = flingBehavior).then(content)
    } else {
      boundary.horizontalScroll(scrollState, flingBehavior = flingBehavior).then(content)
    }
  if (scrollOffsets == null) return scrolled
  // The offset the children are drawn under, published so the tree reader can take it back out of
  // their positions and report it as `scroll_x`/`scroll_y` instead. Derived rather than read at
  // composition: a scroll does not recompose, so a plain read here would report the offset the
  // container had when it was last composed.
  val scrollOffset =
    remember(scrollState, operation.direction) {
      derivedStateOf {
        if (operation.direction == RcScrollModifier.VERTICAL) {
          Offset(0f, -scrollState.value.toFloat())
        } else {
          Offset(-scrollState.value.toFloat(), 0f)
        }
      }
    }
  scrollOffsets += scrollOffset
  return scrolled
}

/**
 * Bounds an unbounded scroll-axis constraint before Compose's `verticalScroll` or
 * `horizontalScroll` runs.
 *
 * When a scrollable container without a fixed size of its own sits inside a same-axis scroller, the
 * outer scroller measures it with `Constraints.Infinity` on that axis, which Compose's `ScrollNode`
 * rejects with `IllegalStateException`. Capping the incoming bound to [boundUnboundedAxis] lets
 * `ScrollNode` still measure the child with `Constraints.Infinity`, wrap the child's content height
 * or width, and report `maxValue == 0` so drags pass through to the enclosing scroller.
 */
private fun Modifier.boundInfiniteScrollAxis(vertical: Boolean): Modifier =
  layout { measurable, constraints ->
    val placeable = measurable.measure(constraints.boundUnboundedAxis(vertical))
    layout(placeable.width, placeable.height) { placeable.place(0, 0) }
  }

/** Keep a scrollable remote container's same-axis remainder inside the player. */
internal class RcScrollBoundaryConnection(
  private val direction: Int,
  private val canScroll: () -> Boolean,
) : NestedScrollConnection {
  override fun onPostScroll(
    consumed: Offset,
    available: Offset,
    source: NestedScrollSource,
  ): Offset =
    if (!canScroll()) Offset.Zero
    else if (direction == RcScrollModifier.VERTICAL) Offset(0f, available.y)
    else Offset(available.x, 0f)

  override suspend fun onPostFling(consumed: Velocity, available: Velocity): Velocity =
    if (!canScroll()) Velocity.Zero
    else if (direction == RcScrollModifier.VERTICAL) Velocity(0f, available.y)
    else Velocity(available.x, 0f)
}

/**
 * On the content of a scrollable container that [canScroll]: what is asked to be brought into view,
 * such as an input being edited, ends where the content does.
 *
 * Compose scrolls towards a place past the end until it is told that a scroll got no further, which
 * it never is by a [RcScrollBoundaryConnection]: it would go on for ever, on every frame.
 */
internal data class RcScrollContentElement(private val canScroll: () -> Boolean) :
  ModifierNodeElement<RcScrollContentNode>() {
  override fun create() = RcScrollContentNode(canScroll)

  override fun update(node: RcScrollContentNode) {
    node.canScroll = canScroll
  }
}

internal class RcScrollContentNode(var canScroll: () -> Boolean) :
  Modifier.Node(), BringIntoViewModifierNode {
  override suspend fun bringIntoView(
    childCoordinates: LayoutCoordinates,
    boundsProvider: () -> Rect?,
  ) {
    bringIntoView {
      if (!isAttached || !childCoordinates.isAttached) null
      else boundsProvider()?.let { inContent(it, childCoordinates) }
    }
  }

  private fun inContent(bounds: Rect, child: LayoutCoordinates): Rect {
    val content = requireLayoutCoordinates()
    val wanted = bounds.translate(content.localBoundingBoxOf(child, clipBounds = false).topLeft)
    if (!canScroll()) return wanted
    val (width, height) = content.size.toSize()
    return Rect(
      left = wanted.left.coerceIn(0f, width),
      top = wanted.top.coerceIn(0f, height),
      right = wanted.right.coerceIn(0f, width),
      bottom = wanted.bottom.coerceIn(0f, height),
    )
  }
}

/** Stop modes whose release settles on a stop other than where the fling leaves the value. */
private val SnappingStopModes =
  setOf(
    ee.schimke.composeai.rcplayer.protocol.RcTouchExpression.STOP_ENDS,
    ee.schimke.composeai.rcplayer.protocol.RcTouchExpression.STOP_NOTCHES_EVEN,
    ee.schimke.composeai.rcplayer.protocol.RcTouchExpression.STOP_NOTCHES_PERCENTS,
    ee.schimke.composeai.rcplayer.protocol.RcTouchExpression.STOP_NOTCHES_ABSOLUTE,
    ee.schimke.composeai.rcplayer.protocol.RcTouchExpression.STOP_NOTCHES_SINGLE_EVEN,
  )

internal fun RcLayoutNode.geometryComponentIds(): List<Int> =
  when (this) {
    is RcLayoutNode.Root ->
      listOf(componentId) + children.filterIsInstance<RcLayoutNode.Content>().map { it.componentId }
    is RcLayoutNode.Canvas -> listOfNotNull(componentId, content?.componentId)
    is RcLayoutNode.CanvasContent -> listOf(componentId)
    is RcLayoutNode.Box -> listOfNotNull(componentId, content?.componentId)
    is RcLayoutNode.Row -> listOf(componentId, content.componentId)
    is RcLayoutNode.Column -> listOf(componentId, content.componentId)
    is RcLayoutNode.Flow -> listOf(componentId, content.componentId)
    is RcLayoutNode.State -> listOf(componentId)
    is RcLayoutNode.CollapsibleRow -> listOf(componentId, content.componentId)
    is RcLayoutNode.CollapsibleColumn -> listOf(componentId, content.componentId)
    is RcLayoutNode.FitBox -> listOf(componentId, content.componentId)
    is RcLayoutNode.Content -> emptyList() // Its layout manager publishes the wrapper geometry.
    is RcLayoutNode.Image -> listOfNotNull(componentId, contentComponentId)
    is RcLayoutNode.EmbeddedDoc -> listOfNotNull(componentId, contentComponentId)
    is RcLayoutNode.Text -> listOfNotNull(componentId, contentComponentId)
    is RcLayoutNode.CoreText -> listOfNotNull(componentId, contentComponentId)
    is RcLayoutNode.Custom -> listOf(componentId)
  }

private fun Modifier.trackComponentGeometry(
  componentIds: List<Int>,
  state: RcPlayerState,
  probe: RcGeometryProbe?,
  playerRoot: RcPlayerRoot?,
  /**
   * Publish each measured size from the measure pass too, before anything is placed or drawn: for a
   * document that reads its geometry only at paint time and so does not settle, this is what puts a
   * circle clip's radius in place for the first frame. See [RcPreparedDocument.settlesFirstLayout].
   */
  publishSizeOnMeasure: Boolean = false,
  /** Asks the player to recompose and redraw, for a size that changes after the first layout. */
  invalidate: () -> Unit = {},
): Modifier {
  val tracked = componentIds.distinct().filter(state::hasComponentValues)
  if (tracked.isEmpty()) return this
  // A component whose size alone the document reads, at paint time (the creation library's rounded
  // and circle clips): its size from the measure pass is all it needs. No positioning callback,
  // which
  // a scrolling list would otherwise run for every such component on every frame. A later resize
  // invalidates, as the positioning callback's publish would have.
  if (probe == null && publishSizeOnMeasure && tracked.all(state::readsComponentSizeOnly)) {
    val published = booleanArrayOf(false)
    return layout { measurable, constraints ->
      val placeable = measurable.measure(constraints)
      val width = placeable.width.toFloat()
      val height = placeable.height.toFloat()
      // After the first layout a change is announced: drawn again when only drawing reads it,
      // recomposed when layout does (`publishComponentSizeChange`).
      if (published[0])
        tracked.forEach { id -> state.publishComponentSizeChange(id, width, height) }
      else tracked.forEach { id -> state.publishComponentSize(id, width, height) }
      published[0] = true
      layout(placeable.width, placeable.height) { placeable.place(0, 0) }
    }
  }
  // A settling pass is measured and thrown away, never placed, so it publishes the one thing a
  // measure pass knows. The size is the node's own from this point of the chain inward — the same
  // size `coordinates.size` reports below — so the pass the player keeps measures against it.
  if (probe != null) {
    return layout { measurable, constraints ->
      val placeable = measurable.measure(constraints)
      tracked.forEach { id ->
        probe.onPublished(
          state.publishComponentSize(id, placeable.width.toFloat(), placeable.height.toFloat()),
        )
      }
      layout(placeable.width, placeable.height) { placeable.place(0, 0) }
    }
  }
  val measured =
    if (probe == null && publishSizeOnMeasure) {
      layout { measurable, constraints ->
        val placeable = measurable.measure(constraints)
        tracked.forEach { id ->
          state.publishComponentSize(id, placeable.width.toFloat(), placeable.height.toFloat())
        }
        layout(placeable.width, placeable.height) { placeable.place(0, 0) }
      }
    } else this
  return measured.onGloballyPositioned { coordinates ->
    val local = coordinates.positionInParent()
    // The document's root, as AndroidX measures ROOT_X / ROOT_Y, not the host window's: a player in
    // a scrolling list would otherwise publish a new position on every frame of the scroll, and a
    // changed value refreshes every expression and recomposes the whole player.
    val root =
      playerRoot?.coordinates?.takeIf { it.isAttached }?.localPositionOf(coordinates, Offset.Zero)
        ?: coordinates.positionInRoot()
    val geometry =
      RcComponentGeometry(
        width = coordinates.size.width.toFloat(),
        height = coordinates.size.height.toFloat(),
        localX = local.x,
        localY = local.y,
        rootX = root.x,
        rootY = root.y,
      )
    tracked.forEach { state.publishComponentGeometry(it, geometry) }
  }
}

/**
 * Publishes this component's identity onto the semantics tree, when inspection is on.
 *
 * The sibling of [trackComponentGeometry], and deliberately separate from it. That one feeds the
 * *document* — it publishes only the components a `ComponentValue` binds, because that is all a
 * document can read — and widening it to every node would make every document pay for an
 * observation only a harness wants.
 *
 * No geometry is written here, and that is the point: a semantics node already exposes
 * `positionInRoot`, `size` and `boundsInRoot`, read from the layout node on demand. Pushing
 * geometry instead would mean an `onGloballyPositioned` per component, firing after every layout
 * pass of the whole tree, to deliver numbers the reader could have pulled.
 *
 * Returns the receiver untouched when inspection is off, so no semantics modifier is added and the
 * chain is byte-for-byte what it was before this existed.
 */

/** Drops padding, for the layouts whose reference sizes to its content rather than to a chain. */
internal fun RcLayoutModifiers.withoutPadding(): RcLayoutModifiers {
  if (padding.isEmpty()) return this
  return removingOrdered { it is RcPaddingModifier }.copy(padding = emptyList())
}

/**
 * This component's modifiers with every width and height dropped, so it wraps its content.
 *
 * Only `StateLayout` uses this, and only because AndroidX's own state container does: its `measure`
 * is overridden to measure the branch it is showing and take that branch's size, and never applies
 * its own dimension modifiers — a fill *or* an exact size. Dropping only fills left
 * `interaction_click_button`'s `height(100)` state container at 100 where AndroidX reports the
 * shown branch's 40. Dropping the modifier from both `ordered` and the resolved `width`/`height`
 * matters — `applyComponentModifiers` walks the ordered list to preserve AndroidX's order-sensitive
 * modifier semantics and consults the resolved fields separately, so removing it from one and not
 * the other would apply half of it.
 */
internal fun RcLayoutModifiers.withoutDimensions(): RcLayoutModifiers {
  if (width == null && height == null) return this
  return removingOrdered { it is RcWidthModifier || it is RcHeightModifier }
    .copy(width = null, height = null)
}

/**
 * Drops the operations [predicate] selects from `ordered`, moving
 * [RcLayoutModifiers.scrollPositions] with them.
 *
 * Each of `scrollPositions` counts the operations that precede the scroll in wire order, so it is
 * an index into `ordered` — filtering an operation out from in front of it leaves the index
 * pointing at the wrong place. `padding -> scroll -> offset` became `[offset]` with the position
 * still at 1, and `applyComponentModifiers` then never matched it and appended scrolling *after*
 * the offset, reversing the two.
 */
internal fun RcLayoutModifiers.removingOrdered(
  predicate: (RcOperation) -> Boolean,
): RcLayoutModifiers {
  val droppedBefore =
    ordered.runningFold(0) { dropped, operation ->
      if (predicate(operation)) dropped + 1 else dropped
    }
  fun moved(position: Int) = position - droppedBefore[position]
  // The deprecated `scrollPosition` is the last of `scrollPositions`, so it moves with them.
  return copy(
    ordered = ordered.filterNot(predicate),
    scrolls = scrolls,
    scrollPositions = scrollPositions.map(::moved),
    pressHandlerPosition = pressHandlerPosition?.let(::moved),
    clicks =
      clicks.map {
        RcClickActionBlock(
          children = it.children,
          type = it.type,
          position = moved(it.position),
          scrollsBefore = it.scrollsBefore,
        )
      },
  )
}

/**
 * Greedy word wrap on character counts — the closed-form Ahem model (`CONFORMANCE_FORMAT.md` §2.3).
 */
/** The latest text layout of one text component, written during its own measure pass. */
private class RcTextLines {
  var result: TextLayoutResult? = null
}

/**
 * Sizes a text component to its lines, as AndroidX's `CoreText` does, rather than to the width it
 * was allowed.
 *
 * Compose lays a paragraph out across the whole available width and reports that width as soon as
 * the text wraps, so a wrapped `CoreText` measured 200 px where AndroidX reports its widest line,
 * 144 — which moves anything aligned against it and widens its background. This keeps the paragraph
 * as laid out and narrows the node to the span its lines cover, shifting it so that centred and
 * end-aligned lines keep their positions within that span. It never goes below the incoming
 * minimum, so an explicit width still wins.
 *
 * Truncated text keeps the full width — it was cut because it did not fit — unless [truncatedWidth]
 * says how a truncated run is sized.
 */
private fun Modifier.fitToLines(
  lines: RcTextLines,
  truncatedBlock: ((maxWidth: Float, fontSize: Float) -> Size)? = null,
): Modifier = layout { measurable, constraints ->
  val placeable = measurable.measure(constraints)
  val result = lines.result
  if (result != null && result.hasVisualOverflow && truncatedBlock != null) {
    // The size the paragraph was laid out at, which autosize chose.
    val laidOutFontSize = with(this) { result.layoutInput.style.fontSize.toPx() }
    val block = truncatedBlock(placeable.width.toFloat(), laidOutFontSize)
    val width =
      constraints
        .constrainWidth(ceil(block.width - LINE_EXTENT_EPSILON).toInt())
        .coerceAtMost(placeable.width)
    val height =
      constraints
        .constrainHeight(ceil(block.height - LINE_EXTENT_EPSILON).toInt())
        .coerceAtMost(placeable.height)
    return@layout layout(width, height) { placeable.place(0, 0) }
  }
  if (result == null || result.lineCount == 0 || result.hasVisualOverflow) {
    return@layout layout(placeable.width, placeable.height) { placeable.place(0, 0) }
  }
  var left = Float.MAX_VALUE
  var right = 0f
  for (line in 0 until result.lineCount) {
    left = minOf(left, result.getLineLeft(line))
    right = maxOf(right, result.getLineRight(line))
  }
  // A line's extent is a float sum of advances, so a run of whole-pixel glyphs can land a hair
  // above an integer; rounding that hair up reported 229 for a 228 px line.
  val span = ceil(right - left - LINE_EXTENT_EPSILON).toInt()
  val width = constraints.constrainWidth(span).coerceAtMost(placeable.width)
  val shift = if (width < placeable.width) -left.roundHalfUpToInt() else 0
  layout(width, placeable.height) { placeable.place(shift, 0) }
}

private const val LINE_EXTENT_EPSILON = 0.01f

/** What a document's reads of the clock ask for, in rising order: see `clockReads`. */
private const val CLOCK_READS_NONE = 0
private const val CLOCK_READS_EVERY_MINUTE = 1
private const val CLOCK_READS_EVERY_SECOND = 2
private const val CLOCK_READS_CONTINUOUS = 3

internal fun rcAhemWrap(text: String, availableWidthPx: Float, fontSizePx: Float): List<String> {
  if (fontSizePx <= 0f || availableWidthPx <= 0f) return listOf(text)
  val perLine = floor(availableWidthPx / fontSizePx).toInt().coerceAtLeast(1)
  val lines = mutableListOf<String>()
  text.split('\n').forEach { paragraph ->
    if (paragraph.isEmpty()) {
      lines += ""
      return@forEach
    }
    var line = ""
    paragraph.split(' ').forEach { word ->
      if (line.isNotEmpty() && line.length + 1 + word.length <= perLine) {
        line = "$line $word"
        return@forEach
      }
      if (line.isNotEmpty()) lines += line
      // A word longer than a line is cut into line-sized pieces; the last piece, if it is short,
      // starts the next line rather than taking one of its own.
      val pieces = word.chunked(perLine).ifEmpty { listOf("") }
      lines += pieces.dropLast(1)
      line = pieces.last()
      if (line.length == perLine && pieces.size > 1) {
        lines += line
        line = ""
      }
    }
    if (line.isNotEmpty()) lines += line
  }
  return lines
}

/**
 * The block a truncated run fills under the closed-form Ahem model (`CONFORMANCE_FORMAT.md` §2.3):
 * greedy word wrap, the first [maxLines] lines kept and, for an [ellipsis], `"..."` appended to the
 * last kept line — cutting it back to three short of a full line when the dots would not fit. As
 * wide as the widest kept line and as tall as the kept lines, one font size a character and a line.
 */
internal fun rcAhemTruncatedBlock(
  text: String,
  availableWidthPx: Float,
  fontSizePx: Float,
  maxLines: Int,
  ellipsis: Boolean = true,
): Size {
  val perLine = floor(availableWidthPx / fontSizePx).toInt().coerceAtLeast(1)
  val wrapped = rcAhemWrap(text, availableWidthPx, fontSizePx)
  val kept = wrapped.take(maxLines.coerceAtLeast(1)).toMutableList()
  if (ellipsis && wrapped.size > kept.size && kept.isNotEmpty()) {
    val last = kept.last()
    kept[kept.lastIndex] =
      if (last.length + ELLIPSIS.length <= perLine) last + ELLIPSIS
      else last.take((perLine - ELLIPSIS.length).coerceAtLeast(0)) + ELLIPSIS
  }
  return Size((kept.maxOfOrNull { it.length } ?: 0) * fontSizePx, kept.size * fontSizePx)
}

private const val ELLIPSIS = "..."

/**
 * Autosize under the closed-form Ahem model, resolved where Compose resolves it.
 *
 * `TextAutoSize.getFontSize` is handed the incoming [Constraints] — the one place the available
 * space is visible at the moment the size is chosen. Earlier attempts at this tried to obtain that
 * space by wrapping `CoreText` in a `BoxWithConstraints` or a `SubcomposeLayout`; both reported the
 * host's size rather than the text run's. No host is needed.
 *
 * The search is the reference harness's own (`CoreText.computeWrapSize` over its Ahem text layout):
 * bisect `[minFontSize, maxFontSize]` on whether the block is *strictly* shorter than the box, snap
 * down to the half-point grid, then take one half-step more if that still fits. The block is the
 * first `maxLines` lines of [rcAhemWrap] — the declared cap, whatever the overflow — and width
 * never enters it: a word too long for a line is cut into more lines, which is what makes a narrow
 * box pick a smaller size.
 *
 * Every line is one em tall (`0.8em` ascent + `0.2em` descent), so a block is `lines × size`.
 */
private class RcAhemAutoSize(
  private val minPx: Float,
  private val maxPx: Float,
  private val maxLines: Int,
  private val stepPx: Float = 0.5f,
) : TextAutoSize {
  override fun TextAutoSizeLayoutScope.getFontSize(
    constraints: Constraints,
    text: AnnotatedString,
  ): TextUnit {
    val width = constraints.maxWidth.toFloat()
    val height = constraints.maxHeight.toFloat()
    fun fits(size: Float): Boolean =
      rcAhemWrap(text.text, width, size).take(maxLines).size * size < height
    // A bisection on height alone, then one half-step up if that still fits — the reference's
    // `CoreText.computeWrapSize`. Width never enters it: a word too long for a line is cut into
    // more lines, which is what makes a narrow box choose a smaller size.
    var low = minPx
    var high = maxPx
    while (high - low >= stepPx) {
      val current = (low + high) / 2f
      if (fits(current)) low = current else high = current
    }
    var size = floor((low - minPx) / stepPx) * stepPx + minPx
    if (size + stepPx < maxPx && fits(size + stepPx)) size += stepPx
    return with(this) { size.coerceAtLeast(minPx).toSp() }
  }

  override fun equals(other: Any?): Boolean =
    other is RcAhemAutoSize &&
      minPx == other.minPx &&
      maxPx == other.maxPx &&
      maxLines == other.maxLines &&
      stepPx == other.stepPx

  override fun hashCode(): Int =
    ((minPx.hashCode() * 31 + maxPx.hashCode()) * 31 + maxLines) * 31 + stepPx.hashCode()
}

/** Reports this component's coordinates to a host listener; nothing at all when there is none. */
private fun Modifier.reportComponentCoordinates(
  componentId: Int?,
  listener: RcComponentCoordinatesListener?,
): Modifier =
  if (listener == null || componentId == null) this
  else onGloballyPositioned { listener.onPositioned(componentId, it) }

/**
 * Reports a text component's layout and content box to a host listener, each time it is placed;
 * nothing when there is none. Only from placement, which follows every re-layout of a text that is
 * shown, so a report always describes where the text is. A text its collapsible parent dropped is
 * not placed, and reports nothing, however often it re-lays out.
 */
private fun Modifier.reportTextLayout(
  componentId: Int?,
  listener: RcComponentCoordinatesListener?,
  lines: RcTextLines,
): Modifier =
  if (listener == null || componentId == null) this
  else
    onGloballyPositioned { coordinates ->
      lines.result?.let { listener.onTextLaidOut(componentId, coordinates, it) }
    }

/**
 * Hands a host listener this component's click and single-click actions as one runnable click, once
 * this composition of it has been placed, and takes that click back when it leaves; nothing at all
 * when there is no listener or no click.
 *
 * "Placed" because some compositions only measure: a `FitBox` composes every alternative to probe
 * its size, and only the one it picks is placed and can be tapped. The returned modifier is what
 * notices the placement. A collapsible layout that drops the component, or one of its ancestors,
 * later takes the click back ([RcPlacementGate]).
 */
@Composable
private fun reportClickAction(
  node: RcLayoutNode,
  state: RcPlayerState,
  listener: RcComponentCoordinatesListener?,
  collapse: RcCollapse?,
): Modifier {
  if (listener == null) return Modifier
  val clicks = node.modifiers.clicks.clicksWithoutPoint()
  if (clicks.isEmpty()) return Modifier
  val componentId = node.componentId
  val haptics = LocalHapticFeedback.current
  var placed by remember { mutableStateOf(false) }
  // Placed once is not placed now: a collapsible layout that kept this component can drop it on a
  // later measure, and a collapsible that kept nothing is not placed itself. An INVISIBLE one is
  // placed, but AndroidX runs no click of a component that is not visible, a programmatic one
  // included.
  val hidden =
    LocalRcPlacementGate.current?.hidden == true ||
      collapse?.collapsed == true ||
      LocalRcClicksDeclined.current
  if (placed && !hidden) {
    DisposableEffect(listener, componentId, clicks, state, haptics) {
      // What a tap runs, feedback included: a single-click block taps the keyboard haptic.
      val click = {
        clicks.forEach(state::executeClick)
        if (clicks.any { it.type == RcClickActionType.SINGLE }) {
          haptics.performHapticFeedback(HapticFeedbackType.KeyboardTap)
        }
      }
      listener.onClickActionAdded(componentId, click)
      onDispose { listener.onClickActionRemoved(componentId, click) }
    }
  }
  return Modifier.onPlaced { placed = true }
}

/**
 * Under inspection, the components inside a GONE one, each reported GONE where it is nested.
 * AndroidX keeps a GONE component's subtree in its tree, unmeasured and unplaced, and reports every
 * component in it as GONE, whatever its own visibility; this player does not compose the subtree,
 * so it publishes the same nodes, at zero size, without rendering anything of them.
 */
@Composable
private fun RcGoneDescendantsReport(node: RcLayoutNode) {
  node.goneSubtreeChildren().forEach { child ->
    val id = child.componentId
    val kind = child.androidXComponentKind()
    if (kind == null) {
      RcGoneDescendantsReport(child)
    } else {
      key(rcStableKey(id)) {
        Layout(
          content = { RcGoneDescendantsReport(child) },
          modifier =
            Modifier.semantics {
              rcComponentId = id
              rcComponentKind = kind
              rcComponentVisibility = 0
            },
        ) { measurables, _ ->
          val placeables = measurables.map { it.measure(Constraints.fixed(0, 0)) }
          layout(0, 0) { placeables.forEach { it.place(0, 0) } }
        }
      }
    }
  }
}

/**
 * Under inspection, whether a component encloses this one that is INVISIBLE. AndroidX reports every
 * component inside an INVISIBLE one as INVISIBLE, whatever its own visibility short of GONE, as it
 * reports those inside a GONE one GONE ([RcGoneDescendantsReport]). This player draws nothing of
 * them either way, through the INVISIBLE component's own alpha; only what the tree reports changes.
 * Always false outside inspection.
 */
private val LocalRcInvisibleAncestor = compositionLocalOf { false }

/**
 * Whether this component, or one enclosing it, is INVISIBLE, so its click handlers take no press.
 * AndroidX's click modifiers run only for a visible component (`Component.isVisible()`, which reads
 * the component's own visibility and its ancestors'), and a press they decline goes on to the
 * component below, as View's `INVISIBLE` does. A component fading out keeps taking presses until it
 * has gone: AndroidX holds it VISIBLE for its exit. Unlike [LocalRcInvisibleAncestor] this is not
 * an inspection seam: it changes what a press does.
 */
private val LocalRcClicksDeclined = compositionLocalOf { false }

/**
 * The composition locals a component's body provides: each of the five only when it differs from
 * the value the enclosing component left (`...Above`), since an equal one changes nothing a reader
 * sees. The probes compare by identity, as their readers match them by their modifiers; [viewport]
 * is the component's own scroll viewport, null to keep the enclosing one.
 */
private fun rcChangedLocals(
  insetProbe: RcContentInsetProbe?,
  insetProbeAbove: RcContentInsetProbe?,
  pressProbe: RcPressProbe?,
  pressProbeAbove: RcPressProbe?,
  viewport: RcViewport?,
  viewportAbove: RcViewport?,
  invisibleAncestor: Boolean,
  invisibleAncestorAbove: Boolean,
  clicksDeclined: Boolean,
  clicksDeclinedAbove: Boolean,
): Array<ProvidedValue<*>> {
  var count = 0
  if (insetProbe !== insetProbeAbove) count++
  if (pressProbe !== pressProbeAbove) count++
  if (viewport != null && viewport !== viewportAbove) count++
  if (invisibleAncestor != invisibleAncestorAbove) count++
  if (clicksDeclined != clicksDeclinedAbove) count++
  if (count == 0) return NoRcChangedLocals
  val values = ArrayList<ProvidedValue<*>>(count)
  if (insetProbe !== insetProbeAbove) values += LocalRcContentInsetProbe provides insetProbe
  if (pressProbe !== pressProbeAbove) values += LocalRcPressProbe provides pressProbe
  if (viewport != null && viewport !== viewportAbove) values += LocalRcViewport provides viewport
  if (invisibleAncestor != invisibleAncestorAbove) {
    values += LocalRcInvisibleAncestor provides invisibleAncestor
  }
  if (clicksDeclined != clicksDeclinedAbove) values += LocalRcClicksDeclined provides clicksDeclined
  return values.toTypedArray()
}

private val NoRcChangedLocals: Array<ProvidedValue<*>> = emptyArray()

/** The children a GONE component's subtree holds, its content nodes included. */
private fun RcLayoutNode.goneSubtreeChildren(): List<RcLayoutNode> =
  when (this) {
    is RcLayoutNode.Canvas -> listOfNotNull(content)
    is RcLayoutNode.Custom -> children
    else -> layoutChildren()
  }

private fun Modifier.inspectComponent(
  node: RcLayoutNode,
  visibility: Int,
  inspecting: Boolean,
  contentInset: Offset,
  insetProbe: RcContentInsetProbe? = null,
  pressProbe: RcPressProbe? = null,
): Modifier {
  if (!inspecting) return this
  val id = node.componentId ?: return this
  val kind = node.androidXComponentKind() ?: return this
  val insetProbed = insetProbe?.let { probe -> onPlaced { probe.outer = it }.then(this) } ?: this
  val probed =
    pressProbe?.let { probe -> onGloballyPositioned { probe.outer = it }.then(insetProbed) }
      ?: insetProbed
  // A clickable merges what it holds, and a node that merges takes its bounds from its outermost
  // merging modifier: the clickable's, which is inside any padding written before it. Merging here
  // too keeps the component's reported box its outer one; the clickable merged the node already.
  return probed.semantics(mergeDescendants = node.modifiers.clicks.isNotEmpty()) {
    rcComponentId = id
    rcComponentKind = kind
    rcComponentVisibility = visibility
    val inset = insetProbe?.inset ?: contentInset
    if (inset != Offset.Zero) rcContentInset = inset
    pressProbe?.bounds?.let { rcPressBounds = it }
  }
}

/**
 * Where a component's press handlers take presses, measured under inspection: the outermost
 * modifier's coordinates and those the handlers were applied at, each time either moves on screen
 * (an ancestor's scroll or transform included, hence `onGloballyPositioned`). See
 * [RcPressBoundsKey].
 */
private class RcPressProbe(val modifiers: RcLayoutModifiers) {
  var outer: LayoutCoordinates? = null
    set(value) {
      field = value
      update()
    }

  var press: LayoutCoordinates? = null
    set(value) {
      field = value
      update()
    }

  /** Null until both ends are placed, or when the handlers cover the whole component. */
  var bounds: androidx.compose.ui.geometry.Rect? by mutableStateOf(null)
    private set

  private fun update() {
    val outer = outer ?: return
    val press = press ?: return
    if (!outer.isAttached || !press.isAttached) return
    val rect = outer.localBoundingBoxOf(press, clipBounds = false)
    val whole =
      androidx.compose.ui.geometry.Rect(
        0f,
        0f,
        outer.size.width.toFloat(),
        outer.size.height.toFloat(),
      )
    // Compared in the component's own space; published in the root's, mapped as Compose's own hit
    // test maps a press: through every transform between the handlers and the root, and cut by
    // every clipping layer on the way (an ancestor's clip or scroll viewport).
    bounds =
      if (rect == whole) null
      else press.findRootCoordinates().localBoundingBoxOf(press, clipBounds = true)
  }
}

private val LocalRcPressProbe = compositionLocalOf<RcPressProbe?> { null }

/**
 * Where a component's content starts inside it, measured under inspection: the outermost and the
 * innermost modifier's coordinates, as each is placed. See `insetProbe` in
 * [RenderLayoutNodeContent].
 */
private class RcContentInsetProbe(val modifiers: RcLayoutModifiers) {
  var outer: LayoutCoordinates? = null
    set(value) {
      field = value
      update()
    }

  var inner: LayoutCoordinates? = null
    set(value) {
      field = value
      update()
    }

  /** Null until both ends are placed, or when the chain never reached the innermost end. */
  var inset: Offset? by mutableStateOf(null)
    private set

  private fun update() {
    val outer = outer ?: return
    val inner = inner ?: return
    if (!outer.isAttached || !inner.isAttached) return
    inset = outer.localPositionOf(inner, Offset.Zero)
  }
}

/**
 * The viewport a scroll gives what it scrolls, for a measure version 5 `fillParentMaxWidth` /
 * `fillParentMaxHeight` (AndroidX `RemoteContext.mViewportWidth`): written as the component that
 * scrolls is measured, so before anything inside it is. -1 on an axis no scroll above bounds.
 */
private class RcViewport(val modifiers: RcLayoutModifiers, val parent: RcViewport?) {
  // Snapshot state: a `fillParentMax*` below reads it in its measure, and its own constraints do
  // not change when the viewport does (the scrolled axis stays unbounded), so it has to be told.
  // One value per layout pass: under a layout animation the lookahead and the approach pass measure
  // at different sizes, and a value both wrote would invalidate the other pass's readers forever.
  private val approachWidth = mutableIntStateOf(-1)
  private val approachHeight = mutableIntStateOf(-1)
  private val lookaheadWidth = mutableIntStateOf(-1)
  private val lookaheadHeight = mutableIntStateOf(-1)

  fun width(scope: IntrinsicMeasureScope): Int =
    (if (scope.isLookingAhead) lookaheadWidth else approachWidth).intValue

  fun height(scope: IntrinsicMeasureScope): Int =
    (if (scope.isLookingAhead) lookaheadHeight else approachHeight).intValue

  fun set(scope: IntrinsicMeasureScope, width: Int, height: Int) {
    if (scope.isLookingAhead) {
      lookaheadWidth.intValue = width
      lookaheadHeight.intValue = height
    } else {
      approachWidth.intValue = width
      approachHeight.intValue = height
    }
  }
}

private val LocalRcViewport = compositionLocalOf<RcViewport?> { null }

/**
 * An INTRINSIC_MIN / INTRINSIC_MAX dimension under measure version 5: the axis fixed at the rest of
 * the chain's intrinsic size, as `Modifier.width(IntrinsicSize.Min)` and its siblings fix it, and
 * clamped into the incoming constraints.
 *
 * Compose's own modifier throws when the content below it holds a `SubcomposeLayout` — a FitBox,
 * whose alternatives this player measures in one — because those cannot answer intrinsics. The
 * document would then crash where AndroidX lays it out, so a query that throws falls back to the
 * size the content measures at with the axis left free (wrap content).
 */
internal fun Modifier.rcIntrinsicSize(horizontal: Boolean, max: Boolean): Modifier =
  layout { measurable, constraints ->
    val intrinsic =
      try {
        when {
          horizontal && max -> measurable.maxIntrinsicWidth(constraints.maxHeight)
          horizontal -> measurable.minIntrinsicWidth(constraints.maxHeight)
          max -> measurable.maxIntrinsicHeight(constraints.maxWidth)
          else -> measurable.minIntrinsicHeight(constraints.maxWidth)
        }
      } catch (_: IllegalStateException) {
        null
      }
    val childConstraints =
      if (intrinsic != null) {
        if (horizontal) {
          val width = constraints.constrainWidth(intrinsic)
          constraints.copy(minWidth = width, maxWidth = width)
        } else {
          val height = constraints.constrainHeight(intrinsic)
          constraints.copy(minHeight = height, maxHeight = height)
        }
      } else if (horizontal) constraints.copy(minWidth = 0) else constraints.copy(minHeight = 0)
    val placeable = measurable.measure(childConstraints)
    layout(
      constraints.constrainWidth(placeable.width),
      constraints.constrainHeight(placeable.height),
    ) {
      placeable.place(0, 0)
    }
  }

/**
 * `fillParentMax*` under measure version 5: [fraction] of the [viewport] less the paddings applied
 * since it was set, or of the incoming maximum outside any scroll; nothing when neither bounds the
 * axis. Clamped into the incoming constraints, as every dimension is.
 */
private fun Modifier.rcFillParentMax(
  horizontal: Boolean,
  fraction: Float,
  viewport: RcViewport?,
  padding: Float,
): Modifier = layout { measurable, constraints ->
  val f = if (fraction < 1f) (if (fraction > 0f) fraction else 0f) else 1f
  val raw = viewport?.let { if (horizontal) it.width(this) else it.height(this) } ?: -1
  val maximum = if (horizontal) constraints.maxWidth else constraints.maxHeight
  val basis =
    when {
      raw >= 0 -> (raw - padding).coerceAtLeast(0f)
      maximum != Constraints.Infinity -> maximum.toFloat()
      else -> -1f
    }
  val fixed =
    if (basis < 0f) constraints
    else {
      val target = (basis * f).roundHalfUpToInt()
      if (horizontal) {
        val width = constraints.constrainWidth(target)
        constraints.copy(minWidth = width, maxWidth = width)
      } else {
        val height = constraints.constrainHeight(target)
        constraints.copy(minHeight = height, maxHeight = height)
      }
    }
  val placeable = measurable.measure(fixed)
  layout(placeable.width, placeable.height) { placeable.place(0, 0) }
}

/** The probe of the component whose modifiers are being applied; see [RcContentInsetProbe]. */
private val LocalRcContentInsetProbe = compositionLocalOf<RcContentInsetProbe?> { null }

/**
 * The top-left inset this component's padding modifiers impose on its children, in pixels.
 *
 * Summed over every `RcPaddingModifier` in the chain, matching how `applyComponentModifiers`
 * applies them — AndroidX writes consecutive padding operations and the player accumulates rather
 * than replaces. Computed here, before the chain is built, because the component's semantics node
 * sits *outside* the padding: a value published from inside it would land on a different layout
 * node and never reach the same semantics configuration.
 */
@Composable
private fun rcContentInsetPixels(
  modifiers: RcLayoutModifiers,
  state: RcPlayerState,
  density: Density,
): Offset {
  var left = 0f
  var top = 0f
  modifiers.ordered.forEach { operation ->
    if (operation is RcPaddingModifier) {
      left += state.dpTypedPixels(state.resolve(operation.left), density)
      top += state.dpTypedPixels(state.resolve(operation.top), density)
    }
  }
  return if (left == 0f && top == 0f) Offset.Zero else Offset(left, top)
}

/**
 * Publishes the document's non-visual state — slots, named variables, particles — onto the player's
 * outermost node.
 *
 * It rides the same semantics channel as the tree so a reader needs one traversal and no second
 * API, and it sits at the player's root rather than the *document's* root component because the two
 * are not the same thing: a canvas-only document has no layout components whatsoever.
 */
private fun Modifier.inspectDocument(state: RcPlayerState, inspecting: Boolean): Modifier =
  if (!inspecting) this else semantics { rcDocumentState = state }

/**
 * This node's class in AndroidX's vocabulary, or null for a node AndroidX's tree does not name.
 *
 * The portable name rather than the Kotlin one, because the wire format is AndroidX's: a consumer
 * comparing two players should not have to know that this one spells its box `RcLayoutNode.Box`.
 * `Content` and `CanvasContent` return null — they are wrappers with no entry of their own.
 */
private fun RcLayoutNode.androidXComponentKind(): String? =
  when (this) {
    is RcLayoutNode.Root -> "RootLayoutComponent"
    is RcLayoutNode.Box -> "BoxLayout"
    is RcLayoutNode.Row -> "RowLayout"
    is RcLayoutNode.Column -> "ColumnLayout"
    is RcLayoutNode.Flow -> "FlowLayout"
    is RcLayoutNode.State -> "StateLayout"
    is RcLayoutNode.FitBox -> "FitBoxLayout"
    is RcLayoutNode.CollapsibleRow -> "CollapsibleRowLayout"
    is RcLayoutNode.CollapsibleColumn -> "CollapsibleColumnLayout"
    is RcLayoutNode.Image -> "ImageLayout"
    is RcLayoutNode.EmbeddedDoc -> "RcDocLayout"
    is RcLayoutNode.Canvas -> "CanvasLayout"
    is RcLayoutNode.CoreText -> "CoreText"
    is RcLayoutNode.Text -> "TextLayout"
    is RcLayoutNode.Custom -> "CustomLayout"
    is RcLayoutNode.Content,
    is RcLayoutNode.CanvasContent -> null
  }

private fun Modifier.applyAccessibilitySemantics(
  operation: RcAccessibilitySemantics,
  state: RcPlayerState,
  hasClickAction: Boolean,
): Modifier {
  val properties: SemanticsPropertyReceiver.() -> Unit = {
    operation.contentDescriptionId
      .takeUnless { it == 0 }
      ?.let { id -> state.text(id)?.let { contentDescription = it } }
    operation.textId
      .takeUnless { it == 0 }
      ?.let { id -> state.text(id)?.let { text = AnnotatedString(it) } }
    operation.stateDescriptionId
      .takeUnless { it == 0 }
      ?.let { id -> state.text(id)?.let { stateDescription = it } }
    androidXSemanticsRole(operation.role)?.let { role = it }
    if (!operation.enabled) disabled()
    if (operation.clickable && !hasClickAction) {
      onClick { false }
      rcAccessibilityOnlyClick = true
    }
  }
  return when (operation.mode) {
    RcAccessibilitySemantics.MODE_SET -> semantics(properties = properties)
    RcAccessibilitySemantics.MODE_CLEAR_AND_SET -> clearAndSetSemantics(properties)
    RcAccessibilitySemantics.MODE_MERGE ->
      semantics(mergeDescendants = true, properties = properties)
    else -> this
  }
}

internal fun androidXSemanticsRole(role: Int): Role? =
  when (role) {
    RcAccessibilitySemantics.ROLE_BUTTON -> Role.Button
    RcAccessibilitySemantics.ROLE_CHECKBOX -> Role.Checkbox
    RcAccessibilitySemantics.ROLE_SWITCH -> Role.Switch
    RcAccessibilitySemantics.ROLE_RADIO_BUTTON -> Role.RadioButton
    RcAccessibilitySemantics.ROLE_TAB -> Role.Tab
    RcAccessibilitySemantics.ROLE_IMAGE -> Role.Image
    RcAccessibilitySemantics.ROLE_DROPDOWN_LIST -> Role.DropdownList
    RcAccessibilitySemantics.ROLE_PICKER -> Role.ValuePicker
    RcAccessibilitySemantics.ROLE_CAROUSEL -> Role.Carousel
    else -> null
  }

/**
 * Indices into a layout compute's bounds list, as the native Swift player's
 * `NativeSwiftLayoutComputeBound` names them; the player reads the first four of the result.
 */
private object LayoutComputeBound {
  const val X = 0
  const val Y = 1
  const val WIDTH = 2
  const val HEIGHT = 3
  /** How many leading values of the result the player reads: x, y, width and height. */
  const val READ_COUNT = HEIGHT + 1
}

private fun Modifier.applyLayoutComputes(
  modifiers: RcLayoutModifiers,
  state: RcPlayerState,
): Modifier = layout { measurable, constraints ->
  val placeable = measurable.measure(constraints)
  val parentWidth = if (constraints.hasBoundedWidth) constraints.maxWidth else placeable.width
  val parentHeight = if (constraints.hasBoundedHeight) constraints.maxHeight else placeable.height
  var width = placeable.width
  var height = placeable.height
  var x = 0
  var y = 0
  modifiers.layoutComputes.forEach { block ->
    val values =
      state.evaluateLayoutCompute(
        block,
        floatArrayOf(
          x.toFloat(),
          y.toFloat(),
          width.toFloat(),
          height.toFloat(),
          parentWidth.toFloat(),
          parentHeight.toFloat(),
        ),
      )
    // A host's float array over the bounds list is what comes back, whatever its length. One that
    // cannot say where or how big the component is leaves it as measured, as the native Swift
    // player does (`NativeSwiftLayoutComputeSnapshot.evaluate` answers nil for it).
    if (
      values.size < LayoutComputeBound.READ_COUNT ||
        (0 until LayoutComputeBound.READ_COUNT).any { !values[it].isFinite() }
    ) {
      return@forEach
    }
    when (block.operation.type) {
      RcLayoutCompute.MEASURE -> {
        width =
          constraints.constrainWidth(
            values[LayoutComputeBound.WIDTH].roundHalfUpToInt().coerceAtLeast(0),
          )
        height =
          constraints.constrainHeight(
            values[LayoutComputeBound.HEIGHT].roundHalfUpToInt().coerceAtLeast(0),
          )
      }
      RcLayoutCompute.POSITION -> {
        x = values[LayoutComputeBound.X].roundHalfUpToInt()
        y = values[LayoutComputeBound.Y].roundHalfUpToInt()
      }
    }
  }
  layout(width, height) { placeable.placeRelative(x, y) }
}

/**
 * AndroidX wraps every graphics-layer float in an `AnimatableValue`, so a variable this modifier
 * reads eases to its new value instead of jumping there. Here each such float is a Compose
 * [Animatable] (see [rcLayerFloat]) — held per component, because two components can share one
 * identical modifier operation and still be mid-tween at different points.
 *
 * The targets are resolved in composition, which a host write or a document action already
 * recomposes; the eased values are read inside the [graphicsLayer] block, so a running tween only
 * updates the layer's properties each frame instead of recomposing the component or holding the
 * player's document frame loop open. Compose's own frame clock drives it, as it drives the player's
 * other layout transitions.
 */
@Composable
private fun Modifier.applyGraphicsLayer(
  operation: RcGraphicsLayerModifier,
  state: RcPlayerState,
  modulateAlphaLayer: RcModulateAlphaLayer?,
): Modifier {
  val attributes = remember(operation) { operation.attributes.associateBy { it.index } }
  fun float(index: Int) = attributes[index]
  fun int(index: Int): Int? = (attributes[index] as? RcGraphicsLayerAttribute.IntValue)?.value

  val scaleX = rcLayerFloat(float(RcGraphicsLayerModifier.SCALE_X), 1f, state)
  val scaleY = rcLayerFloat(float(RcGraphicsLayerModifier.SCALE_Y), 1f, state)
  val rotationX = rcLayerFloat(float(RcGraphicsLayerModifier.ROTATION_X), 0f, state)
  val rotationY = rcLayerFloat(float(RcGraphicsLayerModifier.ROTATION_Y), 0f, state)
  val rotationZ = rcLayerFloat(float(RcGraphicsLayerModifier.ROTATION_Z), 0f, state)
  // `GraphicsLayerModifierOperation`'s own default, so an absent origin pivots at the top-left as
  // it does in AndroidX's embedded Compose player; the current writer writes a centre explicitly.
  val transformOriginX = rcLayerFloat(float(RcGraphicsLayerModifier.TRANSFORM_ORIGIN_X), 0f, state)
  val transformOriginY = rcLayerFloat(float(RcGraphicsLayerModifier.TRANSFORM_ORIGIN_Y), 0f, state)
  val translationX = rcLayerFloat(float(RcGraphicsLayerModifier.TRANSLATION_X), 0f, state)
  val translationY = rcLayerFloat(float(RcGraphicsLayerModifier.TRANSLATION_Y), 0f, state)
  val translationZ = rcLayerFloat(float(RcGraphicsLayerModifier.TRANSLATION_Z), 0f, state)
  val shadowElevation = rcLayerFloat(float(RcGraphicsLayerModifier.SHADOW_ELEVATION), 0f, state)
  val alpha = rcLayerFloat(float(RcGraphicsLayerModifier.ALPHA), 1f, state)
  val cameraDistance = rcLayerFloat(float(RcGraphicsLayerModifier.CAMERA_DISTANCE), 8f, state)
  val shapeRadius = rcLayerFloat(float(RcGraphicsLayerModifier.SHAPE_RADIUS), 0f, state)
  val blurX = rcLayerFloat(float(RcGraphicsLayerModifier.BLUR_RADIUS_X), 0f, state)
  val blurY = rcLayerFloat(float(RcGraphicsLayerModifier.BLUR_RADIUS_Y), 0f, state)
  // The layer's compositing strategy (see [compositingStrategy]): `ModulateAlpha` applies the
  // layer's alpha to each draw rather than to the composited layer, and `Offscreen` isolates the
  // layer at full alpha, which is what lets a `BlendMode.Clear` cut-out stop at the layer instead
  // of punching through what is behind it. The View player still ignores the attribute (a
  // RenderNode layer composites like `Auto`).
  val compositingStrategy = remember(operation) { operation.compositingStrategy() }
  // The offsets drawn into a `ModulateAlpha` layer decide from these same eased values whether
  // they can keep a layer of their own (see [RcModulateAlphaLayer]). Bound once the composition
  // applies, not during it: the readers are snapshot state, and a recomposition that changed none
  // of them hands over the same readers, which writes nothing.
  if (modulateAlphaLayer != null) SideEffect { modulateAlphaLayer.bind(alpha, blurX, blurY) }
  val shapeType = int(RcGraphicsLayerModifier.SHAPE)
  val blurTileMode =
    when (int(RcGraphicsLayerModifier.BLUR_TILE_MODE)) {
      RcGraphicsLayerModifier.TILE_MODE_REPEATED -> TileMode.Repeated
      RcGraphicsLayerModifier.TILE_MODE_MIRROR -> TileMode.Mirror
      RcGraphicsLayerModifier.TILE_MODE_DECAL -> TileMode.Decal
      else -> TileMode.Clamp
    }
  val ambientShadow = int(RcGraphicsLayerModifier.AMBIENT_SHADOW_COLOR)?.let(::Color)
  val spotShadow = int(RcGraphicsLayerModifier.SPOT_SHADOW_COLOR)?.let(::Color)
  return graphicsLayer {
    this.scaleX = scaleX()
    this.scaleY = scaleY()
    this.rotationX = rotationX()
    this.rotationY = rotationY()
    this.rotationZ = rotationZ()
    transformOrigin = TransformOrigin(transformOriginX(), transformOriginY())
    this.translationX = translationX()
    this.translationY = translationY()
    // A RenderNode's shadow sits at elevation + translationZ, which is what AndroidX's paint
    // context sets; Compose has no translationZ, so the sum goes into shadowElevation.
    this.shadowElevation = shadowElevation() + translationZ()
    this.alpha = alpha()
    this.compositingStrategy = compositingStrategy
    this.cameraDistance = cameraDistance()
    // The layer's outline. Compose uses it for the shadow; the layer is not clipped to it, since
    // the document has no clip attribute and neither AndroidX player clips there.
    shape =
      when (shapeType) {
        RcGraphicsLayerModifier.SHAPE_ROUND_RECT -> RoundedCornerShape(CornerSize(shapeRadius()))
        RcGraphicsLayerModifier.SHAPE_CIRCLE -> CircleShape
        else -> RectangleShape
      }
    ambientShadow?.let { ambientShadowColor = it }
    spotShadow?.let { spotShadowColor = it }
    val radiusX = blurX()
    val radiusY = blurY()
    renderEffect =
      if (rcLayerBlurs(radiusX, radiusY)) BlurEffect(radiusX, radiusY, blurTileMode) else null
  }
}

/**
 * One graphics-layer float, as a reader for the [graphicsLayer] block.
 *
 * A variable the document or a host moves eases to its new value over AndroidX `AnimatableValue`'s
 * 300ms standard curve — [DefaultRcAnimationSpec]'s motion, sampled through [rcMotionEasing] — and
 * a change mid-tween eases on from wherever the value is. Two rules come with it, and they matter
 * more than the curve does:
 * * **No animation on first appearance.** The [Animatable] starts at the first value the variable
 *   takes, the document's opening pose.
 * * **A source the document keeps moving is followed, not chased.** A literal cannot change, and a
 *   clock-driven or dragged value (see [RcPlayerState.isContinuouslyDriven]) moves every frame;
 *   easing towards each new target in turn would draw it a third of a second behind itself, so both
 *   are read straight through.
 */
@Composable
// Internal, not private, only so `RcLayerFloatTest` can check the readers stay the same object.
internal fun rcLayerFloat(
  attribute: RcGraphicsLayerAttribute?,
  default: Float,
  state: RcPlayerState,
): () -> Float {
  // Each reader is remembered for what it captures, so a recomposition that changed none of them
  // returns the same reader, and `RcModulateAlphaLayer.bind` sees no change (`RcLayerFloatTest`).
  // A float is keyed by its bits: compared as a number, `-0f` would keep the `0f` reader, and a
  // NaN target (the frame-less clock branch below can resolve one) would never match itself.
  val word =
    (attribute as? RcGraphicsLayerAttribute.FloatValue)?.value
      ?: return remember(default.toRawBits()) { { default } }
  val target = state.resolve(word)
  val referencedId = word.referencedId ?: return remember(target.toRawBits()) { { target } }
  if (state.isContinuouslyDriven(referencedId)) {
    // Resolved in the layer block, not captured here: a component whose parameters did not change
    // is skipped on recomposition, so a captured value left a clock-bound layer on its first frame
    // for good. Reading the frame time in the same block is what re-runs it each frame.
    val frame = LocalRcFrameTime.current
    return if (frame != null) {
      remember(frame, state, word) {
        {
          frame.floatValue
          state.resolve(word)
        }
      }
    } else {
      remember(target.toRawBits()) { { target } }
    }
  }
  val animatable = remember(state) { Animatable(target) }
  // A host change that eases a layer keeps the lookahead pass it switched on until the tween ends:
  // dropping the pass rebuilds the tree, which would land the value mid-way.
  RegisterLayoutAnimation(animatable) { animatable.isRunning }
  LaunchedEffect(animatable, target) {
    when {
      // A value with nothing to ease from lands, as the first one does.
      !target.isFinite() || !animatable.value.isFinite() -> animatable.snapTo(target)
      animatable.targetValue != target -> animatable.animateTo(target, RcLayerTween)
    }
  }
  return remember(animatable) { { animatable.value } }
}

/** AndroidX `AnimatableValue`'s tween: 300ms along `GeneralEasing.CUBIC_STANDARD`. */
private val RcLayerTween: FiniteAnimationSpec<Float> =
  tween(
    durationMillis = DefaultRcAnimationSpec.rcMotionDurationMillis(),
    easing = DefaultRcAnimationSpec.rcMotionEasing(),
  )

private fun Modifier.applyDimensionConstraint(
  operation: ee.schimke.composeai.rcplayer.protocol.RcOperation,
  state: RcPlayerState,
  density: Density,
): Modifier =
  when (operation) {
    is RcWidthInModifier ->
      applyWidthRange(
        state.dimensionConstraintDp(state.resolve(operation.minimum), density),
        state.dimensionConstraintDp(state.resolve(operation.maximum), density),
      )
    is RcHeightInModifier ->
      applyHeightRange(
        state.dimensionConstraintDp(state.resolve(operation.minimum), density),
        state.dimensionConstraintDp(state.resolve(operation.maximum), density),
      )
    is RcDimensionConstraintsModifier ->
      when (operation.type) {
        RcDimensionConstraintsModifier.HORIZONTAL ->
          applyWidthRange(
            state.dimensionConstraintDp(state.resolve(operation.minimum), density),
            state.dimensionConstraintDp(state.resolve(operation.maximum), density),
          )
        RcDimensionConstraintsModifier.VERTICAL ->
          applyHeightRange(
            state.dimensionConstraintDp(state.resolve(operation.minimum), density),
            state.dimensionConstraintDp(state.resolve(operation.maximum), density),
          )
        RcDimensionConstraintsModifier.REQUIRED_HORIZONTAL ->
          applyWidthRange(
            state.dimensionConstraintDp(state.resolve(operation.minimum), density),
            state.dimensionConstraintDp(state.resolve(operation.maximum), density),
            required = true,
          )
        RcDimensionConstraintsModifier.REQUIRED_VERTICAL ->
          applyHeightRange(
            state.dimensionConstraintDp(state.resolve(operation.minimum), density),
            state.dimensionConstraintDp(state.resolve(operation.maximum), density),
            required = true,
          )
        else -> this
      }
    else -> this
  }

private fun RcPlayerState.dimensionConstraintDp(value: Float, density: Density): Float =
  // lint-ok: R36 the cap's four call sites are the existing boundary between remote values and
  // Compose.
  if (value == -1f) value
  else
    rcDimensionConstraintDp(value, density.density, document.header.densityBehavior)
      .capForComposeConstraints(density)

private fun Modifier.applyWidthRange(
  minimum: Float,
  maximum: Float,
  required: Boolean = false,
): Modifier {
  val min = minimum.dp
  val max = maximum.dp
  return when {
    minimum == -1f && maximum == -1f -> this
    required && minimum == -1f -> requiredWidthIn(max = max)
    required && maximum == -1f -> requiredWidthIn(min = min)
    required -> requiredWidthIn(min = min, max = max)
    minimum == -1f -> widthIn(max = max)
    maximum == -1f -> widthIn(min = min)
    else -> widthIn(min = min, max = max)
  }
}

private fun Modifier.applyHeightRange(
  minimum: Float,
  maximum: Float,
  required: Boolean = false,
): Modifier {
  val min = minimum.dp
  val max = maximum.dp
  return when {
    minimum == -1f && maximum == -1f -> this
    required && minimum == -1f -> requiredHeightIn(max = max)
    required && maximum == -1f -> requiredHeightIn(min = min)
    required -> requiredHeightIn(min = min, max = max)
    minimum == -1f -> heightIn(max = max)
    maximum == -1f -> heightIn(min = min)
    else -> heightIn(min = min, max = max)
  }
}

@Composable
private fun Modifier.applyPaintDecorator(
  operation: ee.schimke.composeai.rcplayer.protocol.RcOperation,
  state: RcPlayerState,
): Modifier {
  val localDensity = androidx.compose.ui.platform.LocalDensity.current
  return when (operation) {
    is RcBackgroundModifier -> drawBehind { drawRcBackground(operation, state, size) }
    is RcBorderModifier -> drawBehind { drawRcBorder(operation, state, localDensity, size) }
    // Component clips are Compose's own layer clip — what `Modifier.clip` expands to — so the
    // content (and hit testing) is clipped by the layer rather than by a hand-rolled draw pass.
    // The lambda form of `graphicsLayer` keeps the radius reads in the layer phase: an animated
    // corner re-clips without recomposing.
    RcClipRectModifier -> clipToBounds()
    is RcRoundedClipRectModifier ->
      graphicsLayer {
        shape =
          RcCornerClipShape(
            topLeft = state.dpTypedPixels(state.resolve(operation.topStart), localDensity),
            topRight = state.dpTypedPixels(state.resolve(operation.topEnd), localDensity),
            bottomRight = state.dpTypedPixels(state.resolve(operation.bottomEnd), localDensity),
            bottomLeft = state.dpTypedPixels(state.resolve(operation.bottomStart), localDensity),
          )
        clip = true
      }
    else -> this
  }
}

/**
 * A rounded-rect clip in pixels. Not `RoundedCornerShape`: that one mirrors start/end under RTL,
 * while AndroidX's own `RemoteRoundedClipShape` always maps the wire's "start" corners to the left.
 * `Outline.Rounded` scales oversized radii the same way Skia's `addRoundRect` does.
 */
private data class RcCornerClipShape(
  val topLeft: Float,
  val topRight: Float,
  val bottomRight: Float,
  val bottomLeft: Float,
) : Shape {
  override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density) =
    Outline.Rounded(
      RoundRect(
        left = 0f,
        top = 0f,
        right = size.width,
        bottom = size.height,
        topLeftCornerRadius = CornerRadius(topLeft.coerceAtLeast(0f)),
        topRightCornerRadius = CornerRadius(topRight.coerceAtLeast(0f)),
        bottomRightCornerRadius = CornerRadius(bottomRight.coerceAtLeast(0f)),
        bottomLeftCornerRadius = CornerRadius(bottomLeft.coerceAtLeast(0f)),
      ),
    )
}

private fun RcPlayerState.borderWidthPixels(word: RcFloatWord, density: Density): Float {
  val version = document.header.version
  val atLeastV7 = version.major > 1 || (version.major == 1 && version.minor >= 1)
  return if (document.header.densityBehavior == RcHeader.DENSITY_BEHAVIOR_LEGACY && !atLeastV7) {
    resolve(word) * density.density
  } else {
    dpTypedPixels(resolve(word), density)
  }
}

/**
 * AndroidX's `RippleModifier`, as a Compose [Modifier.indication] at the modifier's wire position.
 *
 * The component's clickable (or multi-click recogniser) emits its presses into [interactions]; a
 * component that asks for a ripple but has no click action of its own gets a press observer in its
 * place, because AndroidX ripples on every touch down whether or not the component is clickable.
 */
private fun Modifier.applyAndroidXRipple(
  interactions: MutableInteractionSource,
  emitOwnPresses: Boolean,
): Modifier {
  val ripple = indication(interactions, RcRippleIndication)
  if (!emitOwnPresses) return ripple
  return ripple.pointerInput(interactions) {
    awaitEachGesture {
      val down = awaitFirstDown(requireUnconsumed = false)
      val press = PressInteraction.Press(down.position)
      interactions.tryEmit(press)
      val up = waitForUpOrCancellation()
      interactions.tryEmit(
        if (up != null) PressInteraction.Release(press) else PressInteraction.Cancel(press),
      )
    }
  }
}

/**
 * The Java player's clipped two-phase ripple, drawn as a Compose [IndicationNodeFactory] rather
 * than Material's ripple: the colour fades from `0xb4fafafa` to transparent over a second while the
 * radius grows to the component's larger side in half that, from the press position. Material's
 * `ripple()` is not in this module's dependency set, and its look is theme-derived rather than the
 * one the document's reference draws.
 */
private data object RcRippleIndication : IndicationNodeFactory {
  override fun create(interactionSource: InteractionSource): DelegatableNode =
    RcRippleNode(interactionSource)
}

private class RcRippleNode(private val interactionSource: InteractionSource) :
  Modifier.Node(), DrawModifierNode, CompositionLocalConsumerModifierNode {
  private val colorProgress = Animatable(1f)
  private val radiusProgress = Animatable(1f)
  private var origin = Offset.Zero

  override fun onAttach() {
    coroutineScope.launch {
      interactionSource.interactions.collect { interaction ->
        if (interaction is PressInteraction.Press) start(interaction.pressPosition)
      }
    }
  }

  private fun start(position: Offset) {
    origin = position
    currentValueOf(LocalHapticFeedback).performHapticFeedback(HapticFeedbackType.LongPress)
    val standard = CubicBezierEasing(.4f, 0f, .2f, 1f)
    coroutineScope.launch {
      colorProgress.snapTo(0f)
      colorProgress.animateTo(1f, tween(durationMillis = 1_000, easing = standard))
    }
    coroutineScope.launch {
      radiusProgress.snapTo(0f)
      radiusProgress.animateTo(1f, tween(durationMillis = 500, easing = standard))
    }
  }

  override fun ContentDrawScope.draw() {
    drawContent()
    if (colorProgress.value < 1f || radiusProgress.value < 1f) {
      val color = lerp(Color(0xb4fafafa.toInt()), Color(0x00c8c8c8), colorProgress.value)
      val radius = maxOf(size.width, size.height) * radiusProgress.value
      clipRect { drawCircle(color = color, radius = radius, center = origin) }
    }
  }
}

private fun Modifier.applyWidth(
  width: RcWidthModifier,
  state: RcPlayerState,
  density: Density,
): Modifier =
  when (width.type) {
    // EXACT is a dp-typed field: pixels in LEGACY and PIXELS documents, dp in DP ones, as AndroidX
    // `DimensionModifierOperation.updateVariables` scales it — and as the embedded player reads it
    // since androidx/androidx@65a3bf206. Dividing it by the density regardless drew a DP document's
    // fixed-size components at 1/density.
    RcDimensionType.EXACT ->
      width(state.dpTypedDp(state.resolve(width.value), density).capForComposeConstraints(density))
    RcDimensionType.EXACT_DP ->
      width(state.resolve(width.value).dp.capForComposeConstraints(density))
    RcDimensionType.FILL,
    RcDimensionType.FILL_PARENT_MAX_WIDTH -> fillMaxWidth(state.fillFraction(width.value))
    // WRAP is the *absence* of a size modifier — Compose already sizes a component to its content,
    // which is how AndroidX's own embedded player implements it too. INTRINSIC_MIN/MAX fall here
    // as well, and those genuinely are unimplemented; `composeSupportReport` draws that line, so
    // the two cases stay distinguishable even though the modifier chain treats them alike.
    else -> this
  }

private fun RowScope.rowWeightModifier(node: RcLayoutNode, state: RcPlayerState): Modifier =
  rcChildWeight(node.modifiers.width?.type, node.modifiers.width?.value, state)?.let {
    Modifier.weight(it)
  } ?: Modifier

/**
 * The weight a row or column gives a child whose main-axis dimension, of [type] and [value], is a
 * `WEIGHT`, or null when the child is not weighted.
 *
 * The weight may be a variable, and a variable can fail to resolve to a number: an id nothing has
 * written yet, or an expression that divides zero by zero. `Modifier.weight` throws on NaN, which
 * took the whole document down. Such a child is left unweighted and sized by its content, as
 * AndroidX's embedded player leaves it (androidx-main `300a543b2`). A zero or negative weight stays
 * a weighted child with no share of the space, which is what `remote-core`'s row and column give
 * it.
 */
private fun rcChildWeight(type: Int?, value: RcFloatWord?, state: RcPlayerState): Float? {
  if (type != RcDimensionType.WEIGHT || value == null) return null
  val weight = state.resolve(value)
  return if (weight.isNaN()) null else weight.coerceAtLeast(Float.MIN_VALUE)
}

private fun Float.finiteOr(default: Float): Float = if (isFinite()) this else default

/** A row child's `alignBy` anchor, as AndroidX's RowLayout resolves it. */
private sealed interface RcRowAnchor {
  /** A text baseline, read from the measured child; a child with no text anchors at its top. */
  data class Baseline(val line: AlignmentLine) : RcRowAnchor

  /** A literal or state-resolved line, or 0 for a child without `alignBy`. */
  data class Fixed(val value: Float) : RcRowAnchor
}

/**
 * The children of a row that carries `alignBy`, and what their measure passes report.
 *
 * AndroidX's RowLayout places every child at `round(base + maxAnchor - anchor)`, where `maxAnchor`
 * spans the literal anchors and the measured baselines alike, and `base` offsets the group against
 * the tallest child. Compose's Row lines children up on integer alignment lines, so a fractional
 * anchor can only be snapped once the row's largest anchor is known — and that includes baselines,
 * which exist only after measure. Compose's Row asks for every child's `alignBy { }` value after it
 * has measured all of them, so each child records its height and baseline here while it is measured
 * and the `alignBy` blocks read the finished set.
 *
 * Kept across recompositions: a child that is not remeasured keeps its last, still current, entry.
 */
private class RcAlignedRowMeasurements(size: Int) {
  val heights = IntArray(size)
  val baselines = IntArray(size)
}

private class RcAlignedRow(
  val anchors: List<RcRowAnchor>,
  /** False for a GONE child: it is not laid out, so its recorded measurements are stale. */
  val laidOut: BooleanArray,
  val measurements: RcAlignedRowMeasurements,
) {
  private val fixedAnchors = anchors.filterIsInstance<RcRowAnchor.Fixed>().map { it.value }
  private val hasBaselines = fixedAnchors.size != anchors.size

  val tallestChild: Int
    get() = anchors.indices.maxOf { if (laidOut[it]) measurements.heights[it] else 0 }

  /**
   * The integer line for a fixed anchor: `reference - round(maxAnchor - anchor)`, so the Row's
   * `maxAnchor - anchor` is exactly the value AndroidX rounds. With baselines in the row the
   * reference is `round(maxAnchor)`, which a baseline (an integer no larger than `maxAnchor`) never
   * exceeds; without them it is the fixed anchors' rounded span, keeping every line non-negative
   * because Compose's Row never aligns to a line above 0.
   */
  fun fixedLine(anchor: Float): Int {
    val maximumFixed = fixedAnchors.max()
    val maximumBaseline =
      anchors.indices
        .filter { anchors[it] is RcRowAnchor.Baseline && laidOut[it] }
        .maxOfOrNull { measurements.baselines[it] }
    val maximum = maxOf(maximumFixed, maximumBaseline?.toFloat() ?: maximumFixed)
    val reference =
      if (hasBaselines) maximum.roundHalfUpToInt()
      else (maximum - fixedAnchors.min()).roundHalfUpToInt()
    return reference - (maximum - anchor).roundHalfUpToInt()
  }
}

/** The aligned-row layout state for [children], or null when none of them carries `alignBy`. */
@Composable
private fun rememberRcAlignedRow(
  children: List<RcLayoutNode>,
  state: RcPlayerState,
): RcAlignedRow? {
  val measurements = remember(children.size) { RcAlignedRowMeasurements(children.size) }
  if (children.none { it.modifiers.alignBy != null }) return null
  val laidOut =
    BooleanArray(children.size) { index ->
      children[index].modifiers.visibility?.let {
        androidXVisibility(state.integer(it.visibilityId) ?: 0) != 0
      } != false
    }
  val anchors = children.mapIndexed { index, child ->
    val line = child.modifiers.alignBy?.line
    when (line?.referencedId) {
      // A GONE baseline child measures as nothing and so anchors at 0, as it does upstream.
      RcAlignByModifier.FIRST_BASELINE_ID ->
        if (laidOut[index]) RcRowAnchor.Baseline(FirstBaseline) else RcRowAnchor.Fixed(0f)
      RcAlignByModifier.LAST_BASELINE_ID ->
        if (laidOut[index]) RcRowAnchor.Baseline(LastBaseline) else RcRowAnchor.Fixed(0f)
      null -> RcRowAnchor.Fixed(line?.value ?: 0f)
      else -> RcRowAnchor.Fixed(state.resolve(line))
    }
  }
  return RcAlignedRow(anchors, laidOut, measurements)
}

/**
 * Records the child's height and baseline for [RcAlignedRow], and aligns it with Compose's
 * `RowScope.alignBy`, whose block the Row evaluates once every child has been measured.
 */
private fun RowScope.rcRowAnchorModifier(row: RcAlignedRow, index: Int): Modifier {
  val anchor = row.anchors[index]
  return Modifier.alignBy { measured ->
      when (anchor) {
        is RcRowAnchor.Fixed -> row.fixedLine(anchor.value)
        // Read from the child rather than the record so the Row observes the baseline and is
        // remeasured when it moves; the record holds the same value for the fixed anchors.
        is RcRowAnchor.Baseline ->
          measured[anchor.line].takeUnless { it == AlignmentLine.Unspecified } ?: 0
      }
    }
    .layout { measurable, constraints ->
      val placeable = measurable.measure(constraints)
      row.measurements.heights[index] = placeable.height
      if (anchor is RcRowAnchor.Baseline) {
        row.measurements.baselines[index] =
          placeable[anchor.line].takeUnless { it == AlignmentLine.Unspecified } ?: 0
      }
      layout(placeable.width, placeable.height) { placeable.place(0, 0) }
    }
}

/**
 * Sizes and positions an aligned row the way AndroidX's RowLayout does: its height is the tallest
 * child's, not the aligned group's extent, and the group is offset by the row's vertical
 * positioning against that height. This runs as part of the Row's own measure, after its children
 * have recorded their heights.
 */
private fun Modifier.rcAlignedRowPositioning(
  row: RcAlignedRow,
  alignment: Alignment.Vertical,
): Modifier = layout { measurable, constraints ->
  val placeable = measurable.measure(constraints.copy(minHeight = 0))
  val tallestChild = row.tallestChild
  val height = constraints.constrainHeight(tallestChild)
  layout(placeable.width, height) { placeable.place(0, alignment.align(tallestChild, height)) }
}

internal inline fun rcAlignByLine(
  alignBy: RcAlignByModifier,
  state: RcPlayerState,
  baseline: (AlignmentLine) -> Int,
): Float =
  when (alignBy.line.referencedId) {
    null -> alignBy.line.value.finiteOr(0f)
    RcAlignByModifier.FIRST_BASELINE_ID ->
      (baseline(FirstBaseline).takeUnless { it == AlignmentLine.Unspecified } ?: 0).toFloat()
    RcAlignByModifier.LAST_BASELINE_ID ->
      (baseline(LastBaseline).takeUnless { it == AlignmentLine.Unspecified } ?: 0).toFloat()
    else -> state.resolve(alignBy.line).finiteOr(0f)
  }

private fun ColumnScope.columnWeightModifier(node: RcLayoutNode, state: RcPlayerState): Modifier =
  rcChildWeight(node.modifiers.height?.type, node.modifiers.height?.value, state)?.let {
    Modifier.weight(it)
  } ?: Modifier

private fun Modifier.applyHeight(
  height: RcHeightModifier,
  state: RcPlayerState,
  density: Density,
): Modifier =
  when (height.type) {
    // A dp-typed field, like EXACT width: see [applyWidth].
    RcDimensionType.EXACT ->
      height(
        state.dpTypedDp(state.resolve(height.value), density).capForComposeConstraints(density),
      )
    RcDimensionType.EXACT_DP ->
      height(state.resolve(height.value).dp.capForComposeConstraints(density))
    RcDimensionType.FILL,
    RcDimensionType.FILL_PARENT_MAX_HEIGHT -> fillMaxHeight(state.fillFraction(height.value))
    // See `applyWidth`: WRAP is Compose's default sizing, INTRINSIC_MIN/MAX are the unimplemented
    // pair the support report names.
    else -> this
  }

/**
 * The fraction a fill modifier fills, or all of it when the document gives none.
 *
 * "None" is a NaN that references nothing — which includes the plain quiet NaN `0x7fc00000`. Its
 * NaN payload is 0, and AndroidX's `Utils.isVariable` rejects id 0 as a reference, so it is not a
 * read of slot 0: resolving it that way read 0 and laid a `fillMaxSize()` box out at 0 x 0, which
 * left its click target untappable.
 */
private fun RcPlayerState.fillFraction(value: RcFloatWord): Float =
  if (value.value.isNaN() && (value.referencedId ?: 0) == 0) 1f else resolve(value)

internal data class RcRootTransform(
  val scaleX: Float,
  val scaleY: Float,
  val translateX: Float,
  val translateY: Float,
)

/** AndroidX CoreDocument.computeScale/computeTranslate semantics for root canvas documents. */
internal fun computeRootTransform(
  documentWidth: Float,
  documentHeight: Float,
  viewportWidth: Float,
  viewportHeight: Float,
  behavior: RcRootContentBehavior?,
): RcRootTransform {
  if (behavior?.sizing != RcRootContentBehavior.SIZING_SCALE) {
    return RcRootTransform(1f, 1f, 0f, 0f)
  }
  val widthRatio = viewportWidth / documentWidth.coerceAtLeast(1f)
  val heightRatio = viewportHeight / documentHeight.coerceAtLeast(1f)
  val scale =
    when (behavior.mode) {
      RcRootContentBehavior.SCALE_INSIDE -> minOf(1f, widthRatio, heightRatio)
      RcRootContentBehavior.SCALE_FIT -> minOf(widthRatio, heightRatio)
      RcRootContentBehavior.SCALE_FILL_WIDTH -> widthRatio
      RcRootContentBehavior.SCALE_FILL_HEIGHT -> heightRatio
      RcRootContentBehavior.SCALE_CROP -> maxOf(widthRatio, heightRatio)
      else -> 1f
    }
  val scaleX = if (behavior.mode == RcRootContentBehavior.SCALE_FILL_BOUNDS) widthRatio else scale
  val scaleY = if (behavior.mode == RcRootContentBehavior.SCALE_FILL_BOUNDS) heightRatio else scale
  val contentWidth = documentWidth * scaleX
  val contentHeight = documentHeight * scaleY
  val translateX =
    when (behavior.alignment and 0xf0) {
      RcRootContentBehavior.ALIGNMENT_HORIZONTAL_CENTER -> (viewportWidth - contentWidth) / 2f
      RcRootContentBehavior.ALIGNMENT_END -> viewportWidth - contentWidth
      else -> 0f
    }
  val translateY =
    when (behavior.alignment and 0x0f) {
      RcRootContentBehavior.ALIGNMENT_VERTICAL_CENTER -> (viewportHeight - contentHeight) / 2f
      RcRootContentBehavior.ALIGNMENT_BOTTOM -> viewportHeight - contentHeight
      else -> 0f
    }
  return RcRootTransform(scaleX, scaleY, translateX, translateY)
}

/**
 * The canvas paint, as `PaintData` operations leave it.
 *
 * [typefaces] is the host's loader, so canvas text resolves its families the way `CoreText` does —
 * a host that supplies a default face gets it on a `DrawText` as well as on a text component.
 */
private class RcPaintState(
  val typefaces: RcTypefaceLoader = RcTypefaceLoader.Empty,
  /** Told about each text run as it is drawn; null — the default — records nothing. */
  val observer: RcDrawObserver? = null,
  /** The document's `FontData` fonts, which a `TYPEFACE` may name as `CoreText` does. */
  val documentFonts: RcDocumentFonts = RcDocumentFonts.Empty,
  /** Draws operations decoded by installed player extensions; null when none apply. */
  val extensions: RcExtensionSessions? = null,
  /** The root transform's scale this stream is drawn under; extensions size their output by it. */
  val rootScaleX: Float = 1f,
  val rootScaleY: Float = 1f,
) {
  var color: Int = 0xff000000.toInt()
  var strokeWidth: Float = 1f
  var strokeMiter: Float = Stroke.DefaultMiter
  var stroke: Boolean = false
  var strokeCap: StrokeCap = StrokeCap.Butt
  var strokeJoin: StrokeJoin = StrokeJoin.Miter
  /** The dash a `PATH_EFFECT` set, or null for solid strokes. */
  var pathEffect: PathEffect? = null
  var alpha: Float = 1f
  var blendMode: BlendMode = BlendMode.SrcOver
  var blendModeValue: Int = 3
  var brush: Brush? = null
  var baseShader: Shader? = null
  var runtimeShaderOwner: Any? = null
  var colorFilter: ColorFilter? = null
  /** How bitmaps are sampled when scaled — `FILTER_BITMAP` / `IMAGE_FILTER_QUALITY`. */
  var filterQuality: FilterQuality = FilterQuality.Low
  var textSize: Float = 16f
  /**
   * The family a `TYPEFACE` command named — a generic or a host family — or null for the default.
   * Kept as a name rather than a resolved [FontFamily] because `FONT_AXIS` may come after it in the
   * same `PaintData`, and the family has to be instanced at those axes.
   */
  var fontName: String? = null
  /** The `FontData` id a `TYPEFACE` named, or -1; see [rcPaintTypeface]. */
  var fontDataId: Int = -1
  /** The axes the last `FONT_AXIS` command set; it replaces the whole set, as AndroidX does. */
  var fontVariations: RcFontVariations? = null
  /**
   * Until a `PaintData` names a font type, the host's default face — as `CoreText` gets it.
   * Resolved per use: the host caches each family per axis set, so this is a lookup.
   */
  val fontFamily: FontFamily
    get() =
      rcResolveTypeface(
        fontName,
        fontDataId,
        documentFonts,
        typefaces,
        fontVariations,
        fontWeight.weight,
        fontStyle == FontStyle.Italic,
      )

  var fontWeight: FontWeight = FontWeight.Normal
  var fontStyle: FontStyle = FontStyle.Normal
  var fontType: Int = 0

  fun composeColor(): Color {
    val color = Color(color)
    return color.copy(alpha = color.alpha * alpha)
  }

  /**
   * The paint's alpha as an Android `Paint` applies it to a shader, brush or bitmap: the colour's
   * own alpha channel times [alpha]. `RemotePaint` writes its alpha into `COLOR` rather than a
   * separate `ALPHA`, so reading [alpha] alone drew translucent gradients and bitmaps opaque.
   */
  fun effectiveAlpha(): Float = (Color(color).alpha * alpha).coerceIn(0f, 1f)

  fun glyphPaint(): RcGlyphPaint =
    RcGlyphPaint(effectiveAlpha(), colorFilter, blendMode, filterQuality)

  fun style() =
    if (stroke) {
      Stroke(
        width = strokeWidth,
        miter = strokeMiter,
        cap = strokeCap,
        join = strokeJoin,
        pathEffect = pathEffect,
      )
    } else {
      Fill
    }
}

/**
 * The float functions a draw stream can call: those it defines itself, then any the document
 * defines elsewhere ([document]). Core resolves a `FloatFunctionCall` against the whole document,
 * and writers put definitions ahead of the layout, so a component's stream calls functions it does
 * not contain.
 */
private class RcFloatFunctionRuntime(
  private val document: Map<Int, RcLinkedNode.Container> = emptyMap(),
) {
  val definitions = mutableMapOf<Int, RcLinkedNode.Container>()

  fun definition(id: Int): RcLinkedNode.Container? = definitions[id] ?: document[id]

  val executing = mutableSetOf<Int>()
  val shaders = mutableMapOf<Int, RcShaderData>()
}

/**
 * Runs a document's custom visibility animations: the `FloatFunctionDefine` an `AnimationSpec`
 * names with `enterFunctionId` / `exitFunctionId` for a `CUSTOM` enter or exit (remote-core alpha22
 * `AnimateMeasure.executeCustomAnimation`).
 *
 * The function is bound as core binds it — (progress, width, height, x, y, component id), the
 * position in the component's parent — and draws in its parent's space from a reset paint. Its
 * `DrawContent` draws the component, clipped to its bounds in a layer at the paint's alpha, as
 * core's `DrawContent` composites an animating component. The component is also the *active* one
 * for alpha22's component offscreen buffers: one drawn into is sized to it, and a `DrawContent`
 * while the buffer is the target paints the component into it at the buffer's origin. Each call
 * runs in an offscreen-buffer scope of its own, as core's `AnimateMeasure` does.
 */
internal class RcVisibilityFunctions(
  private var operations: List<RcLinkedNode>,
  private val state: RcPlayerState,
  private val textMeasurer: TextMeasurer,
  private val images: MutableMap<Int, ImageBitmap>,
  private val theme: Int,
  private val typefaces: RcTypefaceLoader,
  private val drawObserver: RcDrawObserver?,
  private val offscreenTargets: RcOffscreenTargetPool,
  private val captures: RcComponentCaptures? = null,
  /** The document's `FontData` fonts, which a function's paint may name as other streams do. */
  private val documentFonts: RcDocumentFonts = RcDocumentFonts.Empty,
  private val extensionSessions: RcExtensionSessions? = null,
) {
  private var definitionsCache: Map<Int, RcLinkedNode.Container>? = null

  /**
   * Looks functions up in [next] from now on: a version the player took in place (see
   * [RcPreparedDocument.stateBase]).
   */
  fun retarget(next: List<RcLinkedNode>) {
    if (next === operations) return
    operations = next
    definitionsCache = null
  }

  /** Every function the document defines, wherever it sits; found on first use. */
  val definitions: Map<Int, RcLinkedNode.Container>
    get() = definitionsCache ?: definitionsOf().also { definitionsCache = it }

  private fun definitionsOf(): Map<Int, RcLinkedNode.Container> = buildMap {
    fun collect(nodes: List<RcLinkedNode>) {
      for (node in nodes) {
        if (node !is RcLinkedNode.Container) continue
        (node.operation as? RcFloatFunctionDefine)?.let { put(it.id, node) }
        collect(node.children)
      }
    }
    collect(operations)
  }

  /** How deep each function is running: a nested component can animate with the same one. */
  private val depths = mutableMapOf<Int, Int>()

  /**
   * Draws [scope]'s component through function [functionId] at [progress], or returns false — and
   * draws nothing — when the document defines no such function, so the caller paints the component
   * as it is, as core does.
   */
  fun draw(
    scope: ContentDrawScope,
    functionId: Int,
    progress: Float,
    position: Offset,
    componentId: Int,
  ): Boolean {
    val definition = definitions[functionId] ?: return false
    val parameters = (definition.operation as RcFloatFunctionDefine).parameterIds
    val depth = depths[functionId] ?: 0
    // Core's `FloatFunctionDefine.MAX_EXECUTION_DEPTH`; past it core throws and we paint plainly.
    if (depth >= MAX_FUNCTION_DEPTH) return false
    val x = floor(position.x)
    val y = floor(position.y)
    val arguments =
      floatArrayOf(
        progress,
        ceil(position.x - x + scope.size.width),
        ceil(position.y - y + scope.size.height),
        x,
        y,
        // Core loads the component id as both an integer and a float; `setFloat` keeps both.
        componentId.toFloat(),
      )
    val bound = parameters.take(arguments.size)
    // Re-entered from a nested component's content: the outer call's arguments come back after.
    val outer =
      if (depth > 0) bound.map { state.resolve(RcFloatWord(NAN_REFERENCE or (it and ID_MASK))) }
      else null
    bound.forEachIndexed { index, id -> state.setFloat(id, arguments[index]) }
    depths[functionId] = depth + 1
    val canvas = scope.drawContext.canvas
    val paint = RcPaintState(typefaces, drawObserver, documentFonts, extensionSessions)
    canvas.save()
    canvas.translate(-position.x, -position.y)
    // Core's `AnimateMeasure` runs the function in an offscreen-buffer scope of its own, so a
    // nested component animating with this function gets its own buffers.
    offscreenTargets.pushScope()
    try {
      scope.drawOperations(
        definition.children,
        state,
        paint,
        mutableMapOf(),
        textMeasurer,
        images,
        RcFloatFunctionRuntime().also { it.definitions.putAll(definitions) },
        theme,
        filterTheme = false,
        drawContent = {
          val target = scope.drawContext.canvas
          target.save()
          target.translate(position.x, position.y)
          target.saveLayer(
            Rect(0f, 0f, scope.size.width, scope.size.height),
            Paint().apply { alpha = paint.effectiveAlpha() },
          )
          try {
            scope.drawContent()
          } finally {
            target.restore()
            target.restore()
          }
        },
        offscreenTargets = offscreenTargets,
        // The animating component is the active one: a buffer it is captured into is sized to it,
        // and core's `DrawContent` paints it there as it is, at the buffer's origin.
        active = RcActiveComponent(componentId, scope.size, drawSelf = { scope.drawContent() }),
        captures = captures,
        inFunction = true,
      )
    } finally {
      offscreenTargets.popScope(images)
      canvas.restore()
      if (depth == 0) depths.remove(functionId) else depths[functionId] = depth
      outer?.forEachIndexed { index, value -> state.setFloat(bound[index], value) }
    }
    return true
  }

  private companion object {
    const val MAX_FUNCTION_DEPTH = 16
    const val NAN_REFERENCE = 0x7fc00000
    const val ID_MASK = 0x003fffff
  }
}

/**
 * Per-draw-pass canvas routing for AndroidX's mutable bitmap targets, after core's `DrawToBitmap`.
 *
 * A declared bitmap is redirected to as it always was. A component offscreen buffer (alpha22) is
 * sized to its component first, cleared, clipped to its size and pushed as an *offscreen target*
 * with the component it captures; so is any bitmap drawn to with `MODE_COMPONENT_ID`. While one is
 * the innermost target, a function body's `DrawContent` draws that component into it
 * ([drawContent]), and `DrawToBitmap(0)` pops it and resumes the target it interrupted rather than
 * the main canvas — core's `PaintContext.pushOffscreenTarget` / `popOffscreenTarget`.
 *
 * [active] is the component whose stream this pass runs (core's `mLastComponent`), [functionDepth]
 * counts the function bodies the pass is inside: core's `DrawContent` paints the offscreen target's
 * component only when no component owns it, which in a stream is only the case in a function body.
 */
private class RcDrawTargetState(
  private val mainCanvas: androidx.compose.ui.graphics.Canvas,
  private val mainSize: Size,
  private val images: MutableMap<Int, ImageBitmap>,
  private val offscreenTargets: RcOffscreenTargetPool,
  private val state: RcPlayerState,
  private val active: RcActiveComponent?,
  private val captures: RcComponentCaptures?,
  var functionDepth: Int = 0,
) {
  private var mainCanvasSaves = 0

  /** The component this pass draws, or -1 for the document root; see [RcExtensionDrawScope]. */
  val activeComponentId: Int
    get() = active?.componentId ?: -1

  /** An offscreen target: the component it captures, if any, and the canvas to resume. */
  private class Offscreen(
    val componentId: Int?,
    val canvas: androidx.compose.ui.graphics.Canvas,
    val size: Size,
    val clipped: Boolean,
  )

  private val offscreen = ArrayList<Offscreen>()

  /**
   * Whether [scope] draws on the main canvas, which carries the document's root transform. A
   * `DRAW_TO_BITMAP` target is a canvas of its own, in its bitmap's pixels with no root scale.
   */
  fun onMainCanvas(scope: DrawScope): Boolean = scope.drawContext.canvas === mainCanvas

  fun enter() = offscreenTargets.enterDraw()

  fun countOperation() = offscreenTargets.countDrawOperation()

  fun leave(scope: DrawScope, failed: Boolean) {
    var unwound = false
    try {
      // A stream that never returned to the main canvas still leaves every buffer unclipped.
      while (offscreen.isNotEmpty()) popOffscreen()
      if (failed) repeat(mainCanvasSaves) { mainCanvas.restore() }
      unwound = true
    } finally {
      restoreMain(scope)
      offscreenTargets.leaveDraw(failed || !unwound)
    }
  }

  fun saveCanvas(canvas: androidx.compose.ui.graphics.Canvas) {
    canvas.save()
    if (canvas === mainCanvas) mainCanvasSaves++
  }

  fun restoreCanvas(canvas: androidx.compose.ui.graphics.Canvas) {
    canvas.restore()
    if (canvas === mainCanvas && mainCanvasSaves > 0) mainCanvasSaves--
  }

  fun redirect(scope: DrawScope, operation: RcDrawToBitmap, bitmapId: Int) {
    if (bitmapId == 0) {
      if (offscreen.isNotEmpty()) {
        popOffscreen()
        offscreen.lastOrNull()?.let {
          // Back to the target this one interrupted, without clearing it.
          scope.drawContext.canvas = it.canvas
          scope.drawContext.size = it.size
          return
        }
      }
      restoreMain(scope)
      return
    }
    val byComponent = operation.mode and RcDrawToBitmap.MODE_COMPONENT_ID != 0
    var mode = operation.mode
    var color = operation.color
    // Core draws the active component unless the colour word names one the document has.
    var target = active?.componentId
    if (byComponent) {
      mode = mode and RcDrawToBitmap.MODE_COMPONENT_ID.inv()
      val named = state.resolveComponentReference(operation.color)
      if (named == active?.componentId || captures?.exists(named) == true) target = named
      color = 0
    }
    val buffer = offscreenTargets.componentBuffers[bitmapId]
    if (buffer != null) {
      val bound = ensureComponentBuffer(bitmapId, buffer, target)
      val size = Size(bound.image.width.toFloat(), bound.image.height.toFloat())
      val canvas = offscreenTargets.canvasForDraw(bound)
      redirectTo(scope, canvas, size, mode, color)
      canvas.save()
      canvas.clipRect(0f, 0f, size.width, size.height)
      offscreen += Offscreen(target, canvas, size, clipped = true)
      return
    }
    // A bitmap id the document never defined has no pixels to back a canvas. The AndroidX player
    // redirects only when the id resolves to a bitmap, so the stream keeps drawing to the target it
    // was already on rather than failing the document.
    val source = images[bitmapId] ?: return
    val canvas = offscreenTargets.canvasFor(bitmapId, source, images)
    val size = Size(source.width.toFloat(), source.height.toFloat())
    if (byComponent) offscreen += Offscreen(target, canvas, size, clipped = false)
    redirectTo(scope, canvas, size, mode, color)
  }

  /**
   * A component offscreen buffer the stream declares inline: core's `BitmapData.apply` sizes it
   * there and then, to its own component or the current target's or the active one.
   */
  fun declare(operation: RcBitmapData) {
    if (operation.encoding != RcBitmapData.ENCODING_COMPONENT_OFFSCREEN_BUFFER) return
    val buffer = offscreenTargets.componentBuffers[operation.imageId] ?: operation
    val sized = sizeFor(buffer, offscreen.lastOrNull()?.componentId ?: active?.componentId)
    if (sized != null) bind(operation.imageId, sized)
  }

  /**
   * `DrawContent`. Inside a function body, while an offscreen target captures a component, that is
   * the component to draw, into the target; anywhere else it is the stream's own content.
   */
  fun drawContent(scope: DrawScope, drawContent: (() -> Unit)?) {
    val captured = offscreen.lastOrNull()?.componentId
    if (captured == null || functionDepth == 0) {
      drawContent?.invoke()
      return
    }
    if (captured == active?.componentId) {
      active.drawSelf?.invoke()
    } else {
      captures?.draw(scope, captured)
    }
  }

  private fun ensureComponentBuffer(
    bitmapId: Int,
    buffer: RcBitmapData,
    target: Int?,
  ): RcOffscreenTargetPool.Target {
    val size = sizeFor(buffer, target)
    if (size != null) return bind(bitmapId, size)
    // Nothing to size it to: core keeps whatever the bitmap was last bound to, and has nothing to
    // draw into when it never was.
    return requireNotNull(offscreenTargets.boundComponentBuffer(bitmapId)) {
      "DrawToBitmap component offscreen buffer $bitmapId has no component to size it to"
    }
  }

  /**
   * The size core's `ensureOffscreenBitmap` gives [buffer]: its payload's component when the
   * document has it, else [fallback] — the component being drawn into it, or the active one.
   */
  private fun sizeFor(buffer: RcBitmapData, fallback: Int?): Size? {
    val named =
      buffer.offscreenComponentId.takeIf { it != 0 }?.let(state::resolveComponentReference)
    val component =
      named?.takeIf { it == active?.componentId || captures?.exists(it) == true } ?: fallback
    return when {
      component == null -> null
      component == active?.componentId -> active.size
      else -> captures?.size(component)?.let { Size(it.width.toFloat(), it.height.toFloat()) }
    }
  }

  private fun bind(bitmapId: Int, size: Size): RcOffscreenTargetPool.Target {
    // Core's `ensureOffscreenBitmap`: whole pixels covering the component, at least one each way.
    val width = ceil(size.width).toInt().coerceAtLeast(1)
    val height = ceil(size.height).toInt().coerceAtLeast(1)
    require(width <= MAX_OFFSCREEN_DIMENSION && height <= MAX_OFFSCREEN_DIMENSION) {
      "Dimension of image is invalid ${width}x$height"
    }
    return offscreenTargets.componentBuffer(bitmapId, width, height, images)
  }

  private fun redirectTo(
    scope: DrawScope,
    canvas: androidx.compose.ui.graphics.Canvas,
    size: Size,
    mode: Int,
    color: Int,
  ) {
    scope.drawContext.canvas = canvas
    scope.drawContext.size = size
    if (mode and RcDrawToBitmap.MODE_NO_INITIALIZE == 0) {
      canvas.drawRect(
        0f,
        0f,
        size.width,
        size.height,
        Paint().apply {
          this.color = Color(color)
          blendMode = BlendMode.Src
        },
      )
    }
  }

  private fun popOffscreen() {
    val popped = offscreen.removeAt(offscreen.lastIndex)
    if (popped.clipped) popped.canvas.restore()
  }

  private fun restoreMain(scope: DrawScope) {
    scope.drawContext.canvas = mainCanvas
    scope.drawContext.size = mainSize
  }

  private companion object {
    /** Core's `Limits.MAX_IMAGE_DIMENSION`. */
    const val MAX_OFFSCREEN_DIMENSION = 8000
  }
}

private fun DrawScope.drawOperations(
  operations: List<RcLinkedNode>,
  state: RcPlayerState,
  paint: RcPaintState,
  computedPaths: MutableMap<Int, Path>,
  textMeasurer: TextMeasurer,
  images: MutableMap<Int, ImageBitmap>,
  functions: RcFloatFunctionRuntime,
  requestedTheme: Int,
  filterTheme: Boolean,
  drawContent: (() -> Unit)? = null,
  offscreenTargets: RcOffscreenTargetPool? = null,
  targets: RcDrawTargetState? = null,
  active: RcActiveComponent? = null,
  captures: RcComponentCaptures? = null,
  inFunction: Boolean = false,
) {
  val activeTargets =
    targets
      ?: RcDrawTargetState(
        drawContext.canvas,
        drawContext.size,
        images,
        requireNotNull(offscreenTargets) { "Top-level drawing requires an offscreen target pool" },
        state,
        active,
        captures,
        functionDepth = if (inFunction) 1 else 0,
      )
  if (targets == null) activeTargets.enter()
  state.beginPaint()
  var completed = false
  try {
    drawOperationsRouted(
      operations,
      state,
      paint,
      computedPaths,
      textMeasurer,
      images,
      functions,
      requestedTheme,
      filterTheme,
      drawContent,
      activeTargets,
    )
    completed = true
  } catch (limit: RcDrawOperationLimitExceeded) {
    // Unwind to the canvas that started this frame: it stops here, undrawn past the budget, and
    // the host is told; an enclosing canvas (DrawContent) runs out on its next operation in turn.
    if (targets != null) throw limit
    state.reportPlaybackFailure(DRAW_OPERATION_LIMIT_MESSAGE, limit)
  } catch (invalid: RuntimeException) {
    // Data the document carries that this player cannot draw (an unknown paint command, a font or
    // shader it never declared) stops this frame the same way, instead of failing the host's draw.
    if (targets != null || invalid is CancellationException) throw invalid
    state.reportPlaybackFailure(
      invalid.message ?: invalid::class.simpleName ?: "Invalid document",
      invalid,
    )
  } finally {
    state.endPaint()
    if (targets == null) {
      activeTargets.leave(this, failed = !completed)
      // Extensions learn which content to keep after one complete drawing of this stream.
      paint.extensions?.endPass(activeTargets.activeComponentId)
    }
  }
}

/**
 * The containers that belong to a layout tree: components and their content wrappers. Drawn from
 * the operation stream, they have no root around them (see [drawOperationsRouted]).
 */
private val UNROOTED_LAYOUT_CONTAINERS: Set<Int> =
  setOf(
    RcOpcodes.LAYOUT_ROOT,
    RcOpcodes.LAYOUT_CONTENT,
    RcOpcodes.LAYOUT_CANVAS_CONTENT,
    RcOpcodes.LAYOUT_CUSTOM,
    RcOpcodes.LAYOUT_BOX,
    RcOpcodes.LAYOUT_TEXT_INPUT,
    RcOpcodes.LAYOUT_ROW,
    RcOpcodes.LAYOUT_COLUMN,
    RcOpcodes.LAYOUT_STATE,
    RcOpcodes.LAYOUT_FLOW,
    RcOpcodes.LAYOUT_COLLAPSIBLE_ROW,
    RcOpcodes.LAYOUT_COLLAPSIBLE_COLUMN,
    RcOpcodes.LAYOUT_CANVAS,
    RcOpcodes.LAYOUT_FIT_BOX,
    RcOpcodes.LAYOUT_IMAGE,
    RcOpcodes.LAYOUT_RC_DOC,
    RcOpcodes.LAYOUT_TEXT,
    RcOpcodes.CORE_TEXT,
  )

/**
 * Containers that draw nothing outside a layout pass: the event modifiers, which an unrooted
 * component never receives a touch through, and `LayoutCompute`, which only a layout pass runs.
 */
private val UNROOTED_INERT_CONTAINERS: Set<Int> =
  setOf(
    RcOpcodes.LAYOUT_COMPUTE,
    RcOpcodes.MODIFIER_CLICK,
    RcOpcodes.MODIFIER_MULTI_CLICK,
    RcOpcodes.MODIFIER_TOUCH_DOWN,
    RcOpcodes.MODIFIER_TOUCH_UP,
    RcOpcodes.MODIFIER_TOUCH_CANCEL,
    RcOpcodes.MODIFIER_SCROLL,
  )

/**
 * Paints a component that has no `RootLayoutComponent` around it the way AndroidX's
 * `Component.paint` and `LayoutComponent.paintingComponent` do when no layout pass ever placed it
 * (remote-core 1.0.0-alpha25):
 * - A component its visibility modifier makes anything but visible paints nothing.
 * - The canvas is saved, and restored once the whole component has painted, so nothing its
 *   modifiers or content do to the canvas leaks out.
 * - It sits at its origin, (0, 0), at the size `inflate()` gives it from its own modifiers
 *   ([rcUnrootedSize]). A graphics layer of that size wraps the rest ([withUnrootedGraphicsLayer]).
 * - Its modifiers paint in wire order ([drawUnrootedModifiers]), as `ComponentModifiers.paint`
 *   paints them, against that size.
 * - A `CanvasOperations` block draws next, at the component's full bounds, and the component's
 *   content draws where the block's `DrawContent` does. AndroidX's writer attaches the block to the
 *   component whether it sits among the component's own operations or inside its
 *   `LayoutComponentContent` ([rcUnrootedCanvasOperations], the same choice the layout tree makes).
 *   With no block, the content draws after the modifiers.
 * - The content is the component's own content operations and child components, inset by its
 *   padding. An `ImageLayout` draws its bitmap instead, scaled into its padded size as
 *   `ImageLayout.paintingComponent` scales it. A text draws no glyphs: AndroidX only takes up its
 *   string in a measure pass, which never ran.
 *
 * A clip clips pixels, not execution, so content under an empty clip still runs: a paint change
 * inside it carries over to later drawing.
 */
private fun DrawScope.drawUnrootedComponent(
  node: RcLinkedNode.Container,
  state: RcPlayerState,
  images: Map<Int, ImageBitmap>,
  draw: DrawScope.(List<RcLinkedNode>, (() -> Unit)?) -> Unit,
) {
  val operation = node.operation
  val children = node.children
  val modifiers = children.mapNotNull { (it as? RcLinkedNode.Operation)?.operation }
  val visibility = modifiers.lastOrNull { it is RcVisibilityModifier } as RcVisibilityModifier?
  if (visibility != null && androidXVisibility(state.integer(visibility.visibilityId) ?: 0) != 1) {
    return
  }
  val paddings = modifiers.filterIsInstance<RcPaddingModifier>()
  fun px(word: RcFloatWord) = state.dpTypedPixels(state.resolve(word), this)
  val left = paddings.sumOf { px(it.left).toDouble() }.toFloat()
  val top = paddings.sumOf { px(it.top).toDouble() }.toFloat()
  val right = paddings.sumOf { px(it.right).toDouble() }.toFloat()
  val bottom = paddings.sumOf { px(it.bottom).toDouble() }.toFloat()
  val size = rcUnrootedSize(modifiers, state)
  // Saved on the canvas the component starts on: content may redirect into an offscreen target,
  // but the component's own save belongs to the canvas it was painted on.
  val canvas = drawContext.canvas
  canvas.save()
  try {
    withUnrootedGraphicsLayer(modifiers, size, state) {
      drawUnrootedModifiers(modifiers, size, state)
      val content: () -> Unit = {
        translate(left, top) {
          when (operation) {
            is RcImageLayout ->
              drawUnrootedImage(
                operation,
                images,
                state,
                Size(size.width - left - right, size.height - top - bottom),
              )
            // `TextLayout.paintingComponent` and `CoreText`'s stop at a string no measure pass took
            // up; their modifiers have painted.
            is RcTextLayout,
            is RcCoreText -> Unit
            else -> draw(rcUnrootedContent(node), null)
          }
        }
      }
      // The leaf kinds paint themselves and draw no `CanvasOperations` block.
      val canvasOperations =
        if (operation is RcImageLayout || operation is RcTextLayout || operation is RcCoreText) null
        else rcUnrootedCanvasOperations(node)
      if (canvasOperations != null) draw(canvasOperations.children, content) else content()
    }
  } finally {
    canvas.restore()
  }
}

/**
 * The `CanvasOperations` block AndroidX attaches to a component as its draw-content operations: the
 * last one among its own operations or inside its `LayoutComponentContent`, as the layout tree's
 * `canvasOperations` chooses it.
 */
private fun rcUnrootedCanvasOperations(node: RcLinkedNode.Container): RcLinkedNode.Container? {
  val own = node.children.filterIsInstance<RcLinkedNode.Container>()
  val wrapped =
    own
      .filter { it.operation is RcLayoutContent }
      .flatMap { it.children.filterIsInstance<RcLinkedNode.Container>() }
  return (own + wrapped).lastOrNull { it.operation.opcode == RcOpcodes.CANVAS_OPERATIONS }
}

/**
 * A component's content, in wire order: the operations it holds that are not modifiers (so a
 * `CanvasContent` met on its own is all content), its `LayoutComponentContent` wrappers flattened
 * into their operations and child components, and the child components it holds directly. The
 * modifiers have painted, and the `CanvasOperations` block is drawn around the content, not in it.
 */
private fun rcUnrootedContent(node: RcLinkedNode.Container): List<RcLinkedNode> =
  node.children.flatMap { child ->
    when {
      child is RcLinkedNode.Operation ->
        if (child.operation.opcode in UNROOTED_MODIFIER_OPCODES) emptyList() else listOf(child)
      child !is RcLinkedNode.Container -> listOf(child)
      child.operation is RcLayoutContent -> child.children.filterNot { it.isCanvasOperations() }
      child.isCanvasOperations() -> emptyList()
      else -> listOf(child)
    }
  }

/**
 * The modifiers AndroidX keeps in `ComponentModifiers`: they paint before the content, not in it.
 */
private val UNROOTED_MODIFIER_OPCODES =
  setOf(
    RcOpcodes.MODIFIER_WIDTH,
    RcOpcodes.MODIFIER_HEIGHT,
    RcOpcodes.MODIFIER_PADDING,
    RcOpcodes.MODIFIER_CLIP_RECT,
    RcOpcodes.MODIFIER_ROUNDED_CLIP_RECT,
    RcOpcodes.MODIFIER_BACKGROUND,
    RcOpcodes.MODIFIER_BORDER,
    RcOpcodes.MODIFIER_OFFSET,
    RcOpcodes.MODIFIER_ZINDEX,
    RcOpcodes.MODIFIER_WIDTH_IN,
    RcOpcodes.MODIFIER_HEIGHT_IN,
    RcOpcodes.MODIFIER_DIMENSION_CONSTRAINTS,
    RcOpcodes.MODIFIER_COLLAPSIBLE_PRIORITY,
    RcOpcodes.MODIFIER_ALIGN_BY,
    RcOpcodes.MODIFIER_CLICK,
    RcOpcodes.MODIFIER_MULTI_CLICK,
    RcOpcodes.MODIFIER_TOUCH_DOWN,
    RcOpcodes.MODIFIER_TOUCH_UP,
    RcOpcodes.MODIFIER_TOUCH_CANCEL,
    RcOpcodes.MODIFIER_RIPPLE,
    RcOpcodes.MODIFIER_MARQUEE,
    RcOpcodes.MODIFIER_SCROLL,
    RcOpcodes.MODIFIER_VISIBILITY,
    RcOpcodes.MODIFIER_GRAPHICS_LAYER,
  )

/**
 * `ImageLayout.paintingComponent`: the bitmap scaled into the component's padded size by AndroidX's
 * `ImageScaling` ([computeImageScaling]), clipped to that size, at the layout's alpha.
 */
private fun DrawScope.drawUnrootedImage(
  operation: RcImageLayout,
  images: Map<Int, ImageBitmap>,
  state: RcPlayerState,
  size: Size,
) {
  clipRect(0f, 0f, size.width, size.height) {
    val image = images[operation.bitmapId] ?: return@clipRect
    val scaled =
      computeImageScaling(
        0f,
        0f,
        image.width.toFloat(),
        image.height.toFloat(),
        0f,
        0f,
        size.width,
        size.height,
        operation.scaleType,
        1f,
      ) ?: return@clipRect
    drawImage(
      image,
      srcOffset = IntOffset.Zero,
      srcSize = IntSize(image.width, image.height),
      dstOffset = IntOffset(scaled.left.toInt(), scaled.top.toInt()),
      dstSize = IntSize((scaled.right - scaled.left).toInt(), (scaled.bottom - scaled.top).toInt()),
      alpha = state.resolve(operation.alpha).coerceIn(0f, 1f),
    )
  }
}

/**
 * AndroidX's `startGraphicsLayer(width, height)`, `setGraphicsLayer` and `endGraphicsLayer` around
 * a component, for the attributes a canvas can apply: scale and Z rotation about the transform
 * origin, translation, and alpha. A camera rotation about X or Y, a shadow and a blur need a render
 * node; they are not applied.
 */
private fun DrawScope.withUnrootedGraphicsLayer(
  modifiers: List<RcOperation>,
  size: Size,
  state: RcPlayerState,
  block: DrawScope.() -> Unit,
) {
  val layer = modifiers.lastOrNull { it is RcGraphicsLayerModifier } as RcGraphicsLayerModifier?
  if (layer == null) {
    block()
    return
  }
  val attributes = layer.attributes.associateBy { it.index }
  fun float(index: Int, default: Float): Float =
    when (val attribute = attributes[index]) {
      is RcGraphicsLayerAttribute.FloatValue -> state.resolve(attribute.value)
      else -> default
    }
  val scaleX = float(RcGraphicsLayerModifier.SCALE_X, 1f)
  val scaleY = float(RcGraphicsLayerModifier.SCALE_Y, 1f)
  val rotation = float(RcGraphicsLayerModifier.ROTATION_Z, 0f)
  val pivotX = float(RcGraphicsLayerModifier.TRANSFORM_ORIGIN_X, 0f) * size.width
  val pivotY = float(RcGraphicsLayerModifier.TRANSFORM_ORIGIN_Y, 0f) * size.height
  val translationX = float(RcGraphicsLayerModifier.TRANSLATION_X, 0f)
  val translationY = float(RcGraphicsLayerModifier.TRANSLATION_Y, 0f)
  val alpha = float(RcGraphicsLayerModifier.ALPHA, 1f).coerceIn(0f, 1f)
  val canvas = drawContext.canvas
  canvas.save()
  try {
    canvas.translate(translationX + pivotX, translationY + pivotY)
    canvas.rotate(rotation)
    canvas.scale(scaleX, scaleY)
    canvas.translate(-pivotX, -pivotY)
    if (alpha < 1f) {
      canvas.saveLayer(
        androidx.compose.ui.geometry.Rect(-1e6f, -1e6f, 1e6f, 1e6f),
        Paint().apply { this.alpha = alpha },
      )
      try {
        block()
      } finally {
        canvas.restore()
      }
    } else block()
  } finally {
    canvas.restore()
  }
}

/**
 * The size AndroidX's `LayoutComponent.inflate()` gives a component before any layout pass:
 * `computeModifierDefinedWidth(isMin = true)`. That is the padding met before the width modifier,
 * plus an exact width (a fill counts as 0), raised to a `widthIn` minimum; the same holds for the
 * height. An unsized component is 0 by 0.
 */
private fun DrawScope.rcUnrootedSize(modifiers: List<RcOperation>, state: RcPlayerState): Size {
  fun px(word: RcFloatWord) = state.dpTypedPixels(state.resolve(word), this)
  fun exact(type: Int, value: RcFloatWord): Float =
    when (type) {
      RcDimensionType.EXACT -> px(value)
      RcDimensionType.EXACT_DP -> state.resolve(value) * density
      else -> 0f
    }
  // `computeModifierDefinedWidth` reads the first width modifier and the paddings before it (all
  // of them, with no width modifier); `inflate` hands that modifier the last `widthIn` or
  // horizontal `DimensionConstraints` as its minimum.
  var widthIn: Float? = null
  var heightIn: Float? = null
  modifiers.forEach { operation ->
    when (operation) {
      is RcWidthInModifier -> widthIn = px(operation.minimum)
      is RcHeightInModifier -> heightIn = px(operation.minimum)
      is RcDimensionConstraintsModifier ->
        when (operation.type) {
          RcDimensionConstraintsModifier.HORIZONTAL,
          RcDimensionConstraintsModifier.REQUIRED_HORIZONTAL -> widthIn = px(operation.minimum)
          RcDimensionConstraintsModifier.VERTICAL,
          RcDimensionConstraintsModifier.REQUIRED_VERTICAL -> heightIn = px(operation.minimum)
          else -> Unit
        }
      else -> Unit
    }
  }
  fun along(
    isDimension: (RcOperation) -> Boolean,
    value: (RcOperation) -> Float,
    padding: (RcPaddingModifier) -> Float,
    minimum: Float?,
  ): Float {
    var pad = 0f
    for (operation in modifiers) {
      if (isDimension(operation)) {
        val size = value(operation)
        return pad + if (minimum != null) maxOf(size, minimum) else size
      }
      if (operation is RcPaddingModifier) pad += padding(operation)
    }
    return pad
  }
  val width =
    along(
      { it is RcWidthModifier },
      { (it as RcWidthModifier).let { w -> exact(w.type, w.value) } },
      { px(it.left) + px(it.right) },
      widthIn,
    )
  val height =
    along(
      { it is RcHeightModifier },
      { (it as RcHeightModifier).let { h -> exact(h.type, h.value) } },
      { px(it.top) + px(it.bottom) },
      heightIn,
    )
  return Size(width, height)
}

/**
 * AndroidX's `ComponentModifiers.paint` for a component no layout pass placed: each modifier in
 * wire order, a padding translating the ones after it and shrinking the size the decorators after
 * it are laid out to (`ComponentModifiers.layout`), the paddings backed out at the end. An offset
 * translates and a clip clips for the rest of the component, inside its saved canvas. Click, touch
 * and ripple modifiers only draw a ripple once a touch reaches them, which never happens here.
 */
private fun DrawScope.drawUnrootedModifiers(
  modifiers: List<RcOperation>,
  size: Size,
  state: RcPlayerState,
) {
  fun px(word: RcFloatWord) = state.dpTypedPixels(state.resolve(word), this)
  val canvas = drawContext.canvas
  var tx = 0f
  var ty = 0f
  var width = size.width
  var height = size.height
  modifiers.forEach { operation ->
    when (operation) {
      is RcPaddingModifier -> {
        val l = px(operation.left)
        val t = px(operation.top)
        canvas.translate(l, t)
        tx += l
        ty += t
        width -= l + px(operation.right)
        height -= t + px(operation.bottom)
      }
      is RcOffsetModifier -> canvas.translate(px(operation.x), px(operation.y))
      is RcClipRectModifier -> canvas.clipRect(0f, 0f, width, height)
      is RcRoundedClipRectModifier -> {
        val outline =
          RcCornerClipShape(
              topLeft = px(operation.topStart),
              topRight = px(operation.topEnd),
              bottomRight = px(operation.bottomEnd),
              bottomLeft = px(operation.bottomStart),
            )
            .createOutline(
              Size(width.coerceAtLeast(0f), height.coerceAtLeast(0f)),
              layoutDirection,
              this,
            )
        canvas.clipPath(androidx.compose.ui.graphics.Path().apply { addOutline(outline) })
      }
      is RcBackgroundModifier ->
        if (width > 0f && height > 0f) drawRcBackground(operation, state, Size(width, height))
      is RcBorderModifier ->
        if (width > 0f && height > 0f) drawRcBorder(operation, state, this, Size(width, height))
      else -> Unit
    }
  }
  canvas.translate(-tx, -ty)
}

private fun RcLinkedNode.isCanvasOperations(): Boolean =
  this is RcLinkedNode.Container && operation.opcode == RcOpcodes.CANVAS_OPERATIONS

private fun DrawScope.drawOperationsRouted(
  operations: List<RcLinkedNode>,
  state: RcPlayerState,
  paint: RcPaintState,
  computedPaths: MutableMap<Int, Path>,
  textMeasurer: TextMeasurer,
  images: MutableMap<Int, ImageBitmap>,
  functions: RcFloatFunctionRuntime,
  requestedTheme: Int,
  filterTheme: Boolean,
  drawContent: (() -> Unit)?,
  targets: RcDrawTargetState,
) {
  var currentTheme = RcTheme.UNSPECIFIED
  val stats = RcFrameStats.current
  for (operationIndex in operations.indices) {
    val node = operations[operationIndex]
    targets.countOperation()
    if (stats != null) stats.opsExecuted++
    if (node is RcLinkedNode.Container) {
      val functionDefinition = node.operation as? RcFloatFunctionDefine
      if (functionDefinition != null) {
        functions.definitions[functionDefinition.id] = node
        continue
      }
      if (!filterTheme || isThemeVisible(requestedTheme, currentTheme)) {
        when (node.operation.opcode) {
          RcOpcodes.CANVAS_OPERATIONS ->
            drawOperations(
              node.children,
              state,
              paint,
              computedPaths,
              textMeasurer,
              images,
              functions,
              requestedTheme,
              filterTheme = false,
              drawContent = drawContent,
              targets = targets,
            )
          RcOpcodes.RUN_ACTION -> state.executeRunAction(node.children)
          RcOpcodes.CONDITIONAL_OPERATIONS -> {
            val conditional = node.operation as RcConditionalOperations
            val holds = state.evaluateConditional(conditional)
            paint.observer?.onConditional(
              RcBranch(
                conditional,
                state.resolve(conditional.left),
                state.resolve(conditional.right),
                holds,
              ),
            )
            if (holds) {
              drawOperations(
                node.children,
                state,
                paint,
                computedPaths,
                textMeasurer,
                images,
                functions,
                requestedTheme,
                filterTheme = false,
                drawContent = drawContent,
                targets = targets,
              )
            }
          }
          RcOpcodes.LOOP_START -> {
            val loop = node.operation as RcLoopOperation
            state.forEachLoopValue(loop) {
              targets.countOperation()
              if (stats != null) stats.opsExecuted++
              drawOperations(
                node.children,
                state,
                paint,
                computedPaths,
                textMeasurer,
                images,
                functions,
                requestedTheme,
                filterTheme = false,
                drawContent = drawContent,
                targets = targets,
              )
            }
          }
          RcOpcodes.PARTICLE_LOOP -> {
            val loop = node.operation as RcParticleLoop
            state.forEachParticle(loop) {
              drawOperations(
                node.children,
                state,
                paint,
                computedPaths,
                textMeasurer,
                images,
                functions,
                requestedTheme,
                filterTheme = false,
                drawContent = drawContent,
                targets = targets,
              )
            }
          }
          RcOpcodes.PARTICLE_COMPARE -> {
            val comparison = node.operation as RcParticleCompare
            state.compareParticles(comparison) {
              drawOperations(
                node.children,
                state,
                paint,
                computedPaths,
                textMeasurer,
                images,
                functions,
                requestedTheme,
                filterTheme = false,
                drawContent = drawContent,
                targets = targets,
              )
            }
          }
          RcOpcodes.IMPULSE_START -> {
            val impulse = node.operation as RcImpulseStart
            val process =
              (node.children.lastOrNull() as? RcLinkedNode.Container)?.takeIf {
                it.operation === RcImpulseProcess
              }
            when (state.evaluateImpulse(impulse)) {
              RcImpulsePhase.INITIALIZE ->
                drawOperations(
                  if (process == null) node.children else node.children.dropLast(1),
                  state,
                  paint,
                  computedPaths,
                  textMeasurer,
                  images,
                  functions,
                  requestedTheme,
                  filterTheme = false,
                  drawContent = drawContent,
                  targets = targets,
                )
              RcImpulsePhase.PROCESS ->
                process?.let {
                  drawOperations(
                    it.children,
                    state,
                    paint,
                    computedPaths,
                    textMeasurer,
                    images,
                    functions,
                    requestedTheme,
                    filterTheme = false,
                    drawContent = drawContent,
                    targets = targets,
                  )
                }
              RcImpulsePhase.WAITING,
              RcImpulsePhase.IDLE -> Unit
            }
          }
          RcOpcodes.IMPULSE_PROCESS ->
            drawOperations(
              node.children,
              state,
              paint,
              computedPaths,
              textMeasurer,
              images,
              functions,
              requestedTheme,
              filterTheme = false,
              drawContent = drawContent,
              targets = targets,
            )
          // A component or content container met while drawing the operation
          // stream has no `RootLayoutComponent` around it: a layout document never draws its root
          // here. AndroidX still applies it in its paint loop with no layout pass: at the origin
          // and its modifier-defined size (see [drawUnrootedComponent]).
          in UNROOTED_LAYOUT_CONTAINERS ->
            drawUnrootedComponent(node, state, images) { children, content ->
              drawOperations(
                children,
                state,
                paint,
                computedPaths,
                textMeasurer,
                images,
                functions,
                requestedTheme,
                filterTheme = false,
                drawContent = content,
                targets = targets,
              )
            }
          // An event modifier's actions run only when a touch reaches it through the root, which
          // an unrooted one never gets (AndroidX's paint of it draws only a ripple, which needs
          // that touch too), and only a layout pass runs a `LayoutCompute`.
          in UNROOTED_INERT_CONTAINERS -> Unit
          else -> error("Container opcode ${node.operation.opcode} is not renderable")
        }
      }
      continue
    }
    val operation = (node as RcLinkedNode.Operation).operation
    if (operation is RcTheme) {
      currentTheme = operation.theme
      continue
    }
    if (filterTheme && !isThemeVisible(requestedTheme, currentTheme)) continue
    if (stats != null && operation.opcode in DRAW_COMMAND_OPCODES) stats.drawCommands++
    when (operation) {
      is RcPaintData -> applyPaint(operation, paint, state, images, functions.shaders)
      is RcDraw4 -> draw4(operation, paint, state)
      is RcDraw3 -> draw3(operation, paint, state)
      is RcDraw6 -> draw6(operation, paint, state)
      is RcTransform2 -> transform2(operation, state)
      is RcIdOperation -> drawIdOperation(operation, paint, state, computedPaths)
      is RcPathTween ->
        tweenPathData(
            operation.outId,
            operation.path1Id,
            operation.path2Id,
            state.resolve(operation.tween),
            state,
          )
          ?.let { state.setPath(operation.outId, it) }
      is RcPathCreate ->
        state.setPath(
          operation.id,
          RcPathData(
            operation.id,
            listOf(
              RcFloatWord(0x7fc00000 or RcPathCommands.MOVE),
              operation.startX,
              operation.startY,
            ),
          ),
        )
      is RcPathAppend -> {
        val firstCommand = operation.words.firstOrNull()?.referencedId
        if (firstCommand == RcPathCommands.RESET) {
          state.setPath(operation.id, RcPathData(operation.id, emptyList()))
        } else {
          val existing = state.path(operation.id)
          state.setPath(
            operation.id,
            RcPathData(
              existing?.idAndWinding ?: operation.id,
              existing.orEmptyWords() + operation.words,
            ),
          )
        }
      }
      is RcPathCombine -> {
        val first = pathForId(operation.path1Id, state, computedPaths)
        val second = pathForId(operation.path2Id, state, computedPaths)
        val pathOperation =
          when (operation.operation) {
            0 -> PathOperation.Difference
            1 -> PathOperation.Intersect
            2 -> PathOperation.ReverseDifference
            3 -> PathOperation.Union
            4 -> PathOperation.Xor
            else -> error("Unknown AndroidX path operation ${operation.operation}")
          }
        computedPaths[operation.outId] = Path().apply { op(first, second, pathOperation) }
      }
      is RcPathExpression -> state.applyPathExpression(operation)
      is RcFloatExpression -> state.applyFloatExpression(operation)
      is RcMatrixFromPath -> applyMatrixFromPath(operation, state, computedPaths)
      is RcMatrixVectorMath -> state.applyMatrixVectorMath(operation)
      is RcMatrixExpression -> state.applyMatrixExpression(operation)
      is RcTextMerge,
      is RcTextLength,
      is RcTextSubtext -> state.applyTextOperation(operation)
      is RcTextTransform -> state.applyTextOperation(operation)
      is RcTextFromFloat -> state.applyTextOperation(operation)
      is RcTextLookup -> state.applyTextOperation(operation)
      is RcTextLookupInt -> state.applyTextOperation(operation)
      is RcDataMapLookup -> state.applyDataOperation(operation)
      is RcIdLookup -> state.applyDataOperation(operation)
      is RcPropertyBundleLookup -> state.applyDataOperation(operation)
      is RcDynamicFloatList -> state.applyDataOperation(operation)
      is RcUpdateDynamicFloatList -> state.applyDataOperation(operation)
      is RcFloatFunctionCall -> {
        val definition =
          requireNotNull(functions.definition(operation.functionId)) {
            "Missing float function ${operation.functionId}"
          }
        val descriptor = definition.operation as RcFloatFunctionDefine
        require(operation.arguments.size <= descriptor.parameterIds.size) {
          "Float function ${operation.functionId} received ${operation.arguments.size} arguments " +
            "for ${descriptor.parameterIds.size} parameters"
        }
        require(functions.executing.add(operation.functionId)) {
          "Recursive float function ${operation.functionId} is not allowed"
        }
        targets.functionDepth++
        try {
          operation.arguments.forEachIndexed { index, argument ->
            state.setFloat(descriptor.parameterIds[index], state.resolve(argument))
          }
          drawOperations(
            definition.children,
            state,
            paint,
            computedPaths,
            textMeasurer,
            images,
            functions,
            requestedTheme,
            filterTheme = false,
            drawContent = drawContent,
            targets = targets,
          )
        } finally {
          targets.functionDepth--
          functions.executing.remove(operation.functionId)
        }
      }
      is RcImageAttribute -> {
        // A URL or file bitmap's declared size is a placeholder until the image arrives.
        images[operation.imageId]?.let {
          state.setLoadedImageSize(operation.imageId, it.width, it.height)
        }
        state.applyImageAttribute(operation)
      }
      is RcColorAttribute -> state.applyColorAttribute(operation)
      is RcColorExpression -> state.applyColorExpression(operation)
      is RcColorTheme -> state.applyColorTheme(operation, requestedTheme)
      is RcIntegerExpression -> state.applyIntegerExpression(operation)
      is RcHapticFeedback -> state.performHapticFeedback(operation)
      is RcPlaySound -> state.playSound(operation)
      is RcTimeAttribute -> state.applyTimeAttribute(operation)
      is RcWakeIn -> state.requestWakeIn(operation)
      // Re-seeds on every paint, as in the View player; an impulse around it seeds once.
      is RcParticleDefine -> state.seedParticles(operation)
      is RcDebugMessage -> state.emitDebugMessage(operation)
      is RcDrawText -> drawTextOperation(operation, state, paint, textMeasurer)
      is RcDrawTextAnchored -> drawTextAnchored(operation, state, paint, textMeasurer)
      is RcDrawTextOnPath -> drawTextOnPath(operation, state, paint, computedPaths, textMeasurer)
      is RcDrawTextOnCircle -> drawTextOnCircle(operation, state, paint, textMeasurer)
      is RcDrawBitmap -> drawBitmap(operation, state, paint, images)
      is RcDrawBitmapInt -> drawBitmapInt(operation, state, paint, images)
      is RcDrawBitmapScaled -> drawBitmapScaled(operation, state, paint, images)
      is RcDrawBitmapFontTextRun ->
        drawBitmapFontTextRun(operation, state, images, paint.glyphPaint())
      is RcDrawBitmapFontTextRunOnPath ->
        drawBitmapFontTextOnPath(
          operation,
          pathForId(resolveBitmapFontPathId(operation.pathId, state), state, computedPaths),
          state,
          images,
          paint.glyphPaint(),
        )
      is RcDrawBitmapTextAnchored ->
        drawAnchoredBitmapText(operation, state, images, paint.glyphPaint())
      is RcBitmapTextMeasure -> applyBitmapTextMeasure(operation, state)
      is RcTextMeasure -> measureTextOperation(operation, state, paint, textMeasurer)
      is RcTextAttribute ->
        measureTextOperation(
          operation.outId,
          operation.textId,
          operation.type,
          state,
          paint,
          textMeasurer,
        )
      is RcDrawTweenPath -> drawTweenPath(operation, paint, state)
      is RcDrawToBitmap -> targets.redirect(this, operation, state.drawId(operation.bitmapId))
      is RcBitmapData -> targets.declare(operation)
      is RcShaderData -> functions.shaders[operation.shaderId] = operation
      is RcAddMesh2D -> state.applyAddMesh2D(operation)
      is RcDrawMesh2D -> drawMesh2D(operation, state, paint, images)
      is RcMatrixFromMesh2D -> applyMatrixFromMesh2D(operation, state)
      is RcNoArg ->
        when (operation.opcode) {
          RcOpcodes.MATRIX_SAVE -> targets.saveCanvas(drawContext.canvas)
          RcOpcodes.MATRIX_RESTORE -> targets.restoreCanvas(drawContext.canvas)
          RcOpcodes.DRAW_CONTENT -> targets.drawContent(this, drawContent)
        }
      is RcExtensionOperation ->
        paint.extensions?.draw(
          operation,
          RcExtensionDrawScopeImpl(
            this,
            state,
            paint.composeColor().toArgb(),
            images,
            targets.activeComponentId,
            if (targets.onMainCanvas(this)) {
              Size(unscale(size.width, paint.rootScaleX), unscale(size.height, paint.rootScaleY))
            } else {
              size
            },
          ),
        )
      else -> Unit // Constants/data have already populated RcPlayerState.
    }
  }
}

/** [length] in the drawing's units under a root [scale]; an empty or degenerate scale leaves it. */
private fun unscale(length: Float, scale: Float): Float =
  if (scale > 0f && scale.isFinite()) length / scale else length

private class RcExtensionDrawScopeImpl(
  override val drawScope: DrawScope,
  override val state: RcPlayerState,
  override val paintColor: Int,
  private val images: Map<Int, ImageBitmap>,
  override val componentId: Int,
  override val size: Size,
) : RcExtensionDrawScope {
  override fun bitmap(id: Int): ImageBitmap? = images[id]
}

internal fun decodeInlineImages(document: RcDocument): MutableMap<Int, ImageBitmap> =
  rcTrace(RcTraceCategory.DOCUMENT, "rc:decodeImages") { decodeInlineImagesUncounted(document) }

private fun decodeInlineImagesUncounted(document: RcDocument): MutableMap<Int, ImageBitmap> =
  document.operations
    .filterIsInstance<RcBitmapData>()
    .mapNotNull { bitmap ->
      when (bitmap.encoding) {
        RcBitmapData.ENCODING_INLINE ->
          runCatching { bitmap.imageId to decodeInlineImage(bitmap) }.getOrNull()
        // `createBitmap(id, width, height)`: a blank bitmap to draw into, as core allocates one.
        RcBitmapData.ENCODING_EMPTY -> bitmap.imageId to ImageBitmap(bitmap.width, bitmap.height)
        else -> null
      }
    }
    .toMap()
    .toMutableMap()

internal fun decodeInlineFonts(document: RcDocument): RcDocumentFonts =
  rcTrace(RcTraceCategory.DOCUMENT, "rc:decodeFonts") { RcDocumentFonts.of(document) }

/**
 * The [FontFamily] a text op's `fontFamilyId` names, instanced at [settings] when the host holds
 * the face's bytes.
 *
 * [variations] are the document's font-variation axes. They apply to a face whose bytes the player
 * holds — a host face ([RcFontFaces]) or the document's own `FontData` ([RcDocumentFonts]); a
 * generic family resolves to a `FontFamily` whose faces are already built, so for that the axes are
 * dropped rather than approximated. That is a substitution the render shows honestly; approximating
 * `wdth` by scaling would not be.
 *
 * The naming rules themselves live in [rcResolveTypeface], which is shared so every host gets them
 * rather than reimplementing them. All this adds is reading the recorded name out of player state.
 */
private fun resolveFontFamily(
  fontFamilyId: Int,
  state: RcPlayerState,
  embeddedFonts: RcDocumentFonts,
  typefaces: RcTypefaceLoader,
  variations: RcFontVariations? = null,
  weight: Int = 400,
  italic: Boolean = false,
): FontFamily =
  rcResolveTypeface(
    state.text(fontFamilyId),
    fontFamilyId,
    embeddedFonts,
    typefaces,
    variations,
    weight,
    italic,
  )

/**
 * The font-variation axes a `CoreText` style declares: property 20 is a list of *text ids* naming
 * the axis tags (`wght`, `wdth`, …) and property 21 the matching values, which may themselves be
 * document floats rather than literals. Empty when the style names none.
 *
 * Extracted (and pure) so the pairing rule — an axis counts only when both its tag and its value
 * are present — is unit-testable without a document.
 */
private const val CORE_TEXT_FONT_AXIS_TAGS = 20

private const val CORE_TEXT_FONT_AXIS_VALUES = 21

internal fun fontVariationSettings(
  axisTags: List<String?>,
  axisValues: List<Float?>,
): RcFontVariations? {
  val axes = axisTags.mapIndexedNotNull { index, tag ->
    val value = axisValues.getOrNull(index) ?: return@mapIndexedNotNull null
    // A malformed tag fails when the face is instanced, or when Compose builds the setting, and
    // takes the whole text down with it; the paint's FONT_AXIS path already drops one.
    tag?.takeIf(::isFontAxisTag)?.let { RcFontAxis(it, value) }
  }
  return if (axes.isEmpty()) null else RcFontVariations(axes)
}

/**
 * The axes OpenType registers, all lowercase: every other variation axis is foundry-defined and its
 * tag must begin with an uppercase letter (`GRAD`, `XOPQ`). So a four-character, all-lowercase tag
 * outside this set is not an axis of any font — it is a layout feature (`tnum`, `liga`, `ss01`).
 */
private val REGISTERED_FONT_AXES = setOf("wght", "wdth", "opsz", "ital", "slnt")

/**
 * Whether [tag], from a `CoreText` style's axis list, is an OpenType layout feature rather than a
 * variation axis. Remote Compose writes both into the one list
 * (`RemoteTextStyle.fontFeatureSettings` beside `fontVariationSettings`); the OpenType tag rules
 * tell them apart — see [REGISTERED_FONT_AXES].
 */
internal fun isFontFeatureTag(tag: String): Boolean =
  tag.length == 4 &&
    tag !in REGISTERED_FONT_AXES &&
    tag[0] in 'a'..'z' &&
    tag.all { it in 'a'..'z' || it in '0'..'9' }

/**
 * Whether [tag] could be either a variation axis or a layout feature, so the shared list cannot say
 * which the document meant: `ital`, which OpenType registers as both (the Italics GSUB feature is
 * what CJK fonts use for italic Latin), and the uppercase tags, which name foundry axes (`GRAD`)
 * and private features (`PKRN`) alike. Such a tag is applied as both; each is a no-op on a face
 * that lacks it.
 */
private fun isAxisOrFeatureTag(tag: String): Boolean =
  tag == "ital" || (tag.length == 4 && tag[0] in 'A'..'Z')

/**
 * The layout features in [settings], as a `TextStyle.fontFeatureSettings` value — `tnum, liga 0,
 * salt 2` — or null when there are none.
 *
 * Tags are written bare, not CSS-quoted: Skia's `FontFeature.parseW3`, which Compose Desktop, Web
 * and iOS parse this with, takes a tag only when it is exactly four characters, so `'tnum'` is
 * dropped there; Android's HarfBuzz parser takes either spelling. A value of 1 is the tag alone.
 */
internal fun fontFeatureSettings(settings: RcFontVariations?): String? =
  settings
    ?.axes
    ?.filter {
      isFontFeatureTag(it.tag) ||
        // A feature value is a whole number from zero: `GRAD -50` can only be the axis.
        (isAxisOrFeatureTag(it.tag) &&
          it.value >= 0f &&
          it.value == it.value.roundHalfUpToInt().toFloat())
    }
    ?.joinToString(", ") { feature ->
      val setting = feature.value.roundHalfUpToInt().coerceAtLeast(0)
      if (setting == 1) feature.tag else "${feature.tag} $setting"
    }
    ?.ifEmpty { null }

/** [this] without its layout features: the variation axes alone, or null when none are left. */
internal fun RcFontVariations?.withoutFeatures(): RcFontVariations? {
  val axes = this?.axes?.filterNot { isFontFeatureTag(it.tag) }.orEmpty()
  return if (axes.isEmpty()) null
  else if (axes.size == this?.axes?.size) this else RcFontVariations(axes)
}

/**
 * [settings] with the style's weight added as a `wght` axis, unless the document named `wght`
 * itself.
 *
 * `TextStyle.fontWeight` only picks *between* registered faces, so a family carrying one variable
 * file registered at 400 — which is what a `fonts.json` default role usually is — renders every
 * weight at 400: a `CoreText` asking for Medium came out visibly lighter than the reference, which
 * rasterizes with a real 500 face. Naming the axis is what actually moves a variable font, and on a
 * static face an axis the file does not define is ignored by the font engine, so this is a no-op
 * for families that select by weight in the ordinary way.
 *
 * An explicit `wght` from the document wins: a specimen sweeping the axis is naming the value it
 * wants, and the style weight beside it is only there so a non-variable fallback picks a face.
 */
internal fun withWeightAxis(variations: RcFontVariations?, weight: Int): RcFontVariations? {
  val existing = variations?.axes.orEmpty()
  if (existing.any { it.tag == "wght" }) return variations
  return RcFontVariations(existing + RcFontAxis("wght", weight.coerceIn(1, 1000).toFloat()))
}

/**
 * [variations] with `ital` set when the style is italic and the document declared axes of its own
 * but not that one.
 *
 * Declared axes put the text on a variable instance, and an instance names every axis it moves: a
 * `CoreText` asking for italic with only, say, `wdth` came out upright. The embedded player appends
 * `FontVariation.italic(1f)` in exactly this case since androidx/androidx@530b47a2e (the `wght`
 * half of that change is [withWeightAxis]). With no declared axes nothing is added — the italic
 * face is then picked by `FontStyle`, as before.
 */
internal fun withItalicAxis(variations: RcFontVariations?, italic: Boolean): RcFontVariations? {
  if (!italic || variations == null || variations.axes.any { it.tag == "ital" }) return variations
  return RcFontVariations(variations.axes + RcFontAxis("ital", 1f))
}

private fun decodeInlineImage(bitmap: RcBitmapData): ImageBitmap =
  when (bitmap.type) {
    RcBitmapData.TYPE_PNG_8888,
    RcBitmapData.TYPE_PNG,
    RcBitmapData.TYPE_PNG_ALPHA_8 -> decodeRcEncodedImage(bitmap.data)
    RcBitmapData.TYPE_RAW8888 -> {
      require(bitmap.data.size >= bitmap.width * 4 * bitmap.height) { "Truncated RGBA bitmap" }
      rcRasterImage(bitmap.width, bitmap.height, bitmap.data, alphaOnly = false)
    }
    RcBitmapData.TYPE_RAW8 -> {
      require(bitmap.data.size >= bitmap.width * bitmap.height) { "Truncated alpha bitmap" }
      rcRasterImage(bitmap.width, bitmap.height, bitmap.data, alphaOnly = true)
    }
    else -> error("Unknown AndroidX bitmap type ${bitmap.type}")
  }

private fun DrawScope.drawBitmap(
  operation: RcDrawBitmap,
  state: RcPlayerState,
  paint: RcPaintState,
  images: Map<Int, ImageBitmap>,
) {
  val image = images[state.drawId(operation.imageId)] ?: return
  val left = state.resolve(operation.left)
  val top = state.resolve(operation.top)
  val width = state.resolve(operation.right) - left
  val height = state.resolve(operation.bottom) - top
  if (width == 0f || height == 0f) return
  withTransform({
    translate(left, top)
    scale(width / image.width, height / image.height, Offset.Zero)
  }) {
    // The rect overload: it is the one that takes a sampling quality.
    drawImage(
      image = image,
      dstSize = IntSize(image.width, image.height),
      alpha = paint.effectiveAlpha(),
      // AndroidX draws a bitmap with the whole paint (`AndroidPaintContext.drawBitmap`), so a
      // colour filter tints it: a text mask drawn in a host colour, say.
      colorFilter = paint.colorFilter,
      blendMode = paint.blendMode,
      filterQuality = paint.filterQuality,
    )
  }
}

private fun DrawScope.drawBitmapInt(
  operation: RcDrawBitmapInt,
  state: RcPlayerState,
  paint: RcPaintState,
  images: Map<Int, ImageBitmap>,
) {
  val image = images[state.drawId(operation.imageId)] ?: return
  drawBitmapRegion(
    image,
    operation.srcLeft,
    operation.srcTop,
    operation.srcRight,
    operation.srcBottom,
    operation.dstLeft,
    operation.dstTop,
    operation.dstRight,
    operation.dstBottom,
    paint,
  )
}

private fun DrawScope.drawBitmapScaled(
  operation: RcDrawBitmapScaled,
  state: RcPlayerState,
  paint: RcPaintState,
  images: Map<Int, ImageBitmap>,
) {
  val image = images[state.drawId(operation.imageId)] ?: return
  val sl = state.resolve(operation.srcLeft)
  val st = state.resolve(operation.srcTop)
  val sr = state.resolve(operation.srcRight)
  val sb = state.resolve(operation.srcBottom)
  val dl = state.resolve(operation.dstLeft)
  val dt = state.resolve(operation.dstTop)
  val dr = state.resolve(operation.dstRight)
  val db = state.resolve(operation.dstBottom)
  val scaled =
    computeImageScaling(
      sl,
      st,
      sr,
      sb,
      dl,
      dt,
      dr,
      db,
      operation.scaleType,
      state.resolve(operation.scaleFactor),
    ) ?: return
  withTransform({ clipRect(dl, dt, dr, db) }) {
    drawBitmapRegion(
      image,
      sl.toInt(),
      st.toInt(),
      sr.toInt(),
      sb.toInt(),
      scaled.left.toInt(),
      scaled.top.toInt(),
      scaled.right.toInt(),
      scaled.bottom.toInt(),
      paint,
    )
  }
}

private fun DrawScope.drawBitmapRegion(
  image: ImageBitmap,
  srcLeft: Int,
  srcTop: Int,
  srcRight: Int,
  srcBottom: Int,
  dstLeft: Int,
  dstTop: Int,
  dstRight: Int,
  dstBottom: Int,
  paint: RcPaintState,
) {
  val srcWidth = srcRight - srcLeft
  val srcHeight = srcBottom - srcTop
  val dstWidth = dstRight - dstLeft
  val dstHeight = dstBottom - dstTop
  if (srcWidth <= 0 || srcHeight <= 0 || dstWidth == 0 || dstHeight == 0) return
  drawImage(
    image = image,
    srcOffset = IntOffset(srcLeft, srcTop),
    srcSize = IntSize(srcWidth, srcHeight),
    dstOffset = IntOffset(dstLeft, dstTop),
    dstSize = IntSize(dstWidth, dstHeight),
    alpha = paint.effectiveAlpha(),
    colorFilter = paint.colorFilter,
    blendMode = paint.blendMode,
    filterQuality = paint.filterQuality,
  )
}

/**
 * Maps an `ImageLayout`'s AndroidX `ImageScaling` type onto Compose's [ContentScale], as AndroidX's
 * embedded player does. The `ImageLayout` operation carries no scale factor, so `SCALE_FIXED_SCALE`
 * (7) draws 1:1 — [ContentScale.None], which is `FixedScale(1f)`.
 */
internal fun imageLayoutContentScale(scaleType: Int): ContentScale =
  when (scaleType) {
    0 -> ContentScale.None
    1 -> ContentScale.Inside
    2 -> ContentScale.FillWidth
    3 -> ContentScale.FillHeight
    4 -> ContentScale.Fit
    5 -> ContentScale.Crop
    6 -> ContentScale.FillBounds
    7 -> ContentScale.None
    else -> error("Unknown AndroidX image scale type $scaleType")
  }

internal data class RcScaledRect(
  val left: Float,
  val top: Float,
  val right: Float,
  val bottom: Float,
)

/** Exact integer-centering arithmetic from AndroidX ImageScaling.adjustDrawToType. */
internal fun computeImageScaling(
  srcLeft: Float,
  srcTop: Float,
  srcRight: Float,
  srcBottom: Float,
  dstLeft: Float,
  dstTop: Float,
  dstRight: Float,
  dstBottom: Float,
  scaleType: Int,
  scaleFactor: Float,
): RcScaledRect? {
  val srcWidth = (srcRight - srcLeft).toInt()
  val srcHeight = (srcBottom - srcTop).toInt()
  if (srcWidth == 0 || srcHeight == 0) return null
  val dstWidth = (dstRight - dstLeft).toInt()
  val dstHeight = (dstBottom - dstTop).toInt()
  var width = dstWidth
  var height = dstHeight
  when (scaleType) {
    0 -> {
      width = srcWidth
      height = srcHeight
    }
    1 ->
      if (!(dstHeight > srcHeight && dstWidth > srcWidth)) {
        if (srcWidth.toFloat() * (dstBottom - dstTop) > (dstRight - dstLeft) * srcHeight) {
          height = dstWidth * srcHeight / srcWidth
        } else width = dstHeight * srcWidth / srcHeight
      } else {
        width = srcWidth
        height = srcHeight
      }
    2 -> height = dstWidth * srcHeight / srcWidth
    3 -> width = dstHeight * srcWidth / srcHeight
    4 ->
      if (srcWidth.toFloat() * (dstBottom - dstTop) > (dstRight - dstLeft) * srcHeight) {
        height = dstWidth * srcHeight / srcWidth
      } else width = dstHeight * srcWidth / srcHeight
    5 ->
      if (srcWidth.toFloat() * (dstBottom - dstTop) < (dstRight - dstLeft) * srcHeight) {
        height = dstWidth * srcHeight / srcWidth
      } else width = dstHeight * srcWidth / srcHeight
    6 -> Unit
    7 -> {
      width = (srcWidth * scaleFactor).toInt()
      height = (srcHeight * scaleFactor).toInt()
    }
    else -> error("Unknown AndroidX image scale type $scaleType")
  }
  val x = (dstWidth - width) / 2
  val y = (dstHeight - height) / 2
  return RcScaledRect(dstLeft + x, dstTop + y, dstLeft + x + width, dstTop + y + height)
}

private fun DrawScope.textStyle(paint: RcPaintState): TextStyle =
  TextStyle(
    color = paint.composeColor(),
    // Same conversion as `RcTextLayout` and `CoreText`, for the same reason: `DrawScope` is a
    // `Density`, so `/ density` divided out the density and left the font scale in.
    fontSize = paint.textSize.toSp(),
    fontFamily = paint.fontFamily,
    fontWeight = paint.fontWeight,
    fontStyle = paint.fontStyle,
  )

private fun DrawScope.drawTextOperation(
  operation: RcDrawText,
  state: RcPlayerState,
  paint: RcPaintState,
  textMeasurer: TextMeasurer,
) {
  val source = state.text(operation.textId) ?: return
  val end =
    if (operation.end == -1 || operation.end > source.length) source.length else operation.end
  val text = source.substring(operation.start, end)
  val style = textStyle(paint)
  val layout =
    rcTrace(RcTraceCategory.FRAME, "rc:measureText") {
      textMeasurer
        .measure(
          text,
          style,
          layoutDirection = if (operation.rtl) LayoutDirection.Rtl else LayoutDirection.Ltr,
        )
        .counted()
    }
  drawRcTextLayout(
    layout,
    Offset(state.resolve(operation.x), state.resolve(operation.y) - layout.firstBaseline),
    paint,
  )
}

/**
 * Draws an already-measured text layout with the paint's brush or colour, alpha, stroke and blend
 * mode, as AndroidX's `Canvas.drawText` takes them all from its `Paint`.
 *
 * Drawing the measured [layout] rather than handing the text back to `drawText(textMeasurer, …)`
 * saves a second layout per text per frame.
 */
private fun DrawScope.drawRcTextLayout(
  layout: TextLayoutResult,
  topLeft: Offset,
  paint: RcPaintState,
) {
  val brush = paint.brush
  if (brush != null) {
    drawText(
      layout,
      brush = brush,
      topLeft = topLeft,
      alpha = paint.effectiveAlpha(),
      drawStyle = paint.style(),
      blendMode = paint.blendMode,
    )
  } else {
    drawText(
      layout,
      color = paint.composeColor(),
      topLeft = topLeft,
      drawStyle = paint.style(),
      blendMode = paint.blendMode,
    )
  }
}

internal data class RcAnchoredTextPosition(val x: Float, val baselineY: Float)

internal fun computeAnchoredTextPosition(
  anchorX: Float,
  anchorY: Float,
  panX: Float,
  panY: Float,
  left: Float,
  top: Float,
  right: Float,
  bottom: Float,
  baselineRelative: Boolean,
): RcAnchoredTextPosition {
  val width = right - left
  val height = bottom - top
  val x = anchorX - width * (1f + panX) / 2f - left
  val y =
    if (panY.isNaN()) anchorY
    else anchorY - height * (1f - panY) / 2f + if (baselineRelative) height / 2f else -top
  return RcAnchoredTextPosition(x, y)
}

private fun DrawScope.drawTextAnchored(
  operation: RcDrawTextAnchored,
  state: RcPlayerState,
  paint: RcPaintState,
  textMeasurer: TextMeasurer,
) {
  val text = state.text(operation.textId) ?: return
  val style = textStyle(paint)
  val rtl = operation.flags and RcDrawTextAnchored.TEXT_RTL != 0
  val layout =
    rcTrace(RcTraceCategory.FRAME, "rc:measureText") {
      textMeasurer
        .measure(
          text,
          style,
          layoutDirection = if (rtl) LayoutDirection.Rtl else LayoutDirection.Ltr,
        )
        .counted()
    }
  val boxes = text.indices.map(layout::getBoundingBox)
  val left = boxes.minOfOrNull { it.left } ?: 0f
  val right = boxes.maxOfOrNull { it.right } ?: layout.size.width.toFloat()
  val top = (boxes.minOfOrNull { it.top } ?: 0f) - layout.firstBaseline
  val bottom =
    (boxes.maxOfOrNull { it.bottom } ?: layout.size.height.toFloat()) - layout.firstBaseline
  val panY = if (operation.panY.referencedId == 0) Float.NaN else state.resolve(operation.panY)
  val position =
    computeAnchoredTextPosition(
      state.resolve(operation.x),
      state.resolve(operation.y),
      state.resolve(operation.panX),
      panY,
      left,
      top,
      right,
      bottom,
      operation.flags and RcDrawTextAnchored.BASELINE_RELATIVE != 0,
    )
  drawRcTextLayout(layout, Offset(position.x, position.baselineY - layout.firstBaseline), paint)
  paint.observer?.let { observer ->
    val origin = toDevice(Offset(position.x, position.baselineY))
    observer.onTextRun(RcTextRun(text, unicodeScalars(text).size, origin.x, origin.y))
  }
}

/** [local] in device pixels, through every transform the canvas is under — for [RcDrawObserver]. */
/** The angle the current transform turns the local x-axis to on the device, in degrees. */
private fun DrawScope.deviceRotationDegrees(): Float {
  val m = rcLocalToDevice()
  return atan2(m[3], m[0]) * (180f / PI.toFloat())
}

private fun DrawScope.toDevice(local: Offset): Offset {
  val m = rcLocalToDevice()
  return Offset(
    m[0] * local.x + m[1] * local.y + m[2],
    m[3] * local.x + m[4] * local.y + m[5],
  )
}

/**
 * Curved text, laid along an arc cut to the measured width of the string.
 *
 * This mirrors `DrawTextOnCircle.paint` rather than reimplementing it: measure the text, turn that
 * width into a sweep at the effective radius, resolve [RcDrawTextOnCircle.alignment] into the angle
 * the arc actually starts at, then hand the arc to the same glyph-walker `DrawTextOnPath` uses. The
 * measure and the draw share one [TextMeasurer] and one style for a reason — an arc cut to a width
 * measured under a different typeface would lay the string along the wrong curve.
 *
 * [RcDrawTextOnCircle.PLACEMENT_INSIDE] is a negative sweep, which reverses the tangent the
 * glyph-walker rotates each glyph by, and so flips them upright for a reader at the bottom of the
 * dial. That falls out of the shared walker; there is no second code path for it.
 */
private fun DrawScope.drawTextOnCircle(
  operation: RcDrawTextOnCircle,
  state: RcPlayerState,
  paint: RcPaintState,
  textMeasurer: TextMeasurer,
) {
  val text = state.text(operation.textId).orEmpty()
  if (text.isEmpty()) return
  val centerX = state.resolve(operation.centerX)
  val centerY = state.resolve(operation.centerY)
  val radius = state.resolve(operation.radius) + state.resolve(operation.warpRadiusOffset)
  val startAngle = state.resolve(operation.startAngle)
  // A variable can resolve to anything, and a zero or negative radius divides the sweep by zero.
  // Drawing nothing is what the AndroidX player does with an unusable circle, and it keeps a live
  // document that animates the radius through zero from throwing mid-frame.
  if (!centerX.isFinite() || !centerY.isFinite() || !startAngle.isFinite() || !(radius > 0f)) {
    return
  }
  val style = textStyle(paint)
  // Measured once, summed for the arc, then walked — all from the same list. The arc has to be as
  // long as what the walker will actually consume, and the walker consumes per-glyph advances,
  // whose sum is not the width of the string measured whole: shaping and kerning apply across a
  // whole string and not across one-glyph measurements, and every measurement rounds. Cutting the
  // arc to the whole-string width leaves it a few points short, the walker runs off the end, and
  // the trailing glyphs are dropped — "REMOTE COMPOSE" drawn as "REMOTE COMPOS". Sharing one list
  // between the two is what makes that unrepresentable rather than merely fixed.
  val segments = measureTextSegments(text, style, textMeasurer)
  val textWidth = segments.sumOf { it.advance.toDouble() }.toFloat()
  if (textWidth <= 0f) return
  val arc = arcForCircleText(centerX, centerY, radius, startAngle, textWidth, operation)
  val measure = RcPathMeasure(arc)
  if (measure.length <= 0f) return
  drawTextSegmentsOnPath(
    segments = segments,
    measure = measure,
    horizontalOffset = 0f,
    verticalOffset = 0f,
    paint = paint,
  )
}

/**
 * The arc [drawTextOnCircle] lays its glyphs along, split out so the angle arithmetic is testable
 * without a draw scope. [radius] is already the effective radius (the operation's radius plus its
 * warp offset), and [textWidth] the measured width of the whole string.
 */
internal fun arcForCircleText(
  centerX: Float,
  centerY: Float,
  radius: Float,
  startAngle: Float,
  textWidth: Float,
  operation: RcDrawTextOnCircle,
): Path {
  val clockwise = operation.placement != RcDrawTextOnCircle.PLACEMENT_INSIDE
  // Arc length over radius is the angle it subtends, in radians.
  val magnitude = textWidth / radius * 180f / PI.toFloat()
  val sweep = if (clockwise) magnitude else -magnitude
  // `startAngle` pins whichever end of the string `alignment` names, so CENTER and END walk the
  // start of the arc backwards along the direction of travel. Signs differ between the two
  // placements because the direction of travel does.
  val offset =
    when (operation.alignment) {
      RcDrawTextOnCircle.ALIGN_CENTER -> magnitude / 2f
      RcDrawTextOnCircle.ALIGN_END -> magnitude
      else -> 0f
    }
  val arcStart = if (clockwise) startAngle - offset else startAngle + offset
  return Path().apply {
    addArc(
      Rect(centerX - radius, centerY - radius, centerX + radius, centerY + radius),
      arcStart,
      sweep,
    )
  }
}

/** AndroidX-compatible glyph-centre placement implemented with Compose's cross-platform fonts. */
private fun DrawScope.drawTextOnPath(
  operation: RcDrawTextOnPath,
  state: RcPlayerState,
  paint: RcPaintState,
  computedPaths: Map<Int, Path>,
  textMeasurer: TextMeasurer,
) {
  val text = state.text(operation.textId).orEmpty()
  if (text.isEmpty()) return
  val path = pathForId(state.drawId(operation.pathId), state, computedPaths)
  val measure = RcPathMeasure(path)
  if (measure.length <= 0f) return
  drawTextOnPathWithCompose(
    text = text,
    measure = measure,
    horizontalOffset = state.resolve(operation.horizontalOffset),
    verticalOffset = state.resolve(operation.verticalOffset),
    paint = paint,
    textMeasurer = textMeasurer,
  )
}

/**
 * Compose text layout supplies the same bundled/fallback fonts on desktop and Wasm. The AndroidX
 * glyph-centre path placement rule is retained, and surrogate pairs are never split.
 */
private fun DrawScope.drawTextOnPathWithCompose(
  text: String,
  measure: RcPathMeasure,
  horizontalOffset: Float,
  verticalOffset: Float,
  paint: RcPaintState,
  textMeasurer: TextMeasurer,
) {
  val style = textStyle(paint)
  drawTextSegmentsOnPath(
    segments = measureTextSegments(text, style, textMeasurer),
    measure = measure,
    horizontalOffset = horizontalOffset,
    verticalOffset = verticalOffset,
    paint = paint,
  )
}

/** One scalar of a string with the advance the path walker will consume for it. */
private class RcTextSegment(
  val text: String,
  val advance: Float,
  val firstBaseline: Float,
  /** The scalar as measured, drawn as it is rather than measured again where it lands. */
  val layout: TextLayoutResult,
)

/**
 * Measure a string one unicode scalar at a time — the unit the path walker places — so a caller
 * that needs the total width gets the number the walker will really consume rather than one
 * measured a different way. [drawTextOnCircle] cuts its arc from exactly this sum.
 */
private fun measureTextSegments(
  text: String,
  style: androidx.compose.ui.text.TextStyle,
  textMeasurer: TextMeasurer,
): List<RcTextSegment> =
  rcTrace(RcTraceCategory.FRAME, "rc:measureText") {
    unicodeScalars(text).map { scalar ->
      val layout = textMeasurer.measure(scalar, style).counted()
      RcTextSegment(scalar, layout.size.width.toFloat(), layout.firstBaseline, layout)
    }
  }

private fun DrawScope.drawTextSegmentsOnPath(
  segments: List<RcTextSegment>,
  measure: RcPathMeasure,
  horizontalOffset: Float,
  verticalOffset: Float,
  paint: RcPaintState,
) {
  var contourLength = measure.length
  var distance = horizontalOffset
  val glyphs = paint.observer?.let { mutableListOf<RcGlyphPlacement>() }
  for (segment in segments) {
    val advance = segment.advance
    val center = distance + advance / 2f
    if (center > contourLength) {
      // Out of path: stop drawing, but still report the glyphs that were drawn.
      if (!measure.nextContour()) break
      contourLength = measure.length
      distance = 0f
    }
    val position = measure.position(distance + advance / 2f)
    val tangent = measure.tangent(distance + advance / 2f)
    if (position != null && tangent != null) {
      val composePosition = Offset(position.x, position.y)
      val placement =
        computePathTextPlacement(
          composePosition,
          Offset(tangent.x, tangent.y),
          advance,
          verticalOffset,
          segment.firstBaseline,
        )
      withTransform({ rotate(placement.angleDegrees, composePosition) }) {
        // The measured layout, as canvas text draws: handing the scalar back to
        // `drawText(textMeasurer, …)` measures it again within what is left of the draw scope's
        // size from its corner, which inside a canvas component can be nothing, so no glyph
        // reached the frame.
        drawRcTextLayout(segment.layout, placement.topLeft, paint)
        // The glyph's baseline origin and angle, read inside its own rotation so both are where
        // and how it was actually drawn — including any rotation the canvas was already under.
        glyphs?.add(
          toDevice(placement.topLeft + Offset(0f, segment.firstBaseline)).let {
            RcGlyphPlacement(it.x, it.y, deviceRotationDegrees())
          },
        )
      }
    }
    distance += advance
  }
  if (glyphs != null && glyphs.isNotEmpty()) {
    paint.observer?.onTextRun(
      RcTextRun(
        text = segments.joinToString("") { it.text },
        glyphCount = glyphs.size,
        originX = glyphs.first().x,
        originY = glyphs.first().y,
        glyphs = glyphs,
      ),
    )
  }
}

internal data class RcPathTextPlacement(val topLeft: Offset, val angleDegrees: Float)

internal fun computePathTextPlacement(
  position: Offset,
  tangent: Offset,
  advance: Float,
  verticalOffset: Float,
  firstBaseline: Float,
): RcPathTextPlacement =
  RcPathTextPlacement(
    topLeft = Offset(position.x - advance / 2f, position.y + verticalOffset - firstBaseline),
    angleDegrees = atan2(tangent.y, tangent.x) * 180f / PI.toFloat(),
  )

private fun unicodeScalars(text: String): List<String> = buildList {
  var offset = 0
  while (offset < text.length) {
    val first = text[offset].code
    val length =
      if (
        first in 0xd800..0xdbff &&
          offset + 1 < text.length &&
          text[offset + 1].code in 0xdc00..0xdfff
      )
        2
      else 1
    add(text.substring(offset, offset + length))
    offset += length
  }
}

private fun DrawScope.measureTextOperation(
  operation: RcTextMeasure,
  state: RcPlayerState,
  paint: RcPaintState,
  textMeasurer: TextMeasurer,
) =
  measureTextOperation(
    operation.outId,
    operation.textId,
    operation.type,
    state,
    paint,
    textMeasurer,
    supportsLength = false,
  )

private fun DrawScope.measureTextOperation(
  outId: Int,
  textId: Int,
  type: Int,
  state: RcPlayerState,
  paint: RcPaintState,
  textMeasurer: TextMeasurer,
  supportsLength: Boolean = true,
) {
  val text = state.text(textId).orEmpty()
  val layout =
    rcTrace(RcTraceCategory.FRAME, "rc:measureText") {
      textMeasurer.measure(text, textStyle(paint)).counted()
    }
  val baseline = layout.firstBaseline
  // Ink: the pixels the glyphs cover, as `Paint.getTextBounds` measures them. Empty for blank text.
  val ink = baselineRelativeInk(rcTextInk(layout), baseline)
  val lineTop = if (layout.lineCount > 0) layout.getLineTop(0) else 0f
  val lineBottom =
    if (layout.lineCount > 0) layout.getLineBottom(0) else layout.size.height.toFloat()
  val (left, top, right, bottom) =
    androidXTextBounds(
      flags = type ushr 8,
      inkLeft = ink.left,
      inkTop = ink.top,
      inkRight = ink.right,
      inkBottom = ink.bottom,
      advance = layout.multiParagraph.intrinsics.maxIntrinsicWidth,
      ascent = lineTop - baseline,
      descent = lineBottom - baseline,
    )
  selectTextMeasurement(type, left, top, right, bottom, text.length, supportsLength)?.let { value ->
    state.updateFloat(id = outId, value = value)
  }
}

/**
 * [ink] in a layout's coordinates, moved to be relative to its [baseline]. No ink (blank text)
 * stays the empty rectangle at the origin, as `Paint.getTextBounds` reports it, rather than one
 * offset to the baseline.
 */
internal fun baselineRelativeInk(ink: Rect, baseline: Float): Rect =
  if (ink == Rect.Zero) Rect.Zero else ink.translate(0f, -baseline)

/**
 * The bounds AndroidX's View player reports for a text run, from
 * `AndroidPaintContext.getTextBounds` (and, since androidx `697c967d0d9`, the embedded player's
 * `GraphPaintContext.getTextBounds`): `left, top, right, bottom` relative to the run's origin on
 * its baseline.
 *
 * Without flags the box is the run's ink, rounded out to whole pixels as `Paint.getTextBounds`
 * rounds its `Rect`. [TEXT_MEASURE_SPACES] measures horizontally from 0 to the advance width, so
 * leading and trailing spaces count; [TEXT_MEASURE_MONOSPACE_WIDTH] keeps the ink's left edge but
 * ends at the advance width less it; [TEXT_MEASURE_FONT_HEIGHT] takes the font's ascent and
 * descent, rounded, rather than the ink's top and bottom.
 */
internal fun androidXTextBounds(
  flags: Int,
  inkLeft: Float,
  inkTop: Float,
  inkRight: Float,
  inkBottom: Float,
  advance: Float,
  ascent: Float,
  descent: Float,
): List<Float> {
  val left: Float
  val right: Float
  if (flags and TEXT_MEASURE_SPACES != 0) {
    left = 0f
    right = advance
  } else {
    left = floor(inkLeft)
    right = if (flags and TEXT_MEASURE_MONOSPACE_WIDTH != 0) advance - left else ceil(inkRight)
  }
  val top: Float
  val bottom: Float
  if (flags and TEXT_MEASURE_FONT_HEIGHT != 0) {
    top = ascent.roundHalfUpToInt().toFloat()
    bottom = descent.roundHalfUpToInt().toFloat()
  } else {
    top = floor(inkTop)
    bottom = ceil(inkBottom)
  }
  return listOf(left, top, right, bottom)
}

/** `PaintContext.TEXT_MEASURE_MONOSPACE_WIDTH`. */
internal const val TEXT_MEASURE_MONOSPACE_WIDTH: Int = 0x01

/** `PaintContext.TEXT_MEASURE_FONT_HEIGHT`. */
internal const val TEXT_MEASURE_FONT_HEIGHT: Int = 0x02

/** `PaintContext.TEXT_MEASURE_SPACES`. */
internal const val TEXT_MEASURE_SPACES: Int = 0x04

/**
 * Selects the value written by AndroidX's text measurement operations.
 *
 * `TextMeasure` (155) only defines selectors 0..5; `TextAttribute` additionally defines selector 6
 * for string length. AndroidX leaves the destination untouched for an unknown selector, hence the
 * nullable result.
 */
internal fun selectTextMeasurement(
  type: Int,
  left: Float,
  top: Float,
  right: Float,
  bottom: Float,
  textLength: Int,
  supportsLength: Boolean = true,
): Float? =
  when (type and 0xff) {
    0 -> right - left
    1 -> bottom - top
    2 -> left
    3 -> right
    4 -> top
    5 -> bottom
    6 -> if (supportsLength) textLength.toFloat() else null
    else -> null
  }

private fun DrawScope.applyMatrixFromPath(
  operation: RcMatrixFromPath,
  state: RcPlayerState,
  computedPaths: Map<Int, Path>,
) {
  val path = pathForId(operation.pathId, state, computedPaths)
  val measure = PathMeasure().apply { setPath(path, forceClosed = false) }
  if (measure.length <= 0f) return
  // This modulo, and the currently unused vertical offset, intentionally match AndroidPaintContext.
  val distance = (measure.length * state.resolve(operation.percent)) % measure.length
  if (operation.flags and POSITION_MATRIX_FLAG != 0) {
    val position = measure.getPosition(distance)
    drawContext.transform.translate(position.x, position.y)
  }
  if (operation.flags and TANGENT_MATRIX_FLAG != 0) {
    val tangent = measure.getTangent(distance)
    val degrees = atan2(tangent.y, tangent.x) * 180f / PI.toFloat()
    drawContext.transform.rotate(degrees, Offset.Zero)
  }
}

/**
 * `MatrixFromMesh2D`: concatenates the mesh's local frame at (u, v), as `AndroidPaintContext` does,
 * so the stream's save/restore scopes it like any other transform. A mesh that is not there, or has
 * no vertices, leaves the matrix alone.
 */
private fun DrawScope.applyMatrixFromMesh2D(operation: RcMatrixFromMesh2D, state: RcPlayerState) {
  val mesh = state.mesh2D(operation.meshId) ?: return
  val frame =
    mesh.frameMatrix(state.resolve(operation.u), state.resolve(operation.v), operation.flags)
      ?: return
  val matrix = Matrix()
  // [duX, duY, dvX, dvY, originX, originY] is the affine x' = duX·x + dvX·y + originX.
  matrix.values[Matrix.ScaleX] = frame[0]
  matrix.values[Matrix.SkewY] = frame[1]
  matrix.values[Matrix.SkewX] = frame[2]
  matrix.values[Matrix.ScaleY] = frame[3]
  matrix.values[Matrix.TranslateX] = frame[4]
  matrix.values[Matrix.TranslateY] = frame[5]
  drawContext.transform.transform(matrix)
}

/**
 * `DrawMesh2D`: the geometry the last `AddMesh2D` for the id stored, through Compose's
 * `drawVertices` — Skia's `drawVertices` on Skiko, `android.graphics.Canvas.drawVertices` on
 * Android — with the current paint, as `AndroidPaintContext.drawMesh` draws it.
 *
 * Compose's [Vertices] always carries a colour and a texture coordinate per vertex, where the
 * platform calls take them optionally, so the absent channels are filled in: a mesh without vertex
 * colours takes the paint's colour at every vertex (white under an image, so the texel shows
 * unchanged), and an untextured mesh passes its positions, which nothing samples. A textured mesh
 * maps its normalised uv onto the bitmap's pixels and modulates the texel by the vertex colour.
 * [RcDrawMesh2D.BLEND_COLORS_ONLY] ignores the image and lets the vertex colours through, as
 * AndroidX's `ComposePaintContext.drawMesh` does.
 */
private fun DrawScope.drawMesh2D(
  operation: RcDrawMesh2D,
  state: RcPlayerState,
  paint: RcPaintState,
  images: Map<Int, ImageBitmap>,
) {
  val mesh = state.mesh2D(operation.meshId) ?: return
  val count = mesh.vertexCount
  if (count == 0 || mesh.indices.isEmpty()) return
  val image =
    if (
      operation.blend != RcDrawMesh2D.BLEND_COLORS_ONLY &&
        operation.imageId != RcDrawMesh2D.NO_IMAGE &&
        mesh.uv.size == mesh.positions.size
    ) {
      images[state.drawId(operation.imageId)]
    } else {
      null
    }
  val points = mesh.positions
  val positions = List(count) { Offset(points[it * 2], points[it * 2 + 1]) }
  val textureCoordinates =
    if (image == null) {
      positions
    } else {
      val uv = mesh.uv
      List(count) { Offset(uv[it * 2] * image.width, uv[it * 2 + 1] * image.height) }
    }
  val vertexColors = mesh.colors.isNotEmpty()
  // Untextured, the mesh is filled by the paint's own shader (a gradient, a runtime shader) when it
  // has one, sampled at the vertex positions: `ComposePaintContext.drawMesh` leaves the paint's
  // shader in place and passes no texture coordinates. Vertex colours modulate it.
  val brush = if (image == null) paint.brush else null
  val colors =
    when {
      vertexColors -> List(count) { Color(mesh.colors[it]) }
      image != null || brush != null -> List(count) { Color.White }
      else -> List(count) { paint.composeColor() }
    }
  val composePaint =
    Paint().apply {
      // Skia modulates the vertex colours by the paint's shader, or by its colour when there is
      // none, so the colour is white: the vertex colours carry it. They keep the paint's alpha,
      // as on Android; without vertex colours or a shader the colour, alpha included, is in every
      // vertex.
      color = Color.White
      alpha = if (vertexColors || image != null || brush != null) paint.effectiveAlpha() else 1f
      colorFilter = paint.colorFilter
      blendMode = paint.blendMode
      filterQuality = paint.filterQuality
      if (image != null) shader = ImageShader(image, TileMode.Clamp, TileMode.Clamp)
      brush?.applyTo(size, this, paint.effectiveAlpha())
    }
  drawContext.canvas.drawVertices(
    Vertices(VertexMode.Triangles, positions, textureCoordinates, colors, mesh.indices.asList()),
    BlendMode.Modulate,
    composePaint,
  )
}

private const val POSITION_MATRIX_FLAG = 0x01
private const val TANGENT_MATRIX_FLAG = 0x02

private fun RcPathData?.orEmptyWords(): List<RcFloatWord> = this?.words ?: emptyList()

private fun DrawScope.drawTweenPath(
  operation: RcDrawTweenPath,
  paint: RcPaintState,
  state: RcPlayerState,
) {
  val data =
    tweenPathData(
      -1,
      state.drawId(operation.path1Id),
      state.drawId(operation.path2Id),
      state.resolve(operation.tween),
      state,
    ) ?: return
  val path = buildPath(data, state)
  val start = state.resolve(operation.start)
  val stop = state.resolve(operation.stop)
  val trimmed = trimPath(path, start, stop)
  drawRcPath(trimmed, paint)
}

/**
 * The interpolated path, or null when either source path is not in the cache.
 *
 * A missing source is not an error: `path_tween_morph` ships a `PATH_TWEEN` that references two
 * paths the document never declares, and both reference implementations record the tween without
 * morphing anything — the vendored TypeScript player stubs `PathTween` outright. Throwing here took
 * the rest of the document with it, so the tween is skipped instead, exactly as a `DrawPath` with
 * no path draws nothing.
 */
internal fun tweenPathData(
  outId: Int,
  path1Id: Int,
  path2Id: Int,
  tween: Float,
  state: RcPlayerState,
): RcPathData? {
  val first = state.path(path1Id) ?: return null
  val second = state.path(path2Id) ?: return null
  if (tween == 0f) return first.copy(idAndWinding = outId)
  if (tween == 1f) return second.copy(idAndWinding = outId)
  require(first.words.size >= second.words.size) {
    "Path $path1Id has fewer words than path $path2Id"
  }
  // AndroidPaintContext.getPathArray: word by word over the second path, keeping the first path's
  // word wherever either side is a NaN marker (a command, padding) and interpolating the rest. It
  // does not walk the command structure, so a path whose words are not well-formed commands still
  // tweens; only drawing it has to make sense of them.
  val words =
    List(second.words.size) { index ->
      val firstWord = first.words[index]
      val secondWord = second.words[index]
      if (firstWord.isPathMarker() || secondWord.isPathMarker()) {
        firstWord
      } else {
        val start = state.resolve(firstWord)
        val end = state.resolve(secondWord)
        RcFloatWord.literal(start + (end - start) * tween)
      }
    }
  return RcPathData(outId, words)
}

/**
 * Whether a path word stays NaN once AndroidX's `PathData.updateVariables` has resolved the path: a
 * NaN that `Utils.isVariable` does not count as a variable. Ids 10 to 40 (the path commands among
 * them) and id 0 are markers; every other NaN is a variable whose value replaces it.
 */
private fun RcFloatWord.isPathMarker(): Boolean {
  val id = referencedId ?: return false
  return id == 0 || id in 10..40
}

/** AndroidX `Utils.idFromNan`: the low 22 bits, read whether or not the word is a NaN. */
private fun RcFloatWord.pathCommand(): Int = bits and 0x003fffff

private fun trimPath(path: Path, start: Float, stop: Float): Path {
  if (start <= 0f && stop >= 1f) return path
  val result = Path()
  if (start < stop) {
    val measure = PathMeasure().apply { setPath(path, forceClosed = false) }
    measure.getSegment(
      start.coerceAtLeast(0f) * measure.length,
      stop.coerceAtMost(1f) * measure.length,
      result,
      startWithMoveTo = true,
    )
  }
  return result
}

internal fun isThemeVisible(requestedTheme: Int, operationTheme: Int): Boolean =
  requestedTheme == RcTheme.UNSPECIFIED ||
    operationTheme == RcTheme.UNSPECIFIED ||
    operationTheme == requestedTheme

private fun DrawScope.drawIdOperation(
  operation: RcIdOperation,
  paint: RcPaintState,
  state: RcPlayerState,
  computedPaths: Map<Int, Path>,
) {
  when (operation.opcode) {
    RcOpcodes.DRAW_PATH -> {
      drawRcPath(pathForId(state.drawId(operation.id), state, computedPaths), paint)
    }
    RcOpcodes.CLIP_PATH -> {
      // AndroidX packs the path id in the low 20 bits and the Region.Op in the high byte.
      val pathId = operation.id and 0x000fffff
      val regionOp = operation.id shr 24
      drawContext.canvas.clipPath(
        pathForId(pathId, state, computedPaths),
        if (regionOp == 1) ClipOp.Difference else ClipOp.Intersect,
      )
    }
  }
}

private fun DrawScope.drawRcPath(path: Path, paint: RcPaintState) {
  val brush = paint.brush
  if (brush == null) {
    drawPath(
      path = path,
      color = paint.composeColor(),
      style = paint.style(),
      colorFilter = paint.colorFilter,
      blendMode = paint.blendMode,
    )
  } else {
    drawPath(
      path = path,
      brush = brush,
      alpha = paint.effectiveAlpha(),
      style = paint.style(),
      colorFilter = paint.colorFilter,
      blendMode = paint.blendMode,
    )
  }
}

/**
 * The path [id] names, or an empty one when the document never defined it: AndroidPaintContext's
 * `getPath` hands back a fresh `Path` when there is no path data, so a `DrawPath` draws nothing, a
 * `ClipPath` clips everything away and a `MatrixFromPath` measures a zero-length path.
 */
private fun pathForId(id: Int, state: RcPlayerState, computedPaths: Map<Int, Path>): Path =
  computedPaths[id] ?: state.path(id)?.let { buildPath(it, state) } ?: Path()

/** Convert AndroidX's padded float-word path encoding without canonicalising command NaNs. */
private fun buildPath(data: RcPathData, state: RcPlayerState): Path {
  val path =
    Path().apply {
      fillType = if (data.winding == 1) PathFillType.EvenOdd else PathFillType.NonZero
    }
  var index = 0
  // Common `Path` cannot report its current point, and a conic drawn as quads needs its start.
  var lastX = 0f
  var lastY = 0f
  var contourX = 0f
  var contourY = 0f
  fun argument(): Float {
    if (index >= data.words.size) error("Truncated PathData ${data.id} at word $index")
    return state.resolve(data.words[index++])
  }
  fun skipLegacyPadding() {
    if (index + 2 > data.words.size) error("Truncated PathData ${data.id} legacy padding")
    index += 2
  }
  while (index < data.words.size) {
    // AndroidX reads the command with `idFromNan` alone, so a word that is not a NaN still names a
    // command by its low bits.
    when (data.words[index++].pathCommand()) {
      RcPathCommands.MOVE -> {
        lastX = argument()
        lastY = argument()
        contourX = lastX
        contourY = lastY
        path.moveTo(lastX, lastY)
      }
      RcPathCommands.LINE -> {
        skipLegacyPadding()
        lastX = argument()
        lastY = argument()
        path.lineTo(lastX, lastY)
      }
      RcPathCommands.QUADRATIC -> {
        skipLegacyPadding()
        val cx = argument()
        val cy = argument()
        lastX = argument()
        lastY = argument()
        path.quadraticTo(cx, cy, lastX, lastY)
      }
      RcPathCommands.CONIC -> {
        skipLegacyPadding()
        val cx = argument()
        val cy = argument()
        val x = argument()
        val y = argument()
        path.rcConicTo(lastX, lastY, cx, cy, x, y, argument())
        lastX = x
        lastY = y
      }
      RcPathCommands.CUBIC -> {
        skipLegacyPadding()
        val c1x = argument()
        val c1y = argument()
        val c2x = argument()
        val c2y = argument()
        lastX = argument()
        lastY = argument()
        path.cubicTo(c1x, c1y, c2x, c2y, lastX, lastY)
      }
      RcPathCommands.CLOSE -> {
        path.close()
        lastX = contourX
        lastY = contourY
      }
      RcPathCommands.DONE -> return path
      // AndroidX's `FloatsToPath.genPath` logs an odd command and never moves past it, so nothing
      // after it reaches the path. Keep what came before, as the GPUI player does.
      else -> return path
    }
  }
  return path
}

private fun DrawScope.draw4(operation: RcDraw4, paint: RcPaintState, state: RcPlayerState) {
  val a = state.resolve(operation.first)
  val b = state.resolve(operation.second)
  val c = state.resolve(operation.third)
  val d = state.resolve(operation.fourth)
  when (operation.opcode) {
    RcOpcodes.DRAW_RECT -> {
      val topLeft = Offset(a, b)
      val size = Size(c - a, d - b)
      val brush = paint.brush
      if (brush == null) {
        drawRect(
          paint.composeColor(),
          topLeft,
          size,
          style = paint.style(),
          colorFilter = paint.colorFilter,
          blendMode = paint.blendMode,
        )
      } else {
        drawRect(
          brush,
          topLeft,
          size,
          alpha = paint.effectiveAlpha(),
          style = paint.style(),
          colorFilter = paint.colorFilter,
          blendMode = paint.blendMode,
        )
      }
    }
    RcOpcodes.DRAW_OVAL -> {
      val brush = paint.brush
      if (brush == null) {
        drawOval(
          paint.composeColor(),
          Offset(a, b),
          Size(c - a, d - b),
          style = paint.style(),
          colorFilter = paint.colorFilter,
          blendMode = paint.blendMode,
        )
      } else {
        drawOval(
          brush,
          Offset(a, b),
          Size(c - a, d - b),
          alpha = paint.effectiveAlpha(),
          style = paint.style(),
          colorFilter = paint.colorFilter,
          blendMode = paint.blendMode,
        )
      }
    }
    RcOpcodes.DRAW_LINE -> {
      val brush = paint.brush
      if (brush == null) {
        drawLine(
          paint.composeColor(),
          Offset(a, b),
          Offset(c, d),
          strokeWidth = paint.strokeWidth,
          cap = paint.strokeCap,
          pathEffect = paint.pathEffect,
          colorFilter = paint.colorFilter,
          blendMode = paint.blendMode,
        )
      } else {
        drawLine(
          brush,
          Offset(a, b),
          Offset(c, d),
          strokeWidth = paint.strokeWidth,
          cap = paint.strokeCap,
          pathEffect = paint.pathEffect,
          alpha = paint.effectiveAlpha(),
          colorFilter = paint.colorFilter,
          blendMode = paint.blendMode,
        )
      }
    }
    RcOpcodes.CLIP_RECT -> drawContext.canvas.clipRect(a, b, c, d)
    RcOpcodes.MATRIX_SCALE -> drawContext.transform.scale(a, b, rcMatrixPivot(c, d))
  }
}

private fun DrawScope.draw3(operation: RcDraw3, paint: RcPaintState, state: RcPlayerState) {
  val a = state.resolve(operation.first)
  val b = state.resolve(operation.second)
  val c = state.resolve(operation.third)
  when (operation.opcode) {
    RcOpcodes.DRAW_CIRCLE -> {
      // A gradient set on the paint shades a circle as it does a rect: drawing the flat colour
      // instead painted `canvas_shader_gradient`'s sweep-gradient disc solid black.
      val brush = paint.brush
      if (brush == null) {
        drawCircle(
          paint.composeColor(),
          c,
          Offset(a, b),
          style = paint.style(),
          colorFilter = paint.colorFilter,
          blendMode = paint.blendMode,
        )
      } else {
        drawCircle(
          brush,
          c,
          Offset(a, b),
          alpha = paint.effectiveAlpha(),
          style = paint.style(),
          colorFilter = paint.colorFilter,
          blendMode = paint.blendMode,
        )
      }
    }
    RcOpcodes.MATRIX_ROTATE -> drawContext.transform.rotate(a, rcMatrixPivot(b, c))
  }
}

/** AndroidX encodes an omitted matrix pivot as NaN in the first pivot coordinate. */
internal fun rcMatrixPivot(x: Float, y: Float): Offset =
  if (x.isNaN()) Offset.Zero else Offset(x, y)

private fun DrawScope.draw6(operation: RcDraw6, paint: RcPaintState, state: RcPlayerState) {
  val a = state.resolve(operation.first)
  val b = state.resolve(operation.second)
  val c = state.resolve(operation.third)
  val d = state.resolve(operation.fourth)
  val e = state.resolve(operation.fifth)
  val f = state.resolve(operation.sixth)
  when (operation.opcode) {
    RcOpcodes.DRAW_ROUND_RECT -> {
      val topLeft = Offset(a, b)
      val size = Size(c - a, d - b)
      val cornerRadius = CornerRadius(e, f)
      val brush = paint.brush
      if (brush == null) {
        drawRoundRect(
          paint.composeColor(),
          topLeft,
          size,
          cornerRadius,
          style = paint.style(),
          colorFilter = paint.colorFilter,
          blendMode = paint.blendMode,
        )
      } else {
        drawRoundRect(
          brush,
          topLeft,
          size,
          cornerRadius,
          alpha = paint.effectiveAlpha(),
          style = paint.style(),
          colorFilter = paint.colorFilter,
          blendMode = paint.blendMode,
        )
      }
    }
    RcOpcodes.DRAW_ARC,
    RcOpcodes.DRAW_SECTOR -> {
      val useCenter = operation.opcode == RcOpcodes.DRAW_SECTOR
      val brush = paint.brush
      if (brush == null) {
        drawArc(
          paint.composeColor(),
          e,
          f,
          useCenter = useCenter,
          topLeft = Offset(a, b),
          size = Size(c - a, d - b),
          style = paint.style(),
          colorFilter = paint.colorFilter,
          blendMode = paint.blendMode,
        )
      } else {
        drawArc(
          brush,
          e,
          f,
          useCenter = useCenter,
          topLeft = Offset(a, b),
          size = Size(c - a, d - b),
          alpha = paint.effectiveAlpha(),
          style = paint.style(),
          colorFilter = paint.colorFilter,
          blendMode = paint.blendMode,
        )
      }
    }
  }
}

private fun DrawScope.transform2(operation: RcTransform2, state: RcPlayerState) {
  val a = state.resolve(operation.first)
  val b = state.resolve(operation.second)
  when (operation.opcode) {
    RcOpcodes.MATRIX_TRANSLATE -> drawContext.transform.translate(a, b)
    RcOpcodes.MATRIX_SKEW -> {
      val matrix =
        Matrix().apply {
          this[1, 0] = a
          this[0, 1] = b
        }
      drawContext.transform.transform(matrix)
    }
  }
}

private fun applyPaint(
  operation: RcPaintData,
  state: RcPaintState,
  values: RcPlayerState,
  images: Map<Int, ImageBitmap>,
  shaders: Map<Int, RcShaderData>,
) {
  var index = 0
  while (index < operation.words.size) {
    val command = operation.words[index++]
    when (command and 0xffff) {
      1 ->
        state.textSize =
          rcTextSizePixels(
            size =
              values.resolve(
                ee.schimke.composeai.rcplayer.protocol.RcFloatWord(operation.words[index++]),
              ),
            previous = state.textSize,
          )
      4 -> state.color = operation.words[index++] // PaintBundle.COLOR
      5 ->
        state.strokeWidth =
          values.resolve(
            ee.schimke.composeai.rcplayer.protocol.RcFloatWord(operation.words[index++]),
          )
      PAINT_STROKE_MITER ->
        state.strokeMiter = values.resolve(RcFloatWord(operation.words[index++]))
      7 ->
        state.strokeCap =
          when (command ushr 16) {
            1 -> StrokeCap.Round
            2 -> StrokeCap.Square
            else -> StrokeCap.Butt
          }
      8 -> state.stroke = command ushr 16 == 1
      9 -> {
        val shaderId = operation.words[index++]
        if (shaderId == 0) {
          state.baseShader = null
          state.runtimeShaderOwner = null
          state.brush = null
        } else {
          val runtimeShader = buildRuntimeShader(shaderId, values, images, shaders)
          state.runtimeShaderOwner = runtimeShader.owner
          state.baseShader = runtimeShader.shader
          state.brush = constantShaderBrush(runtimeShader.shader)
        }
      }
      11 -> index = applyGradient(operation.words, index, command, state, values)
      12 ->
        state.alpha =
          values
            .resolve(ee.schimke.composeai.rcplayer.protocol.RcFloatWord(operation.words[index++]))
            .coerceIn(0f, 1f)
      15 ->
        state.strokeJoin =
          when (command ushr 16) {
            1 -> StrokeJoin.Round
            2 -> StrokeJoin.Bevel
            else -> StrokeJoin.Miter
          }
      18 -> {
        state.blendModeValue = command ushr 16
        state.blendMode = blendMode(state.blendModeValue)
      }
      // Sampling hints whose value is packed in the command's high bits, with no operand word. A
      // container painter emits FILTER_BITMAP ahead of its TEXTURE, so rejecting one rejected the
      // whole document. The bitmap ones set how scaled bitmaps are sampled, as the embedded player
      // maps them; ANTI_ALIAS is Compose's to decide and is consumed.
      10 ->
        state.filterQuality =
          when (command ushr 16) {
            0 -> FilterQuality.None
            1 -> FilterQuality.Low
            2 -> FilterQuality.Medium
            3 -> FilterQuality.High
            else -> FilterQuality.Low
          }
      17 ->
        state.filterQuality = if (command ushr 16 != 0) FilterQuality.Low else FilterQuality.None
      14 -> Unit
      19 -> state.color = values.color(operation.words[index++])
      13 -> {
        state.colorFilter =
          ColorFilter.tint(Color(operation.words[index++]), blendMode(command ushr 16))
      }
      20 -> {
        state.colorFilter =
          ColorFilter.tint(
            Color(values.color(operation.words[index++])),
            blendMode(command ushr 16),
          )
      }
      21 -> state.colorFilter = null
      22 -> {
        val matrixId =
          ee.schimke.composeai.rcplayer.protocol.RcFloatWord(operation.words[index++]).referencedId
        val shader = state.baseShader
        if (shader != null) {
          state.brush =
            constantShaderBrush(transformRcShader(shader, matrixId?.let(values::matrixValues)))
        }
      }
      23 -> {
        val count = command ushr 16
        val axes = mutableListOf<RcFontAxis>()
        repeat(count) {
          val tag = paintFontAxisTag(operation.words[index++], values)
          val value =
            values.resolve(
              ee.schimke.composeai.rcplayer.protocol.RcFloatWord(operation.words[index++]),
            )
          // The face is instanced at every axis below; wght/ital/slnt also pick the face when the
          // family is not a variable host face, as a static family's weights and styles do.
          when (tag) {
            "wght" -> state.fontWeight = FontWeight(rcFontWeight(value))
            "ital" -> state.fontStyle = if (value >= 0.5f) FontStyle.Italic else FontStyle.Normal
            "slnt" -> state.fontStyle = if (value != 0f) FontStyle.Italic else FontStyle.Normal
          }
          if (tag != null) axes += RcFontAxis(tag, value)
        }
        state.fontVariations = RcFontVariations(axes).takeUnless { it.isEmpty }
      }
      24 -> {
        val imageId = operation.words[index++]
        val tileModes = operation.words[index++]
        index++ // filter/max-anisotropy; Compose owns bitmap sampling.
        state.baseShader =
          images[imageId]?.let {
            ImageShader(
              it,
              gradientTileMode(tileModes and 0xf),
              gradientTileMode((tileModes ushr 16) and 0xf),
            )
          }
        state.brush = state.baseShader?.let(::constantShaderBrush)
      }
      16 -> {
        val style = command ushr 16
        val fontType = operation.words[index++]
        state.fontType = fontType
        val typeface = rcPaintTypeface(fontType, style, values::text, state.documentFonts)
        state.fontName = typeface.familyName
        state.fontDataId = typeface.fontDataId
        state.fontWeight = FontWeight((style and 0x3ff).takeIf { it > 0 } ?: 400)
        state.fontStyle = if (style and 0x800 != 0) FontStyle.Italic else FontStyle.Normal
      }
      PAINT_PATH_EFFECT -> {
        val count = command ushr 16
        state.pathEffect =
          when (
            val effect =
              rcPathEffect(operation.words, index, count) { word ->
                values.resolve(RcFloatWord(word))
              }
          ) {
            is RcPathEffect.Dash -> PathEffect.dashPathEffect(effect.intervals, effect.phase)
            // An effect the player cannot draw strokes solid, as the support report says.
            RcPathEffect.None,
            is RcPathEffect.Unsupported -> null
          }
        index += count
      }
      else -> error("Paint command ${command and 0xffff} is not implemented by the baseline player")
    }
  }
}

private fun buildRuntimeShader(
  shaderId: Int,
  state: RcPlayerState,
  images: Map<Int, ImageBitmap>,
  shaders: Map<Int, RcShaderData>,
): RcRuntimeShader {
  val data =
    requireNotNull(
      shaders[shaderId]
        ?: state.document.operations.filterIsInstance<RcShaderData>().lastOrNull {
          it.shaderId == shaderId
        },
    ) {
      "Missing ShaderData for shader $shaderId"
    }
  val source =
    requireNotNull(state.text(data.shaderTextId)) {
      "Shader $shaderId references missing text ${data.shaderTextId}"
    }
  return try {
    val builder = rcRuntimeShaderBuilder(source)
    data.floatUniforms.forEach { (name, words) ->
      val dynamic = words.singleOrNull()?.referencedId?.let(state::floatValues)
      builder.floatUniform(name, dynamic ?: words.map(state::resolve).toFloatArray())
    }
    data.intUniforms.forEach { (name, values) ->
      require(values.size in 1..4) {
        "Shader $shaderId integer uniform '$name' has ${values.size} values; expected 1..4"
      }
      builder.intUniform(name, values.toIntArray())
    }
    data.bitmapUniforms.forEach { (name, bitmapId) ->
      val image =
        requireNotNull(images[bitmapId]) {
          "Shader $shaderId bitmap uniform '$name' references missing bitmap $bitmapId"
        }
      builder.bitmapUniform(name, image)
    }
    builder.build()
  } catch (failure: Throwable) {
    throw IllegalArgumentException(
      "Shader $shaderId is unsupported by the platform runtime: ${failure.message}",
      failure,
    )
  }
}

/**
 * The most colours a gradient holds: its descriptor's low byte, as AndroidX writes and plays it
 * (`PaintBundle`). Only the first [GRADIENT_COLOR_ID_SLOTS] may be colour ids.
 */
internal const val MAX_GRADIENT_COLORS: Int = 255

/** How many of a gradient's colours its descriptor's high half can mark as colour ids. */
internal const val GRADIENT_COLOR_ID_SLOTS: Int = 16

/**
 * Whether a gradient's [colorIndex]th colour is a colour id under [idMask]. Past the mask's 16
 * slots it never is: a shift of 32 or more would wrap onto an earlier colour's bit.
 */
internal fun isGradientColorId(idMask: Int, colorIndex: Int): Boolean =
  colorIndex < GRADIENT_COLOR_ID_SLOTS && idMask and (1 shl colorIndex) != 0

private fun applyGradient(
  words: List<Int>,
  startIndex: Int,
  command: Int,
  state: RcPaintState,
  values: RcPlayerState,
): Int {
  var index = startIndex
  val descriptor = words[index++]
  val colorCount = descriptor and 0xff
  val colorIdMask = descriptor ushr 16
  val colors =
    List(colorCount) { colorIndex ->
      val word = words[index++]
      Color(if (isGradientColorId(colorIdMask, colorIndex)) values.color(word) else word)
    }
  val stopCount = words[index++]
  val stops = List(stopCount) { values.resolve(RcFloatWord(words[index++])) }
  fun coordinate(): Float = values.resolve(RcFloatWord(words[index++]))
  // A gradient replaces the preceding shader, so a following SHADER_MATRIX clear must not
  // resurrect an image texture from an earlier PaintData operation.
  state.baseShader = null
  state.brush =
    when (command ushr 16) {
      0 -> {
        val start = Offset(coordinate(), coordinate())
        val end = Offset(coordinate(), coordinate())
        val tileMode = gradientTileMode(words[index++])
        if (stops.isEmpty()) Brush.linearGradient(colors, start, end, tileMode)
        else
          Brush.linearGradient(
            *stops.zip(colors).map { it.first to it.second }.toTypedArray(),
            start = start,
            end = end,
            tileMode = tileMode,
          )
      }
      1 -> {
        val center = Offset(coordinate(), coordinate())
        val radius = coordinate()
        val tileMode = gradientTileMode(words[index++])
        if (stops.isEmpty()) Brush.radialGradient(colors, center, radius, tileMode)
        else
          Brush.radialGradient(
            *stops.zip(colors).map { it.first to it.second }.toTypedArray(),
            center = center,
            radius = radius,
            tileMode = tileMode,
          )
      }
      2 -> {
        val center = Offset(coordinate(), coordinate())
        if (stops.isEmpty()) Brush.sweepGradient(colors, center)
        else
          Brush.sweepGradient(
            *stops.zip(colors).map { it.first to it.second }.toTypedArray(),
            center = center,
          )
      }
      else -> error("Gradient type ${command ushr 16} is not implemented")
    }
  return index
}

private fun constantShaderBrush(shader: Shader): Brush =
  object : ShaderBrush() {
    override fun createShader(size: Size): Shader = shader
  }

internal expect fun transformRcShader(shader: Shader, matrix: FloatArray?): Shader

private fun gradientTileMode(value: Int): TileMode =
  when (value) {
    1 -> TileMode.Repeated
    2 -> TileMode.Mirror
    3 -> TileMode.Decal
    else -> TileMode.Clamp
  }

/**
 * The axis tag a `FONT_AXIS` word names. AndroidX writes the text id of the tag (`RcPaint.setAxis`
 * and the Compose paint tracker both `addText` it); a four-character code packed into the word is
 * also accepted, for documents written by hand. Null when the word is neither.
 */
internal fun paintFontAxisTag(word: Int, values: RcPlayerState): String? =
  values.text(word)?.takeIf(::isFontAxisTag) ?: fourCharacterTag(word)

internal fun fourCharacterTag(word: Int): String? =
  CharArray(4) { ((word ushr (24 - it * 8)) and 0xff).toChar() }
    .concatToString()
    .takeIf(::isFontAxisTag)

/**
 * An OpenType axis tag: four printable ASCII characters, not starting with a space. Anything else
 * would fail when the face is instanced and take the whole family down to the default with it.
 */
internal fun isFontAxisTag(tag: String): Boolean =
  tag.length == 4 && tag.all { it in ' '..'~' } && tag[0] != ' '

private fun blendMode(value: Int): BlendMode =
  when (value) {
    0 -> BlendMode.Clear
    1 -> BlendMode.Src
    2 -> BlendMode.Dst
    3 -> BlendMode.SrcOver
    4 -> BlendMode.DstOver
    5 -> BlendMode.SrcIn
    6 -> BlendMode.DstIn
    7 -> BlendMode.SrcOut
    8 -> BlendMode.DstOut
    9 -> BlendMode.SrcAtop
    10 -> BlendMode.DstAtop
    11 -> BlendMode.Xor
    12 -> BlendMode.Plus
    13 -> BlendMode.Modulate
    14 -> BlendMode.Screen
    15 -> BlendMode.Overlay
    16 -> BlendMode.Darken
    17 -> BlendMode.Lighten
    18 -> BlendMode.ColorDodge
    19 -> BlendMode.ColorBurn
    20 -> BlendMode.Hardlight
    21 -> BlendMode.Softlight
    22 -> BlendMode.Difference
    23 -> BlendMode.Exclusion
    24 -> BlendMode.Multiply
    25 -> BlendMode.Hue
    26 -> BlendMode.Saturation
    27 -> BlendMode.Color
    28 -> BlendMode.Luminosity
    else -> BlendMode.SrcOver
  }

private const val MILLIS_PER_SECOND = 1_000L
private const val MILLIS_PER_MINUTE = 60_000L

/** Frames without a continuous clock read before a document stops asking for every frame. */
private const val QUIET_FRAMES_BEFORE_IDLE = 3

/**
 * Ticks without a clock read at the tick's rate before a document stops asking for one a second (it
 * drops to a minute) or a minute (to none).
 */
private const val QUIET_TICKS_BEFORE_IDLE = 2

/**
 * A frame for one of the player's never-ending loops, asked for as an infinite animation: through
 * the context's `InfiniteAnimationPolicy` when there is one, as `withInfiniteAnimationFrameNanos`
 * does.
 *
 * A policy may refuse a frame by throwing `CancellationException` (a Compose UI test does while its
 * clock advances on its own). That refusal is not the loop's own cancellation, and treating it as
 * one would end the loop for good, leaving the document frozen even once the policy allows frames
 * again. So a refused frame is asked for again a little later, and only a real cancellation of the
 * calling coroutine ends the loop.
 */
private suspend fun withInfiniteFrameNanos(onFrame: (Long) -> Unit) {
  while (true) {
    val policy =
      currentCoroutineContext()[InfiniteAnimationPolicy] ?: return withFrameNanos(onFrame)
    try {
      return policy.onInfiniteOperation { withFrameNanos(onFrame) }
    } catch (refused: CancellationException) {
      currentCoroutineContext().ensureActive()
      delay(REFUSED_FRAME_RETRY_MILLIS)
    }
  }
}

/** How long a refused infinite-animation frame waits before it is asked for again. */
private const val REFUSED_FRAME_RETRY_MILLIS = 100L

/**
 * The wire's text font style (`TextLayout.fontStyle`, `CoreText` style property 6) for italic.
 * AndroidX `remote-core` draws `CoreText` and `TextLayout` with `setTextStyle(type, weight,
 * fontStyle == 1)` and `RemoteFontStyle.Italic` writes 1, so the value is an enum rather than an
 * Android `Typeface` style mask: 1 is italic, any other value is upright, and the weight comes only
 * from the font weight.
 */
internal const val WIRE_FONT_STYLE_ITALIC: Int = 1

internal fun isWireItalic(fontStyle: Int): Boolean = fontStyle == WIRE_FONT_STYLE_ITALIC

/**
 * What [RcFlatContainer] lays out and draws for one plain `CoreText`: as the component styles it.
 */
internal class RcFlatTextSpec(
  val text: String,
  val style: TextStyle,
  val overflow: TextOverflow,
  val maxLines: Int,
)

/**
 * The text, style and line limits a `CoreText` component lays out with, built by the same code as
 * its composable (generated from it for the flat-layout prototype). Null for auto-sized text, which
 * the flat layout leaves to the component.
 */
internal fun rcFlatTextSpec(
  node: RcLayoutNode.CoreText,
  state: RcPlayerState,
  density: Density,
  fontFamilies: RcDocumentFonts,
  typefaces: RcTypefaceLoader,
): RcFlatTextSpec? {
  val properties = node.resolvedStyle
  val fontSize = state.textFontSizePixels(properties.floatProperty(5, 36f), density)
  // Letter spacing and line height may be variables — `RemoteText` writes them as a ratio to
  // the font size, a variable when the font size is — and a variable can fail to resolve to a
  // number. AndroidX's embedded player reads such a value as unset (androidx-main
  // `300a543b2`) rather than handing NaN to text layout, and so does this one.
  val letterSpacing = state.resolve(properties.floatProperty(12, 0f)).finiteOr(0f)
  val lineHeightAdd = state.resolve(properties.floatProperty(13, 0f)).finiteOr(0f)
  val lineHeightMultiplier = state.resolve(properties.floatProperty(14, 1f)).finiteOr(1f)
  val italic = isWireItalic(properties.intProperty(6, 0))
  val fontWeight =
    rcFontWeight(state.resolve(properties.floatProperty(7, RC_NORMAL_TEXT_WEIGHT.toFloat())))
  val colorId = properties.intProperty(4, -1)
  val autosize = properties.booleanProperty(22, false)
  val minFontSize = properties.floatProperty(25, -1f).let(state::resolve)
  val maxFontSize = properties.floatProperty(26, -1f).let(state::resolve)
  val resolvedMaxFontSize = if (maxFontSize > 0f) maxFontSize else 400f
  val resolvedMinFontSize = minOf(if (minFontSize > 0f) minFontSize else 4f, resolvedMaxFontSize)
  // Font-variation axes (properties 20/21) — a variable font's `wght` / `wdth` / … instance.
  // The tags arrive as text ids and the values may be document floats, so both are resolved
  // through the player state before they are paired up.
  //
  // The same list carries the style's OpenType *features*: Remote Compose's `RemoteTextStyle`
  // writes `fontFeatureSettings` into it beside the axes (`tnum` = 1 next to `wght` = 650).
  // Those are split back out and applied as the style's `fontFeatureSettings`; handed to the
  // font as variation axes they were silently ignored.
  val fontSettings =
    fontVariationSettings(
      axisTags = properties.intArrayProperty(CORE_TEXT_FONT_AXIS_TAGS).map { state.text(it) },
      axisValues =
        properties.floatArrayProperty(CORE_TEXT_FONT_AXIS_VALUES).map { state.resolve(it) },
    )
  val variations = fontSettings.withoutFeatures()
  val fontFeatures = fontFeatureSettings(fontSettings)
  if (autosize) return null
  val style =
    TextStyle(
      color =
        Color(
          if (colorId == -1) properties.intProperty(3, 0xff000000.toInt())
          else state.color(colorId),
        ),
      fontSize = with(density) { fontSize.toSp() },
      // **Ems, not pixels.** Property 12 carries what
      // `android.graphics.Paint.setLetterSpacing`
      // takes, which is a multiple of the font size — the vendored AndroidX player spells
      // the
      // same value `data.letterSpacing.em`. Converting it as a pixel length made every
      // document's spacing effectively zero: the `remote-m3` body style asks for 0.02857
      // em,
      // and `0.02857.toSp()` at density 2 is 0.014 sp. Text then measured about 5% narrow,
      // which is invisible on one line and re-breaks every paragraph that wraps.
      letterSpacing = letterSpacing.em,
      lineHeight =
        if (lineHeightAdd == 0f && lineHeightMultiplier == 1f) TextUnit.Unspecified
        else if (autosize)
          (lineHeightMultiplier + lineHeightAdd / fontSize.coerceAtLeast(0.0001f)).em
        else with(density) { (fontSize * lineHeightMultiplier + lineHeightAdd).toSp() },
      // Half-leading above and below each line, trimmed at the paragraph's first and last
      // line. The default style left the first baseline about 2px lower than the AndroidX
      // frames for a 1.125 multiplier at 32px, in every remote-m3 card. Measured over the
      // 703-document catalog against the baked frames: card 2.47% -> 1.72% mismatch,
      // appcard 2.33% -> 1.76%, titlecard 2.45% -> 2.10%, with nothing else moving.
      lineHeightStyle =
        LineHeightStyle(LineHeightStyle.Alignment.Center, LineHeightStyle.Trim.Both),
      fontWeight = FontWeight(fontWeight),
      fontStyle = if (italic) FontStyle.Italic else FontStyle.Normal,
      fontFeatureSettings = fontFeatures,
      fontFamily =
        resolveFontFamily(
          properties.intProperty(8, -1),
          state,
          fontFamilies,
          typefaces,
          withWeightAxis(withItalicAxis(variations, italic), fontWeight),
          fontWeight,
          italic,
        ),
      textAlign =
        if (properties.intProperty(17, 0) == 1) TextAlign.Justify
        else androidXTextAlign(properties.intProperty(9, RcTextLayout.ALIGN_LEFT)),
      lineBreak =
        when (properties.intProperty(15, 0)) {
          1 -> LineBreak.Paragraph
          2 -> LineBreak.Heading
          else -> LineBreak.Simple
        },
      hyphens = if (properties.intProperty(16, 0) > 0) Hyphens.Auto else Hyphens.None,
      textDecoration =
        when {
          properties.booleanProperty(18, false) && properties.booleanProperty(19, false) ->
            TextDecoration.combine(
              listOf(TextDecoration.Underline, TextDecoration.LineThrough),
            )
          properties.booleanProperty(18, false) -> TextDecoration.Underline
          properties.booleanProperty(19, false) -> TextDecoration.LineThrough
          else -> TextDecoration.None
        },
    )
  return RcFlatTextSpec(
    text = state.text(node.operation.textId).orEmpty(),
    style = style,
    overflow = androidXTextOverflow(properties.intProperty(10, RcTextLayout.OVERFLOW_CLIP)),
    maxLines =
      androidXMaxLines(
        properties.intProperty(10, RcTextLayout.OVERFLOW_CLIP),
        properties.intProperty(11, Int.MAX_VALUE),
      ),
  )
}

// ---- Flat layout (prototype) ----------------------------------------------------------------

/**
 * Whether players below lay out and draw the plain parts of a layout container in one node
 * ([RcFlatContainer]) rather than one composable per component. Experimental and off by default: a
 * prototype for feeds of cards, measured against the per-component path.
 */
@ExperimentalRcPlayerApi
public val LocalRcFlattenLayout: androidx.compose.runtime.ProvidableCompositionLocal<Boolean> =
  androidx.compose.runtime.staticCompositionLocalOf { false }

/** The prepared document's [RcPreparedDocument.plainComponents]. */
internal val LocalRcPlainComponents =
  androidx.compose.runtime.staticCompositionLocalOf<Set<Int>> { emptySet() }

/** A container's content as [RcFlatContainer] handles it. */
private sealed class RcFlat {
  abstract val node: RcLayoutNode

  /** A plain box, row or column: its own modifiers and arrangement are laid out here. */
  class Group(override val node: RcLayoutNode, val children: List<RcFlat>) : RcFlat()

  /** A plain core text: measured with [TextMeasurer] and drawn here. */
  class Text(override val node: RcLayoutNode.CoreText, val spec: RcFlatTextSpec) : RcFlat()

  /** Anything else: composed as its own component and placed here. */
  class Hole(override val node: RcLayoutNode) : RcFlat()
}

/**
 * A plain component's visibility as the per-component path reads it: 1 shown, 2 invisible (it keeps
 * its space and draws nothing), 0 gone.
 */
private fun RcLayoutNode.flatVisibility(state: RcPlayerState): Int =
  modifiers.visibility?.let { androidXVisibility(state.integer(it.visibilityId) ?: 0) } ?: 1

private fun rcFlatChildren(
  children: List<RcLayoutNode>,
  plain: Set<Int>,
  decided: RcFlatDecisions = RcFlatDecisions(),
  spec: (RcLayoutNode.CoreText) -> RcFlatTextSpec?,
): List<RcFlat> = children.flatMap { child ->
  if (child.componentId !in plain || !rcFlattens(child, plain, asGroup = true, decided)) {
    return@flatMap listOf(RcFlat.Hole(child))
  }
  when (child) {
    is RcLayoutNode.Content -> rcFlatChildren(child.children, plain, decided, spec)
    is RcLayoutNode.CoreText ->
      listOf(spec(child)?.let { RcFlat.Text(child, it) } ?: RcFlat.Hole(child))
    is RcLayoutNode.Row ->
      listOf(RcFlat.Group(child, rcFlatChildren(child.content.children, plain, decided, spec)))
    is RcLayoutNode.Column ->
      listOf(RcFlat.Group(child, rcFlatChildren(child.content.children, plain, decided, spec)))
    is RcLayoutNode.Box ->
      listOf(
        RcFlat.Group(
          child,
          child.content?.let { rcFlatChildren(listOf(it), plain, decided, spec) }.orEmpty(),
        ),
      )
    else -> listOf(RcFlat.Hole(child))
  }
}

/** The children of a box, row or column container, as its own composable renders them. */
private fun RcLayoutNode.flatContainerChildren(): List<RcLayoutNode>? =
  when (this) {
    is RcLayoutNode.Row -> content.children
    is RcLayoutNode.Column -> content.children
    is RcLayoutNode.Box -> listOfNotNull(content)
    else -> null
  }

/** One measured piece: its size, and how to place it (draws and holes) at an offset. */
private class RcFlatMeasured(
  val width: Int,
  val height: Int,
  val place: (x: Int, y: Int, out: RcFlatOut) -> Unit,
)

private class RcFlatOut {
  val draws = ArrayList<androidx.compose.ui.graphics.drawscope.DrawScope.() -> Unit>()
  /** Each placed hole, by component id, in the order the flat layout placed them. */
  val holeAt = LinkedHashMap<Int, Triple<androidx.compose.ui.layout.Placeable, Int, Int>>()
  /** Where each plain clickable was placed, outermost first. */
  val targets = ArrayList<RcFlatTargetBounds>()
  /** The box of each click written inside a clickable's first one, in wire order. */
  val innerClicks = HashMap<Int, ArrayList<IntRect>>()
  /** Where each plain text was placed, by component id. */
  val texts = HashMap<Int, androidx.compose.ui.unit.IntRect>()
}

/**
 * A run of the container's own texts after a hole: its texts' nodes are placed after the hole's,
 * see [RcFlatContainer].
 */
private class RcFlatRun {
  val texts = ArrayList<RcFlat.Text>()
}

/**
 * A plain text's semantics node's layout id and composition key. Each text has a node of its own,
 * at its bounds, as its own composable would: Android gives an accessibility node one text, the
 * first of a node's texts, so texts sharing a node were lost to TalkBack and UI automation from the
 * second on.
 */
private data class RcFlatTextNode(val componentId: Int)

/**
 * Where each text a plain clickable holds sits in its tap target, by the text's component id: the
 * container's measure writes it, and the tap target places its texts' nodes by it.
 */
private class RcFlatTargetTexts {
  var rects by mutableStateOf(emptyMap<Int, androidx.compose.ui.unit.IntRect>())
}

/**
 * [text]'s semantics node: nothing to draw, only its text, at its bounds (see [RcFlatTextNode]).
 */
@Composable
private fun RcFlatTextSemantics(text: RcFlat.Text) {
  key(RcFlatTextNode(text.node.componentId)) {
    Box(
      Modifier.layoutId(RcFlatTextNode(text.node.componentId)).semantics {
        this[androidx.compose.ui.semantics.SemanticsProperties.Text] =
          listOf(androidx.compose.ui.text.AnnotatedString(text.spec.text))
      },
    )
  }
}

/** A plain clickable's tap target's layout id, with the [pressed] click it runs. */
private data class RcFlatTarget(val componentId: Int, val pressed: RcPressedClick? = null)

/** A plain clickable's bounds in the flat container, which its tap target covers. */
private class RcFlatTargetBounds(
  val componentId: Int,
  val x: Int,
  val y: Int,
  val width: Int,
  val height: Int,
) {
  /** How far each side of [box] is inside this target. */
  fun insetOf(box: IntRect) =
    IntRect(
      left = box.left - x,
      top = box.top - y,
      right = x + width - box.right,
      bottom = y + height - box.bottom,
    )
}

/**
 * Lays out [container]'s content (its own modifiers are already in [modifier]) as one layout node:
 * plain groups and texts are measured, placed and drawn here, and every other child is composed by
 * [hole] and placed where the container's arrangement puts it. Prototype: plain components use the
 * subset [rcPlainComponents] admits, and a rounded clip does not clip a hole inside it.
 */
@Composable
private fun RcFlatContainer(
  container: RcLayoutNode,
  modifier: Modifier,
  state: RcPlayerState,
  plain: Set<Int>,
  textMeasurer: TextMeasurer,
  hole: @Composable (RcLayoutNode, Modifier) -> Unit,
) {
  val density = androidx.compose.ui.platform.LocalDensity.current
  val fontFamilies = LocalRcFonts.current
  val typefaces = LocalRcTypefaces.current
  val frameTime = LocalRcFrameTime.current
  val paintVersion = LocalRcPaintVersion.current
  val compositional = state.compositionalMeasure()
  val children = container.flatContainerChildren().orEmpty()
  val flat =
    rcFlatChildren(children, plain) { rcFlatTextSpec(it, state, density, fontFamilies, typefaces) }
  val holes = ArrayList<RcLayoutNode>()
  // The container's own texts, its holes and its tap targets, in the order the per-component path
  // has them: a run of texts after a hole is read after the hole's own, so it goes on a node placed
  // after it; and a tap target is placed where its component is, so a run that starts before it is
  // placed below it. Android reports a node's bounds to accessibility services less what the nodes
  // placed above it cover, and a run spanning a clickable text covered the target's touch bounds.
  val sequence = ArrayList<Any>()
  // The plain components with a click, each with the texts it holds: on the per-component path a
  // clickable merges the semantics below it, so its texts are its own rather than the container's.
  val clickables = ArrayList<Pair<RcLayoutNode, ArrayList<RcFlat.Text>>>()
  val ownedTexts = HashMap<Int, ArrayList<RcFlat.Text>>()
  fun collect(items: List<RcFlat>, owner: ArrayList<RcFlat.Text>?, declined: Boolean) {
    items.forEach {
      // A gone component has no node on the per-component path, so nothing to say or to tap; an
      // invisible one is drawn at alpha 0 there, and keeps its semantics, but takes no tap
      // ([LocalRcClicksDeclined]), nor does anything inside it.
      val visibility = if (it is RcFlat.Hole) 1 else it.node.flatVisibility(state)
      if (visibility == 0) return@forEach
      val hidden = declined || visibility == 2
      val own =
        if (it !is RcFlat.Hole && !hidden && it.node.modifiers.clicks.isNotEmpty()) {
          ArrayList<RcFlat.Text>().also { list ->
            clickables += it.node to ArrayList()
            ownedTexts[it.node.componentId] = list
            sequence += RcFlatTarget(it.node.componentId)
          }
        } else owner
      when (it) {
        is RcFlat.Hole -> {
          holes += it.node
          if (owner == null) sequence += it.node
        }
        is RcFlat.Text ->
          if (own != null) own += it
          else
            ((sequence.lastOrNull { entry -> entry !is RcFlatTarget } as? RcFlatRun)
                ?: RcFlatRun().also(sequence::add))
              .texts += it
        is RcFlat.Group -> collect(it.children, own, hidden)
      }
    }
  }
  collect(flat, null, LocalRcClicksDeclined.current)
  clickables.forEach { (node, texts) ->
    ownedTexts[node.componentId]?.let(texts::addAll)
  }
  // The texts before the first hole are the container's own, and every later run is placed after
  // the hole before it. A node says one text to accessibility services (see [RcFlatTextNode]): a
  // container or a clickable with a single text carries it itself, as a text component does, and
  // one with more has a node for each, inside it, so a clickable still merges them.
  val ownRun =
    sequence.takeWhile { it !is RcLayoutNode }.firstOrNull { it is RcFlatRun } as RcFlatRun?
  val ownTexts = ownRun?.texts.orEmpty()
  val texts = ownTexts.singleOrNull()?.let { listOf(it.spec.text) }.orEmpty()
  val laterRuns = sequence.filter { it !== ownRun }
  val targetTexts = remember { RcFlatTargetTexts() }
  val drawn = remember {
    mutableStateOf(emptyList<androidx.compose.ui.graphics.drawscope.DrawScope.() -> Unit>())
  }
  val clockGate = RcClockDrawGate(LocalRcGateClockDraws.current)
  androidx.compose.ui.layout.Layout(
    content = {
      // A tap target for each plain clickable, where the flat layout puts it: a node with nothing
      // to draw, carrying the component's click and the texts it holds, as its own composable
      // would. Placed in the container's order (see the layout below): below a clickable group's
      // composed children, which still take their own taps, or let them through to the group when
      // they have no pointer input of their own.
      clickables.forEach { (node, nodeTexts) ->
        androidx.compose.runtime.key(RcFlatTarget(node.componentId)) {
          val clicks = node.modifiers.clicks
          val pressed = remember { RcPressedClick() }
          val clickable =
            Modifier.layoutId(RcFlatTarget(node.componentId, pressed))
              .then(RcPressedClickElement(clicks, pressed))
              .clickable(interactionSource = null, indication = null) {
                pressed.clicksToRun(clicks).forEach(state::executeClick)
              }
          val target =
            (1 until clicks.size).fold(clickable) { chain, index ->
              chain.then(RcInnerClickElement(index, inset = null, pressed = pressed))
            }
          if (nodeTexts.size <= 1) {
            Box(
              target.semantics {
                nodeTexts.singleOrNull()?.let {
                  this[androidx.compose.ui.semantics.SemanticsProperties.Text] =
                    listOf(androidx.compose.ui.text.AnnotatedString(it.spec.text))
                }
              },
            )
          } else {
            // A node for each text, inside the tap target, where the text is drawn.
            androidx.compose.ui.layout.Layout(
              content = { nodeTexts.forEach { RcFlatTextSemantics(it) } },
              modifier = target,
            ) { measurables, constraints ->
              val rects = targetTexts.rects
              val placeables = measurables.map { measurable ->
                val rect = rects[(measurable.layoutId as RcFlatTextNode).componentId]
                rect to
                  measurable.measure(
                    Constraints.fixed(rect?.width ?: 0, rect?.height ?: 0),
                  )
              }
              layout(constraints.maxWidth, constraints.maxHeight) {
                placeables.forEach { (rect, placeable) ->
                  placeable.place(rect?.left ?: 0, rect?.top ?: 0)
                }
              }
            }
          }
        }
      }
      // The container's own texts, when it has more than one: below everything else, as the
      // container's own semantics are.
      if (texts.isEmpty()) ownTexts.forEach { RcFlatTextSemantics(it) }
      @Composable
      fun composeHole(node: RcLayoutNode) {
        androidx.compose.runtime.key(node.componentId) {
          if (node is RcLayoutNode.Content) {
            // Layout content lays its children out in its parent, without a node of its own to
            // carry the id: give it one.
            Box(Modifier.layoutId(node.componentId)) { hole(node, Modifier) }
          } else {
            hole(node, Modifier.layoutId(node.componentId))
          }
        }
      }
      // The container's holes and later runs of text in order, then the holes inside clickables.
      laterRuns.forEach { entry ->
        if (entry is RcFlatRun) entry.texts.forEach { RcFlatTextSemantics(it) }
        else if (entry is RcLayoutNode) composeHole(entry)
      }
      holes.forEach { node -> if (node !in laterRuns) composeHole(node) }
    },
    modifier =
      modifier
        .semantics {
          if (texts.isNotEmpty()) {
            this[androidx.compose.ui.semantics.SemanticsProperties.Text] = texts.map {
              androidx.compose.ui.text.AnnotatedString(it)
            }
          }
        }
        .drawBehind {
          // Redraw with repainted values, and with the clock while what it draws reads the clock:
          // a background colour can be a document variable over it.
          clockGate.follow(frameTime)
          paintVersion?.intValue
          clockGate.observe(state) {
            rcTrace(RcTraceCategory.FRAME, "rc:drawFlat") { drawn.value.forEach { it() } }
          }
        },
  ) { measurables, constraints ->
    val byId = HashMap<Int, androidx.compose.ui.layout.Measurable>()
    val targets = HashMap<Int, androidx.compose.ui.layout.Measurable>()
    val pressedClicks = HashMap<Int, RcPressedClick>()
    val textNodes = HashMap<Int, androidx.compose.ui.layout.Measurable>()
    measurables.forEach { measurable ->
      when (val id = measurable.layoutId) {
        is Int -> byId[id] = measurable
        is RcFlatTarget -> {
          targets[id.componentId] = measurable
          id.pressed?.let { pressedClicks[id.componentId] = it }
        }
        is RcFlatTextNode -> textNodes[id.componentId] = measurable
      }
    }
    val engine = RcFlatEngine(this, state, textMeasurer, byId, compositional)
    val measured = engine.arrange(container, flat, constraints)
    val out = RcFlatOut()
    measured.place(0, 0, out)
    drawn.value = out.draws
    // Where each text of a clickable with more than one sits in its tap target, before the targets
    // are measured: they place their texts' nodes by it.
    val inTargets = HashMap<Int, androidx.compose.ui.unit.IntRect>()
    out.targets.forEach { target ->
      pressedClicks[target.componentId]?.flatInsets =
        out.innerClicks[target.componentId].orEmpty().map(target::insetOf)
      ownedTexts[target.componentId]
        ?.takeIf { it.size > 1 }
        ?.forEach { text ->
          out.texts[text.node.componentId]?.let {
            inTargets[text.node.componentId] = it.translate(-target.x, -target.y)
          }
        }
    }
    if (inTargets != targetTexts.rects) targetTexts.rects = inTargets
    val tapTargets =
      out.targets.associate { target ->
        target.componentId to
          targets[target.componentId]?.let {
            Triple(it.measure(Constraints.fixed(target.width, target.height)), target.x, target.y)
          }
      }
    // A text's node covers its bounds, so it is read, and found, where the text is drawn.
    val placedTexts = textNodes.mapValues { (id, measurable) ->
      out.texts[id]?.let { rect ->
        Triple(measurable.measure(Constraints.fixed(rect.width, rect.height)), rect.left, rect.top)
      }
    }
    layout(measured.width, measured.height) {
      // The tap targets, holes and runs in the container's order, then the holes inside
      // clickables: a clickable group's composed child sits above its tap target, and takes its own
      // taps.
      val placed = HashSet<Int>()
      fun placeTexts(texts: List<RcFlat.Text>) = texts.forEach { text ->
        placedTexts[text.node.componentId]?.let { (placeable, x, y) -> placeable.place(x, y) }
      }
      if (texts.isEmpty()) placeTexts(ownTexts)
      laterRuns.forEach { entry ->
        if (entry is RcFlatRun) {
          placeTexts(entry.texts)
          return@forEach
        }
        val at =
          when (entry) {
            is RcFlatTarget -> tapTargets[entry.componentId]
            else ->
              (entry as RcLayoutNode).componentId.let { id ->
                placed += id
                out.holeAt[id]
              }
          }
        at?.let { (placeable, x, y) -> placeable.place(x, y) }
      }
      out.holeAt.forEach { (id, at) ->
        if (id !in placed) at.let { (placeable, x, y) -> placeable.place(x, y) }
      }
    }
  }
}

private class RcFlatEngine(
  private val scope: androidx.compose.ui.layout.MeasureScope,
  private val state: RcPlayerState,
  private val textMeasurer: TextMeasurer,
  private val holes: Map<Int, androidx.compose.ui.layout.Measurable>,
  /** Measure version 5: every dimension applies in order, and gaps are reserved before weights. */
  private val compositional: Boolean,
) {
  private fun px(value: Float): Float = state.dpTypedPixels(value, scope)

  /** A child, or null when it is gone. */
  fun measure(item: RcFlat, constraints: Constraints): RcFlatMeasured? {
    if (item is RcFlat.Hole) return measureShown(item, constraints)
    return when (item.node.flatVisibility(state)) {
      0 -> null
      // Invisible: its space and its tap targets, and nothing drawn. (A group with a visibility
      // holds no hole: see [rcFlattens].)
      2 ->
        measureShown(item, constraints)?.let { shown ->
          RcFlatMeasured(shown.width, shown.height) { x, y, out ->
            val hidden = RcFlatOut()
            shown.place(x, y, hidden)
            out.targets += hidden.targets
            out.texts += hidden.texts
          }
        }
      else -> measureShown(item, constraints)
    }
  }

  private fun measureShown(item: RcFlat, constraints: Constraints): RcFlatMeasured? =
    when (item) {
      is RcFlat.Hole -> {
        val measurable = holes[item.node.componentId]
        if (measurable == null) null
        else {
          val placeable = measurable.measure(constraints)
          RcFlatMeasured(placeable.width, placeable.height) { x, y, out ->
            out.holeAt[item.node.componentId] = Triple(placeable, x, y)
          }
        }
      }
      is RcFlat.Text ->
        chain(item.node, 0, constraints, widthSet = false, heightSet = false) {
            text(item.spec, it)
          }
          .let { measured ->
            RcFlatMeasured(measured.width, measured.height) { x, y, out ->
              out.texts[item.node.componentId] =
                androidx.compose.ui.unit.IntRect(x, y, x + measured.width, y + measured.height)
              measured.place(x, y, out)
            }
          }
      is RcFlat.Group ->
        chain(item.node, 0, constraints, widthSet = false, heightSet = false) {
          arrange(item.node, item.children, it)
        }
    }

  /**
   * [node]'s modifiers from [index] on, outermost first, around [inner]; with the component's tap
   * target at the box the chain has at its click's wire position, as the component's own clickable
   * is (see `applyComponentModifiers`): inside the padding written before the click, around the
   * padding written after it. The boxes of its inner clicks are told by the same rule.
   */
  private fun chain(
    node: RcLayoutNode,
    index: Int,
    constraints: Constraints,
    widthSet: Boolean,
    heightSet: Boolean,
    inner: (Constraints) -> RcFlatMeasured,
  ): RcFlatMeasured {
    val measured = chainFrom(node, index, constraints, widthSet, heightSet, inner)
    val modifiers = node.modifiers
    val handler = modifiers.pressHandlerPosition ?: return measured
    val isTarget = modifiers.clicks.isNotEmpty() && index == min(handler, modifiers.ordered.size)
    val innerClicks = node.innerClicksAt(index)
    if (!isTarget && innerClicks == 0) return measured
    return RcFlatMeasured(measured.width, measured.height) { x, y, out ->
      if (isTarget) {
        out.targets += RcFlatTargetBounds(node.componentId, x, y, measured.width, measured.height)
      }
      val box = IntRect(IntOffset(x, y), IntSize(measured.width, measured.height))
      repeat(innerClicks) { out.addInnerClick(node, box) }
      measured.place(x, y, out)
    }
  }

  /** How many inner clicks each component has at a position, counted once a measure. */
  private val innerClickCounts = HashMap<Int, Map<Int, Int>>()

  private fun RcLayoutNode.innerClicksAt(position: Int): Int {
    if (modifiers.clicks.size < 2) return 0
    val counts =
      innerClickCounts.getOrPut(componentId) {
        modifiers.nestedClicks().drop(1).groupingBy { it.position }.eachCount()
      }
    return counts[position] ?: 0
  }

  private fun RcFlatOut.addInnerClick(node: RcLayoutNode, box: IntRect) {
    innerClicks.getOrPut(node.componentId, ::ArrayList) += box
  }

  private fun chainFrom(
    node: RcLayoutNode,
    index: Int,
    constraints: Constraints,
    widthSet: Boolean,
    heightSet: Boolean,
    inner: (Constraints) -> RcFlatMeasured,
  ): RcFlatMeasured {
    val ordered = node.modifiers.ordered
    if (index >= ordered.size) return inner(constraints)
    return when (val operation = ordered[index]) {
      is RcWidthModifier ->
        if (widthSet && !compositional) chain(node, index + 1, constraints, true, heightSet, inner)
        else chain(node, index + 1, constraints.withWidth(operation), true, heightSet, inner)
      is RcHeightModifier ->
        if (heightSet && !compositional) chain(node, index + 1, constraints, widthSet, true, inner)
        else chain(node, index + 1, constraints.withHeight(operation), widthSet, true, inner)
      is RcPaddingModifier -> {
        var left = 0f
        var top = 0f
        var right = 0f
        var bottom = 0f
        var next = index
        val rtl = scope.layoutDirection == androidx.compose.ui.unit.LayoutDirection.Rtl
        val innerClickInsets = ArrayList<IntRect>()
        while (next < ordered.size) {
          if (next > index && node.modifiers.breaksPaddingRunAt(next)) break
          val padding = ordered[next] as? RcPaddingModifier ?: break
          if (next > index) {
            repeat(node.innerClicksAt(next)) {
              innerClickInsets += rcPaddingInset(left, top, right, bottom, rtl)
            }
          }
          left += px(state.resolve(padding.left))
          top += px(state.resolve(padding.top))
          right += px(state.resolve(padding.right))
          bottom += px(state.resolve(padding.bottom))
          next++
        }
        val inset = rcPaddingInset(left, top, right, bottom, rtl)
        val horizontal = rcCombinedPaddingPixels(left, right)
        val vertical = rcCombinedPaddingPixels(top, bottom)
        val content =
          chain(node, next, constraints.offset(-horizontal, -vertical), widthSet, heightSet, inner)
        val width = constraints.constrainWidth(content.width + horizontal)
        val height = constraints.constrainHeight(content.height + vertical)
        RcFlatMeasured(width, height) { x, y, out ->
          innerClickInsets.forEach {
            val box = IntRect(x + it.left, y + it.top, x + width - it.right, y + height - it.bottom)
            out.addInnerClick(node, box)
          }
          content.place(x + inset.left, y + inset.top, out)
        }
      }
      is RcBackgroundModifier,
      is RcBorderModifier -> {
        val content = chain(node, index + 1, constraints, widthSet, heightSet, inner)
        RcFlatMeasured(content.width, content.height) { x, y, out ->
          val size = Size(content.width.toFloat(), content.height.toFloat())
          out.draws += { decorate(operation, Offset(x.toFloat(), y.toFloat()), size) }
          content.place(x, y, out)
        }
      }
      is RcRoundedClipRectModifier -> {
        val content = chain(node, index + 1, constraints, widthSet, heightSet, inner)
        RcFlatMeasured(content.width, content.height) { x, y, out ->
          val size = Size(content.width.toFloat(), content.height.toFloat())
          val direction = scope.layoutDirection
          out.draws += {
            // The radii are read as it draws, as the component's layer clip reads them: a corner a
            // document variable moves re-clips without a new layout.
            val outline =
              RcCornerClipShape(
                  topLeft = px(state.resolve(operation.topStart)),
                  topRight = px(state.resolve(operation.topEnd)),
                  bottomRight = px(state.resolve(operation.bottomEnd)),
                  bottomLeft = px(state.resolve(operation.bottomStart)),
                )
                .createOutline(size, direction, this)
            val path =
              androidx.compose.ui.graphics.Path().apply {
                addOutline(outline)
                translate(Offset(x.toFloat(), y.toFloat()))
              }
            drawContext.canvas.save()
            drawContext.canvas.clipPath(path)
          }
          content.place(x, y, out)
          out.draws += { drawContext.canvas.restore() }
        }
      }
      else -> chain(node, index + 1, constraints, widthSet, heightSet, inner)
    }
  }

  private fun Constraints.withWidth(width: RcWidthModifier): Constraints =
    when (width.type) {
      RcDimensionType.EXACT ->
        fixWidth(
          px(state.resolve(width.value))
            .roundHalfUpToInt()
            .coerceAtMost(RC_COMPOSE_CONSTRAINT_PX.toInt()),
        )
      RcDimensionType.EXACT_DP ->
        fixWidth(
          (state.resolve(width.value) * scope.density)
            .roundHalfUpToInt()
            .coerceAtMost(RC_COMPOSE_CONSTRAINT_PX.toInt()),
        )
      RcDimensionType.FILL,
      RcDimensionType.FILL_PARENT_MAX_WIDTH ->
        if (hasBoundedWidth)
          fixWidth((maxWidth * state.fillFraction(width.value)).roundHalfUpToInt())
        else this
      else -> this
    }

  private fun Constraints.withHeight(height: RcHeightModifier): Constraints =
    when (height.type) {
      RcDimensionType.EXACT ->
        fixHeight(
          px(state.resolve(height.value))
            .roundHalfUpToInt()
            .coerceAtMost(RC_COMPOSE_CONSTRAINT_PX.toInt()),
        )
      RcDimensionType.EXACT_DP ->
        fixHeight(
          (state.resolve(height.value) * scope.density)
            .roundHalfUpToInt()
            .coerceAtMost(RC_COMPOSE_CONSTRAINT_PX.toInt()),
        )
      RcDimensionType.FILL,
      RcDimensionType.FILL_PARENT_MAX_HEIGHT ->
        if (hasBoundedHeight)
          fixHeight((maxHeight * state.fillFraction(height.value)).roundHalfUpToInt())
        else this
      else -> this
    }

  private fun Constraints.fixWidth(width: Int): Constraints {
    val w = constrainWidth(width.coerceAtLeast(0))
    return copy(minWidth = w, maxWidth = w)
  }

  private fun Constraints.fixHeight(height: Int): Constraints {
    val h = constrainHeight(height.coerceAtLeast(0))
    return copy(minHeight = h, maxHeight = h)
  }

  private fun androidx.compose.ui.graphics.drawscope.DrawScope.decorate(
    operation: ee.schimke.composeai.rcplayer.protocol.RcOperation,
    topLeft: Offset,
    size: Size,
  ) {
    // The components' own drawing, moved to where the flat layout placed the component.
    translate(topLeft.x, topLeft.y) {
      when (operation) {
        is RcBackgroundModifier -> drawRcBackground(operation, state, size)
        is RcBorderModifier -> drawRcBorder(operation, state, scope, size)
        else -> Unit
      }
    }
  }

  /** A plain text, sized to its lines as `fitToLines` sizes the component. */
  private fun text(spec: RcFlatTextSpec, constraints: Constraints): RcFlatMeasured {
    val result =
      textMeasurer
        .measure(
          spec.text,
          spec.style,
          spec.overflow,
          softWrap = true,
          maxLines = spec.maxLines,
          constraints =
            // The component's height limits too: a text clipped or ellipsised by a fixed height
            // is laid out within it, as `BasicText` lays it out.
            Constraints(
              minWidth = constraints.minWidth,
              maxWidth =
                if (constraints.hasBoundedWidth) constraints.maxWidth else Constraints.Infinity,
              minHeight = constraints.minHeight,
              maxHeight = constraints.maxHeight,
            ),
          layoutDirection = scope.layoutDirection,
          density = scope,
        )
        .counted()
    var width = constraints.constrainWidth(result.size.width)
    var shift = 0
    if (result.lineCount > 0 && !result.hasVisualOverflow) {
      var left = Float.MAX_VALUE
      var right = 0f
      for (line in 0 until result.lineCount) {
        left = minOf(left, result.getLineLeft(line))
        right = maxOf(right, result.getLineRight(line))
      }
      val span = ceil(right - left - LINE_EXTENT_EPSILON).toInt()
      val fitted = constraints.constrainWidth(span).coerceAtMost(result.size.width)
      if (fitted < result.size.width) shift = -left.roundHalfUpToInt()
      width = fitted
    }
    val height = constraints.constrainHeight(result.size.height)
    // `BasicText` clips a paragraph that overflows its box unless its overflow is visible.
    val clip = result.hasVisualOverflow && spec.overflow != TextOverflow.Visible
    return RcFlatMeasured(width, height) { x, y, out ->
      out.draws += {
        val origin = Offset(x.toFloat(), y.toFloat())
        if (clip) {
          clipRect(origin.x, origin.y, origin.x + width, origin.y + height) {
            drawText(result, topLeft = Offset((x + shift).toFloat(), y.toFloat()))
          }
        } else {
          drawText(result, topLeft = Offset((x + shift).toFloat(), y.toFloat()))
        }
      }
    }
  }

  /** [container]'s content, arranged as its row, column or box arranges it. */
  fun arrange(
    container: RcLayoutNode,
    items: List<RcFlat>,
    constraints: Constraints,
  ): RcFlatMeasured =
    when (container) {
      is RcLayoutNode.Row -> linear(container, items, constraints, horizontal = true)
      is RcLayoutNode.Column -> linear(container, items, constraints, horizontal = false)
      else -> box(container as RcLayoutNode.Box, items, constraints)
    }

  private fun box(
    node: RcLayoutNode.Box,
    items: List<RcFlat>,
    constraints: Constraints,
  ): RcFlatMeasured {
    val loose = constraints.copy(minWidth = 0, minHeight = 0)
    val children = items.mapNotNull { measure(it, loose) }
    val width = constraints.constrainWidth(children.maxOfOrNull { it.width } ?: 0)
    val height = constraints.constrainHeight(children.maxOfOrNull { it.height } ?: 0)
    val alignment =
      boxAlignment(node.operation.horizontalPositioning, node.operation.verticalPositioning)
    return RcFlatMeasured(width, height) { x, y, out ->
      children.forEach { child ->
        val offset =
          alignment.align(
            androidx.compose.ui.unit.IntSize(child.width, child.height),
            androidx.compose.ui.unit.IntSize(width, height),
            scope.layoutDirection,
          )
        child.place(x + offset.x, y + offset.y, out)
      }
    }
  }

  private fun linear(
    node: RcLayoutNode,
    allItems: List<RcFlat>,
    constraints: Constraints,
    horizontal: Boolean,
  ): RcFlatMeasured {
    // A gone child is not a child of the row at all: no weight, no gap (as on the per-component
    // path, where it emits no node).
    val items = allItems.filter {
      if (it is RcFlat.Hole) it.node.componentId in holes else it.node.flatVisibility(state) != 0
    }
    val (spacedBy, mainPositioning, crossPositioning) =
      if (node is RcLayoutNode.Row)
        Triple(
          node.operation.spacedBy,
          androidXRowMainPosition(node.operation.horizontalPositioning),
          node.operation.verticalPositioning,
        )
      else {
        node as RcLayoutNode.Column
        Triple(
          node.operation.spacedBy,
          androidXColumnMainPosition(node.operation.verticalPositioning),
          node.operation.horizontalPositioning,
        )
      }
    val spacing =
      with(scope) {
        val spacingDp = state.dpTypedDp(state.resolve(spacedBy), scope)
        (if (compositional) compositionalSpacing(mainPositioning, spacingDp) else spacingDp)
          .roundToPx()
      }
    fun weightOf(item: RcFlat): Float? {
      val node = item.node
      return if (horizontal)
        rcChildWeight(node.modifiers.width?.type, node.modifiers.width?.value, state)
      else rcChildWeight(node.modifiers.height?.type, node.modifiers.height?.value, state)
    }
    val maxMain = if (horizontal) constraints.maxWidth else constraints.maxHeight
    val maxCross = if (horizontal) constraints.maxHeight else constraints.maxWidth
    val bounded = maxMain != Constraints.Infinity
    val weights = items.map(::weightOf)
    val weighted = weights.any { it != null }
    // A weighted row measures its children without the gaps and adds them as it places them, as
    // `RcHorizontalArrangement` does; a column reserves them, as `RcVerticalArrangement` does.
    val gap = if (weighted && horizontal && !compositional) 0 else spacing
    val measured = arrayOfNulls<RcFlatMeasured>(items.size)
    var used = 0
    var count = 0
    items.forEachIndexed { index, item ->
      if (weights[index] != null) return@forEachIndexed
      // The gaps before this child are taken too, as the row's arrangement spacing is.
      val remaining =
        if (bounded) (maxMain - used - gap * count).coerceAtLeast(0) else Constraints.Infinity
      val child =
        measure(
          item,
          if (horizontal) Constraints(0, remaining, 0, maxCross)
          else Constraints(0, maxCross, 0, remaining),
        ) ?: return@forEachIndexed
      measured[index] = child
      used += if (horizontal) child.width else child.height
      count++
    }
    val weightedCount = weights.count { it != null }
    if (weighted) {
      val totalWeight = weights.sumOf { (it ?: 0f).toDouble() }.toFloat()
      // As Compose's rows and columns: weights share the maximum when it is bounded, and the
      // minimum (often nothing) when it is not; a weighted child is measured either way.
      val target =
        if (bounded) maxMain else if (horizontal) constraints.minWidth else constraints.minHeight
      val free =
        (target - used - gap * (count + weightedCount - 1).coerceAtLeast(0)).coerceAtLeast(0)
      // As Compose's rows and columns: each share rounded, and the remainder those roundings leave
      // handed out a pixel at a time, so the shares add up to exactly the free space.
      val unit = if (totalWeight > 0f) free / totalWeight else 0f
      var remainder =
        free - weights.sumOf { weight -> weight?.let { (unit * it).roundHalfUpToInt() } ?: 0 }
      items.forEachIndexed { index, item ->
        val weight = weights[index] ?: return@forEachIndexed
        val step = remainder.sign
        remainder -= step
        val share = ((unit * weight).roundHalfUpToInt() + step).coerceAtLeast(0)
        val child =
          measure(
            item,
            if (horizontal) Constraints(share, share, 0, maxCross)
            else Constraints(0, maxCross, share, share),
          ) ?: return@forEachIndexed
        measured[index] = child
        used += if (horizontal) child.width else child.height
        count++
      }
    }
    val children = measured.filterNotNull()
    val content = used + gap * (children.size - 1).coerceAtLeast(0)
    val minMain = if (horizontal) constraints.minWidth else constraints.minHeight
    val main =
      if (weighted && bounded && !compositional) maxMain
      else maxOf(content, minMain).coerceAtMost(maxMain)
    val cross =
      (children.maxOfOrNull { if (horizontal) it.height else it.width } ?: 0).let {
        if (horizontal) constraints.constrainHeight(it) else constraints.constrainWidth(it)
      }
    val sizes =
      IntArray(children.size) { if (horizontal) children[it].width else children[it].height }
    val positions = IntArray(children.size)
    // A row runs from the end in right-to-left layout, as `RcHorizontalArrangement` arranges it.
    val reverse =
      horizontal && scope.layoutDirection == androidx.compose.ui.unit.LayoutDirection.Rtl
    if (compositional) {
      arrangeCompositional(main, sizes, mainPositioning, spacing, reverse, positions)
    } else {
      arrangeLinear(main, sizes, mainPositioning, spacing, reverse, positions)
    }
    val width = if (horizontal) main else cross
    val height = if (horizontal) cross else main
    return RcFlatMeasured(width, height) { x, y, out ->
      children.forEachIndexed { index, child ->
        val crossOffset =
          if (horizontal) rowAlignment(crossPositioning).align(child.height, cross)
          else columnAlignment(crossPositioning).align(child.width, cross, scope.layoutDirection)
        if (horizontal) child.place(x + positions[index], y + crossOffset, out)
        else child.place(x + crossOffset, y + positions[index], out)
      }
    }
  }
}

private fun RcLayoutNode.flatCanvasOperations(): List<RcLinkedNode>? =
  when (this) {
    is RcLayoutNode.Row -> canvasOperations
    is RcLayoutNode.Column -> canvasOperations
    is RcLayoutNode.Box -> canvasOperations
    else -> null
  }

/**
 * A component's `RcBackgroundModifier`, drawn over [size]: the component's and the flat layout's.
 */
internal fun androidx.compose.ui.graphics.drawscope.DrawScope.drawRcBackground(
  operation: RcBackgroundModifier,
  state: RcPlayerState,
  size: Size,
) {
  val color =
    if (operation.usesColorId) {
      Color(state.color(operation.colorId))
    } else {
      Color(
        red = state.resolve(operation.red),
        green = state.resolve(operation.green),
        blue = state.resolve(operation.blue),
        alpha = state.resolve(operation.alpha),
      )
    }
  when (operation.shapeType) {
    RcBackgroundModifier.SHAPE_RECTANGLE -> drawRect(color, size = size)
    RcBackgroundModifier.SHAPE_CIRCLE ->
      drawCircle(color, radius = minOf(size.width, size.height) / 2f, center = size.center)
  }
}

/** A component's `RcBorderModifier`, drawn over [size]: the component's and the flat layout's. */
internal fun androidx.compose.ui.graphics.drawscope.DrawScope.drawRcBorder(
  operation: RcBorderModifier,
  state: RcPlayerState,
  localDensity: Density,
  size: Size,
) {
  val color =
    if (operation.usesColorId) {
      Color(state.color(operation.colorId))
    } else {
      Color(
        red = state.resolve(operation.red),
        green = state.resolve(operation.green),
        blue = state.resolve(operation.blue),
        alpha = state.resolve(operation.alpha),
      )
    }
  val borderWidth = state.borderWidthPixels(operation.borderWidth, localDensity).coerceAtLeast(0f)
  val corner =
    state.dpTypedPixels(state.resolve(operation.roundedCorner), localDensity).coerceAtLeast(0f)
  val halfSize = minOf(size.width, size.height) / 2f
  if (operation.wireVersion != 0 && borderWidth >= halfSize) {
    when (operation.shapeType) {
      RcBackgroundModifier.SHAPE_RECTANGLE -> drawRect(color, size = size)
      RcBackgroundModifier.SHAPE_CIRCLE ->
        drawCircle(color, radius = halfSize, center = size.center)
      else -> drawRoundRect(color, size = size, cornerRadius = CornerRadius(corner))
    }
  } else {
    val inset = if (operation.wireVersion == 0) 0f else borderWidth / 2f
    val stroke = Stroke(width = borderWidth)
    when (operation.shapeType) {
      RcBackgroundModifier.SHAPE_RECTANGLE ->
        drawRect(
          color,
          topLeft = Offset(inset, inset),
          size = Size(size.width - inset * 2f, size.height - inset * 2f),
          style = stroke,
        )
      RcBackgroundModifier.SHAPE_CIRCLE ->
        drawCircle(
          color,
          radius = (halfSize - inset).coerceAtLeast(0f),
          center = size.center,
          style = stroke,
        )
      else ->
        drawRoundRect(
          color,
          topLeft = Offset(inset, inset),
          size = Size(size.width - inset * 2f, size.height - inset * 2f),
          cornerRadius = CornerRadius((corner - inset).coerceAtLeast(0f)),
          style = stroke,
        )
    }
  }
}

/**
 * Whether the flat layout can arrange [container]'s children as the container's own composable
 * does. Not a row whose children align by an anchor or baseline (`alignBy`), which the flat layout
 * does not implement; and not a box where a composed child comes before a plain one, since the flat
 * layout draws everything plain behind the composed children and a box's children overlap.
 */
private fun rcFlattens(
  container: RcLayoutNode,
  plain: Set<Int>,
  asGroup: Boolean = false,
  decided: RcFlatDecisions = RcFlatDecisions(),
): Boolean {
  if (!asGroup) return rcFlattensDecided(container, plain, asGroup = false, decided)
  return decided.flattens.getOrPut(container.componentId) {
    rcFlattensDecided(container, plain, asGroup = true, decided)
  }
}

/**
 * What one walk over a tree has decided, by component id: whether each group flattens as a group,
 * and whether anything below it is composed. A group asks both about everything below it, and so
 * does each group below it: without these, nested groups repeated the walk at every level, doubling
 * the work per level.
 */
private class RcFlatDecisions {
  val flattens = HashMap<Int, Boolean>()
  val composedBelow = HashMap<Int, Boolean>()
}

private fun rcFlattensDecided(
  container: RcLayoutNode,
  plain: Set<Int>,
  asGroup: Boolean,
  decided: RcFlatDecisions,
): Boolean {
  // A clickable's tap target is a rectangle at the box its click is written at, inside any clip
  // before that: a rounded clip there makes the component a real layer clip, which clips its taps,
  // so the clickable stays a component.
  if (asGroup && container.modifiers.clicks.isNotEmpty() && container.clipsBeforeClick()) {
    return false
  }
  val children = container.flatContainerChildren() ?: return true
  // A clickable merges the semantics of what it holds, and a composed child is no descendant of its
  // tap target: one holding a composed child stays a component, whose clickable merges its texts.
  //
  // Likewise a group with a rounded clip around a clickable: its clip would cut that tap target
  // too, and only a component's layer clip clips taps.
  if (
    asGroup &&
      ((container.modifiers.clicks.isNotEmpty() &&
        rcHasComposedDescendant(children, plain, decided)) ||
        (container.modifiers.ordered.any { it is RcRoundedClipRectModifier } &&
          rcHasClickableDescendant(children)))
  ) {
    return false
  }
  // A group's rounded clip is drawn by the flat layout, which clips what it draws but not a
  // composed
  // child placed inside it. Such a group stays a component, whose clip is a real layer clip. (The
  // flattened container's own clip is one already: its modifiers are applied as a component's.)
  //
  // Likewise a group with a visibility: the flat layout hides what it draws, not a composed child.
  if (
    asGroup &&
      (container.modifiers.visibility != null ||
        container.modifiers.ordered.any { it is RcRoundedClipRectModifier }) &&
      rcHasComposedDescendant(children, plain, decided)
  ) {
    return false
  }
  // The flat layout aligns no `alignBy` child: a measure version 5 column honours it too.
  if (
    (container is RcLayoutNode.Row || container is RcLayoutNode.Column) &&
      children.any { it.modifiers.alignBy != null }
  ) {
    return false
  }
  if (container is RcLayoutNode.Box) {
    fun inline(nodes: List<RcLayoutNode>): List<RcLayoutNode> = nodes.flatMap {
      if (it is RcLayoutNode.Content && it.componentId in plain) inline(it.children) else listOf(it)
    }
    var composedSeen = false
    for (child in inline(children)) {
      // A plain group the flat layout leaves a component (see above) is composed too.
      val composed =
        child.componentId !in plain || !rcFlattens(child, plain, asGroup = true, decided)
      if (composed) composedSeen = true else if (composedSeen) return false
    }
  }
  return true
}

/** Whether a rounded clip comes before this component's click. */
private fun RcLayoutNode.clipsBeforeClick(): Boolean {
  val handler = modifiers.pressHandlerPosition ?: return false
  return modifiers.ordered.take(handler).any { it is RcRoundedClipRectModifier }
}

/** Whether any of [children], or anything below them, has a click. */
private fun rcHasClickableDescendant(children: List<RcLayoutNode>): Boolean =
  children.any { child ->
    child.modifiers.clicks.isNotEmpty() ||
      rcHasClickableDescendant(
        (if (child is RcLayoutNode.Content) child.children else child.flatContainerChildren())
          .orEmpty(),
      )
  }

/**
 * Whether any of [children], or anything plain below them, is composed rather than flattened: not
 * plain, or a plain group the flat layout leaves a component ([rcFlattens], as [rcFlatChildren]
 * decides it), such as a clickable a rounded clip cuts.
 */
private fun rcHasComposedDescendant(
  children: List<RcLayoutNode>,
  plain: Set<Int>,
  decided: RcFlatDecisions,
): Boolean = children.any { child ->
  child.componentId !in plain ||
    !rcFlattens(child, plain, asGroup = true, decided) ||
    decided.composedBelow.getOrPut(child.componentId) {
      rcHasComposedDescendant(
        (if (child is RcLayoutNode.Content) child.children else child.flatContainerChildren())
          .orEmpty(),
        plain,
        decided,
      )
    }
}

/**
 * The key a child is composed under, by component id: [RcPreparedDocument.stableKey] of the
 * document being played, so a stream's edit that renumbers a component keeps its composition.
 */
internal val LocalRcStableKeys = staticCompositionLocalOf<(Int) -> Long> { { it.toLong() } }

@Composable
@ReadOnlyComposable
private fun rcStableKey(componentId: Int): Long = LocalRcStableKeys.current(componentId)

/**
 * Counts this text layout into the frame's [RcFrameStats], when something listens. A cache hit in
 * `TextMeasurer` is a copy of the cached result around the same paragraph, so the paragraph is what
 * tells a hit from a fresh layout.
 */
private fun TextLayoutResult.counted(): TextLayoutResult {
  val stats = RcFrameStats.current
  if (stats != null) stats.textMeasured(multiParagraph)
  return this
}

/** The operations [RcFrameStats.drawCommands] counts: each issues canvas drawing calls. */
private val DRAW_COMMAND_OPCODES: Set<Int> =
  setOf(
    RcOpcodes.DRAW_RECT,
    RcOpcodes.DRAW_TEXT_RUN,
    RcOpcodes.DRAW_BITMAP,
    RcOpcodes.DRAW_BITMAP_FONT_TEXT_RUN,
    RcOpcodes.DRAW_BITMAP_FONT_TEXT_RUN_ON_PATH,
    RcOpcodes.DRAW_CIRCLE,
    RcOpcodes.DRAW_BITMAP_INT,
    RcOpcodes.DRAW_LINE,
    RcOpcodes.DRAW_ROUND_RECT,
    RcOpcodes.DRAW_SECTOR,
    RcOpcodes.DRAW_TEXT_ON_PATH,
    RcOpcodes.DRAW_OVAL,
    RcOpcodes.DRAW_TEXT_ON_CIRCLE,
    RcOpcodes.DRAW_MESH_2D,
    RcOpcodes.DRAW_PATH,
    RcOpcodes.DRAW_TWEEN_PATH,
    RcOpcodes.DRAW_TEXT_ANCHOR,
    RcOpcodes.DRAW_BITMAP_SCALED,
    RcOpcodes.DRAW_BITMAP_TEXT_ANCHORED,
    RcOpcodes.DRAW_ARC,
  )

/**
 * One [RcPlayerEffect.WakeIn] the player will honour. Compared by identity, so a draw that asks
 * again for the same interval is a new request even if the loop never saw the one before end.
 */
private class RcWakeRequest(val deadline: ComparableTimeMark)

/**
 * A monotonic clock for relative waits, driven by the coroutine scheduler in virtual-time tests.
 */
internal interface RcWakeClockProvider {
  val wakeClock: TimeSource.WithComparableMarks
}
