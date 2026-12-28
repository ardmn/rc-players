import Foundation

/// Well-known property keys for `PropertyBundleModifierOperation` (95) /
/// `PropertyBundleLookupOperation` (96) (`PropertyKeys` in AndroidX alpha26).
public enum NativeSwiftPropertyKey {
  public static let focused = 1
  public static let pressed = 2
  public static let canFocus = 34
  public static let focusNextID = 35
  public static let focusPreviousID = 36
  public static let focusLeftID = 37
  public static let focusRightID = 38
  public static let focusUpID = 39
  public static let focusDownID = 40

  /// `Limits.MAX_PROPERTY_BUNDLE_ENTRIES` in AndroidX alpha26.
  public static let maxEntries = 256
  /// `PropertyBundleLookupOperation.SELF_COMPONENT_ID` in AndroidX alpha26.
  public static let selfComponentID = -1
  /// Wire format version for both property bundle operations.
  public static let wireVersion = 0
}

/// Native names for the image scale values defined by AndroidX `ImageScaling`.
/// Keep every wire value here so native hosts do not grow independent magic-number mappings.
public enum NativeSwiftImageScaleType {
  public static let none = 0
  public static let inside = 1
  public static let fitWidth = 2
  public static let fitHeight = 3
  public static let fit = 4
  public static let crop = 5
  public static let fillBounds = 6
  public static let fixed = 7
}

/// The text transform values defined by AndroidX `TextTransform`.
public enum NativeSwiftTextTransformOperation {
  public static let identity = 0
  public static let lowercase = 1
  public static let uppercase = 2
  public static let trim = 3
  public static let capitalizeWords = 4
  public static let capitalizeFirst = 5
}

public enum NativeSwiftWireOpcode {
  public static let drawText = 43
  public static let drawTextOnPath = 53
  public static let drawTextOnCircle = 57
  public static let drawTextAnchored = 133
  public static let conditionalOperations = 178
  public static let drawBitmap = 44
  public static let textFromFloat = 135
  public static let textMerge = 136
  public static let drawBitmapScaled = 149
  public static let textLookup = 151
  public static let textLookupInt = 153
  public static let textTransform = 199
  public static let matrixConstant = 186
  public static let matrixExpression = 187
  public static let matrixVectorMath = 188

  // Every other opcode in AndroidX's `Operations` registry, from the authoritative wire
  // implementation (`rc-player-protocol`'s `rc-operations.manifest`). Named here so a decoder,
  // census or probe never has to spell one as a literal; the core does not execute them all.
  public static let header = 0
  public static let componentStart = 2
  public static let animationSpec = 14
  public static let modifierWidth = 16
  public static let clipPath = 38
  public static let clipRect = 39
  public static let paintValues = 40
  public static let drawRect = 42
  public static let dataShader = 45
  public static let drawCircle = 46
  public static let drawLine = 47
  public static let drawBitmapFontTextRun = 48
  public static let drawBitmapFontTextRunOnPath = 49
  public static let drawRoundRect = 51
  public static let drawSector = 52
  public static let modifierRoundedClipRect = 54
  public static let modifierBackground = 55
  public static let drawOval = 56
  public static let modifierPadding = 58
  public static let modifierClick = 59
  public static let layoutTextInput = 60
  public static let theme = 63
  public static let clickArea = 64
  public static let rootContentBehavior = 65
  public static let drawBitmapInt = 66
  public static let modifierHeight = 67
  public static let dataFloat = 80
  public static let animatedFloat = 81
  public static let modifierMultiClick = 83
  public static let layoutCustom = 93
  public static let modifierPropertyBundle = 95
  public static let propertyBundleLookup = 96
  public static let modifierEventHandler = 100
  public static let dataBitmap = 101
  public static let dataText = 102
  public static let rootContentDescription = 103
  public static let addMesh2D = 104
  public static let drawMesh2D = 105
  public static let matrixFromMesh2D = 106
  public static let modifierBorder = 107
  public static let modifierClipRect = 108
  /// Legacy pre-alpha24 EVENT_ACTION opcode (superseded by `modifierEventHandler = 100` in alpha24).
  public static let eventAction = 110
  public static let layoutRcDoc = 121
  public static let mapRcDocVariables = 122
  public static let dataPath = 123
  public static let drawPath = 124
  public static let drawTweenPath = 125
  public static let matrixScale = 126
  public static let matrixTranslate = 127
  public static let matrixSkew = 128
  public static let matrixRotate = 129
  public static let matrixSave = 130
  public static let matrixRestore = 131
  public static let colorExpressions = 134
  public static let namedVariable = 137
  public static let colorConstant = 138
  public static let drawContent = 139
  public static let dataInt = 140
  public static let playSound = 141
  public static let referencedOperations = 142
  public static let dataBoolean = 143
  public static let integerExpression = 144
  public static let idMap = 145
  public static let idList = 146
  public static let floatList = 147
  public static let dataLong = 148
  public static let componentValue = 150
  public static let drawArc = 152
  public static let dataMapLookup = 154
  public static let textMeasure = 155
  public static let textLength = 156
  public static let touchExpression = 157
  public static let pathTween = 158
  public static let pathCreate = 159
  public static let pathAdd = 160
  public static let particleDefine = 161
  public static let particleProcess = 162
  public static let particleLoop = 163
  public static let impulseStart = 164
  public static let impulseProcess = 165
  public static let functionCall = 166
  public static let dataBitmapFont = 167
  public static let functionDefine = 168
  public static let dataSound = 169
  public static let attributeText = 170
  public static let attributeImage = 171
  public static let attributeTime = 172
  public static let canvasOperations = 173
  public static let modifierDrawContent = 174
  public static let pathCombine = 175
  public static let layoutFitBox = 176
  public static let hapticFeedback = 177
  public static let debugMessage = 179
  public static let attributeColor = 180
  public static let matrixFromPath = 181
  public static let textSubtext = 182
  public static let bitmapTextMeasure = 183
  public static let drawBitmapTextAnchored = 184
  public static let rem = 185
  public static let dataFont = 189
  public static let drawToBitmap = 190
  public static let wakeIn = 191
  public static let idLookup = 192
  public static let pathExpression = 193
  public static let particleCompare = 194
  public static let colorTheme = 196
  public static let dynamicFloatList = 197
  public static let updateDynamicFloatList = 198
  public static let layoutRoot = 200
  public static let layoutContent = 201
  public static let layoutBox = 202
  public static let layoutRow = 203
  public static let layoutColumn = 204
  public static let layoutCanvas = 205
  public static let soundExpression = 206
  public static let layoutCanvasContent = 207
  public static let layoutText = 208
  public static let hostAction = 209
  public static let hostNamedAction = 210
  public static let modifierVisibility = 211
  public static let valueIntegerChangeAction = 212
  public static let valueStringChangeAction = 213
  public static let containerEnd = 214
  public static let loopStart = 215
  public static let hostMetadataAction = 216
  public static let layoutState = 217
  public static let valueIntegerExpressionChangeAction = 218
  public static let modifierTouchDown = 219
  public static let modifierTouchUp = 220
  public static let modifierOffset = 221
  public static let valueFloatChangeAction = 222
  public static let modifierZindex = 223
  public static let modifierGraphicsLayer = 224
  public static let modifierTouchCancel = 225
  public static let modifierScroll = 226
  public static let valueFloatExpressionChangeAction = 227
  public static let modifierMarquee = 228
  public static let modifierRipple = 229
  public static let layoutCollapsibleRow = 230
  public static let modifierWidthIn = 231
  public static let modifierHeightIn = 232
  public static let layoutCollapsibleColumn = 233
  public static let layoutImage = 234
  public static let modifierCollapsiblePriority = 235
  public static let runAction = 236
  public static let modifierAlignBy = 237
  public static let layoutCompute = 238
  public static let coreText = 239
  public static let layoutFlow = 240
  public static let skip = 241
  public static let textStyle = 242
  public static let modifierDimensionConstraints = 243
  public static let macroForEach = 244
  public static let includeReferencedOperations = 245
  public static let macroDefine = 246
  public static let macroCall = 247
  public static let macroArgument = 248
  public static let macroBlock = 249
  public static let accessibilitySemantics = 250
  public static let loadBitmap = 4
  public static let matrixSet = 132
  public static let update = 195
  public static let extensionRangeReserved4 = 251
  public static let extensionRangeReserved3 = 252
  public static let extensionRangeReserved2 = 253
  public static let extensionRangeReserved1 = 254
  public static let extendedOpcode = 255
}

/// `EVENT_ACTION`'s wire values: its one payload version, and its common flags -- every value
/// AndroidX's `EventActionOperation.CommonFlagsUtil` defines. A set flag leaves its field out.
enum NativeSwiftEventActionWire {
  static let version = 0
  static let flagNone = 0
  /// No condition follows; the handler always runs.
  static let flagUnconditional = 1
  /// No data ids follow; the event's data is not written anywhere.
  static let flagNoData = 2
}

/// `SKIP`'s condition types: every value AndroidX's `Skip` defines (the vendored
/// `third_party/remote-compose-player` `Skip.ts`). Any other condition never skips.
enum NativeSwiftSkipCondition {
  static let apiLessThan = 1
  static let apiGreaterThan = 2
  static let apiEqualTo = 3
  static let apiNotEqualTo = 4
  static let profileIncludes = 5
  static let profileExcludes = 6

  /// The library API level a `SKIP` condition is compared against: AndroidX's
  /// `CoreDocument.DOCUMENT_API_LEVEL`, which `SystemInfo` hands `Skip` by default. The CMP and
  /// GPUI decoders compare against the same level.
  static let libraryAPILevel = 8
  /// The profile bits a `SKIP` condition is compared against: `Skip.ts`'s default `sProfile`.
  static let profile = 0
}

/// `ATTRIBUTE_TIME`'s type field: every value AndroidX's `TimeAttribute` defines. 13 is unassigned.
public enum NativeSwiftTimeAttributeType {
  public static let fromNowSeconds = 0
  public static let fromNowMinutes = 1
  public static let fromNowHours = 2
  public static let fromArgumentSeconds = 3
  public static let fromArgumentMinutes = 4
  public static let fromArgumentHours = 5
  public static let second = 6
  public static let minute = 7
  public static let hour = 8
  public static let dayOfMonth = 9
  public static let monthValue = 10
  public static let dayOfWeek = 11
  public static let year = 12
  public static let fromLoadSeconds = 14
  public static let dayOfYear = 15
}

/// The DrawTextRun `end` value AndroidX reads as "to the end of the text".
let nativeSwiftDrawTextRunEndOfText = -1

/// `RcDimensionType`: the width/height modifier types, as AndroidX writes them. Shared by the core
/// and both native renderers so none of them infers the wire meaning from a literal.
/// `AlignByModifierOperation`'s reserved line ids: a line NaN-encoding one of these names a text
/// baseline rather than a position.
public enum NativeSwiftAlignByLine {
  public static let firstBaseline = 1
  public static let lastBaseline = 2
}

/// AndroidX `LayoutManager`'s measure versions, the values of the header's
/// `FEATURE_MEASURE_VERSION` (17). `CoreDocument` defaults to `DEFAULT_MEASURE_TYPE`, the
/// compositional measure, when a document does not declare one.
public enum NativeSwiftMeasureVersion {
  public static let legacy = 0
  public static let baseModern = 1
  public static let insetWrap = 2
  public static let inlineExpression = 3
  public static let enforceConstraints = 4
  public static let compositional = 5

  /// Whether `version` names one of the versions above.
  public static func isKnown(_ version: Int) -> Bool {
    (legacy...compositional).contains(version)
  }
}

public enum NativeSwiftDimensionType {
  public static let exact = 0
  public static let fill = 1
  public static let wrap = 2
  public static let weight = 3
  public static let intrinsicMin = 4
  public static let intrinsicMax = 5
  public static let exactDp = 6
  public static let fillParentMaxWidth = 7
  public static let fillParentMaxHeight = 8

  /// The types whose value is a fill fraction.
  public static func isFill(_ type: Int) -> Bool {
    type == fill || type == fillParentMaxWidth || type == fillParentMaxHeight
  }

  /// The types whose value is the size itself.
  public static func isExact(_ type: Int) -> Bool { type == exact || type == exactDp }
}

/// The LOOM id tiers, from AndroidX `RemapContext` (the vendored
/// `third_party/remote-compose-player` `Utils.ts` `isSystemGlobal` / `isMacroLocal`). System
/// globals keep their meaning inside a macro; macro-local ids are always made unique per expansion.
enum NativeSwiftLoomID {
  static let lastSystemGlobal = 41
  static let firstMacroLocal = 0x4000
  static let lastMacroLocal = 0x4fff
}

/// AndroidX `NanMap`'s id regions: bits 20-22 of a NaN-encoded id say what the id names
/// (`ID_REGION_MASK`, `TYPE_SYSTEM` ... `TYPE_OPERATION` shifted into place). An array id stays an
/// id on the expression stack, where the array operators (`A_DEREF`, `A_LEN`, ...) read it; every
/// other region is a value.
enum NativeSwiftIDRegion {
  static let mask = 0x70_0000
  static let system = 0x00_0000
  static let variable = 0x10_0000
  static let array = 0x20_0000
  static let operation = 0x30_0000
}

/// AndroidX `LayoutComputeOperation`'s `type`: which half of the bounds a computation writes back.
/// Any other value is kept as read and never applied, since the reference only ever applies
/// computations of these two types.
public enum NativeSwiftLayoutComputeType {
  /// `TYPE_MEASURE`: the width and height, bounds 2 and 3.
  public static let measure = 0
  /// `TYPE_POSITION`: the x and y, bounds 0 and 1.
  public static let position = 1
}

/// The six slots of a `LayoutComputeOperation`'s bounds array, in the order the reference writes
/// them before the computation runs.
public enum NativeSwiftLayoutComputeBound {
  public static let x = 0
  public static let y = 1
  public static let width = 2
  public static let height = 3
  public static let parentWidth = 4
  public static let parentHeight = 5
  public static let count = 6
}

/// Opcode groups that share one fixed payload shape inside a LOOM macro body. The capture walk and
/// the parameter-remapping walk both switch on them, so each group is spelled once here.
struct NativeSwiftOpcodeGroup {
  let opcodes: Set<Int>

  init(_ opcodes: Set<Int>) { self.opcodes = opcodes }

  static func ~= (group: NativeSwiftOpcodeGroup, opcode: Int) -> Bool {
    group.opcodes.contains(opcode)
  }

  /// Draws whose payload is four float words: clip rectangle, rectangle, line, oval.
  static let fourWordDraws = NativeSwiftOpcodeGroup([
    NativeSwiftWireOpcode.clipRect, NativeSwiftWireOpcode.drawRect,
    NativeSwiftWireOpcode.drawLine, NativeSwiftWireOpcode.drawOval,
  ])
  /// Draws whose payload is six float words: rounded rectangle, sector, arc.
  static let sixWordDraws = NativeSwiftOpcodeGroup([
    NativeSwiftWireOpcode.drawRoundRect, NativeSwiftWireOpcode.drawSector,
    NativeSwiftWireOpcode.drawArc,
  ])
  /// The payload-free matrix stack operations.
  static let matrixStack = NativeSwiftOpcodeGroup([
    NativeSwiftWireOpcode.matrixSave, NativeSwiftWireOpcode.matrixRestore,
  ])
}

/// The kind of a decoded draw command (`ParsedDrawCommand.kind`, `NativeSwiftDrawCommandSnapshot.kind`).
/// These are the core's own command kinds, not wire opcodes: every kind the core emits is listed,
/// and the renderers switch on these names. 9 is unassigned. Kinds below `rect` change matrix, clip
/// or save/restore state; `rect` and above draw.
public enum NativeSwiftDrawKind {
  public static let matrixSave = 0
  public static let matrixRestore = 1
  public static let matrixTranslate = 2
  public static let matrixScale = 3
  public static let matrixRotate = 4
  public static let matrixSkew = 5
  public static let clipRect = 6
  public static let clipPath = 7
  /// `MATRIX_FROM_PATH`: an affine matrix to concatenate, already measured off its path. Its six
  /// values are in `CGAffineTransform` order, `[a, b, c, d, tx, ty]`, mapping `(x, y)` to
  /// `(a·x + c·y + tx, b·x + d·y + ty)`.
  public static let matrixFromPath = 8
  public static let rect = 10
  public static let oval = 11
  public static let circle = 12
  public static let line = 13
  public static let roundRect = 14
  public static let arc = 15
  public static let sector = 16
  public static let text = 17
  public static let path = 18
  public static let bitmap = 19
  public static let textOnPath = 20
  public static let textOnCircle = 21
  /// `DrawToBitmap`: later draws of this node go to the offscreen bitmap its
  /// `offscreenTarget` names, or back to the node's own canvas when that target's id is 0.
  public static let drawToBitmap = 22
  /// `DRAW_TWEEN_PATH`: drawn exactly as `path` is. The interpolation and trim are already applied
  /// to the command's path elements; the kind only keeps the operation's name distinct.
  public static let tweenPath = 23
  /// `DrawContent` where it draws a component: inside a custom visibility function, the animating
  /// component, clipped to its bounds in a layer at the paint's alpha; inside a component offscreen
  /// target, the target's component at the target's origin. Its `alpha` is the paint's.
  public static let drawContent = 24
}

/// `DrawToBitmap`'s `mode` flags, from AndroidX `DrawToBitmap`. `MODE_NO_INITIALIZE` is the only
/// flag the reference defines; without it the target is erased to the operation's colour each
/// time drawing is redirected into it (`AndroidPaintContext.drawToBitmap`'s `eraseColor`).
public enum NativeSwiftDrawToBitmapMode {
  public static let noInitialize = 1
  /// `MODE_COMPONENT_ID` (remote-core 1.0.0-alpha22): the colour word is not a colour but the
  /// component the target captures — a literal id, or an integer or float variable holding one —
  /// and the target is erased to transparent. A `DrawContent` drawn into the target draws that
  /// component at the target's origin.
  public static let componentID = 2
}

/// How a paint operation's path or bitmap id word is read, from AndroidX `PaintOperation`
/// (`VALUE_MASK`, `PTR_DEREFERENCE`) and its `getId`: the low sixteen bits are the id, and the
/// dereference bit makes those bits an integer variable whose value, read when the operation
/// paints, is the id.
public enum NativeSwiftPaintOperationID {
  public static let valueMask = 0xffff
  public static let pointerDereference = 1 << 30
}

/// How `DrawToBitmap`'s bitmap-id word is read: as every `NativeSwiftPaintOperationID` is.
public enum NativeSwiftDrawToBitmapID {
  /// The id that returns drawing to the main canvas rather than naming a bitmap.
  public static let mainCanvas = 0
  public static let valueMask = NativeSwiftPaintOperationID.valueMask
  public static let pointerDereference = NativeSwiftPaintOperationID.pointerDereference
}

/// AndroidX `PathExpression`'s flag bits: every value it defines. The two interpolation bits are
/// read together, as `flags & interpolationMask`, and a value that is neither `monotonic` nor
/// `linear` draws the default `spline`, as AndroidX's `PathGenerator` does.
enum NativeSwiftPathExpressionFlag {
  /// The last point joins back to the first, and the path is closed.
  static let loop = 1
  static let monotonic = 2
  static let linear = 4
  /// The X expression is a radius over the angle, around the centre the Y words give.
  static let polar = 8
  static let spline = 0
  static let interpolationMask = monotonic | linear
  /// The path's winding, in the high byte.
  static let windingMask = 0x0300_0000
  static let windingShift = 24
}

/// AndroidX `MatrixFromPath`'s flag bits, which it notes must match `SkPathMeasure`'s
/// `MatrixFlags`: every value it defines.
enum NativeSwiftMatrixFromPathFlag {
  /// Translate to the point at the distance along the path.
  static let position = 1
  /// Rotate onto the path's tangent at that point.
  static let tangent = 2
}

/// The former name of `NativeSwiftPathCommand`, which carries the same values.
@available(*, deprecated, renamed: "NativeSwiftPathCommand")
public typealias NativeSwiftPathVerb = NativeSwiftPathCommand

/// AndroidX `AnimatedFloatExpression` operators, as offsets from its NaN-boxed operator base.
/// 68 and 69 are unassigned.
enum NativeSwiftFloatOperator {
  static let add = 1
  static let sub = 2
  static let mul = 3
  static let div = 4
  static let mod = 5
  static let min = 6
  static let max = 7
  static let pow = 8
  static let sqrt = 9
  static let abs = 10
  static let sign = 11
  static let copySign = 12
  static let exp = 13
  static let floor = 14
  static let log = 15
  static let ln = 16
  static let round = 17
  static let sin = 18
  static let cos = 19
  static let tan = 20
  static let asin = 21
  static let acos = 22
  static let atan = 23
  static let atan2 = 24
  static let mad = 25
  static let ifElse = 26
  static let clamp = 27
  static let cbrt = 28
  static let deg = 29
  static let rad = 30
  static let ceil = 31
  static let arrayDeref = 32
  static let arrayMax = 33
  static let arrayMin = 34
  static let arraySum = 35
  static let arrayAverage = 36
  static let arrayLength = 37
  static let arraySpline = 38
  static let rand = 39
  static let randSeed = 40
  static let noiseFrom = 41
  static let randInRange = 42
  static let squareSum = 43
  static let step = 44
  static let square = 45
  static let dup = 46
  static let hypot = 47
  static let swap = 48
  static let lerp = 49
  static let smoothStep = 50
  static let log2 = 51
  static let inv = 52
  static let fract = 53
  static let pingPong = 54
  static let nop = 55
  static let storeR0 = 56
  static let storeR1 = 57
  static let storeR2 = 58
  static let storeR3 = 59
  static let loadR0 = 60
  static let loadR1 = 61
  static let loadR2 = 62
  static let loadR3 = 63
  /// Commands reserved for an operation's own use. `PARTICLE_COMPARE` reads a particle variable
  /// followed by `cmd1` as the first particle's value and by `cmd2` as the second's; nothing
  /// assigns `cmd3` or `cmd4` yet, and the evaluator itself runs none of the four.
  static let cmd1 = 64
  static let cmd2 = 65
  static let cmd3 = 66
  static let cmd4 = 67
  static let var1 = 70
  static let var2 = 71
  static let var3 = 72
  static let changeSign = 73
  static let cubic = 74
  static let arraySplineLoop = 75
  static let arraySumTill = 76
  static let arraySumXY = 77
  static let arraySumSquares = 78
  static let arrayLerp = 79
  /// The highest operator AndroidX assigns; payloads above it are references.
  static let last = arrayLerp
}

/// `RcIntegerExpression`'s operators, as offsets from `offset`.
enum NativeSwiftIntegerOperator {
  static let offset = 65_536
  static let add = 1
  static let sub = 2
  static let mul = 3
  static let div = 4
  static let mod = 5
  static let shl = 6
  static let shr = 7
  static let ushr = 8
  static let or = 9
  static let and = 10
  static let xor = 11
  static let copySign = 12
  static let min = 13
  static let max = 14
  static let neg = 15
  static let abs = 16
  static let incr = 17
  static let decr = 18
  static let not = 19
  static let sign = 20
  static let clamp = 21
  static let ifElse = 22
  static let mad = 23
  static let var1 = 24
  static let var2 = 25
  static let var3 = 26
}

/// AndroidX `MatrixOperations` operators, as offsets from its NaN-boxed operator base.
enum NativeSwiftMatrixOperator {
  static let identity = 1
  static let rotateX = 2
  static let rotateY = 3
  static let rotateZ = 4
  static let translateX = 5
  static let translateY = 6
  static let translateZ = 7
  static let translate2 = 8
  static let translate3 = 9
  static let scaleX = 10
  static let scaleY = 11
  static let scaleZ = 12
  static let scale2 = 13
  static let scale3 = 14
  static let mul = 15
  static let rotatePivotZ = 16
  static let rotateAxis = 17
  static let projection = 18
  /// The end of the range `MatrixOperations` reserves for operators (`LAST_OP`).
  static let last = 54
}

/// `MATRIX_VECTOR_MATH`'s types: the two the vendored `third_party/remote-compose-player`
/// `MatrixVectorMath.ts` applies -- 0 multiplies the vector by the matrix, and 1 evaluates it with
/// the perspective divide. The core refuses any other type.
enum NativeSwiftMatrixVectorMathType {
  static let multiply = 0
  static let perspective = 1
}

/// `RcHeader`'s modern property-map keys: the low 10 bits of a property tag. Every key AndroidX's
/// `Header` defines (the vendored `third_party/remote-compose-player` `Header.ts`); the core reads
/// only the size, density and density-behaviour keys and reads past the rest by their type.
enum NativeSwiftHeaderKey {
  static let documentWidth = 5
  static let documentHeight = 6
  static let densityAtGeneration = 7
  static let desiredFPS = 8
  static let contentDescription = 9
  static let source = 11
  static let dataUpdate = 12
  static let hostExceptionHandler = 13
  static let profiles = 14
  static let featurePaintMeasure = 15
  static let debug = 16
  static let featureMeasureVersion = 17
  static let featureTouchVersion = 18
  static let densityBehavior = 27
}

/// `BackgroundModifierOperation`'s `shapeType`: every value AndroidX defines. The native core draws
/// only the rectangle and reports a circle as unsupported.
enum NativeSwiftBackgroundShape {
  static let rectangle = 0
  static let circle = 1
}

/// Background and border modifier `flags` (`BackgroundModifierOperation`,
/// `BorderModifierOperation`): bit 1 says the colour is the id in the `colorId` word rather than
/// the four channel floats. AndroidX names no other bit.
enum NativeSwiftModifierColorFlag {
  static let colorID = 2
}

/// The magic a modern header ORs into the high half of its major-version word
/// (`Header.MAGIC_NUMBER`).
let nativeSwiftHeaderMagic = 0x048c_0000

/// The type field (`tag >> 10`) of a modern header property.
enum NativeSwiftHeaderValueType {
  static let int = 0
  static let float = 1
  static let long = 2
  static let string = 3
}

/// `RcHeader`'s density behaviours.
public enum NativeSwiftDensityBehavior {
  public static let legacy = 0
  public static let pixels = 1
  public static let dp = 2
}

/// `RcCustomProperty`'s data types.
public enum NativeSwiftCustomPropertyType {
  public static let intProperty = 0
  public static let floatProperty = 1
  public static let stringProperty = 2
  public static let floatReturn = 3
  public static let textReturn = 4
  public static let intReturn = 5
  public static let colorReturn = 6
  public static let colorIDProperty = 7
  public static let colorProperty = 8
  public static let intIDProperty = 9
}

/// `RcGraphicsLayerModifier`'s attribute ids: the low 10 bits of each attribute tag.
enum NativeSwiftGraphicsLayerAttribute {
  static let scaleX = 0
  static let scaleY = 1
  static let rotationX = 2
  static let rotationY = 3
  static let rotationZ = 4
  static let transformOriginX = 5
  static let transformOriginY = 6
  static let translationX = 7
  static let translationY = 8
  static let translationZ = 9
  static let shadowElevation = 10
  static let alpha = 11
  static let cameraDistance = 12
  static let compositingStrategy = 13
  static let spotShadowColor = 14
  static let ambientShadowColor = 15
  static let hasBlur = 16
  static let blurRadiusX = 17
  static let blurRadiusY = 18
  static let blurTileMode = 19
  static let shape = 20
  static let shapeRadius = 21
  static let attributeCount = 22
}

/// `GraphicsLayerModifierOperation.COMPOSITING_STRATEGY` values (`RemoteCompositingStrategy`).
public enum NativeSwiftCompositingStrategy {
  public static let auto = 0
  public static let offscreen = 1
  public static let modulateAlpha = 2
}

/// Wire text font style (`TextLayout.fontStyle`, `CoreText` style property 6).
/// AndroidX `remote-core` writes `RemoteFontStyle.Italic` as 1 (enum, not a Typeface bitmask).
public enum NativeSwiftFontStyle {
  public static let normal = 0
  public static let italic = 1
}

/// The value type of a graphics-layer attribute: bits 10-11 of its tag. Every type
/// `rc-player-protocol`'s `GraphicsLayerModifierCodec` accepts (AndroidX
/// `GraphicsLayerModifierOperation`); the core reads any other type as an int, as the vendored
/// `third_party/remote-compose-player` player does.
enum NativeSwiftGraphicsLayerValueType {
  static let int = 0
  static let float = 1
}

/// `MODIFIER_MULTI_CLICK`'s click types: every value AndroidX's `MultiClickModifier` defines
/// (`RcMultiClickType`, and the vendored `third_party/remote-compose-player` `MultiClickModifier`).
enum NativeSwiftMultiClickType {
  static let single = 0
  static let long = 1
  static let double = 2
}

/// `ACCESSIBILITY_SEMANTICS`' roles: every value AndroidX's `CoreSemantics` defines
/// (`RcAccessibilitySemantics.ROLE_*`).
enum NativeSwiftAccessibilityRole {
  static let button = 0
  static let checkbox = 1
  static let switchRole = 2
  static let radioButton = 3
  static let tab = 4
  static let image = 5
  static let dropdownList = 6
  static let picker = 7
  static let carousel = 8
  static let unknown = 9
  /// Not a wire value: what the core records for a role outside `button...unknown` (the catalog
  /// writes 255 for "no role"), and the unspecified role the native hosts fall back to.
  static let unspecified = -1
}

/// `ACCESSIBILITY_SEMANTICS`' merge modes: every value AndroidX's `CoreSemantics` defines
/// (`RcAccessibilitySemantics.MODE_*`).
enum NativeSwiftAccessibilityMode {
  static let set = 0
  static let clearAndSet = 1
  static let merge = 2
}

/// AndroidX `Component.Visibility`: the plain states, and the override bits that apply above 15.
public enum NativeSwiftVisibility {
  public static let gone = 0
  public static let visible = 1
  public static let invisible = 2
  public static let overrideGone = 16
  public static let overrideVisible = 32
  public static let overrideInvisible = 64
  public static let clearOverride = 128
}

/// AndroidX `LayoutManager` positioning values, shared by the box, row, column, flow, fit-box,
/// state and collapsible layouts. The `space*` distributions apply on the row/column main axis.
public enum NativeSwiftPositioning {
  public static let start = 1
  public static let center = 2
  public static let end = 3
  public static let top = 4
  public static let bottom = 5
  public static let spaceBetween = 6
  public static let spaceEvenly = 7
  public static let spaceAround = 8
}

/// `RcLayoutAnimation`: AndroidX `AnimationSpec.ANIMATION`, a layout's enter and exit animation.
public enum NativeSwiftLayoutAnimation {
  public static let fadeIn = 0
  public static let fadeOut = 1
  public static let slideLeft = 2
  public static let slideRight = 3
  public static let slideTop = 4
  public static let slideBottom = 5
  public static let rotate = 6
  public static let particle = 7
  /// Drawn by the spec's enter or exit `FloatFunctionDefine` (remote-core 1.0.0-alpha22).
  public static let custom = 8
  /// The animation's byte of the wire word. Since alpha22 the byte above it is the side's
  /// `AnimationSpec.SEQUENCE` (`AnimationSpec.packAnimation`).
  public static let kindMask = 0xFF

  /// The animation a side's wire word names: its low byte, and `fadeIn` for a byte outside
  /// `fadeIn...custom`, as `AnimationSpec.intToAnimation` reads an unknown value.
  public static func kind(ofWord word: Int) -> Int {
    let kind = word & kindMask
    return (fadeIn...custom).contains(kind) ? kind : fadeIn
  }
}

/// `AnimationSpec.SEQUENCE` (remote-core 1.0.0-alpha22): how a side's visibility animation is
/// ordered against the layout change it belongs to. Packed into the byte above the animation byte
/// of the enter and exit words (`AnimationSpec.packAnimation`).
public enum NativeSwiftAnimationSequence {
  /// The visibility animation plays alongside the layout change (the default).
  public static let concurrent = 0
  /// The visibility animation plays first: an exiting component keeps its layout space until its
  /// exit has played.
  public static let before = 1
  /// The visibility animation waits for the layout change: it starts once the motion duration has
  /// passed.
  public static let after = 2
  /// Where the sequence sits in a side's wire word, and its width.
  public static let shift = 8
  public static let mask = 0xFF

  /// The sequence a side's wire word packs, and `concurrent` for an unknown value, as
  /// `AnimationSpec.intToSequence` reads one.
  public static func sequence(ofWord word: Int) -> Int {
    let sequence = (word >> shift) & mask
    return (concurrent...after).contains(sequence) ? sequence : concurrent
  }
}

/// AndroidX `FloatFunctionDefine`'s bounds and the id an `AnimationSpec` leaves a side without a
/// function at.
public enum NativeSwiftFunctionDefine {
  /// `Limits.MAX_FUNCTION_ARGUMENTS`: `FloatFunctionDefine.read` refuses a longer argument list.
  public static let maximumArguments = 32
  /// `FloatFunctionDefine.MAX_EXECUTION_DEPTH`: how deeply one function, or functions in all, may
  /// run inside one another before the reference refuses ("Recursion not allowed").
  public static let maximumExecutionDepth = 16
  /// An `AnimationSpec` side with no function (`enterFunctionId` / `exitFunctionId`).
  public static let unsetID = -1
}

/// The arguments a custom visibility animation's `FloatFunctionDefine` is called with, by
/// position, as `AnimateMeasure.executeCustomAnimation` loads them: progress, then the component's
/// pixel-aligned bounds in its parent, then the component's id (loaded as an integer and a float).
/// A function declaring fewer arguments receives that many.
public enum NativeSwiftVisibilityFunctionArgument {
  public static let progress = 0
  public static let width = 1
  public static let height = 2
  public static let x = 3
  public static let y = 4
  public static let componentID = 5
  public static let count = 6
}

/// The winding of a `PATH_DATA` path, the top byte of its id word (`RcPathData.winding` in
/// `rc-player-protocol`'s `RcModel.kt`). AndroidX fills even-odd for 1 and non-zero otherwise
/// (`RcDocumentDrawing.kt`'s `PathFillType` mapping), so `init(wireValue:)` reads any other value
/// as `nonZero`.
public enum NativeSwiftPathWinding: Int, Sendable, Equatable {
  case nonZero = 0
  case evenOdd = 1

  /// The winding a wire value fills with: `evenOdd` for 1, `nonZero` for anything else.
  public init(wireValue: Int) {
    self = NativeSwiftPathWinding(rawValue: wireValue) ?? .nonZero
  }
}

/// A paint's `STROKE_CAP` value (the high half of the paint command word): every value AndroidX's
/// `Paint.Cap` defines, as `rc-player`'s `RcDocumentDrawing.kt` and the vendored
/// `third_party/rc-embedded-player` `RcPlayerPaint.kt` `mapStrokeCap` read it. Any other value
/// draws as `butt`, which `init(wireValue:)` applies.
/// AndroidX `ClipPath.PATH_CLIP_*`, the region operation `CLIP_PATH` packs above its path id. The
/// reference clips *out* the path for `difference` and intersects with it for every other value.
public enum NativeSwiftClipRegionOp {
  public static let replace = 0
  public static let difference = 1
  public static let intersect = 2
  public static let union = 3
  public static let xor = 4
  public static let reverseDifference = 5
  public static let undefined = 6
}

/// How `CLIP_PATH` packs its one operand: the path id in the low 20 bits, and the region operation
/// in the high byte, read with an arithmetic shift as AndroidX's `ClipPath.read` does.
enum NativeSwiftClipPathOperand {
  static let pathIDMask = 0x000f_ffff
  static let regionOpShift = 24
}

public enum NativeSwiftStrokeCap: Int, Sendable, Equatable {
  case butt = 0
  case round = 1
  case square = 2

  /// The cap a wire value draws with: its own case, or `butt` for a value outside 0...2.
  public init(wireValue: Int) {
    self = NativeSwiftStrokeCap(rawValue: wireValue) ?? .butt
  }
}

/// A paint's `STROKE_JOIN` value (the high half of the paint command word): every value AndroidX's
/// `Paint.Join` defines, as `rc-player`'s `RcDocumentDrawing.kt` and the vendored
/// `third_party/rc-embedded-player` `RcPlayerPaint.kt` `mapStrokeJoin` read it. Any other value
/// draws as `miter`, which `init(wireValue:)` applies.
public enum NativeSwiftStrokeJoin: Int, Sendable, Equatable {
  case miter = 0
  case round = 1
  case bevel = 2

  /// The join a wire value draws with: its own case, or `miter` for a value outside 0...2.
  public init(wireValue: Int) {
    self = NativeSwiftStrokeJoin(rawValue: wireValue) ?? .miter
  }
}

/// A paint's `BLEND_MODE` value, and the mode of a `COLOR_FILTER` / `COLOR_FILTER_ID` tint (both
/// the high half of the paint command word): every AndroidX `PaintBundle.BLEND_MODE_*` value,
/// 0...28, in the order `rc-player`'s `RcDocumentDrawing.kt` `blendMode`, the vendored
/// `third_party/rc-embedded-player` `RcPlayerPaint.kt` `mapBlendMode` and
/// `third_party/remote-compose-player`'s `CanvasPaintContext.ts` `mapBlendMode` read it, for the
/// paint and the colour filter alike. Those players draw any other value as `SrcOver` (the
/// TypeScript player alone also reads `PORTER_MODE_ADD`, 30, which none of the others do), so
/// `init(wireValue:)` reads any value outside 0...28 as `sourceOver`.
public enum NativeSwiftPaintBlendMode: Int, Sendable, Equatable {
  case clear = 0
  case source = 1
  case destination = 2
  case sourceOver = 3
  case destinationOver = 4
  case sourceIn = 5
  case destinationIn = 6
  case sourceOut = 7
  case destinationOut = 8
  case sourceAtop = 9
  case destinationAtop = 10
  case xor = 11
  case plus = 12
  case modulate = 13
  case screen = 14
  case overlay = 15
  case darken = 16
  case lighten = 17
  case colorDodge = 18
  case colorBurn = 19
  case hardLight = 20
  case softLight = 21
  case difference = 22
  case exclusion = 23
  case multiply = 24
  case hue = 25
  case saturation = 26
  case color = 27
  case luminosity = 28

  /// The mode a wire value blends with: its own case, or `sourceOver` for a value outside 0...28.
  public init(wireValue: Int) {
    self = NativeSwiftPaintBlendMode(rawValue: wireValue) ?? .sourceOver
  }
}

/// `RcDrawTextAnchored`'s flag bits.
public enum NativeSwiftDrawTextAnchoredFlag {
  public static let textRTL = 1
  public static let monospaceMeasure = 2
  public static let measureEveryTime = 4
  public static let baselineRelative = 8
}

/// Where `DrawTextAnchored` puts its baseline, as AndroidX `DrawTextAnchored.paint` computes it.
///
/// The text's ink bounds (`getTextBounds` with no measuring flags) are panned against a zero-height
/// box at the anchor: `panY` -1 sets the ink's bottom on the anchor, 0 centres the ink on it and 1
/// sets the ink's top there. Under `BASELINE_RELATIVE` the baseline moves half the ink's height
/// instead of to its top. A NaN `panY` is the reference's "no vertical pan": the anchor is the
/// baseline, which is also how a plain `DrawText` places its text.
public enum NativeSwiftAnchoredText {
  /// The baseline's y.
  ///
  /// - Parameters:
  ///   - anchorY: The operation's `y`.
  ///   - panY: The operation's `panY`, NaN for no vertical pan.
  ///   - inkTop: The top of the text's ink relative to its baseline, negative above it (y-down).
  ///   - inkBottom: The bottom of the text's ink relative to its baseline (y-down).
  ///   - flags: The operation's `NativeSwiftDrawTextAnchoredFlag` bits.
  public static func baseline(
    anchorY: Float, panY: Float, inkTop: Float, inkBottom: Float, flags: Int
  ) -> Float {
    guard !panY.isNaN else { return anchorY }
    let height = inkBottom - inkTop
    let relative =
      flags & NativeSwiftDrawTextAnchoredFlag.baselineRelative != 0 ? height / 2 : -inkTop
    return anchorY - height * (1 - panY) / 2 + relative
  }
}

/// `RcBitmapData`'s encodings, from AndroidX `BitmapData`. Only inline data is decodable offline;
/// a component offscreen buffer has no pixels to decode, a host allocates it while drawing.
public enum NativeSwiftBitmapEncoding {
  public static let inline = 0
  public static let url = 1
  public static let file = 2
  public static let empty = 3
  /// `ENCODING_COMPONENT_OFFSCREEN_BUFFER` (remote-core 1.0.0-alpha22): an offscreen buffer sized
  /// to a component each time it is drawn into; see `NativeSwiftComponentOffscreenBuffer`.
  public static let componentOffscreenBuffer = 4

  /// Whether the bitmap's data is a reference the host loads, so its declared size may be a
  /// placeholder and the loaded image's own size is the one to draw.
  public static func isLoadedByHost(_ encoding: Int) -> Bool {
    encoding == url || encoding == file
  }
}

/// `RcBitmapData`'s pixel types, from AndroidX `BitmapData` (`TYPE_*`): the high half of the
/// operation's width word, `pngARGB8888` when that word carries no type.
public enum NativeSwiftBitmapType {
  public static let pngARGB8888 = 0
  /// Any PNG; not for inline data, which the reference decodes by a specific type.
  public static let png = 1
  public static let raw8 = 2
  public static let raw8888 = 3
  /// PNG pixels decoded as an alpha-only bitmap.
  public static let pngAlpha8 = 4
}

/// A `BitmapData` with `NativeSwiftBitmapEncoding.componentOffscreenBuffer`, from AndroidX
/// `BitmapData.ensureOffscreenBitmap`.
///
/// Its payload is empty, meaning the active component, or the target component's id as four
/// big-endian bytes; that id, like `DrawToBitmap`'s, may name an integer or float variable holding
/// the id. Each time drawing is redirected into it the buffer is sized to its component: the
/// component's bounds in its parent, widened to whole pixels from the floor of its origin.
public enum NativeSwiftComponentOffscreenBuffer {
  /// The payload length that names a component; a shorter payload names the active one.
  public static let componentIDByteCount = 4
  /// The component id that means "the active component".
  public static let activeComponent = 0
  /// `Limits.MAX_IMAGE_DIMENSION`: the widest or tallest buffer the reference allocates.
  public static let maximumDimension = 8_000
  /// `Limits.MAX_BITMAP_MEMORY`: the most bytes, at four per pixel, one buffer may take.
  public static let maximumBytes = 20 * 1024 * 1024
  public static let bytesPerPixel = 4

  /// The buffer's size for a component at `x`, `y` in its parent and `width` by `height`, as
  /// `ensureOffscreenBitmap` computes it — at least one pixel each way — or nil when the reference
  /// would refuse it ("Dimension of image is invalid"): a non-finite bound, or a buffer over
  /// `maximumDimension` or `maximumBytes`.
  public static func size(x: Float, y: Float, width: Float, height: Float) -> (
    width: Int, height: Int
  )? {
    guard x.isFinite, y.isFinite, width.isFinite, height.isFinite else { return nil }
    // Clamped to one pixel before converting, so a negative extent cannot reach `Int.init`.
    let requestedWidth = max(1, (x - x.rounded(.down) + width).rounded(.up))
    let requestedHeight = max(1, (y - y.rounded(.down) + height).rounded(.up))
    guard requestedWidth <= Float(maximumDimension), requestedHeight <= Float(maximumDimension)
    else { return nil }
    let pixelWidth = Int(requestedWidth)
    let pixelHeight = Int(requestedHeight)
    guard pixelWidth * pixelHeight * bytesPerPixel <= maximumBytes else { return nil }
    return (pixelWidth, pixelHeight)
  }

  /// The component a buffer's payload names, or `activeComponent` when it names none. Bytes past
  /// the first four are ignored, as `BitmapData.getComponentId` ignores them.
  public static func componentID(payload: Data) -> Int {
    guard payload.count >= componentIDByteCount else { return activeComponent }
    let bytes = Array(payload.prefix(componentIDByteCount))
    let word = bytes.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
    return Int(Int32(bitPattern: word))
  }
}

/// A text's alignment: the low half of `TextLayout`'s alignment word and of the `CoreText` /
/// `TextStyle` `textAlign` property. Every value `RcTextLayout.ALIGN_*` in `rc-player-protocol`'s
/// `RcModel.kt` defines, which are AndroidX's `CoreText.TEXT_ALIGN_*` as the vendored
/// `third_party/rc-embedded-player` `RcPlayerTextLayout.kt` and
/// `third_party/remote-compose-player`'s `CoreText.ts` read them. `justify` aligns to the start
/// (justification is `CoreText`'s separate `justificationMode`), and the reference aligns any
/// other value to the start too, which `init(wireValue:)` applies. `TextLayout` refuses a value
/// outside 1...6 before it gets here.
public enum NativeSwiftTextAlignment: Int, Sendable, Equatable {
  case left = 1
  case right = 2
  case center = 3
  case justify = 4
  case start = 5
  case end = 6

  /// The bits of an alignment word that hold the alignment; flags sit above them, and AndroidX
  /// reads `mTextAlign & 0xFFFF` (CoreText.java:173).
  static let wireMask = 0xffff

  /// How far the flags above the alignment sit in the word.
  static let flagsShift = 16

  /// The alignment a wire value lays out with: the case of its low 16 bits, or `start` for one
  /// outside 1...6.
  public init(wireValue: Int) {
    self = NativeSwiftTextAlignment(rawValue: wireValue & Self.wireMask) ?? .start
  }
}

/// `TextLayout`'s flags, the upper half of its `textAlign` word (shifted down), from the schema's
/// `TextLayout.textAlign` bits: `isDynamicColor` is bit 16 of the word; bits 17 to 31 are
/// reserved.
public enum NativeSwiftTextLayoutFlag {
  /// `color` is a colour id, not an ARGB value.
  public static let dynamicColor: UInt32 = 1
}

/// `RcTextLayout`'s text overflow values.
public enum NativeSwiftTextOverflow {
  public static let clip = 1
  public static let visible = 2
  public static let ellipsis = 3
  public static let startEllipsis = 4
  public static let middleEllipsis = 5
}

/// The property ids of a `CoreText` / `TextStyle` parameter list, from AndroidX `CoreText`.
enum NativeSwiftTextProperty {
  static let componentID = 1
  static let animationID = 2
  static let color = 3
  static let colorID = 4
  static let fontSize = 5
  static let fontStyle = 6
  static let fontWeight = 7
  static let fontFamily = 8
  static let textAlign = 9
  static let overflow = 10
  static let maxLines = 11
  static let letterSpacing = 12
  static let lineHeightAdd = 13
  static let lineHeightMultiplier = 14
  static let breakStrategy = 15
  static let hyphenationFrequency = 16
  static let justificationMode = 17
  static let underline = 18
  static let strikethrough = 19
  static let fontAxis = 20
  static let fontAxisValues = 21
  static let autosize = 22
  static let flags = 23
  static let textStyleID = 24
  static let minFontSize = 25
  static let maxFontSize = 26
}

/// `RcIdMap`'s entry types.
enum NativeSwiftDataMapType {
  static let string = 0
  static let int = 1
  static let float = 2
  static let long = 3
  static let boolean = 4
}

/// `RcNamedVariable`'s types.
enum NativeSwiftNamedVariableType {
  static let string = 0
  static let float = 1
  static let color = 2
  static let image = 3
  static let int = 4
  static let long = 5
  static let floatArray = 6
}

/// `DimensionConstraintsModifierOperation`'s types: every value AndroidX defines. The required ones
/// clamp whatever the chain decided; the others narrow the incoming constraint like `widthIn`.
enum NativeSwiftDimensionConstraintType {
  static let horizontal = 0
  static let vertical = 1
  static let requiredHorizontal = 2
  static let requiredVertical = 3
}

/// `RcComponentValue`'s types.
enum NativeSwiftComponentValueType {
  static let width = 0
  static let height = 1
  static let localX = 2
  static let localY = 3
  static let rootX = 4
  static let rootY = 5
  static let contentWidth = 6
  static let contentHeight = 7
}

/// `RcConditionalOperations`' comparison types.
public enum NativeSwiftConditionalType {
  public static let equal = 0
  public static let notEqual = 1
  public static let lessThan = 2
  public static let lessThanOrEqual = 3
  public static let greaterThan = 4
  public static let greaterThanOrEqual = 5
  public static let changed = 6
}

/// `RcHostNamedActionValue`'s value types.
enum NativeSwiftHostActionValueType {
  static let none = -1
  static let float = 0
  static let integer = 1
  static let string = 2
  static let floatArray = 3
}

/// `RcColorAttribute`'s channel types.
enum NativeSwiftColorAttributeType {
  static let hue = 0
  static let saturation = 1
  static let brightness = 2
  static let red = 3
  static let green = 4
  static let blue = 5
  static let alpha = 6
}

/// `RcColorExpression`'s modes: the low byte of its mode-and-alpha word.
enum NativeSwiftColorExpressionMode {
  static let colorColorInterpolate = 0
  static let idColorInterpolate = 1
  static let colorIDInterpolate = 2
  static let idIDInterpolate = 3
  static let hsv = 4
  static let argb = 5
  static let idARGB = 6
}

/// `RcImageAttribute`'s types.
enum NativeSwiftImageAttributeType {
  static let width = 0
  static let height = 1
}

/// The field labels the document decoder and the session's resolution name in an error: one owner
/// for every label read at more than one site, in the decoder or across the decoder and the
/// session, and for every label of the reads this type was introduced with (numeric constants,
/// image attributes, LayoutCompute bodies). A label read at a single site elsewhere is still a
/// literal there, to move here when that code is touched. The values are part of the error text
/// hosts and logs see, so they keep their exact wording.
enum NativeSwiftWireField {
  static let textSize = "text size"
  static let maximumWidth = "maximum width"
  static let maximumHeight = "maximum height"
  static let cornerRadius = "corner radius"
  static let paddingLeft = "padding left"
  static let paddingTop = "padding top"
  static let paddingRight = "padding right"
  static let paddingBottom = "padding bottom"
  static let minimumWidth = "minimum width"
  static let minimumHeight = "minimum height"
  static let borderWidth = "border width"
  static let collapsiblePriority = "collapsible priority"
  static let marqueeRepeatDelay = "marquee repeat delay"
  static let marqueeInitialDelay = "marquee initial delay"
  static let marqueeSpacing = "marquee spacing"
  static let marqueeVelocity = "marquee velocity"
  static let conditionalLeft = "conditional left"
  static let conditionalRight = "conditional right"
  static let conditionalType = "conditional type"
  static let dynamicFloatListID = "dynamic float list id"
  static let dynamicFloatListIndex = "dynamic float list index"
  static let dynamicFloatListLength = "dynamic float list length"
  static let dynamicFloatListValue = "dynamic float list value"
  static let floatID = "float id"
  static let floatValue = "float value"
  static let height = "height"
  static let imageAttributeArgument = "image attribute argument"
  static let imageAttributeArgumentCount = "image attribute argument count"
  static let imageAttributeImageID = "image attribute image id"
  static let imageAttributeOutputID = "image attribute output id"
  static let imageAttributeType = "image attribute type"
  static let integerID = "integer id"
  static let integerValue = "integer value"
  static let layoutComputeFloatID = "layout compute float id"
  static let layoutComputeFloatValue = "layout compute float value"
  static let layoutComputeOperation = "layout compute operation"
  static let layoutComputeExpressionID = "layout compute expression id"
  static let layoutComputeExpressionLengths = "layout compute expression lengths"
  static let layoutComputeExpressionWord = "layout compute expression word"
  static let macroArgumentIndex = "macro argument index"
  static let macroBitmapDescriptionID = "macro bitmap description id"
  static let macroBitmapID = "macro bitmap id"
  static let macroBlockIndex = "macro block index"
  static let macroBodyOpcode = "macro body opcode"
  static let macroDrawToBitmapColor = "macro draw to bitmap color"
  static let macroDrawToBitmapID = "macro draw to bitmap id"
  static let macroDrawToBitmapMode = "macro draw to bitmap mode"
  static let macroDrawingValue = "macro drawing value"
  static let macroID = "macro id"
  static let macroPaintWord = "macro paint word"
  static let macroPaintWordCount = "macro paint word count"
  static let nestedMacroArgument = "nested macro argument"
  static let nestedMacroArgumentCount = "nested macro argument count"
  static let nestedMacroBlockIndex = "nested macro block index"
  static let nestedMacroCallOperation = "nested macro call operation"
  static let nestedMacroID = "nested macro id"
  static let referencedOperationsID = "referenced operations id"
  static let textID = "text id"
  static let textLookupListID = "text lookup list id"
  static let textLookupOutputID = "text lookup output id"
  static let width = "width"

  /// The `index`th property of a header.
  static func headerProperty(_ index: Int) -> String { "header property \(index)" }

  /// A text property read as a boolean, named after the operation that carries it (`label`).
  static func boolean(of label: String) -> String { "\(label) boolean" }
}

/// The reasons the document decoder gives for a malformed document at more than one site.
enum NativeSwiftDecodeReason {
  static let floatValueMustBeFinite = "float value must be finite"
  static let floatExpressionWorkExceeded =
    "Float expression work exceeds \(maximumWords) words"
  private static let maximumWords = NativeSwiftDocumentDecoder.maximumDecodedExpressionWords
}
