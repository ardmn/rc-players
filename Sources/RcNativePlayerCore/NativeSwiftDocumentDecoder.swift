import Foundation
#if canImport(RcNumerics)
  import RcNumerics
#endif

let nativeSwiftMaximumStringBytes = 4_000

enum NativeSwiftDocumentDecoder {
  static let maximumStringBytes = nativeSwiftMaximumStringBytes
  /// The float-expression words one document may evaluate at decode time.
  static let maximumDecodedExpressionWords = 200_000
  private static let maximumOperations = 100_000
  private static let maximumProperties = 2_000
  /// The most values a float list may hold — a document's `DataListFloat`, a `DynamicFloatList`'s
  /// length, and a host's float array: AndroidX `DataListFloat.MAX_FLOAT_ARRAY`. The Kotlin player
  /// declares it as `RcFloatList.MAX_VALUES`; this core links no Kotlin, so it keeps its own copy,
  /// and `NativeSwiftFloatListLimitParityTests` fails when the two drift.
  static let maximumFloatListValues = 2_000
  private static let maximumNodes = 20_000
  private static let maximumNestingDepth = 256
  /// The component id of a root the decoder makes itself (implicit canvas, rootless or empty root).
  /// Such roots stay out of the id registry, so no document id collides with one on any `Int` width.
  private static let decoderMadeRootID = Int.min
  /// AndroidX's own bound on one loop's passes.
  private static let maximumLoopPasses = 10_000
  /// Why a loop of more than `maximumLoopPasses` passes is refused.
  static let loopPassLimitReason = "Loop exceeds \(maximumLoopPasses) passes"
  /// The bytes every LOOM loop and for-each expansion in one document may unroll to, together.
  /// Their bodies are small drawing and structural operations, so this is far above anything a real
  /// template produces; it exists because an unrolled body is held in memory before it runs, and a
  /// 100 KB document could otherwise build gigabytes of it.
  private static let maximumExpandedBytes = 16 * 1024 * 1024
  /// AndroidX's own bounds for a sound resource and a sound expression's parameters.
  private static let maximumSoundBytes = 256 * 1024
  private static let maximumSoundParameters = 64
  /// What a `FloatFunctionDefine` body may hold here: drawing, paint, the matrix and clip stack,
  /// offscreen redirects, `DrawContent`, its own float expressions and plain data declarations. Each
  /// of these either draws into the body or declares a value that does not depend on when the body
  /// runs. Anything else — a conditional, a loop, an integer or colour expression, a nested
  /// definition — would be decided once at decode or with the frame's values rather than per call,
  /// so it is refused rather than run at the wrong time.
  private static let functionBodyOpcodes: Set<Int> = [
    NativeSwiftWireOpcode.containerEnd, NativeSwiftWireOpcode.paintValues,
    NativeSwiftWireOpcode.clipPath, NativeSwiftWireOpcode.clipRect,
    NativeSwiftWireOpcode.drawRect, NativeSwiftWireOpcode.drawCircle,
    NativeSwiftWireOpcode.drawLine, NativeSwiftWireOpcode.drawOval,
    NativeSwiftWireOpcode.drawRoundRect, NativeSwiftWireOpcode.drawSector,
    NativeSwiftWireOpcode.drawArc, NativeSwiftWireOpcode.drawPath,
    NativeSwiftWireOpcode.drawTweenPath, NativeSwiftWireOpcode.drawText,
    NativeSwiftWireOpcode.drawTextAnchored, NativeSwiftWireOpcode.drawTextOnPath,
    NativeSwiftWireOpcode.drawTextOnCircle, NativeSwiftWireOpcode.drawBitmap,
    NativeSwiftWireOpcode.drawBitmapScaled, NativeSwiftWireOpcode.matrixSave,
    NativeSwiftWireOpcode.matrixRestore, NativeSwiftWireOpcode.matrixTranslate,
    NativeSwiftWireOpcode.matrixScale, NativeSwiftWireOpcode.matrixRotate,
    NativeSwiftWireOpcode.matrixSkew, NativeSwiftWireOpcode.matrixFromPath,
    NativeSwiftWireOpcode.drawToBitmap, NativeSwiftWireOpcode.drawContent,
    NativeSwiftWireOpcode.dataBitmap, NativeSwiftWireOpcode.dataFloat,
    NativeSwiftWireOpcode.animatedFloat, NativeSwiftWireOpcode.colorConstant,
    NativeSwiftWireOpcode.dataText, NativeSwiftWireOpcode.dataPath,
  ]

  static func decode(_ data: Data, toleratingRootlessData: Bool = false) throws -> ParsedDocument {
    var spans: [NativeSwiftOperationSpan] = []
    return try decode(data, spans: &spans, toleratingRootlessData: toleratingRootlessData)
  }

  /// Decodes a document and records each top-level operation's byte extent in `spans`.
  ///
  /// The recording is unconditional because it is three assignments per operation and the array is
  /// discarded by the ordinary entry point; a second, span-collecting walk would be a second
  /// decoder that could drift from this one.
  static func decode(
    _ data: Data, spans: inout [NativeSwiftOperationSpan], toleratingRootlessData: Bool = false
  ) throws -> ParsedDocument {
    // A `MacroDefine` whose body is written as a length and bytes comes in two forms. AndroidX's
    // writer closes it with a ContainerEnd the length leaves out (`endPatternDefine`); a document
    // built in memory and encoded op by op (`MacroDefineCodec`) does not, so the end after it may
    // be the enclosing container's. As the Kotlin linker's `dropMacroBodyTerminators` does, the
    // ends are taken as the definitions' own only when that leaves the document balanced.
    //
    // Every pass returns straight into this function's caller, so no decoded document is held in
    // this frame while another pass runs: `decodePass` alone needs over 160 KB of stack in a debug
    // build, and a test thread or a cooperative-pool thread has 512 KB.
    var definitionEnds = MacroDefinitionEnds(consumes: true, requiresBalance: true)
    spans = []
    do {
      return try decodePass(
        data, spans: &spans, toleratingRootlessData: toleratingRootlessData,
        definitionEnds: &definitionEnds)
    } catch {
      // Nothing was taken as a definition's own end, so there is no other reading to try.
      guard definitionEnds.consumed > 0 else { throw error }
    }
    do {
      var asEncoded = MacroDefinitionEnds(consumes: false, requiresBalance: false)
      spans = []
      return try decodePass(
        data, spans: &spans, toleratingRootlessData: toleratingRootlessData,
        definitionEnds: &asEncoded)
    } catch {}
    // Neither reading balanced the document: the first one's answer, document or error, stands.
    var firstReading = MacroDefinitionEnds(consumes: true, requiresBalance: false)
    spans = []
    return try decodePass(
      data, spans: &spans, toleratingRootlessData: toleratingRootlessData,
      definitionEnds: &firstReading)
  }

  /// Whether a decoding pass takes the ContainerEnd after a length-prefixed `MacroDefine` as the
  /// definition's own, how many it took, and whether the document balanced with them taken.
  private struct MacroDefinitionEnds {
    let consumes: Bool
    /// Whether a pass that took any of those ends throws when the document did not balance with
    /// them taken, so that the other reading is tried.
    let requiresBalance: Bool
    var consumed = 0
    /// Every container closed by its own end, with no end left over.
    var balanced = true
  }

  private static func decodePass(
    _ data: Data, spans: inout [NativeSwiftOperationSpan], toleratingRootlessData: Bool,
    definitionEnds: inout MacroDefinitionEnds
  ) throws -> ParsedDocument {
    var input = WireReader(data)
    guard try input.u8("header opcode") == NativeSwiftWireOpcode.header else {
      throw input.malformed("Document must begin with a header")
    }
    let encodedMajor = try input.int("major version")
    _ = try input.int("minor version")
    _ = try input.int("patch version")
    let major: Int
    let width: Int
    let height: Int
    var density: Float = 1
    var densityBehavior = NativeSwiftDensityBehavior.legacy
    var measureVersion: Int?
    if encodedMajor < 0x10000 {
      major = encodedMajor
      width = try input.int(NativeSwiftWireField.width)
      height = try input.int(NativeSwiftWireField.height)
      _ = try input.int("capabilities high word")
      _ = try input.int("capabilities low word")
    } else {
      guard encodedMajor & ~0xffff == nativeSwiftHeaderMagic else {
        throw input.malformed("Invalid modern header magic")
      }
      major = encodedMajor & 0xffff
      let count = try input.count("header property count", maximum: maximumProperties)
      var modernWidth: Int?
      var modernHeight: Int?
      for index in 0..<count {
        let tag = try input.u16("header property \(index) tag")
        let length = Int(try input.u16("header property \(index) length"))
        let type = Int(tag >> 10)
        let key = Int(tag & 0x03ff)
        switch type {
        case NativeSwiftHeaderValueType.int:
          guard length == 4 else { throw input.malformed("Invalid integer header property length") }
          let value = try input.int(NativeSwiftWireField.headerProperty(index))
          if key == NativeSwiftHeaderKey.documentWidth { modernWidth = value }
          if key == NativeSwiftHeaderKey.documentHeight { modernHeight = value }
          if key == NativeSwiftHeaderKey.densityBehavior { densityBehavior = value }
          if key == NativeSwiftHeaderKey.featureMeasureVersion { measureVersion = value }
        case NativeSwiftHeaderValueType.float:
          guard length == 4 else { throw input.malformed("Invalid float header property length") }
          let value = Float(bitPattern: try input.word(NativeSwiftWireField.headerProperty(index)))
          if key == NativeSwiftHeaderKey.densityAtGeneration { density = value }
        case NativeSwiftHeaderValueType.long:
          guard length == 8 else { throw input.malformed("Invalid long header property length") }
          _ = try input.int("header property \(index) high word")
          _ = try input.int("header property \(index) low word")
        case NativeSwiftHeaderValueType.string:
          guard length >= 4 else { throw input.malformed("Invalid string header property length") }
          let value = try input.utf8(
            NativeSwiftWireField.headerProperty(index), maximum: maximumStringBytes)
          guard value.utf8.count + 4 == length else {
            throw input.malformed("Invalid string header property length")
          }
        default: throw input.malformed("Unknown header property type \(type)")
        }
      }
      // LOOM templates deliberately carry no intrinsic canvas: their caller supplies the capture
      // viewport after macro expansion. Keep a positive neutral size for the shared snapshot; the
      // host still uses the requested viewport when it paints the expanded document.
      width = modernWidth ?? 1
      height = modernHeight ?? 1
    }
    guard major >= 0, width > 0, height > 0, density.isFinite, density > 0,
      (NativeSwiftDensityBehavior.legacy...NativeSwiftDensityBehavior.dp).contains(densityBehavior)
    else {
      throw input.malformed("Header dimensions, version, or density metadata are invalid")
    }

    var texts: [Int: String] = [:]
    var floats: [Int: Float] = [:]
    var colors: [Int: UInt32] = [:]
    var integers: [Int: Int] = [:]
    var numericConstants: [ParsedNumericConstant] = []
    /// The integer view of each literal constant's id as the constants so far leave it, so an
    /// integer constant moves a float constant's value as the reference's load does, and a
    /// decode-time condition or loop bound reads that float. (They read floats only: an id holding
    /// only an integer, or an expression's output, still reads as the decoder's float map has it.)
    var constantIntegerViewByID: [Int: Int] = [:]
    /// `ImageAttribute` outputs: the reference writes their size again on every pass, so a
    /// constant at one of these ids never changes the float the decode-time reads see.
    var imageSizeIDs: Set<Int> = []
    var integerExpressions: [Int: ParsedIntegerExpression] = [:]
    var resolutionSteps: [ParsedResolutionStep] = []
    var namedVariables: [String: ParsedNamedVariable] = [:]
    var expressions: [ParsedFloatExpression] = []
    /// The last expression at each id, for a click action's existence check.
    var floatExpressions: [Int: ParsedFloatExpression] = [:]
    var componentValues: [ParsedComponentValue] = []
    var longConstants: [Int: Int64] = [:]
    var booleanConstants: [Int: Bool] = [:]
    var timeAttributes: [ParsedTimeAttribute] = []
    var documentAccessibility: ParsedAccessibility?
    var idLookups: [ParsedIdLookup] = []
    var propertyBundles: [Int: [Int: Int]] = [:]
    var contentParentComponentIDs: [Int: Int] = [:]
    /// Declared text styles by id, for `CoreText` to inherit from.
    var textStyles: [Int: ParsedTextProperties] = [:]
    var colorExpressions: [ParsedColorExpression] = []
    var paths: [Int: ParsedPath] = [:]
    var images: [Int: ParsedImageResource] = [:]
    var sounds: [Int: ParsedSound] = [:]
    var clickAreas: [ParsedClickArea] = []
    var frameEffects: [ParsedFrameEffect] = []
    /// The distinct bitmaps `DrawToBitmap` draws into, and their pixels. Each is an offscreen
    /// target a host allocates, so both are bounded as the CMP player's `RcOffscreenTargetLimits`.
    var offscreenTargetIDs: Set<Int> = []
    var offscreenTargetPixels = 0
    /// Text operations in wire order.
    var textOperations: [ParsedTextOperation] = []
    var idLists: [Int: [Int]] = [:]
    var floatLists: [Int: [UInt32]] = [:]
    var floatListUpdates: [Int: [(index: UInt32, value: UInt32)]] = [:]
    var dynamicFloatLists: [Int: ParsedDynamicFloatList] = [:]
    var dataMaps: [Int: [String: (type: Int, valueID: Int)]] = [:]
    var matrixConstants: [Int: NativeSwiftMatrixSnapshot] = [:]
    var matrixExpressions: [Int: ParsedMatrixExpression] = [:]
    var matrixVectorMath: [ParsedMatrixVectorMath] = []
    var animationSpecs: [Int: NativeSwiftAnimationSpec] = [:]
    var animationSpecOrder: [Int] = []
    var pathIDs: Set<Int> = []
    var pathTweenIDs: Set<Int> = []
    var accessibilityRecords: [ParsedAccessibility] = []
    var shaderUniformNames: [Int: Set<String>] = [:]
    var conditionalTraces: [NativeSwiftConditionalTraceSnapshot] = []
    var conditionalIndex = 0
    /// The executing conditional bodies, innermost last: each one's path, the index its next
    /// nested conditional takes, and the expansion depth that closes it.
    struct ConditionalScope {
      let path: String
      var next: Int
      let depth: Int
    }
    var conditionalScopes: [ConditionalScope] = []
    var particleDefinitions: [ParsedParticleDefinition] = []
    var particleOperations: [ParsedParticleOperation] = []
    var eventHandlers: [ParsedEventHandler] = []
    var runActions: [ParsedRunAction] = []
    var functions: [Int: ParsedFunction] = [:]
    /// The `FloatFunctionDefine` whose body is being read: its drawing goes to `body` rather than
    /// a component, its expressions to `expressions` rather than the frame's, and the paint state
    /// outside it comes back when it ends.
    struct FunctionScope {
      let id: Int
      let argumentIDs: [Int]
      let body: ParsedNode
      var expressions: [ParsedFloatExpression]
      /// How many body commands precede each of `expressions`.
      var expressionPositions: [Int] = []
      let outerPaint: ParsedPaint
      let offset: Int
    }
    var functionScope: FunctionScope?
    var nodes: [Int: ParsedNode] = [:]
    /// Every component begun, a repeated id included: what `maximumNodes` bounds.
    var nodeCount = 0
    var stack: [OpenComponent] = []
    /// For each component of `stack` with a rounded clip, where its last background after it stands.
    var backgroundsAfterClips: [Int?] = []
    var root: ParsedNode?
    var implicitCanvasRoot: ParsedNode?
    var operationCount = 0
    var linkedTopLevelOperationCount = 0
    /// The root a tolerated rootless document's top-level layouts hang under.
    var syntheticRoot: ParsedNode?
    /// Whether any layout component has been read yet: what a `RUN_ACTION` needs before it runs.
    var componentSeen = false
    var expressionWordCount = 0
    var modifierContainers: [ParsedModifierContainer] = []
    // A marquee moves with the clock, so a document holding one is never served from the static
    // snapshot cache. Whether it asks for frames is the host's call: only its measurement knows
    // whether the content overflows (`applyAndroidXMarquee` acquires frame demand the same way).
    var hasMarquee = false
    var impulses: [ParsedImpulse] = []
    var wakeWords: [UInt32] = []
    /// An open impulse container: its setup (-1) or one of its process containers, closed when
    /// `modifierContainers` returns to `depth`.
    struct ImpulseScope {
      let impulse: Int
      let segment: Int
      let depth: Int
    }
    var impulseScopes: [ImpulseScope] = []
    var impulseSegmentCounts: [Int: Int] = [:]
    /// The process container an impulse's setup most recently ended with, if nothing followed it.
    var impulseTrailingProcess: [Int: Int] = [:]
    /// Nodes an operation drew into while an impulse was open, with their command count before.
    var impulseDrawTargets: [(node: ParsedNode, count: Int)] = []
    var paint = ParsedPaint()
    // AndroidX has two wire forms for MacroDefine: an inline byte body and a container body
    // terminated by ContainerEnd.  Retaining raw bytes lets a call execute its body with the
    // caller's current paint and layout state, rather than treating a definition as drawing work.
    struct MacroDefinition {
      let parameterIDs: [Int]
      let body: Data
    }
    struct MacroExpansionFrame {
      let input: WireReader
      let blocks: [Int: Data]
      /// Whether AndroidX's `materialize` replaces the operation by this body (pattern call,
      /// for-each, argument, include) instead of keeping a container that holds it.
      let splicesIntoEnclosingList: Bool
    }
    var macroDefinitions: [Int: MacroDefinition] = [:]
    var referencedOperations: [Int: Data] = [:]
    var suspendedInputs: [MacroExpansionFrame] = []
    /// Every operation on the source wire, once each, in wire order: what the reference's
    /// `document.operations` holds. Bytes replayed by an expansion (a macro call, an unrolled loop,
    /// a branch that runs) or re-walked for a trace were counted when they were first read.
    var operationCensus: [Int] = []
    var rewalkingCapturedBody = false
    func census(_ opcode: Int) {
      if suspendedInputs.isEmpty, !rewalkingCapturedBody { operationCensus.append(opcode) }
    }
    var macroBlocks: [Int: Data] = [:]
    // Tier-two LOOM IDs (`NativeSwiftLoomID`'s macro-local tier) are local declarations.  A macro
    // call must materialise a fresh ID for each one, or two otherwise independent calls try to add
    // the same ParsedNode to `nodes`.  Keep generated IDs outside the local tier: they remain valid
    // 22-bit NaN-reference payloads and cannot be mistaken for a template-local declaration on a
    // later nested expansion.
    var nextMacroGeneratedID = NativeSwiftLoomID.lastMacroLocal + 1
    /// Bytes unrolled by loop and for-each expansions so far; see `maximumExpandedBytes`.
    var expandedBytes = 0

    /// Whether `opcode` is one operation of AndroidX's top-level list after `expandMacros`
    /// (eea249910d72 CoreDocument.java:1348); splicing opcodes, Skip and ContainerEnd are not.
    func isTopLevelOperation(_ opcode: Int) -> Bool {
      guard stack.isEmpty, modifierContainers.isEmpty,
        suspendedInputs.allSatisfy(\.splicesIntoEnclosingList)
      else { return false }

      switch opcode {
      case NativeSwiftWireOpcode.macroDefine, NativeSwiftWireOpcode.macroCall,
        NativeSwiftWireOpcode.macroBlock, NativeSwiftWireOpcode.macroForEach,
        NativeSwiftWireOpcode.macroArgument, NativeSwiftWireOpcode.includeReferencedOperations,
        NativeSwiftWireOpcode.skip, NativeSwiftWireOpcode.containerEnd:
        return false
      default:
        return true
      }
    }

    func begin(_ node: ParsedNode) throws {
      guard nodeCount < maximumNodes else {
        throw input.malformed("Node count exceeds \(maximumNodes)")
      }
      guard stack.count < maximumNestingDepth else {
        throw input.malformed("Nesting depth exceeds \(maximumNestingDepth)")
      }
      nodeCount += 1
      componentSeen = true
      if let parent = stack.last?.node {
        node.parent = parent
        parent.children.append(node)
        if node.kind == .content {
          contentParentComponentIDs[node.componentID] =
            contentParentComponentIDs[parent.componentID] ?? parent.componentID
        }
      } else if let implicitCanvasRoot {
        node.parent = implicitCanvasRoot
        implicitCanvasRoot.children.append(node)
      } else if root == nil, node.kind == .root || !toleratingRootlessData {
        root = node
      } else if toleratingRootlessData {
        // Conformance-only data/LOOM documents may hold top-level layouts without a
        // RootLayoutComponent, even one. Keep their tree under a synthetic root for the probes.
        let parent = syntheticRoot ?? installSyntheticRoot()
        node.parent = parent
        parent.children.append(node)
      } else {
        throw input.malformed("Document has more than one root component")
      }
      // A repeated id replaces the earlier component in the lookup, as AndroidX's
      // `CoreDocument.mComponentMap.put` does; both stay in the tree. AndroidX's writer gives every
      // `LayoutContent` id -1, so a document with two content slots repeats it.
      nodes[node.componentID] = node
      stack.append(
        OpenComponent(
          node: node, expansionDepth: suspendedInputs.count,
          modifierDepth: modifierContainers.count))
    }

    /// Installs the synthetic root as `root`, moving the RootLayout read so far under it if there
    /// is one, and returns it.
    func installSyntheticRoot() -> ParsedNode {
      let adopter = ParsedNode(kind: .root, componentID: decoderMadeRootID)
      adopter.componentKind = NativeSwiftComponentKind.root
      if let existingRoot = root {
        existingRoot.parent = adopter
        adopter.children.append(existingRoot)
      }
      root = adopter
      syntheticRoot = adopter
      return adopter
    }

    // AndroidX permits a document to begin with canvas commands.  LOOM fixtures use this form to
    // paint a base layer before defining and inflating a pattern, so it is not equivalent to a
    // rootless data document.  Create the implicit canvas only at the first drawing operation:
    // doing it eagerly would hide a genuinely missing layout root in an otherwise data-only file.
    /// The sparse property list `TEXT_STYLE` and `CoreText` share. Underline and strikethrough are
    /// read past; nothing in this core renders them yet.
    func textProperties(_ label: String) throws -> ParsedTextProperties {
      let count = Int(try input.u16("\(label) property count"))
      guard count <= 26 else { throw input.malformed("Too many \(label) properties") }
      var properties = ParsedTextProperties()
      for _ in 0..<count {
        let id = try input.u8("\(label) property id")
        typealias Property = NativeSwiftTextProperty
        if [
          Property.componentID, Property.animationID, Property.color, Property.colorID,
          Property.fontStyle, Property.fontFamily, Property.textAlign, Property.overflow,
          Property.maxLines, Property.breakStrategy, Property.hyphenationFrequency,
          Property.justificationMode, Property.flags, Property.textStyleID,
        ].contains(id) {
          properties.integers[id] = try input.int("\(label) integer")
        } else if [
          Property.fontSize, Property.fontWeight, Property.letterSpacing, Property.lineHeightAdd,
          Property.lineHeightMultiplier, Property.minFontSize, Property.maxFontSize,
        ].contains(id) {
          properties.floats[id] = try input.word("\(label) float")
        } else if id == Property.autosize {
          // Kept, as 0 or 1, because it changes the component's size: the text takes the largest
          // font in its range that fits the box. A style can set it for every text using it.
          properties.integers[id] = Int(try input.u8(NativeSwiftWireField.boolean(of: label)))
        } else if [Property.underline, Property.strikethrough].contains(id) {
          _ = try input.u8(NativeSwiftWireField.boolean(of: label))
        } else if id == Property.fontAxis || id == Property.fontAxisValues {
          let count = Int(try input.u16("\(label) array count"))
          guard count <= maximumProperties else {
            throw input.malformed("\(label) array is too long")
          }
          var values: [Int] = []
          values.reserveCapacity(count)
          for _ in 0..<count { values.append(try input.int("\(label) array value")) }
          properties.arrays[id] = values
        } else {
          throw input.malformed("Unknown \(label) property \(id)")
        }
      }
      return properties
    }

    /// A style's properties with its parent chain folded in, nearest last. The identity fields —
    /// component, animation, style and parent ids — describe the declaration, not the text, and
    /// are not inherited.
    ///
    /// The chain is collected iteratively and at most `maximumNestingDepth` styles deep: it is as
    /// long as the document makes it, and folding it by recursion overflowed a 512 KiB
    /// secondary-thread stack on a few thousand chained styles.
    func inheritedTextProperties(_ styleID: Int) throws -> ParsedTextProperties {
      var chain: [ParsedTextProperties] = []  // Nearest first.
      var visiting: Set<Int> = []
      var currentID = styleID
      while true {
        guard !visiting.contains(currentID) else {
          throw input.malformed("Cyclic TextStyle parent at id \(currentID)")
        }
        guard let style = textStyles[currentID] else {
          throw input.malformed("Missing TextStyle id \(currentID)")
        }
        guard chain.count < maximumNestingDepth else {
          throw input.malformed("TextStyle inheritance exceeds \(maximumNestingDepth)")
        }
        visiting.insert(currentID)
        chain.append(style)
        guard let parent = style.integers[NativeSwiftTextProperty.textStyleID], parent != -1
        else { break }
        currentID = parent
      }
      let identity = [
        NativeSwiftTextProperty.componentID, NativeSwiftTextProperty.animationID,
        NativeSwiftTextProperty.flags, NativeSwiftTextProperty.textStyleID,
      ]
      var merged = ParsedTextProperties()
      for style in chain.reversed() {
        for (id, value) in style.integers where !identity.contains(id) {
          merged.integers[id] = value
        }
        merged.floats.merge(style.floats) { _, own in own }
        merged.arrays.merge(style.arrays) { _, own in own }
      }
      return merged
    }

    /// The interpolation between `first` and `second`, which `PATH_TWEEN` stores and
    /// `DRAW_TWEEN_PATH` draws. It fills non-zero, as the reference's fresh `Path` does. A tween
    /// that would read more than `ParsedPathTween.maximumSources` paths of their own is refused.
    func tweenPath(
      _ first: ParsedPath, _ second: ParsedPath, fraction: UInt32, start: UInt32, stop: UInt32,
      opcode: Int, offset: Int
    ) throws -> ParsedPath {
      guard first.sourceCount + second.sourceCount <= ParsedPathTween.maximumSources else {
        throw NativeSwiftCoreError.malformed(
          offset: offset,
          reason: "Path tween reads more than \(ParsedPathTween.maximumSources) paths")
      }
      let tween = ParsedPathTween(
        first: first, second: second, fraction: fraction, start: start, stop: stop,
        opcode: opcode, offset: offset)
      return ParsedPath(
        winding: NativeSwiftPathWinding.nonZero, source: .tween(tween), opcode: opcode,
        offset: offset)
    }

    /// The path a paint operation's id word names, read as AndroidX `PaintOperation.getId` reads
    /// it: the low sixteen bits are the path id, or with the dereference bit set, an integer
    /// variable whose value picks among the paths declared so far each time the operation paints.
    /// Nil for a literal id that names no path. A literal id is looked up whole first: a macro
    /// expansion can generate path ids past sixteen bits, and those carry no flag bits to strip.
    func paintOperationPath(_ word: Int, opcode: Int, offset: Int) -> ParsedPath? {
      let id = word & NativeSwiftPaintOperationID.valueMask
      guard word & NativeSwiftPaintOperationID.pointerDereference != 0 else {
        return paths[word] ?? paths[id]
      }
      return ParsedPath(
        winding: NativeSwiftPathWinding.nonZero,
        source: .dereferenced(ParsedPathDereference(variableID: id, candidates: paths)),
        opcode: opcode, offset: offset)
    }

    func drawingNode() throws -> ParsedNode {
      let node = try drawingTarget()
      if !impulseScopes.isEmpty, !impulseDrawTargets.contains(where: { $0.node === node }) {
        impulseDrawTargets.append((node: node, count: node.commands.count))
      }
      return node
    }

    func drawingTarget() throws -> ParsedNode {
      if let functionScope { return functionScope.body }
      if stack.isEmpty {
        if let implicitCanvasRoot { return implicitCanvasRoot }
        guard root == nil, nodeCount < maximumNodes else {
          throw input.malformed("Drawing operation has no active canvas")
        }
        let canvas = ParsedNode(kind: .root, componentID: decoderMadeRootID)
        canvas.componentKind = "Canvas"
        root = canvas
        implicitCanvasRoot = canvas
        return canvas
      }
      return try nodeTakingOperation(stack, input: input)
    }

    /// The innermost container an action operation belongs to: a click, multi-click or touch
    /// modifier, for its component's gesture, or an `EVENT_ACTION` or `RUN_ACTION` body. Other
    /// modifier containers (canvas operations, impulses, particle comparisons) are transparent.
    func actionContainer() -> ParsedModifierContainer? {
      modifierContainers.reversed().first { $0.node != nil || $0.actionSink != nil }
    }

    func appendAction(_ action: ParsedAction, to container: ParsedModifierContainer) {
      switch container.actionSink {
      case .eventHandler(let index): eventHandlers[index].actions.append(action)
      case .runAction(let index): runActions[index].actions.append(action)
      case nil:
        guard let node = container.node, let gesture = container.gesture else { return }
        node.actions[gesture, default: []].append(action)
      }
    }

    // A MacroCall nests further MacroBlock bodies, and a malformed chain of 247 -> 249 would nest
    // them without end. The capture walks that nesting with an explicit frame stack rather than
    // recursing, so a chain up to the cap costs no call-stack depth: a debug build recursing 256
    // bodies deep overflows a 512 KiB secondary-thread stack (SIGBUS), which is where hosts and
    // swift-testing decode. Captured operations are not charged to the operation budget here: a
    // captured body is counted when it executes, and the capture itself is bounded by the input
    // length.
    func captureMacroBody(depth: Int = 0) throws -> Data {
      guard depth < maximumNestingDepth else {
        throw input.malformed("Macro body nesting exceeds \(maximumNestingDepth)")
      }
      enum Frame {
        /// A body being captured, with the containers opened inside it and not yet closed.
        case body(nesting: Int)
        /// A nested MacroCall, whose remaining children are MacroBlocks up to its end.
        case call
      }
      let start = input.offset
      var frames: [Frame] = [.body(nesting: 0)]
      var bodyDepth = depth
      while let frame = frames.last {
        switch frame {
        case .call:
          let childOpcode = try input.u8(NativeSwiftWireField.nestedMacroCallOperation)
          census(childOpcode)
          if childOpcode == NativeSwiftWireOpcode.containerEnd {
            frames.removeLast()
            continue
          }
          guard childOpcode == NativeSwiftWireOpcode.macroBlock else {
            throw NativeSwiftCoreError.unsupported(
              opcode: childOpcode, offset: input.offset - 1,
              reason: "LOOM nested macro calls only support MacroBlock children")
          }
          _ = try input.int(NativeSwiftWireField.nestedMacroBlockIndex)
          guard bodyDepth + 1 < maximumNestingDepth else {
            throw input.malformed("Macro body nesting exceeds \(maximumNestingDepth)")
          }
          bodyDepth += 1
          frames.append(.body(nesting: 0))
        case .body(let nesting):
          let opcodeOffset = input.offset
          let opcode = try input.u8(NativeSwiftWireField.macroBodyOpcode)
          census(opcode)
          if opcode == NativeSwiftWireOpcode.containerEnd {
            frames.removeLast()
            if nesting > 0 {
              frames.append(.body(nesting: nesting - 1))
            } else if frames.isEmpty {
              return input.rawBytes(from: start, to: opcodeOffset)
            } else {
              bodyDepth -= 1
            }
          } else if opcode == NativeSwiftWireOpcode.macroCall {
            // A MacroCall is itself a container: preserve its supplied MacroBlocks and consume its
            // matching end so the surrounding definition's end remains the capture terminator.
            try skipMacroCallHeader()
            frames.append(.call)
          } else if try skipOperationPayload(opcode, at: opcodeOffset, depth: bodyDepth) {
            frames.removeLast()
            frames.append(.body(nesting: nesting + 1))
          }
        }
      }
      preconditionFailure("the outermost body frame returns when it closes")
    }

    /// Reads a `LayoutComputeOperation`'s body up to its `ContainerEnd`.
    ///
    /// The body runs each time the host measures or places the component, so its expressions are
    /// kept here rather than joining the document's frame-time evaluation: they read the bounds
    /// array through `A_DEREF`, which only a layout pass supplies. A float constant is also loaded
    /// into the document's values and a `DynamicFloatList` registered with the document's lists,
    /// as the reference's data pass does for every operation in every container.
    func readLayoutComputeBody() throws -> [NativeSwiftLayoutComputeStep] {
      var steps: [NativeSwiftLayoutComputeStep] = []
      while true {
        operationCount += 1
        guard operationCount <= maximumOperations else {
          throw input.malformed("Operation count exceeds \(maximumOperations)")
        }
        let opcodeOffset = input.offset
        let opcode = try input.u8(NativeSwiftWireField.layoutComputeOperation)
        census(opcode)
        switch opcode {
        case NativeSwiftWireOpcode.containerEnd:
          return steps
        case NativeSwiftWireOpcode.dataFloat:
          let id = try input.int(NativeSwiftWireField.layoutComputeFloatID)
          let word = try input.word(NativeSwiftWireField.layoutComputeFloatValue)
          if NativeSwiftFloatExpression.referenceID(word) == nil {
            let value = Float(bitPattern: word)
            guard value.isFinite else {
              throw input.malformed(
                NativeSwiftDecodeReason.floatValueMustBeFinite)
            }
            if !imageSizeIDs.contains(id) {
              floats[id] = value
              constantIntegerViewByID[id] = RcFloatConversion.integerView(value)
            }
            numericConstants.append(.float(id: id, value: value))
          }
          steps.append(.float(id: id, words: [word], offset: opcodeOffset))
        case NativeSwiftWireOpcode.animatedFloat:
          let id = try input.int(NativeSwiftWireField.layoutComputeExpressionID)
          let lengths = try input.int(NativeSwiftWireField.layoutComputeExpressionLengths)
          let valueCount = lengths & 0xffff
          let animationCount = (lengths >> 16) & 0xffff
          guard animationCount == 0 else {
            throw NativeSwiftCoreError.unsupported(
              opcode: opcode, offset: opcodeOffset,
              reason: "an animated float inside LayoutCompute is not migrated")
          }
          expressionWordCount += valueCount
          guard expressionWordCount <= maximumDecodedExpressionWords else {
            throw input.malformed(NativeSwiftDecodeReason.floatExpressionWorkExceeded)
          }
          var words: [UInt32] = []
          words.reserveCapacity(valueCount)
          for _ in 0..<valueCount {
            words.append(
              try input.word(
                NativeSwiftWireField.layoutComputeExpressionWord))
          }
          steps.append(.float(id: id, words: words, offset: opcodeOffset))
        case NativeSwiftWireOpcode.dynamicFloatList:
          let id = try input.int(NativeSwiftWireField.dynamicFloatListID)
          let length = try input.word(NativeSwiftWireField.dynamicFloatListLength)
          guard dynamicFloatLists[id] == nil else {
            throw input.malformed("Duplicate dynamic float list \(id)")
          }
          dynamicFloatLists[id] = ParsedDynamicFloatList(lengthWord: length, updates: [])
        case NativeSwiftWireOpcode.updateDynamicFloatList:
          let id = try input.int(NativeSwiftWireField.dynamicFloatListID)
          let index = try input.word(NativeSwiftWireField.dynamicFloatListIndex)
          let value = try input.word(NativeSwiftWireField.dynamicFloatListValue)
          steps.append(.update(listID: id, index: index, value: value))
        default:
          throw NativeSwiftCoreError.unsupported(
            opcode: opcode, offset: opcodeOffset,
            reason: "operation inside LayoutCompute is not migrated")
        }
      }
    }

    func skipMacroCallHeader() throws {
      _ = try input.int(NativeSwiftWireField.nestedMacroID)
      let argumentCount = try input.count(
        NativeSwiftWireField.nestedMacroArgumentCount, maximum: maximumProperties)
      for _ in 0..<argumentCount { _ = try input.int(NativeSwiftWireField.nestedMacroArgument) }
    }

    /// Texts a conditional, function or impulse body writes; an action sends them as last written.
    var scopedTextOutputs: Set<Int> = []
    func appendTextOperation(_ operation: ParsedTextOperation) {
      textOperations.append(operation)
      resolutionSteps.append(.text(operation))
      let runsEveryFrame =
        conditionalScopes.isEmpty && impulseScopes.isEmpty && functionScope == nil
      if !runsEveryFrame { scopedTextOutputs.insert(operation.outputID) }
    }

    /// Reads past one captured operation's payload, returning whether it opens a container. The
    /// operations a captured body may hold are the ones listed here; anything else refuses.
    func skipOperationPayload(_ opcode: Int, at opcodeOffset: Int, depth: Int) throws -> Bool {
      switch opcode {
      case NativeSwiftWireOpcode.paintValues:
        let count = try input.count(NativeSwiftWireField.macroPaintWordCount, maximum: 1_024)
        for _ in 0..<count { _ = try input.int(NativeSwiftWireField.macroPaintWord) }
      case NativeSwiftWireOpcode.clipPath, NativeSwiftWireOpcode.drawPath,
        NativeSwiftWireOpcode.macroArgument:
        _ = try input.int("macro clip path id")
      case NativeSwiftWireOpcode.macroCall:
        // captureMacroBody walks nested calls itself; this path serves callers skipping a single
        // top-level operation, so it recurses at most once into the iterative capture.
        try skipMacroCallHeader()
        while true {
          let childOpcode = try input.u8(NativeSwiftWireField.nestedMacroCallOperation)
          census(childOpcode)
          if childOpcode == NativeSwiftWireOpcode.containerEnd { break }
          guard childOpcode == NativeSwiftWireOpcode.macroBlock else {
            throw NativeSwiftCoreError.unsupported(
              opcode: childOpcode, offset: input.offset - 1,
              reason: "LOOM nested macro calls only support MacroBlock children")
          }
          _ = try input.int(NativeSwiftWireField.nestedMacroBlockIndex)
          _ = try captureMacroBody(depth: depth + 1)
        }
      case NativeSwiftOpcodeGroup.fourWordDraws:
        for _ in 0..<4 { _ = try input.word(NativeSwiftWireField.macroDrawingValue) }
      case NativeSwiftWireOpcode.drawBitmap:
        _ = try input.int(NativeSwiftWireField.macroBitmapID)
        for _ in 0..<4 { _ = try input.word("macro bitmap destination") }
        _ = try input.int(NativeSwiftWireField.macroBitmapDescriptionID)
      case NativeSwiftWireOpcode.drawCircle:
        for _ in 0..<3 { _ = try input.word("macro circle value") }
      case NativeSwiftWireOpcode.drawToBitmap:
        // Bitmap id, mode and colour; validated when the captured body executes.
        _ = try input.int(NativeSwiftWireField.macroDrawToBitmapID)
        _ = try input.int(NativeSwiftWireField.macroDrawToBitmapMode)
        _ = try input.int(NativeSwiftWireField.macroDrawToBitmapColor)
      case NativeSwiftWireOpcode.modifierPropertyBundle:
        let version = try input.int("property bundle version")
        guard version == NativeSwiftPropertyKey.wireVersion else {
          throw input.malformed("Unsupported PropertyBundleModifierOperation version: \(version)")
        }
        _ = try input.int("property bundle id")
        _ = try input.int("property bundle parent id")
        let count = try input.int("property bundle count")
        guard count >= 0, count <= NativeSwiftPropertyKey.maxEntries else {
          throw input.malformed("Invalid PropertyBundle entry count: \(count)")
        }
        for _ in 0..<count {
          _ = try input.int("property bundle key")
          _ = try input.int("property bundle value")
        }
      case NativeSwiftWireOpcode.propertyBundleLookup:
        let version = try input.int("property bundle lookup version")
        guard version == NativeSwiftPropertyKey.wireVersion else {
          throw input.malformed("Unsupported PropertyBundleLookupOperation version: \(version)")
        }
        for _ in 0..<4 { _ = try input.int("property bundle lookup field") }
      case NativeSwiftWireOpcode.conditionalOperations:
        _ = try input.u8(NativeSwiftWireField.conditionalType)
        _ = try input.word(NativeSwiftWireField.conditionalLeft)
        _ = try input.word(NativeSwiftWireField.conditionalRight)
        return true
      case NativeSwiftOpcodeGroup.sixWordDraws:
        for _ in 0..<6 { _ = try input.word(NativeSwiftWireField.macroDrawingValue) }
      case NativeSwiftWireOpcode.layoutBox:
        // BoxLayout declares both its component and animation IDs; positioning is plain data.
        for _ in 0..<4 { _ = try input.int("macro box value") }
        return true
      case NativeSwiftOpcodeGroup.matrixStack:
        break
      case NativeSwiftWireOpcode.canvasOperations:
        return true
      case NativeSwiftWireOpcode.macroBlock:
        // A block outside a MacroCall: a container like any other, inert when it executes.
        _ = try input.int(NativeSwiftWireField.macroBlockIndex)
        return true
      default:
        throw NativeSwiftCoreError.unsupported(
          opcode: opcode, offset: opcodeOffset,
          reason: "LOOM macro body operation is not yet structurally migrated")
      }
      return false
    }

    /// Walks a conditional's captured body without running it: counts its direct child
    /// operations, and when `tracePath` is given, traces each nested conditional under it as not
    /// executed, as the reference records every conditional in a branch that did not run.
    ///
    /// Nested skipped bodies are walked with an explicit stack of the bodies they interrupt rather
    /// than by recursion, and no deeper than `maximumNestingDepth`, the bound an executed chain of
    /// conditionals already has: a malformed document can nest them as deep as its length allows,
    /// and recursing once per level overflows a 512 KiB secondary-thread stack. Traces are emitted
    /// in the same depth-first order the recursive walk produced.
    func walkConditionalBody(_ body: Data, tracePath: String?) throws -> Int {
      /// A body whose walk is suspended while a nested conditional's body is walked.
      struct SuspendedBody {
        let input: WireReader
        let path: String
        let nestedIndex: Int
      }
      let saved = input
      let savedRewalking = rewalkingCapturedBody
      input = WireReader(body)
      rewalkingCapturedBody = true
      defer {
        input = saved
        rewalkingCapturedBody = savedRewalking
      }
      var suspended: [SuspendedBody] = []
      var path = tracePath
      var nestedIndex = 0
      var children = 0
      while true {
        if input.isAtEnd {
          guard let outer = suspended.popLast() else { break }
          input = outer.input
          path = outer.path
          nestedIndex = outer.nestedIndex
          continue
        }
        let opcodeOffset = input.offset
        let opcode = try input.u8("conditional body opcode")
        // Only the outermost body's direct children are counted, as the recursive walk returned.
        if suspended.isEmpty { children += 1 }
        if opcode == NativeSwiftWireOpcode.conditionalOperations {
          let type = try input.u8(NativeSwiftWireField.conditionalType)
          let left = NativeSwiftFloatExpression.resolve(
            try input.word(NativeSwiftWireField.conditionalLeft), values: floats)
          let right = NativeSwiftFloatExpression.resolve(
            try input.word(NativeSwiftWireField.conditionalRight), values: floats)
          let inner = try captureMacroBody()
          guard let parentPath = path else { continue }
          let innerPath = "\(parentPath).\(nestedIndex)"
          nestedIndex += 1
          conditionalTraces.append(
            NativeSwiftConditionalTraceSnapshot(
              type: type, left: left, right: right, executed: false, executedChildOps: 0,
              path: innerPath))
          guard suspended.count < maximumNestingDepth else {
            throw input.malformed("Conditional nesting exceeds \(maximumNestingDepth)")
          }
          suspended.append(SuspendedBody(input: input, path: parentPath, nestedIndex: nestedIndex))
          input = WireReader(inner)
          path = innerPath
          nestedIndex = 0
        } else if try skipOperationPayload(opcode, at: opcodeOffset, depth: 0) {
          _ = try captureMacroBody()
        }
      }
      return children
    }

    func captureMacroCallBlocks() throws -> [Int: Data] {
      var blocks: [Int: Data] = [:]
      while true {
        let opcodeOffset = input.offset
        let opcode = try input.u8("macro call operation")
        census(opcode)
        if opcode == NativeSwiftWireOpcode.containerEnd { return blocks }
        guard opcode == NativeSwiftWireOpcode.macroBlock else {
          throw NativeSwiftCoreError.unsupported(
            opcode: opcode, offset: opcodeOffset,
            reason: "LOOM macro calls only support MacroBlock children")
        }
        let index = try input.int(NativeSwiftWireField.macroBlockIndex)
        guard blocks[index] == nil else { throw input.malformed("Duplicate macro block \(index)") }
        blocks[index] = try captureMacroBody()
      }
    }

    func remappedMacroBody(_ body: Data, mappings initialMappings: [Int: Int]) throws -> Data {
      var reader = WireReader(body)
      var output = [UInt8](body)
      var mappings = initialMappings
      func replaceWord(at offset: Int, with word: UInt32) {
        output[offset] = UInt8(truncatingIfNeeded: word >> 24)
        output[offset + 1] = UInt8(truncatingIfNeeded: word >> 16)
        output[offset + 2] = UInt8(truncatingIfNeeded: word >> 8)
        output[offset + 3] = UInt8(truncatingIfNeeded: word)
      }
      func replaceID(at offset: Int, with value: Int) {
        replaceWord(at: offset, with: UInt32(bitPattern: Int32(value)))
      }
      func remapFloatReference(at offset: Int) throws {
        let word = try reader.word(NativeSwiftWireField.macroDrawingValue)
        if let id = NativeSwiftFloatExpression.referenceID(word), let replacement = mappings[id] {
          replaceWord(
            at: offset,
            with: (word & ~UInt32(0x003f_ffff)) | UInt32(truncatingIfNeeded: replacement))
        }
      }
      func declaredID(at offset: Int, name: String) throws {
        let id = try reader.int(name)
        if let replacement = mappings[id] {
          replaceID(at: offset, with: replacement)
          return
        }
        // `declareId` in the canonical LOOM reader preserves system globals, then allocates a
        // distinct ID for every declaration read while expanding a macro (including regular IDs).
        guard id > NativeSwiftLoomID.lastSystemGlobal, id != -1 else { return }
        guard nextMacroGeneratedID <= 0x003f_ffff else {
          throw input.malformed("LOOM macro generated-id range is exhausted")
        }
        let replacement = nextMacroGeneratedID
        nextMacroGeneratedID += 1
        mappings[id] = replacement
        replaceID(at: offset, with: replacement)
      }
      while !reader.isAtEnd {
        let opcodeOffset = reader.offset
        let opcode = try reader.u8(NativeSwiftWireField.macroBodyOpcode)
        switch opcode {
        case NativeSwiftWireOpcode.clipPath:
          // Only the packed path id is remapped; the region operation above it is kept.
          let operandOffset = reader.offset
          let operand = try reader.int("macro clip path operand")
          let mask = NativeSwiftClipPathOperand.pathIDMask
          if let replacement = mappings[operand & mask] {
            replaceID(at: operandOffset, with: (operand & ~mask) | (replacement & mask))
          }
        case NativeSwiftWireOpcode.drawPath:
          let idOffset = reader.offset
          let id = try reader.int("macro path id")
          if let replacement = mappings[id] { replaceID(at: idOffset, with: replacement) }
        case NativeSwiftWireOpcode.macroCall:
          // The nested call's own expansion performs the next level of parameter rewrite after
          // this parent body is resumed. Its MacroBlock children and their contents follow inline
          // and are rewritten by this same walk: the reference inflates a block's operations with
          // the enclosing body's remap context, and a MacroArgument later inserts them as they are.
          _ = try reader.int(NativeSwiftWireField.nestedMacroID)
          let argumentCount = try reader.count(
            NativeSwiftWireField.nestedMacroArgumentCount, maximum: maximumProperties)
          for _ in 0..<argumentCount {
            let argumentOffset = reader.offset
            let argument = try reader.int(NativeSwiftWireField.nestedMacroArgument)
            if let replacement = mappings[argument] {
              replaceID(at: argumentOffset, with: replacement)
            }
          }
        case NativeSwiftWireOpcode.macroBlock:
          // Only the slot index, which names a parameter position rather than an id.
          _ = try reader.int(NativeSwiftWireField.macroBlockIndex)
        case NativeSwiftWireOpcode.paintValues:
          let count = try reader.count(NativeSwiftWireField.macroPaintWordCount, maximum: 1_024)
          for _ in 0..<count { _ = try reader.int(NativeSwiftWireField.macroPaintWord) }
        case NativeSwiftWireOpcode.macroArgument:
          _ = try reader.int(NativeSwiftWireField.macroArgumentIndex)
        case NativeSwiftOpcodeGroup.fourWordDraws:
          for _ in 0..<4 {
            let offset = reader.offset
            try remapFloatReference(at: offset)
          }
        case NativeSwiftWireOpcode.drawBitmap:
          _ = try reader.int(NativeSwiftWireField.macroBitmapID)
          for _ in 0..<4 {
            let offset = reader.offset
            try remapFloatReference(at: offset)
          }
          _ = try reader.int(NativeSwiftWireField.macroBitmapDescriptionID)
        case NativeSwiftWireOpcode.drawCircle:
          for _ in 0..<3 {
            let offset = reader.offset
            try remapFloatReference(at: offset)
          }
        case NativeSwiftWireOpcode.drawToBitmap:
          // AndroidX `DrawToBitmap.read` takes the bitmap id with `readId()`, which a LOOM
          // expansion resolves through its remap context: the whole word, as a parameter names it.
          // Mode and colour are plain `readInt()`s.
          let idOffset = reader.offset
          let id = try reader.int(NativeSwiftWireField.macroDrawToBitmapID)
          if let replacement = mappings[id] { replaceID(at: idOffset, with: replacement) }
          _ = try reader.int(NativeSwiftWireField.macroDrawToBitmapMode)
          _ = try reader.int(NativeSwiftWireField.macroDrawToBitmapColor)
        case NativeSwiftOpcodeGroup.sixWordDraws:
          for _ in 0..<6 {
            let offset = reader.offset
            try remapFloatReference(at: offset)
          }
        case NativeSwiftWireOpcode.layoutBox:
          let componentOffset = reader.offset
          try declaredID(at: componentOffset, name: "macro box component id")
          let animationOffset = reader.offset
          try declaredID(at: animationOffset, name: "macro box animation id")
          _ = try reader.int("macro box horizontal positioning")
          _ = try reader.int("macro box vertical positioning")
        case NativeSwiftOpcodeGroup.matrixStack:
          break
        case NativeSwiftWireOpcode.conditionalOperations:
          // A conditional opens a container whose body follows inline; only its two condition
          // words can name a parameter (a loop conditioning on its own index is the usual case).
          _ = try reader.u8("macro conditional type")
          for _ in 0..<2 {
            let offset = reader.offset
            try remapFloatReference(at: offset)
          }
        case NativeSwiftWireOpcode.canvasOperations:
          break
        case NativeSwiftWireOpcode.modifierPropertyBundle:
          let version = try reader.int("macro property bundle version")
          guard version == NativeSwiftPropertyKey.wireVersion else {
            throw input.malformed(
              "Unsupported PropertyBundleModifierOperation version: \(version)")
          }
          _ = try reader.int("macro property bundle id")
          _ = try reader.int("macro property bundle parent id")
          let count = try reader.int("macro property bundle count")
          guard count >= 0, count <= NativeSwiftPropertyKey.maxEntries else {
            throw input.malformed("Invalid PropertyBundle entry count: \(count)")
          }
          for _ in 0..<count {
            _ = try reader.int("macro property bundle key")
            _ = try reader.int("macro property bundle value")
          }
        case NativeSwiftWireOpcode.propertyBundleLookup:
          let version = try reader.int("macro property bundle lookup version")
          guard version == NativeSwiftPropertyKey.wireVersion else {
            throw input.malformed(
              "Unsupported PropertyBundleLookupOperation version: \(version)")
          }
          let outputOffset = reader.offset
          try declaredID(at: outputOffset, name: "macro property bundle lookup output id")
          let componentOffset = reader.offset
          let componentID = try reader.int("macro property bundle lookup component id")
          if componentID != NativeSwiftPropertyKey.selfComponentID,
            let replacement = mappings[componentID]
          {
            replaceID(at: componentOffset, with: replacement)
          }
          _ = try reader.int("macro property bundle lookup property id")
          _ = try reader.int("macro property bundle lookup default value")
        case NativeSwiftWireOpcode.containerEnd:
          // Container ends carry no IDs. Component containers inside a macro body retain their
          // own terminator after capture, so the expanded stream must preserve it verbatim.
          break
        default:
          throw NativeSwiftCoreError.unsupported(
            opcode: opcode, offset: opcodeOffset,
            reason: "LOOM macro parameter remapping is not migrated for this operation")
        }
      }
      return Data(output)
    }

    func remappedMacroBody(_ definition: MacroDefinition, arguments: [Int]) throws -> Data {
      guard definition.parameterIDs.count == arguments.count else {
        throw input.malformed(
          "Macro expects \(definition.parameterIDs.count) arguments, got \(arguments.count)")
      }
      // A definition may name the same parameter id twice; `uniqueKeysWithValues` trapped on it.
      var mappings: [Int: Int] = [:]
      for (parameterID, argument) in zip(definition.parameterIDs, arguments) {
        guard mappings.updateValue(argument, forKey: parameterID) == nil else {
          throw input.malformed("Macro parameter id \(parameterID) is repeated")
        }
      }
      return try remappedMacroBody(definition.body, mappings: mappings)
    }

    /// Charges an expansion being unrolled against the document's budgets as it grows, so an
    /// amplifying loop fails while it is still small rather than after it has been built.
    ///
    /// `operations` is a floor on what the expansion will execute: every non-empty pass runs at
    /// least one operation, and each one counts against `maximumOperations` when it runs. Failing
    /// here therefore reports the same limit the document would reach later, only sooner.
    func chargeExpansion(operations: Int, bytes: Int) throws {
      guard operations <= maximumOperations - operationCount else {
        throw input.malformed("Operation count exceeds \(maximumOperations)")
      }
      guard bytes <= maximumExpandedBytes - expandedBytes else {
        throw input.malformed("LOOM expansion exceeds \(maximumExpandedBytes) bytes")
      }
    }

    while true {
      if input.isAtEnd {
        guard let suspended = suspendedInputs.popLast() else { break }
        while let scope = conditionalScopes.last, scope.depth > suspendedInputs.count {
          conditionalScopes.removeLast()
        }
        input = suspended.input
        macroBlocks = suspended.blocks
        continue
      }
      operationCount += 1
      guard operationCount <= maximumOperations else {
        throw input.malformed("Operation count exceeds \(maximumOperations)")
      }
      let opcodeOffset = input.offset
      let opcode = try input.u8("opcode")
      census(opcode)
      let impulseScope = impulseScopes.last
      let frameEffectCountBeforeOperation = frameEffects.count
      if functionScope != nil, !functionBodyOpcodes.contains(opcode) {
        throw NativeSwiftCoreError.unsupported(
          opcode: opcode, offset: opcodeOffset,
          reason: "operation inside a FloatFunctionDefine body is not migrated")
      }
      if isTopLevelOperation(opcode) { linkedTopLevelOperationCount += 1 }
      switch opcode {
      case NativeSwiftWireOpcode.conditionalOperations:
        let type = Int(try input.u8(NativeSwiftWireField.conditionalType))
        let leftWord = try input.word(NativeSwiftWireField.conditionalLeft)
        let rightWord = try input.word(NativeSwiftWireField.conditionalRight)
        let body = try captureMacroBody()
        let left = NativeSwiftFloatExpression.resolve(leftWord, values: floats)
        let right = NativeSwiftFloatExpression.resolve(rightWord, values: floats)
        let executed: Bool
        switch type {
        case NativeSwiftConditionalType.equal: executed = left == right
        case NativeSwiftConditionalType.notEqual: executed = left != right
        case NativeSwiftConditionalType.lessThan: executed = left < right
        case NativeSwiftConditionalType.lessThanOrEqual: executed = left <= right
        case NativeSwiftConditionalType.greaterThan: executed = left > right
        case NativeSwiftConditionalType.greaterThanOrEqual: executed = left >= right
        case NativeSwiftConditionalType.changed: executed = left != 0 || right != 0
        default: executed = false
        }
        // Paths are the reference's: the n-th conditional at top level is "n", and the m-th
        // conditional directly inside it is "n.m".
        let path: String
        if let scope = conditionalScopes.last {
          path = "\(scope.path).\(scope.next)"
          conditionalScopes[conditionalScopes.count - 1].next += 1
        } else {
          path = String(conditionalIndex)
          conditionalIndex += 1
        }
        // A skipped body's nested conditionals are traced by the walk, after this one.
        let traceIndex = conditionalTraces.count
        let childOps = try walkConditionalBody(body, tracePath: executed ? nil : path)
        conditionalTraces.insert(
          NativeSwiftConditionalTraceSnapshot(
            type: type, left: left, right: right, executed: executed,
            executedChildOps: executed ? childOps : 0, path: path),
          at: traceIndex)
        if executed {
          guard suspendedInputs.count < maximumNestingDepth else {
            throw input.malformed("Conditional nesting exceeds \(maximumNestingDepth)")
          }
          suspendedInputs.append(
            MacroExpansionFrame(input: input, blocks: macroBlocks, splicesIntoEnclosingList: false))
          input = WireReader(body)
          conditionalScopes.append(
            ConditionalScope(path: path, next: 0, depth: suspendedInputs.count))
        }
      case NativeSwiftWireOpcode.componentStart:
        // Legacy ComponentStart. Retain its structure; modern documents use 200...205.
        let kind = try input.int("legacy component kind")
        let componentID = try input.int("legacy component id")
        _ = try input.word("legacy component width")
        _ = try input.word("legacy component height")
        let node = ParsedNode(kind: .box, componentID: componentID)
        node.componentKind = "LegacyComponent\(kind)"
        try begin(node)
      case NativeSwiftWireOpcode.skip:  // Parse-time conditional section skip.
        let condition = try input.int("skip condition")
        let value = try input.int("skip value")
        let length = try input.count("skip length", maximum: maximumStringBytes)
        let shouldSkip: Bool
        typealias Condition = NativeSwiftSkipCondition
        switch condition {
        case Condition.apiLessThan: shouldSkip = Condition.libraryAPILevel < value
        case Condition.apiGreaterThan: shouldSkip = Condition.libraryAPILevel > value
        case Condition.apiEqualTo: shouldSkip = Condition.libraryAPILevel == value
        case Condition.apiNotEqualTo: shouldSkip = Condition.libraryAPILevel != value
        case Condition.profileIncludes: shouldSkip = (Condition.profile & value) != 0
        case Condition.profileExcludes: shouldSkip = (Condition.profile & value) == 0
        default: shouldSkip = false  // An unknown condition never skips, as in AndroidX.
        }
        if shouldSkip { _ = try input.rawData("skipped operation section", length: length) }
      case NativeSwiftWireOpcode.referencedOperations:
        // ReferencedOperations definition container.
        let referenceID = try input.int(NativeSwiftWireField.referencedOperationsID)
        guard referencedOperations[referenceID] == nil else {
          throw input.malformed("Duplicate referenced operations \(referenceID)")
        }
        referencedOperations[referenceID] = try captureMacroBody()
      case NativeSwiftWireOpcode.includeReferencedOperations:
        // Inline a previously captured ReferencedOperations body.
        let referenceID = try input.int(NativeSwiftWireField.referencedOperationsID)
        guard let body = referencedOperations[referenceID] else {
          throw input.malformed("Missing referenced operations \(referenceID)")
        }
        guard suspendedInputs.count < maximumNestingDepth else {
          throw input.malformed("Structural expansion nesting exceeds \(maximumNestingDepth)")
        }
        suspendedInputs.append(
          MacroExpansionFrame(input: input, blocks: macroBlocks, splicesIntoEnclosingList: true))
        input = WireReader(body)
      case NativeSwiftWireOpcode.macroForEach:
        // Expand a template body once for each ID in a DataListIds collection.
        let collectionID = try input.int("pattern foreach collection id")
        let localItemID = try input.int("pattern foreach local item id")
        let body = try captureMacroBody()
        guard let ids = idLists[collectionID] else {
          throw input.malformed("Missing pattern foreach collection \(collectionID)")
        }
        var expanded = Data()
        var expandedOperations = 0
        for id in ids {
          let pass = try remappedMacroBody(body, mappings: [localItemID: id])
          if !pass.isEmpty { expandedOperations += 1 }
          try chargeExpansion(operations: expandedOperations, bytes: expanded.count + pass.count)
          expanded.append(pass)
        }
        expandedBytes += expanded.count
        guard suspendedInputs.count < maximumNestingDepth else {
          throw input.malformed("LOOM expansion nesting exceeds \(maximumNestingDepth)")
        }
        suspendedInputs.append(
          MacroExpansionFrame(input: input, blocks: macroBlocks, splicesIntoEnclosingList: true))
        input = WireReader(expanded)
      case NativeSwiftWireOpcode.loopStart:
        // AndroidX's ascending loop: `index < until`, stepping by `step`, with the index variable
        // set before each pass. This core unrolls it: each pass is the body with the index bound
        // to a constant of its own, so a draw in pass n reads n rather than the final value.
        // Bounds are read when the loop is; a bound that is not known then refuses the document
        // rather than unrolling to the wrong count.
        let indexID = try input.int("loop index id")
        let words = try (0..<3).map { _ in try input.word("loop bound") }
        let body = try captureMacroBody()
        let bounds = try words.map { word -> Float in
          if let id = NativeSwiftFloatExpression.referenceID(word), floats[id] == nil {
            throw NativeSwiftCoreError.unsupported(
              opcode: opcode, offset: opcodeOffset, reason: "loop bound \(id) is not a constant")
          }
          return NativeSwiftFloatExpression.resolve(word, values: floats)
        }
        let (from, step, until) = (bounds[0], bounds[1], bounds[2])
        guard from.isFinite, step.isFinite, until.isFinite else {
          throw input.malformed("Loop bounds and step must be finite")
        }
        var expanded = Data()
        func appendConstant(_ id: Int, _ value: Float) {
          var bytes = [UInt8(NativeSwiftWireOpcode.dataFloat)]
          for word in [UInt32(bitPattern: Int32(id)), value.bitPattern] {
            bytes += [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: word >> $0) }
          }
          expanded.append(contentsOf: bytes)
        }
        if from < until {
          guard step > 0 else { throw input.malformed("Loop step must be positive") }
          var value = from
          var passes = 0
          var expandedOperations = 0
          while value < until {
            passes += 1
            guard passes <= maximumLoopPasses else {
              throw input.malformed(loopPassLimitReason)
            }
            let passStart = expanded.count
            if indexID == 0 {
              expanded.append(body)
            } else {
              guard nextMacroGeneratedID <= 0x003f_ffff else {
                throw input.malformed("LOOM macro generated-id range is exhausted")
              }
              let passID = nextMacroGeneratedID
              nextMacroGeneratedID += 1
              appendConstant(passID, value)
              expanded.append(try remappedMacroBody(body, mappings: [indexID: passID]))
            }
            let next = value + step
            guard next > value else { throw input.malformed("Loop step does not advance") }
            // After the loop the index holds the last value it was given, as in the reference.
            if indexID != 0, next >= until { appendConstant(indexID, value) }
            if expanded.count > passStart { expandedOperations += 1 }
            try chargeExpansion(operations: expandedOperations, bytes: expanded.count)
            value = next
          }
        }
        expandedBytes += expanded.count
        guard suspendedInputs.count < maximumNestingDepth else {
          throw input.malformed("LOOM expansion nesting exceeds \(maximumNestingDepth)")
        }
        suspendedInputs.append(
          MacroExpansionFrame(input: input, blocks: macroBlocks, splicesIntoEnclosingList: false))
        input = WireReader(expanded)
      case NativeSwiftWireOpcode.macroArgument:
        // Insert the block supplied to the enclosing MacroCall.
        let index = try input.int(NativeSwiftWireField.macroArgumentIndex)
        guard let block = macroBlocks[index] else {
          throw input.malformed("Missing macro block \(index)")
        }
        guard suspendedInputs.count < maximumNestingDepth else {
          throw input.malformed("LOOM expansion nesting exceeds \(maximumNestingDepth)")
        }
        suspendedInputs.append(
          MacroExpansionFrame(input: input, blocks: macroBlocks, splicesIntoEnclosingList: true))
        input = WireReader(block)
      case NativeSwiftWireOpcode.macroDefine:
        // Macro definition. Definitions are structural and do not execute their body.
        let macroID = try input.int(NativeSwiftWireField.macroID)
        let parameterCount = try input.count("macro parameter count", maximum: maximumProperties)
        let parameterIDs = try (0..<parameterCount).map { _ in try input.int("macro parameter id") }
        let bodySize = try input.count("macro body size", maximum: maximumStringBytes)
        let body: Data
        if bodySize == 0 {
          body = try captureMacroBody()
        } else {
          body = try input.rawData("macro body", length: bodySize)
          // `PatternDefine` is a container: AndroidX's `endPatternDefine` writes the body's length
          // into the header and then a ContainerEnd after the body, which the length leaves out.
          if definitionEnds.consumes,
            input.consumeByte(ifEqualTo: NativeSwiftWireOpcode.containerEnd)
          {
            definitionEnds.consumed += 1
            census(NativeSwiftWireOpcode.containerEnd)
          }
        }
        guard macroDefinitions[macroID] == nil else {
          throw input.malformed("Duplicate macro definition \(macroID)")
        }
        macroDefinitions[macroID] = MacroDefinition(parameterIDs: parameterIDs, body: body)
      case NativeSwiftWireOpcode.macroCall:  // Macro call container.
        let macroID = try input.int(NativeSwiftWireField.macroID)
        let argumentCount = try input.count("macro argument count", maximum: maximumProperties)
        let arguments = try (0..<argumentCount).map { _ in try input.int("macro argument id") }
        guard let definition = macroDefinitions[macroID] else {
          throw input.malformed("Missing macro definition \(macroID)")
        }
        let callBlocks = try captureMacroCallBlocks()
        guard suspendedInputs.count < maximumNestingDepth else {
          throw input.malformed("LOOM expansion nesting exceeds \(maximumNestingDepth)")
        }
        suspendedInputs.append(
          MacroExpansionFrame(input: input, blocks: macroBlocks, splicesIntoEnclosingList: true))
        input = WireReader(try remappedMacroBody(definition, arguments: arguments))
        macroBlocks = callBlocks
      case NativeSwiftWireOpcode.paintValues:  // Paint data
        let count = try input.count("paint word count", maximum: 1_024)
        var words: [Int] = []
        words.reserveCapacity(count)
        for _ in 0..<count { words.append(try input.int("paint word")) }
        try applyPaint(words, to: &paint, input: input)
      case NativeSwiftWireOpcode.dataShader:
        // Runtime shader resource; retain names for decoded-operation records.
        let shaderID = try input.int("shader id")
        _ = try input.int("shader text id")
        let sizes = UInt32(bitPattern: Int32(try input.int("shader uniform sizes")))
        guard sizes >> 24 == 0 else { throw input.malformed("Invalid shader uniform sizes") }
        var names: Set<String> = []
        for _ in 0..<(sizes & 0xff) {
          names.insert(try input.utf8("shader float uniform name", maximum: maximumStringBytes))
          let count = try input.count("shader float uniform value count", maximum: 1_024)
          for _ in 0..<count { _ = try input.word("shader float uniform value") }
        }
        for _ in 0..<((sizes >> 8) & 0xff) {
          names.insert(try input.utf8("shader int uniform name", maximum: maximumStringBytes))
          let count = try input.count("shader int uniform value count", maximum: 1_024)
          for _ in 0..<count { _ = try input.int("shader int uniform value") }
        }
        for _ in 0..<((sizes >> 16) & 0xff) {
          names.insert(try input.utf8("shader bitmap uniform name", maximum: maximumStringBytes))
          _ = try input.int("shader bitmap uniform id")
        }
        shaderUniformNames[shaderID] = names
      case NativeSwiftWireOpcode.clipPath:  // Clip path
        // One packed operand: the path id below the region operation. Reading the whole word as
        // the id found no path for any region but REPLACE (0), which refused the document.
        let operand = try input.int("clip path operand")
        let id = operand & NativeSwiftClipPathOperand.pathIDMask
        let regionOp = operand >> NativeSwiftClipPathOperand.regionOpShift
        guard let path = paths[id] else { throw input.malformed("Missing path \(id)") }
        // The region operation travels as the command's one literal value, so the hosts read it
        // beside the path the way the other clip and matrix commands read their operands.
        try drawingNode().commands.append(
          ParsedDrawCommand(
            kind: NativeSwiftDrawKind.clipPath, words: [Float(regionOp).bitPattern], paint: paint,
            path: path))
      case NativeSwiftWireOpcode.clipRect:  // Clip rectangle
        let words = try (0..<4).map { _ in try input.word("clip rectangle value") }
        try drawingNode().commands.append(
          ParsedDrawCommand(kind: NativeSwiftDrawKind.clipRect, words: words, paint: paint))
      case NativeSwiftWireOpcode.drawRect:  // Draw rectangle
        let words = try (0..<4).map { _ in try input.word("draw rectangle value") }
        try drawingNode().commands.append(
          ParsedDrawCommand(kind: NativeSwiftDrawKind.rect, words: words, paint: paint))
      case NativeSwiftWireOpcode.drawText:
        let textID = try input.int("draw text id")
        let start = try input.int("draw text start")
        let end = try input.int("draw text end")
        _ = try input.int("draw text context start")
        _ = try input.int("draw text context end")
        let x = try input.word("draw text x")
        let y = try input.word("draw text y")
        let rtl = Int(try input.u8("draw text rtl"))
        // Drawn as anchored text with no pan: x at the start of the text, and the id-0 NaN
        // `panY` that keeps y as the baseline (`NativeSwiftAnchoredText.baseline`).
        try drawingNode().commands.append(
          ParsedDrawCommand(
            kind: NativeSwiftDrawKind.text,
            words: [x, y, Float(-1).bitPattern, Float.nan.bitPattern],
            paint: paint, textID: textID, textStart: start, textEnd: end, textFlags: rtl,
            nanSentinelIndices: [3]))
      case NativeSwiftWireOpcode.drawTextAnchored:
        let textID = try input.int("draw anchored text id")
        let words = try (0..<4).map { _ in try input.word("draw anchored text value") }
        let flags = try input.int("draw anchored text flags")
        try drawingNode().commands.append(
          ParsedDrawCommand(
            kind: NativeSwiftDrawKind.text, words: words, paint: paint, textID: textID,
            textFlags: flags, nanSentinelIndices: [3]))
      case NativeSwiftWireOpcode.drawTextOnPath:
        let textID = try input.int("draw text path text id")
        let pathID = try input.int("draw text path id")
        guard let path = paths[pathID] else { throw input.malformed("Missing text path \(pathID)") }
        let vertical = try input.word("draw text path vertical offset")
        let horizontal = try input.word("draw text path horizontal offset")
        try drawingNode().commands.append(
          ParsedDrawCommand(
            kind: NativeSwiftDrawKind.textOnPath, words: [horizontal, vertical], paint: paint,
            path: path, textID: textID))
      case NativeSwiftWireOpcode.drawTextOnCircle:
        // AndroidX `DrawTextOnCircle.read`: textId, centerX, centerY, radius, startAngle,
        // warpRadiusOffset, then the alignment and placement bytes.
        let textID = try input.int("draw text circle text id")
        let geometry = try (0..<NativeSwiftTextOnCircle.ValueIndex.geometryCount).map { _ in
          try input.word("draw text circle value")
        }
        let alignment = try input.u8("draw text circle alignment")
        let placement = try input.u8("draw text circle placement")
        // Carried as literal floats after the geometry, in `ValueIndex` order.
        let words = geometry + [Float(alignment).bitPattern, Float(placement).bitPattern]
        try drawingNode().commands.append(
          ParsedDrawCommand(
            kind: NativeSwiftDrawKind.textOnCircle, words: words, paint: paint, textID: textID))
      case NativeSwiftWireOpcode.drawBitmap:
        let imageID = try input.int("draw bitmap image id")
        guard let bitmap = images[imageID] else {
          throw input.malformed("Missing bitmap \(imageID)")
        }
        let destination = try (0..<4).map { _ in try input.word("draw bitmap destination") }
        let descriptionID = try input.int("draw bitmap content description id")
        try drawingNode().commands.append(
          ParsedDrawCommand(
            kind: NativeSwiftDrawKind.bitmap, words: [], paint: paint,
            image: ParsedImageDraw(
              imageID: imageID,
              source: [0, 0, Float(bitmap.width).bitPattern, Float(bitmap.height).bitPattern],
              destination: destination, scaleType: NativeSwiftImageScaleType.fillBounds,
              scaleFactor: Float(1).bitPattern,
              contentDescriptionID: descriptionID,
              sourceIsWholeBitmap: bitmap.isDrawnWhole)))
      case NativeSwiftWireOpcode.drawBitmapScaled:
        // Draw bitmap with explicit source, destination and scale mode.
        let imageID = try input.int("scaled bitmap image id")
        guard let bitmap = images[imageID] else {
          throw input.malformed("Missing bitmap \(imageID)")
        }
        let source = try (0..<4).map { _ in try input.word("scaled bitmap source") }
        let destination = try (0..<4).map { _ in try input.word("scaled bitmap destination") }
        let scaleType = try input.int("scaled bitmap scale type")
        guard (NativeSwiftImageScaleType.none...NativeSwiftImageScaleType.fixed).contains(scaleType)
        else {
          throw input.malformed("Invalid bitmap scale type")
        }
        let scaleFactor = try input.word("scaled bitmap scale factor")
        let descriptionID = try input.int("scaled bitmap content description id")
        // Keep the resource validation aligned with DrawBitmap even though this operation carries
        // its source rectangle explicitly.
        guard bitmap.width > 0, bitmap.height > 0 else {
          throw input.malformed("Invalid bitmap dimensions")
        }
        try drawingNode().commands.append(
          ParsedDrawCommand(
            kind: NativeSwiftDrawKind.bitmap, words: [], paint: paint,
            image: ParsedImageDraw(
              imageID: imageID, source: source, destination: destination, scaleType: scaleType,
              scaleFactor: scaleFactor, contentDescriptionID: descriptionID)))
      case NativeSwiftWireOpcode.drawBitmapInt:
        try drawingNode().commands.append(
          intBitmapDraw(input: &input, images: images, paint: paint))
      case NativeSwiftWireOpcode.drawToBitmap:
        // AndroidX `DrawToBitmap(bitmapId, mode, color)`: later drawing goes to the declared
        // bitmap, or back to the canvas for id 0. The id word is read as `PaintOperation.getId`
        // reads it: the low sixteen bits, unless the dereference bit makes them an integer
        // variable, which this core does not resolve at draw time.
        let rawBitmapID = try input.int("draw to bitmap id")
        let mode = try input.int("draw to bitmap mode")
        let colorWord = try input.int("draw to bitmap color")
        let color = UInt32(bitPattern: Int32(truncatingIfNeeded: colorWord))
        guard rawBitmapID & NativeSwiftDrawToBitmapID.pointerDereference == 0 else {
          throw NativeSwiftCoreError.unsupported(
            opcode: opcode, offset: opcodeOffset,
            reason: "DrawToBitmap through an integer variable is not migrated")
        }
        let bitmapID = rawBitmapID & NativeSwiftDrawToBitmapID.valueMask
        var width = 0
        var height = 0
        var isComponentBuffer = false
        var bufferComponentID = NativeSwiftComponentOffscreenBuffer.activeComponent
        if bitmapID != NativeSwiftDrawToBitmapID.mainCanvas {
          // The reference `requireNonNull`s the bitmap, so an undeclared one is a document error.
          guard let bitmap = images[bitmapID] else {
            throw input.malformed("Missing bitmap \(bitmapID)")
          }
          width = bitmap.width
          height = bitmap.height
          // A component offscreen buffer's declared size is a placeholder: the host sizes it to its
          // component when drawing is redirected into it, within the reference's own bounds
          // (`NativeSwiftComponentOffscreenBuffer`). It counts as a target here like any other.
          isComponentBuffer = bitmap.isComponentOffscreenBuffer
          if isComponentBuffer {
            bufferComponentID = NativeSwiftComponentOffscreenBuffer.componentID(
              payload: bitmap.data)
          }
          if !offscreenTargetIDs.contains(bitmapID) {
            guard offscreenTargetIDs.count < 64 else {
              throw input.malformed("DrawToBitmap exceeds 64 offscreen targets")
            }
            // Declared dimensions are at most 4096 each, so this sum cannot overflow.
            guard offscreenTargetPixels + width * height <= 16_777_216 else {
              throw input.malformed("DrawToBitmap exceeds 16777216 offscreen pixels")
            }
            offscreenTargetIDs.insert(bitmapID)
            offscreenTargetPixels += width * height
          }
        }
        // `MODE_COMPONENT_ID`: the colour word names the component the target captures, and the
        // target is erased to transparent. On the canvas redirect the reference ignores the mode.
        let capturesComponent =
          bitmapID != NativeSwiftDrawToBitmapID.mainCanvas
          && mode & NativeSwiftDrawToBitmapMode.componentID != 0
        try drawingNode().commands.append(
          ParsedDrawCommand(
            kind: NativeSwiftDrawKind.drawToBitmap, words: [], paint: paint,
            offscreenTarget: NativeSwiftOffscreenTargetSnapshot(
              bitmapID: bitmapID, mode: mode, colorARGB: capturesComponent ? 0 : color,
              width: width, height: height, isComponentBuffer: isComponentBuffer,
              bufferComponentID: bufferComponentID,
              capturedComponentID: capturesComponent ? colorWord : nil)))
      case NativeSwiftWireOpcode.drawCircle:  // Draw circle
        let words = try (0..<3).map { _ in try input.word("draw circle value") }
        try drawingNode().commands.append(
          ParsedDrawCommand(kind: NativeSwiftDrawKind.circle, words: words, paint: paint))
      case NativeSwiftWireOpcode.drawLine:  // Draw line
        let words = try (0..<4).map { _ in try input.word("draw line value") }
        try drawingNode().commands.append(
          ParsedDrawCommand(kind: NativeSwiftDrawKind.line, words: words, paint: paint))
      case NativeSwiftWireOpcode.drawRoundRect:  // Draw rounded rectangle
        let words = try (0..<6).map { _ in try input.word("draw rounded rectangle value") }
        try drawingNode().commands.append(
          ParsedDrawCommand(kind: NativeSwiftDrawKind.roundRect, words: words, paint: paint))
      case NativeSwiftWireOpcode.drawSector:  // Draw sector
        let words = try (0..<6).map { _ in try input.word("draw sector value") }
        try drawingNode().commands.append(
          ParsedDrawCommand(kind: NativeSwiftDrawKind.sector, words: words, paint: paint))
      case NativeSwiftWireOpcode.drawOval:  // Draw oval
        let words = try (0..<4).map { _ in try input.word("draw oval value") }
        try drawingNode().commands.append(
          ParsedDrawCommand(kind: NativeSwiftDrawKind.oval, words: words, paint: paint))
      case NativeSwiftWireOpcode.modifierClipRect:  // Clip to the component's bounds
        // No payload. The reference clips to the component's laid-out width and height at paint
        // time, taking them from layout rather than the wire, so all this has to record is that the
        // component clips at all.
        let node = try nodeTakingOperation(stack, input: input)
        node.clipsToBounds = true
        node.pressSteps.append(.clip(chainPosition: node.layoutModifiers.count))
      case NativeSwiftWireOpcode.modifierGraphicsLayer:  // Graphics layer
        // INT length, then that many [INT tag, value] pairs. The tag's low 10 bits are the
        // attribute id and bits 10-11 its data type: 1 is a float, anything else an int.
        let attributeCount = try input.count("graphics layer attribute count", maximum: 64)
        for _ in 0..<attributeCount {
          let tag = try input.int("graphics layer tag")
          let word = try input.word("graphics layer value")
          let attribute = tag & 0x3ff
          let isFloat = (tag >> 10) & 0x3 == NativeSwiftGraphicsLayerValueType.float
          let value =
            isFloat
            ? NativeSwiftFloatExpression.resolve(word, values: [:])
            : Float(Int32(bitPattern: word))
          try nodeTakingOperation(stack, input: input).graphicsLayer[attribute] = value
        }
      case NativeSwiftWireOpcode.modifierRoundedClipRect:  // Rounded clip rectangle
        let node = try nodeTakingOperation(stack, input: input)
        node.cornerRadiusWords = try (0..<4).map { _ in
          try input.word(
            NativeSwiftWireField.cornerRadius)
        }
        let position = node.layoutModifiers.count
        node.pressSteps.append(.clip(chainPosition: position))
        // A layer can't cut inside the box behind a paint or a scroll.
        let isFirstToPaint =
          node.backgroundARGB == nil && node.backgroundColorID == nil && node.scrollDirection == nil
        if node.roundedClip == .none { backgroundsAfterClips.append(nil) }
        node.roundedClip = isFirstToPaint ? .inside(position: position) : .misplaced
      case NativeSwiftWireOpcode.modifierClick:  // Click modifier encloses its action operations.
        let node = try nodeTakingOperation(stack, input: input)
        node.isClickable = true
        node.pressSteps.append(.handler(.tap, chainPosition: node.layoutModifiers.count))
        modifierContainers.append(ParsedModifierContainer(node: node, gesture: .tap))
      case NativeSwiftWireOpcode.modifierMultiClick:  // Multi-click modifier.
        let node = try nodeTakingOperation(stack, input: input)
        let raw = try input.int("multi-click type")
        let gesture: NativeSwiftGestureKind
        switch raw {
        case NativeSwiftMultiClickType.single: gesture = .tap
        case NativeSwiftMultiClickType.long: gesture = .longPress
        case NativeSwiftMultiClickType.double: gesture = .doubleTap
        default: throw input.malformed("Unknown multi-click type \(raw)")
        }
        node.isClickable = true
        node.pressSteps.append(.handler(gesture, chainPosition: node.layoutModifiers.count))
        modifierContainers.append(ParsedModifierContainer(node: node, gesture: gesture))
      case NativeSwiftWireOpcode.modifierTouchDown, NativeSwiftWireOpcode.modifierTouchUp,
        NativeSwiftWireOpcode.modifierTouchCancel:
        // Pointer lifecycle action containers.
        let node = try nodeTakingOperation(stack, input: input)
        let gesture: NativeSwiftGestureKind =
          opcode == NativeSwiftWireOpcode.modifierTouchDown
          ? .touchDown
          : (opcode == NativeSwiftWireOpcode.modifierTouchUp ? .touchUp : .touchCancel)
        node.isClickable = true
        node.pressSteps.append(.handler(gesture, chainPosition: node.layoutModifiers.count))
        modifierContainers.append(ParsedModifierContainer(node: node, gesture: gesture))
      case NativeSwiftWireOpcode.matrixSave:  // Matrix save
        try drawingNode().commands.append(
          ParsedDrawCommand(kind: NativeSwiftDrawKind.matrixSave, words: [], paint: paint))
      case NativeSwiftWireOpcode.matrixRestore:  // Matrix restore
        try drawingNode().commands.append(
          ParsedDrawCommand(kind: NativeSwiftDrawKind.matrixRestore, words: [], paint: paint))
      case NativeSwiftWireOpcode.canvasOperations:  // Canvas operations container
        modifierContainers.append(ParsedModifierContainer(node: nil, gesture: nil))
      case NativeSwiftWireOpcode.functionDefine:  // FloatFunctionDefine container
        // An id, an argument count and that many argument ids (`FloatFunctionDefine.read`), then
        // a body up to its ContainerEnd. The allow-list above already refused a nested one.
        let id = try input.int("function id")
        let count = try input.count(
          "function argument count", maximum: NativeSwiftFunctionDefine.maximumArguments)
        var argumentIDs: [Int] = []
        argumentIDs.reserveCapacity(count)
        for _ in 0..<count { argumentIDs.append(try input.int("function argument id")) }
        let body = ParsedNode(kind: .canvas, componentID: id)
        body.componentKind = "FloatFunctionDefine"
        functionScope = FunctionScope(
          id: id, argumentIDs: argumentIDs, body: body, expressions: [], outerPaint: paint,
          offset: opcodeOffset)
        // The reference resets the paint before running a function, so its body starts from the
        // default paint whatever the document had set before the definition.
        paint = ParsedPaint()
        modifierContainers.append(
          ParsedModifierContainer(node: nil, gesture: nil, isFunctionBody: true))
      case NativeSwiftWireOpcode.drawContent, NativeSwiftWireOpcode.modifierDrawContent:
        // A modifier marker without payload, where the component's content draws among its
        // modifiers; the component views draw content anyway. `DrawContent` draws a component in
        // two places, and only those are kept: in a function body (the animating component), and
        // after a redirect into a component offscreen target (the target's component).
        guard opcode == NativeSwiftWireOpcode.drawContent else { break }
        let target: ParsedNode?
        if let functionScope {
          target = functionScope.body
        } else if let node = stack.last?.node ?? implicitCanvasRoot,
          node.commands.last(where: { $0.kind == NativeSwiftDrawKind.drawToBitmap })?
            .offscreenTarget?.capturesComponent == true
        {
          target = node
        } else {
          target = nil
        }
        target?.commands.append(
          ParsedDrawCommand(kind: NativeSwiftDrawKind.drawContent, words: [], paint: paint))
      case NativeSwiftWireOpcode.modifierWidth:  // Width
        let node = try nodeTakingSize(stack, input: input)
        let widthType = try input.dimensionType("width type")
        let widthWord = try input.word(NativeSwiftWireField.width)
        // First one wins, because these are a Compose modifier *chain*, not a property. AndroidX
        // emits `width(172.dp)` followed by `fillMaxWidth()` on every title card: the outer
        // modifier fixes the constraint at 172dp and the inner fill then fills exactly that, so the
        // outer is the one that decides. Overwriting instead kept the fill and drew the card at the
        // document's full width — 454 instead of 344, the largest single divergence on the catalog
        // corpus. `WRAP` is the absence of a size modifier rather than one of its own, so it never
        // claims the slot and never displaces what an earlier modifier set.
        if node.widthType == NativeSwiftDimensionType.wrap {
          node.widthType = widthType
          node.widthWord = widthWord
        }
        node.layoutModifiers.append(
          .dimension(horizontal: true, type: widthType, word: widthWord))
      case NativeSwiftWireOpcode.modifierBackground:  // Background
        let node = try nodeTakingOperation(stack, input: input)
        let flags = try input.int("background flags")
        let colorID = try input.int("background color id")
        _ = try input.int("background reserved1")
        _ = try input.int("background reserved2")
        let usesColorID = flags & NativeSwiftModifierColorFlag.colorID != 0
        let red = try input.floatWord(
          "background red", requireLiteral: !usesColorID, opcode: opcode)
        let green = try input.floatWord(
          "background green", requireLiteral: !usesColorID, opcode: opcode)
        let blue = try input.floatWord(
          "background blue", requireLiteral: !usesColorID, opcode: opcode)
        let alpha = try input.floatWord(
          "background alpha", requireLiteral: !usesColorID, opcode: opcode)
        let shape = try input.int("background shape")
        guard shape == NativeSwiftBackgroundShape.rectangle else {
          throw NativeSwiftCoreError.unsupported(
            opcode: opcode, offset: opcodeOffset, reason: "non-rectangular backgrounds")
        }
        node.backgroundARGB =
          !usesColorID ? argb(red: red, green: green, blue: blue, alpha: alpha) : nil
        node.backgroundColorID = usesColorID ? colorID : nil
        if node.roundedClip != .none {
          backgroundsAfterClips[backgroundsAfterClips.count - 1] = node.layoutModifiers.count
        }
      case NativeSwiftWireOpcode.modifierPadding:  // Padding
        let node = try nodeTakingSize(stack, input: input)
        node.paddingWords = ParsedInsetWords(
          left: try input.word(NativeSwiftWireField.paddingLeft),
          top: try input.word(NativeSwiftWireField.paddingTop),
          right: try input.word(NativeSwiftWireField.paddingRight),
          bottom: try input.word(NativeSwiftWireField.paddingBottom))
        node.layoutModifiers.append(.padding(node.paddingWords))
        node.pressSteps.append(.padding(node.paddingWords))
      case NativeSwiftWireOpcode.modifierHeight:  // Height
        let node = try nodeTakingSize(stack, input: input)
        let heightType = try input.dimensionType("height type")
        let heightWord = try input.word(NativeSwiftWireField.height)
        // See `modifierWidth`: the outer modifier of a chain decides, and `WRAP` is not a modifier.
        if node.heightType == NativeSwiftDimensionType.wrap {
          node.heightType = heightType
          node.heightWord = heightWord
        }
        node.layoutModifiers.append(
          .dimension(horizontal: false, type: heightType, word: heightWord))
      case NativeSwiftWireOpcode.dataFloat:  // Float constant
        let floatID = try input.int(NativeSwiftWireField.floatID)
        let constantWord = try input.word(NativeSwiftWireField.floatValue)
        if NativeSwiftFloatExpression.referenceID(constantWord) != nil {
          // A constant that names another value is an alias, not a number. Expressing it as a
          // one-word expression runs it through the same ordered evaluation as any other computed
          // value, instead of freezing a reference's raw NaN bits into the seed map.
          let alias = ParsedFloatExpression(
            id: floatID, words: [constantWord], animationWords: nil, opcode: opcode,
            offset: opcodeOffset)
          // Inside a function body it may name an argument, so it is evaluated per call.
          if functionScope != nil {
            functionScope?.expressions.append(alias)
            let position = functionScope?.body.commands.count ?? 0
            functionScope?.expressionPositions.append(position)
          } else {
            expressions.append(alias)
            floatExpressions[floatID] = alias
            resolutionSteps.append(.floatExpression(alias))
          }
        } else {
          let value = Float(bitPattern: constantWord)
          guard value.isFinite else {
            throw input.malformed(
              NativeSwiftDecodeReason.floatValueMustBeFinite)
          }
          if !imageSizeIDs.contains(floatID) {
            floats[floatID] = value
            constantIntegerViewByID[floatID] = RcFloatConversion.integerView(value)
          }
          numericConstants.append(.float(id: floatID, value: value))
        }
      case NativeSwiftWireOpcode.dataBitmap:  // Bitmap data
        let imageID = try input.int("bitmap id")
        let widthAndType = UInt32(bitPattern: Int32(try input.int("bitmap width and type")))
        let heightAndEncoding = UInt32(
          bitPattern: Int32(try input.int("bitmap height and encoding")))
        let width = Int(widthAndType & 0xffff)
        let height = Int(heightAndEncoding & 0xffff)
        let type = Int(widthAndType >> 16)
        let encoding = Int(heightAndEncoding >> 16)
        guard width > 0, height > 0, width <= 4_096, height <= 4_096 else {
          throw input.malformed("Invalid bitmap dimensions \(width)x\(height)")
        }
        let data = try input.data("bitmap data", maximum: 8 * 1_024 * 1_024)
        if let existing = images[imageID] {
          // A component offscreen buffer is declared where it is drawn into — inside a function
          // body that runs once per animating component, say — and the reference re-applies the
          // declaration each time. The same declaration again is that, not a duplicate.
          guard existing.isComponentOffscreenBuffer,
            encoding == NativeSwiftBitmapEncoding.componentOffscreenBuffer,
            NativeSwiftComponentOffscreenBuffer.componentID(payload: existing.data)
              == NativeSwiftComponentOffscreenBuffer.componentID(payload: data)
          else { throw input.malformed("Duplicate bitmap \(imageID)") }
        }
        images[imageID] = ParsedImageResource(
          id: imageID, width: width, height: height, type: type, encoding: encoding, data: data)
      case NativeSwiftWireOpcode.animatedFloat:  // Float expression
        let id = try input.int("float expression id")
        // The length word packs the expression token count in its low half and an optional packed
        // FloatAnimation descriptor count in its high half. Keep their raw words separate: NaN
        // operator/reference payloads belong to the RPN expression, while the animation metadata
        // is interpreted as Float32 bit patterns by the animation runtime.
        let lengths = try input.int("float expression lengths")
        let valueCount = lengths & 0xffff
        let animationCount = (lengths >> 16) & 0xffff
        let count = valueCount + animationCount
        guard count <= 65_567 else { throw input.malformed("Float expression is too long") }
        expressionWordCount += count
        guard expressionWordCount <= maximumDecodedExpressionWords else {
          throw input.malformed(NativeSwiftDecodeReason.floatExpressionWorkExceeded)
        }
        var words: [UInt32] = []
        words.reserveCapacity(count)
        for _ in 0..<count { words.append(try input.word("float expression word")) }
        let animationWords = animationCount == 0 ? nil : Array(words.suffix(animationCount))
        if let animationWords {
          _ = try NativeSwiftFloatAnimationRuntime(
            animationWords: animationWords, offset: opcodeOffset)
        }
        let expression = ParsedFloatExpression(
          id: id, words: Array(words.prefix(valueCount)), animationWords: animationWords,
          opcode: opcode, offset: opcodeOffset)
        if functionScope != nil {
          // A function's expression reads its arguments, so it is evaluated per call. An animated
          // one would need a retained runtime per call site, which is not migrated.
          guard animationWords == nil else {
            throw NativeSwiftCoreError.unsupported(
              opcode: opcode, offset: opcodeOffset,
              reason: "an animated float inside a FloatFunctionDefine body is not migrated")
          }
          functionScope?.expressions.append(expression)
          let position = functionScope?.body.commands.count ?? 0
          functionScope?.expressionPositions.append(position)
        } else {
          expressions.append(expression)
          floatExpressions[id] = expression
          resolutionSteps.append(.floatExpression(expression))
        }
      case NativeSwiftWireOpcode.layoutCustom:  // Custom
        let id = try input.int("custom component id")
        _ = try input.int("custom animation id")
        let configID = try input.int("custom config id")
        let count = try input.count("custom property count", maximum: maximumProperties)
        var properties: [ParsedCustomProperty] = []
        properties.reserveCapacity(count)
        for index in 0..<count {
          let type = try input.signedU16("custom property \(index) type")
          let dataType = try input.signedU16("custom property \(index) data type")
          guard
            (NativeSwiftCustomPropertyType.intProperty...NativeSwiftCustomPropertyType.intIDProperty)
              .contains(dataType)
          else {
            throw input.malformed("Unknown custom property data type \(dataType)")
          }
          let valueBits = try input.int("custom property \(index) value")
          if [
            NativeSwiftCustomPropertyType.intReturn, NativeSwiftCustomPropertyType.colorReturn,
            NativeSwiftCustomPropertyType.intIDProperty,
          ].contains(dataType) {
            throw NativeSwiftCoreError.unsupported(
              opcode: opcode, offset: opcodeOffset,
              reason: "custom property data type \(dataType) is not migrated")
          }
          if dataType == NativeSwiftCustomPropertyType.floatReturn,
            NativeSwiftFloatExpression.referenceID(UInt32(bitPattern: Int32(valueBits))) == nil
          {
            throw input.malformed("Custom float return property has no target")
          }
          properties.append(
            ParsedCustomProperty(
              type: type, dataType: dataType, valueBits: valueBits))
        }
        let node = ParsedNode(kind: .custom, componentID: id)
        node.componentKind = "CustomLayout"
        node.custom = ParsedCustom(
          configID: configID, properties: properties, offset: opcodeOffset)
        #if os(macOS)
          // A box around a host's control keeps its view, which decides where Tab goes next.
          stack.last?.node.keepViewsAround()
        #endif
        try begin(node)
      case NativeSwiftWireOpcode.dataText:  // Text data
        let id = try input.int(NativeSwiftWireField.textID)
        texts[id] = try input.utf8("text", maximum: maximumStringBytes)
      case NativeSwiftWireOpcode.colorConstant:  // Color constant
        colors[try input.int("color id")] = UInt32(bitPattern: Int32(try input.int("color")))
      case NativeSwiftWireOpcode.colorTheme:  // Color theme
        // INT id, INT colorGroupId, SHORT lightIndex, SHORT darkIndex, INT lightFallback,
        // INT darkFallback. The two indices select from a colour group this player does not carry,
        // so only the fallbacks are usable -- which is what the reference seeds its light and dark
        // values with at construction, so a player that is never told a theme still resolves to a
        // real colour.
        //
        // Light is the one taken, and that is measured rather than reasoned. The TypeScript
        // reference resolves light only for THEME_LIGHT (-3) and falls to dark for everything else
        // including THEME_UNSPECIFIED, which is what a player with no theme concept is -- so
        // following it would mean dark. Against the reference JVM lane, which is what this player is
        // scored on, dark renders theme-systemthemeswatches 25.59% wrong and light renders it
        // pixel-exact. The catalog publishes a light-theme sheet, so light is what its reference
        // pixels are.
        //
        // This is a constant standing in for a theme this player does not model. The moment it
        // gains one, this reads it instead, and both fallbacks are already parsed for that.
        let colorID = try input.int("color theme id")
        _ = try input.int("color theme group id")
        _ = try input.signedU16("color theme light index")
        _ = try input.signedU16("color theme dark index")
        let light = UInt32(bitPattern: Int32(try input.int("color theme light fallback")))
        let dark = UInt32(bitPattern: Int32(try input.int("color theme dark fallback")))
        colors[colorID] = light
        resolutionSteps.append(.colorTheme(id: colorID, light: light, dark: dark))
      case NativeSwiftWireOpcode.dataInt:  // Integer constant
        let id = try input.int(NativeSwiftWireField.integerID)
        let value = try input.int(NativeSwiftWireField.integerValue)
        integers[id] = value
        numericConstants.append(.integer(id: id, value: value))
        // `RcSeedValues.load`: an unchanged integer leaves a float constant's value; another one
        // replaces it.
        if constantIntegerViewByID[id] != value {
          constantIntegerViewByID[id] = value
          if floats[id] != nil, !imageSizeIDs.contains(id) { floats[id] = Float(value) }
        }
      case NativeSwiftWireOpcode.integerExpression:  // Integer expression
        let outputID = try input.int("integer expression output id")
        let mask = try input.int("integer expression mask")
        let count = try input.count("integer expression value count", maximum: 320)
        var tokens: [Int] = []
        tokens.reserveCapacity(count)
        for _ in 0..<count { tokens.append(try input.int("integer expression value")) }
        let expression = ParsedIntegerExpression(mask: mask, tokens: tokens, offset: opcodeOffset)
        integerExpressions[outputID] = expression
        resolutionSteps.append(.integerExpression(id: outputID, expression))
        integers[outputID] = try NativeSwiftIntegerExpression.evaluate(
          mask: mask, tokens: tokens, values: integers, offset: opcodeOffset)
      case NativeSwiftWireOpcode.idList:  // List of resource ids
        let id = try input.int("id list id")
        let count = try input.count("id list count", maximum: maximumProperties)
        idLists[id] = try (0..<count).map { _ in try input.int("id list value") }
      case NativeSwiftWireOpcode.floatList:  // Static float list.
        let id = try input.int("float list id")
        let count = try input.count("float list count", maximum: maximumFloatListValues)
        guard floatLists[id] == nil else { throw input.malformed("Duplicate float list \(id)") }
        floatLists[id] = try (0..<count).map { _ in try input.word("float list value") }
      case NativeSwiftWireOpcode.dynamicFloatList:  // Zero-filled float list with a dynamic length.
        let id = try input.int(NativeSwiftWireField.dynamicFloatListID)
        let length = try input.word(NativeSwiftWireField.dynamicFloatListLength)
        guard dynamicFloatLists[id] == nil else {
          throw input.malformed("Duplicate dynamic float list \(id)")
        }
        dynamicFloatLists[id] = ParsedDynamicFloatList(lengthWord: length, updates: [])
      case NativeSwiftWireOpcode.updateDynamicFloatList:
        // Update one dynamic float-list element; invalid indices are ignored at resolve.
        let id = try input.int(NativeSwiftWireField.dynamicFloatListID)
        let update = (
          index: try input.word(NativeSwiftWireField.dynamicFloatListIndex),
          value: try input.word(NativeSwiftWireField.dynamicFloatListValue)
        )
        if dynamicFloatLists[id] != nil {
          // Appended in place: rebuilding the list per update was quadratic in a long update run.
          dynamicFloatLists[id]?.updates.append(update)
        } else if floatLists[id] != nil {
          floatListUpdates[id, default: []].append(update)
        } else {
          throw input.malformed("Missing float list \(id)")
        }
      case NativeSwiftWireOpcode.idMap:
        // Data map of typed resource IDs, addressed by a text key at lookup time.
        let mapID = try input.int("data map id")
        let count = try input.count("data map entry count", maximum: maximumProperties)
        var entries: [String: (type: Int, valueID: Int)] = [:]
        for index in 0..<count {
          let key = try input.utf8("data map entry \(index) key", maximum: maximumStringBytes)
          let type = try input.u8("data map entry \(index) type")
          guard (NativeSwiftDataMapType.string...NativeSwiftDataMapType.boolean).contains(type)
          else {
            throw input.malformed("Unknown data map type \(type)")
          }
          guard entries[key] == nil else { throw input.malformed("Duplicate data map key \(key)") }
          entries[key] = (type, try input.int("data map entry \(index) value id"))
        }
        guard dataMaps[mapID] == nil else { throw input.malformed("Duplicate data map \(mapID)") }
        dataMaps[mapID] = entries
      case NativeSwiftWireOpcode.dataMapLookup:
        // Resolve one typed value from a DataMap by a text resource key.
        let outputID = try input.int("data map lookup output id")
        let mapID = try input.int("data map lookup map id")
        let keyTextID = try input.int("data map lookup key text id")
        let lookup = ParsedDataMapLookup(
          outputID: outputID, mapID: mapID, keyTextID: keyTextID, offset: opcodeOffset)
        resolutionSteps.append(.dataMapLookup(lookup))
      case NativeSwiftWireOpcode.modifierPropertyBundle:
        let version = try input.int("property bundle version")
        guard version == NativeSwiftPropertyKey.wireVersion else {
          throw input.malformed("Unsupported PropertyBundleModifierOperation version: \(version)")
        }
        _ = try input.int("property bundle id")
        _ = try input.int("property bundle parent id")
        let count = try input.int("property bundle count")
        guard count >= 0, count <= NativeSwiftPropertyKey.maxEntries else {
          throw input.malformed("Invalid PropertyBundle entry count: \(count)")
        }
        var properties: [Int: Int] = [:]
        properties.reserveCapacity(count)
        for index in 0..<count {
          let propertyID = try input.int("property bundle key \(index)")
          let value = try input.int("property bundle value \(index)")
          properties[propertyID] = value
        }
        if let owner = stack.last?.node {
          let resolvedOwnerID = contentParentComponentIDs[owner.componentID] ?? owner.componentID
          propertyBundles[resolvedOwnerID] = properties
        }
      case NativeSwiftWireOpcode.propertyBundleLookup:
        let version = try input.int("property bundle lookup version")
        guard version == NativeSwiftPropertyKey.wireVersion else {
          throw input.malformed("Unsupported PropertyBundleLookupOperation version: \(version)")
        }
        let outputID = try input.int("property bundle lookup output id")
        let rawComponentID = try input.int("property bundle lookup component id")
        let propertyID = try input.int("property bundle lookup property id")
        let defaultValue = try input.int("property bundle lookup default value")
        let targetComponentID: Int
        if rawComponentID == NativeSwiftPropertyKey.selfComponentID, let owner = stack.last?.node {
          targetComponentID = contentParentComponentIDs[owner.componentID] ?? owner.componentID
        } else {
          targetComponentID = contentParentComponentIDs[rawComponentID] ?? rawComponentID
        }
        resolutionSteps.append(
          .propertyBundleLookup(
            ParsedPropertyBundleLookup(
              outputID: outputID, componentID: targetComponentID, propertyID: propertyID,
              defaultValue: defaultValue)))
      case NativeSwiftWireOpcode.colorExpressions:  // Dynamic color expression
        let expression = ParsedColorExpression(
          outputID: try input.int("color expression output id"),
          modeAndAlpha: try input.int("color expression mode and alpha"),
          first: try input.int("color expression first value"),
          second: try input.int("color expression second value"),
          third: try input.int("color expression third value"))
        guard
          (NativeSwiftColorExpressionMode
            .colorColorInterpolate...NativeSwiftColorExpressionMode.idARGB)
            .contains(expression.modeAndAlpha & 0xff)
        else {
          throw input.malformed("Unknown color expression mode")
        }
        colorExpressions.append(expression)
        resolutionSteps.append(.colorExpression(expression))
      case NativeSwiftWireOpcode.textFromFloat:
        let outputID = try input.int("text from float output id")
        let value = try input.word("text from float value")
        let digits = UInt32(bitPattern: Int32(try input.int("text from float digits")))
        let flags = try input.int("text from float flags")
        let conversion = ParsedTextFromFloat(
          outputID: outputID, value: value,
          digitsBefore: Int(Int16(bitPattern: UInt16(digits >> 16))),
          digitsAfter: Int(Int16(bitPattern: UInt16(digits & 0xffff))), flags: flags)
        appendTextOperation(.fromFloat(conversion))
      case NativeSwiftWireOpcode.textMerge:
        let merge = ParsedTextMerge(
          outputID: try input.int("text merge output id"),
          leftID: try input.int("text merge left id"),
          rightID: try input.int("text merge right id"))
        appendTextOperation(.merge(merge))
      case NativeSwiftWireOpcode.textLookupInt:
        let lookup = ParsedTextLookupInt(
          outputID: try input.int(NativeSwiftWireField.textLookupOutputID),
          listID: try input.int(NativeSwiftWireField.textLookupListID),
          indexID: try input.int("text lookup index id"))
        appendTextOperation(.lookupInt(lookup))
      case NativeSwiftWireOpcode.textLookup:
        let lookup = ParsedTextLookup(
          outputID: try input.int(NativeSwiftWireField.textLookupOutputID),
          listID: try input.int(NativeSwiftWireField.textLookupListID),
          index: try input.word("text lookup index"))
        appendTextOperation(.lookup(lookup))
      case NativeSwiftWireOpcode.textTransform:
        let transform = ParsedTextTransform(
          outputID: try input.int("text transform output id"),
          textID: try input.int("text transform source id"),
          start: try input.word("text transform start"),
          length: try input.word("text transform length"),
          operation: try input.int("text transform operation"))
        // Zero is the protocol's identity transform: it still slices its source, but applies no
        // case or whitespace rewrite. The remaining values are the five AndroidX transforms.
        guard
          (NativeSwiftTextTransformOperation
            .identity...NativeSwiftTextTransformOperation.capitalizeFirst)
            .contains(transform.operation)
        else {
          throw input.malformed("Unknown text transform operation")
        }
        appendTextOperation(.transform(transform))
      case NativeSwiftWireOpcode.dataPath:
        // Path data; bounded now, drawing support is a separate operation family.
        let idAndWinding = try input.int("path id and winding")
        let count = try input.count("path word count", maximum: 20_000)
        var words: [UInt32] = []
        words.reserveCapacity(count)
        for _ in 0..<count { words.append(try input.word("path word")) }
        paths[idAndWinding & 0x00ff_ffff] = ParsedPath(
          winding: NativeSwiftPathWinding(wireValue: idAndWinding >> 24), words: words,
          opcode: opcode, offset: opcodeOffset)
        pathIDs.insert(idAndWinding & 0x00ff_ffff)
      case NativeSwiftWireOpcode.pathTween:
        // A path interpolated between two others, each as it stands here, at a fraction resolved
        // on every frame. A missing source is not an error: both reference players record such a
        // tween without morphing anything, so the output simply stays undeclared.
        let outID = try input.int("path tween output id")
        let firstID = try input.int("path tween first path id")
        let secondID = try input.int("path tween second path id")
        let fraction = try input.word("path tween factor")
        pathTweenIDs.insert(outID)
        if let first = paths[firstID], let second = paths[secondID] {
          paths[outID] = try tweenPath(
            first, second, fraction: fraction, start: Float(0).bitPattern,
            stop: Float(1).bitPattern, opcode: opcode, offset: opcodeOffset)
        }
      case NativeSwiftWireOpcode.pathExpression:
        // A path sampled from two float expressions over a parameter range (AndroidX
        // `PathExpression`): id, flags, min, max and count, then each expression's length-prefixed
        // words. The path is generated on every frame, as its expressions may read variables.
        let id = try input.int("path expression id")
        let flags = try input.int("path expression flags")
        let minimum = try input.word("path expression minimum")
        let maximum = try input.word("path expression maximum")
        let count = try input.word("path expression count")
        let xCount = try input.count(
          "path expression x length", maximum: ParsedPathExpression.maximumExpressionWords)
        let expressionX = try (0..<xCount).map { _ in try input.word("path expression x word") }
        let yCount = try input.count(
          "path expression y length", maximum: ParsedPathExpression.maximumExpressionWords)
        let expressionY = try (0..<yCount).map { _ in try input.word("path expression y word") }
        let expression = ParsedPathExpression(
          flags: flags, minimum: minimum, maximum: maximum, count: count, expressionX: expressionX,
          expressionY: expressionY, opcode: opcode, offset: opcodeOffset)
        // What AndroidX refuses when it first applies the operation is refused here while it can
        // be: a literal count below one point, and a polar path without its centre.
        if NativeSwiftFloatExpression.referenceID(count) == nil {
          _ = try ParsedPathExpression.pointCount(Float(bitPattern: count), offset: opcodeOffset)
        }
        if expression.isPolar, expressionY.count < 2 {
          throw NativeSwiftCoreError.malformed(
            offset: opcodeOffset, reason: "A polar PathExpression needs a centre")
        }
        paths[id] = ParsedPath(
          winding: expression.winding, source: .expression(expression), opcode: opcode,
          offset: opcodeOffset)
        pathIDs.insert(id)
      case NativeSwiftWireOpcode.pathCreate:
        // A path built in steps: a move to the start point, which later appends extend. It is a
        // path like any `PATH_DATA`, so drawing and text on a path can name it.
        let id = try input.int("path create id")
        let x = try input.word("path create x")
        let y = try input.word("path create y")
        paths[id] = ParsedPath(
          winding: NativeSwiftPathWinding.nonZero,
          words: [pathCommandWord(NativeSwiftPathCommand.move), x, y], opcode: opcode,
          offset: opcodeOffset)
        pathIDs.insert(id)
      case NativeSwiftWireOpcode.pathAdd:
        // Appends path commands in `PATH_DATA`'s encoding; a leading RESET empties the path first.
        let id = try input.int("path append id")
        let count = try input.count("path append word count", maximum: 2_000)
        let words = try (0..<count).map { _ in try input.word("path append word") }
        if words.first.flatMap(NativeSwiftFloatExpression.referenceID)
          == NativeSwiftPathCommand.reset
        {
          paths[id] = ParsedPath(
            winding: paths[id]?.winding ?? NativeSwiftPathWinding.nonZero, words: [],
            opcode: opcode, offset: opcodeOffset)
        } else if paths[id] != nil {
          paths[id]?.append(words, opcode: opcode, offset: opcodeOffset)
        } else {
          paths[id] = ParsedPath(
            winding: NativeSwiftPathWinding.nonZero, words: words, opcode: opcode,
            offset: opcodeOffset)
        }
        pathIDs.insert(id)
      case NativeSwiftWireOpcode.drawPath:
        let id = try input.int("path id")
        guard let path = paintOperationPath(id, opcode: opcode, offset: opcodeOffset) else {
          throw input.malformed("Missing path \(id & NativeSwiftPaintOperationID.valueMask)")
        }
        try drawingNode().commands.append(
          ParsedDrawCommand(kind: NativeSwiftDrawKind.path, words: [], paint: paint, path: path))
      case NativeSwiftWireOpcode.drawTweenPath:
        // Draws the interpolation between two paths, trimmed to the [start, stop] fraction of its
        // length (AndroidX `DrawTweenPath`): both path ids, then the tween, start and stop. Each
        // id is read through `PaintOperation.getId`, so either may name an integer variable.
        let firstID = try input.int("tween path first path id")
        let secondID = try input.int("tween path second path id")
        let fraction = try input.word("tween path fraction")
        let start = try input.word("tween path start")
        let stop = try input.word("tween path stop")
        let mask = NativeSwiftPaintOperationID.valueMask
        guard let first = paintOperationPath(firstID, opcode: opcode, offset: opcodeOffset) else {
          throw input.malformed("Missing path \(firstID & mask)")
        }
        guard let second = paintOperationPath(secondID, opcode: opcode, offset: opcodeOffset)
        else { throw input.malformed("Missing path \(secondID & mask)") }
        let path = try tweenPath(
          first, second, fraction: fraction, start: start, stop: stop, opcode: opcode,
          offset: opcodeOffset)
        try drawingNode().commands.append(
          ParsedDrawCommand(
            kind: NativeSwiftDrawKind.tweenPath, words: [], paint: paint, path: path))
      case NativeSwiftWireOpcode.matrixFromPath:
        // Concatenates the matrix at a fraction along a path (AndroidX `MatrixFromPath`): the path
        // id, the fraction, a vertical offset, then the position and tangent flags. The reference
        // measures the path when it paints and never reads the offset; neither does this. Its
        // missing path leaves the identity, as the reference's empty path does.
        let pathID = try input.int("matrix from path id")
        let fraction = try input.word("matrix from path fraction")
        let verticalOffset = try input.word("matrix from path vertical offset")
        let flags = try input.int("matrix from path flags")
        try drawingNode().commands.append(
          ParsedDrawCommand(
            kind: NativeSwiftDrawKind.matrixFromPath, words: [fraction, verticalOffset],
            paint: paint, path: paths[pathID], matrixFlags: flags))
      case NativeSwiftWireOpcode.namedVariable:  // Named variable
        let id = try input.int("named variable id")
        let type = try input.int("named variable type")
        guard
          (NativeSwiftNamedVariableType.string...NativeSwiftNamedVariableType.floatArray).contains(
            type)
        else {
          throw input.malformed("Unknown named variable type")
        }
        let name = try input.utf8("named variable name", maximum: maximumStringBytes)
        namedVariables[name] = ParsedNamedVariable(id: id, type: type)
      case NativeSwiftWireOpcode.componentValue:  // Component value binding
        let type = try input.int("component value type")
        let componentID = try input.int("component value component id")
        let valueID = try input.int("component value id")
        guard
          (NativeSwiftComponentValueType.width...NativeSwiftComponentValueType.contentHeight)
            .contains(type)
        else {
          throw NativeSwiftCoreError.unsupported(
            opcode: opcode, offset: opcodeOffset, reason: "component value type \(type)")
        }
        // A binding may name a component that is not an open ancestor at this point in the stream --
        // one already closed, or one the document declares elsewhere. The old guard searched the
        // open stack only and rejected the whole document otherwise, which is both stricter than
        // the lookup that consumes these bindings (it searches every known node) and stricter than
        // the reference player, which falls back to the document's own dimensions when it cannot
        // find the component. Resolution below handles an unknown component on its own.
        componentValues.append(
          ParsedComponentValue(type: type, componentID: componentID, valueID: valueID))
      case NativeSwiftWireOpcode.attributeColor:  // Color channel attribute
        let attribute = ParsedColorAttribute(
          outputID: try input.int("color attribute output id"),
          colorID: try input.int("color attribute color id"),
          type: try input.signedU16("color attribute type"))
        guard
          (NativeSwiftColorAttributeType.hue...NativeSwiftColorAttributeType.alpha)
            .contains(attribute.type)
        else {
          throw input.malformed("Unknown color attribute type \(attribute.type)")
        }
        resolutionSteps.append(.colorAttribute(attribute))
      case NativeSwiftWireOpcode.matrixConstant:
        let matrixID = try input.int("matrix constant id")
        _ = try input.int("matrix constant type")
        let count = try input.count("matrix constant value count", maximum: 16)
        guard count == 9 || count == 16 else {
          throw input.malformed("Matrix constant must contain 9 or 16 values")
        }
        let words = try (0..<count).map { _ in try input.word("matrix constant value") }
        let values = words.map { NativeSwiftFloatExpression.resolve($0, values: floats) }
        guard values.allSatisfy(\.isFinite) else {
          throw input.malformed("Matrix constant contains a non-finite value")
        }
        matrixConstants[matrixID] = NativeSwiftMatrixSnapshot(id: matrixID, values: values)
      case NativeSwiftWireOpcode.matrixExpression:
        // Matrix expression, named by a paint's SHADER_MATRIX field.
        let matrixID = try input.int("matrix expression id")
        let matrixType = try input.int("matrix expression type")
        let count = try input.count("matrix expression value count", maximum: 32)
        let matrixWords = try (0..<count).map { _ in try input.word("matrix expression value") }
        matrixExpressions[matrixID] = ParsedMatrixExpression(
          id: matrixID, type: matrixType, words: matrixWords)
      case NativeSwiftWireOpcode.matrixVectorMath:
        let type = Int(try input.u16("matrix vector math type"))
        guard
          type == NativeSwiftMatrixVectorMathType.multiply
            || type == NativeSwiftMatrixVectorMathType.perspective
        else {
          throw input.malformed("Unknown matrix vector math type")
        }
        let matrixID = try input.int("matrix vector math matrix id")
        let outputCount = try input.count("matrix vector math output count", maximum: 4)
        guard outputCount > 0 else { throw input.malformed("Matrix vector math has no outputs") }
        let outputs = try (0..<outputCount).map { _ in try input.int("matrix vector math output") }
        let inputCount = try input.count("matrix vector math input count", maximum: 4)
        guard inputCount > 0 else { throw input.malformed("Matrix vector math has no inputs") }
        let inputs = try (0..<inputCount).map { _ in try input.word("matrix vector math input") }
        let math = ParsedMatrixVectorMath(
          type: type, outputIDs: outputs, matrixID: matrixID, inputWords: inputs)
        matrixVectorMath.append(math)
        resolutionSteps.append(.matrixVectorMath(math))
      case NativeSwiftWireOpcode.attributeImage:  // Image dimension attribute
        let outputID = try input.int(NativeSwiftWireField.imageAttributeOutputID)
        let imageID = try input.int(NativeSwiftWireField.imageAttributeImageID)
        let type = try input.signedU16(NativeSwiftWireField.imageAttributeType)
        let count = Int(try input.u16(NativeSwiftWireField.imageAttributeArgumentCount))
        guard count <= maximumProperties else {
          throw input.malformed("Too many image attribute arguments")
        }
        for _ in 0..<count { _ = try input.int(NativeSwiftWireField.imageAttributeArgument) }
        guard let image = images[imageID] else {
          throw input.malformed("Missing bitmap \(imageID)")
        }
        guard
          type == NativeSwiftImageAttributeType.width
            || type == NativeSwiftImageAttributeType.height
        else {
          throw NativeSwiftCoreError.unsupported(
            opcode: opcode, offset: opcodeOffset, reason: "image attribute type \(type)")
        }
        let size = Float(
          type == NativeSwiftImageAttributeType.width ? image.width : image.height)
        floats[outputID] = size
        constantIntegerViewByID[outputID] = RcFloatConversion.integerView(size)
        imageSizeIDs.insert(outputID)
        resolutionSteps.append(.imageSize(id: outputID, value: size))
      case NativeSwiftWireOpcode.layoutRoot:  // Root
        let root = ParsedNode(kind: .root, componentID: try input.int("root component id"))
        root.componentKind = NativeSwiftComponentKind.root
        try begin(root)
      case NativeSwiftWireOpcode.layoutContent:  // Content
        try begin(ParsedNode(kind: .content, componentID: try input.int("content component id")))
      case NativeSwiftWireOpcode.layoutBox:  // Box
        let node = ParsedNode(kind: .box, componentID: try input.int("box component id"))
        node.componentKind = NativeSwiftComponentKind.box
        #if os(macOS)
          node.hasOnlySizes = true
        #endif
        node.animationID = try input.int("box animation id")
        node.horizontalPositioning = try input.int("box horizontal positioning")
        node.verticalPositioning = try input.int("box vertical positioning")
        try begin(node)
      case NativeSwiftWireOpcode.layoutTextInput:
        // AndroidX's input is a BoxLayout at START/TOP (the node's default). Nothing here edits
        // the text, so the data id an editor would write is read and dropped.
        let node = ParsedNode(kind: .box, componentID: try input.int("text input component id"))
        node.componentKind = NativeSwiftComponentKind.textInput
        node.animationID = try input.int("text input animation id")
        _ = try input.int("text input data id")
        try readPlainSingleLineTextInputAttributes(&input, opcode: opcode, offset: opcodeOffset)
        try begin(node)
      case NativeSwiftWireOpcode.layoutRow:  // Row
        let node = ParsedNode(kind: .row, componentID: try input.int("row component id"))
        node.componentKind = NativeSwiftComponentKind.row
        node.animationID = try input.int("row animation id")
        node.horizontalPositioning = try input.int("row horizontal positioning")
        node.verticalPositioning = try input.int("row vertical positioning")
        node.spacingWord = try input.word("row spacing")
        try begin(node)
      case NativeSwiftWireOpcode.layoutColumn:  // Column
        let node = ParsedNode(kind: .column, componentID: try input.int("column component id"))
        node.componentKind = NativeSwiftComponentKind.column
        node.animationID = try input.int("column animation id")
        node.horizontalPositioning = try input.int("column horizontal positioning")
        node.verticalPositioning = try input.int("column vertical positioning")
        node.spacingWord = try input.word("column spacing")
        try begin(node)
      case NativeSwiftWireOpcode.animationSpec:  // Animation spec
        // Verified against AndroidX's own AnimationSpec.read in remote-core: an id, the motion
        // duration as a float, its easing as an int, the visibility duration as a float, its easing,
        // then the enter and exit animation kinds. Seven words, and two more for a CUSTOM side.
        //
        let id = try input.int("animation spec id")
        let motionDuration = try input.floatWord(
          "animation spec motion duration", requireLiteral: true, opcode: opcode)
        let motionEasingType = try input.int("animation spec motion easing")
        let visibilityDuration = try input.floatWord(
          "animation spec visibility duration", requireLiteral: true, opcode: opcode)
        let visibilityEasingType = try input.int("animation spec visibility easing")
        let enterAnimation = try input.int("animation spec enter animation")
        let exitAnimation = try input.int("animation spec exit animation")
        // alpha22 then appends the enter and exit function ids when either side is CUSTOM, which
        // AnimationSpec.read tests on the animation byte alone.
        var enterFunctionID = NativeSwiftFunctionDefine.unsetID
        var exitFunctionID = NativeSwiftFunctionDefine.unsetID
        let custom = NativeSwiftLayoutAnimation.custom
        if NativeSwiftLayoutAnimation.kind(ofWord: enterAnimation) == custom
          || NativeSwiftLayoutAnimation.kind(ofWord: exitAnimation) == custom
        {
          enterFunctionID = try input.int("animation spec enter function id")
          exitFunctionID = try input.int("animation spec exit function id")
        }
        guard motionDuration.isFinite, motionDuration >= 0, visibilityDuration.isFinite,
          visibilityDuration >= 0
        else {
          throw input.malformed("Invalid animation spec duration")
        }
        let spec = NativeSwiftAnimationSpec(
          motionDuration: motionDuration, motionEasingType: motionEasingType,
          visibilityDuration: visibilityDuration, visibilityEasingType: visibilityEasingType,
          enterAnimation: enterAnimation, exitAnimation: exitAnimation,
          enterFunctionID: enterFunctionID, exitFunctionID: exitFunctionID)
        animationSpecs[id] = spec
        animationSpecOrder.append(id)
        // A spec among a component's own operations is that component's, the last one winning, as
        // the reference binds it. One nested in any body inside the component is not a direct
        // child, and belongs to nobody.
        if let opened = stack.last, opened.node.kind != .root,
          opened.expansionDepth == suspendedInputs.count,
          opened.modifierDepth == modifierContainers.count
        {
          let owner = opened.node
          owner.animationSpecID = id
          owner.animationSpec = spec
          #if os(macOS)
            owner.hasOnlySizes = false
          #endif
        }
      case NativeSwiftWireOpcode.touchExpression:  // Touch expression
        let scrollOwner = modifierContainers.last?.scrollOwner
        let touchExpression = try NativeSwiftScrollTouchExpression.read(
          from: &input, keepingWords: scrollOwner != nil)
        // Inside a scroll modifier this is the scroll's drag (AndroidX's
        // `ScrollModifierOperation.inflate` adopts it), which stops at the last child.
        scrollOwner?.scrollHasTouchExpression = true
        // Only one that writes the scroll's own position settles it.
        let scrollPositionID = scrollOwner?.scrollPositionWord.flatMap(
          NativeSwiftFloatExpression.referenceID)
        if let scrollOwner, scrollPositionID == touchExpression.positionID {
          scrollOwner.scrollTouchExpression = touchExpression
        }
      case NativeSwiftWireOpcode.particleDefine:  // Particle define
        // From AndroidX's ParticlesCreate.read: an id, the particle count, then a variable count and
        // that many variables, each an id followed by a length-prefixed expression. The bounds are
        // the reader's own -- fewer than 8000 particles, at most 2000 variables, at most 32 words
        // per expression -- and they are kept because they are what stops a malformed length from
        // allocating the document's remainder.
        let particleID = try input.int("particle id")
        let particleCount = try input.int("particle count")
        guard (0..<8000).contains(particleCount) else {
          throw input.malformed("Particle count is outside 0..<8000")
        }
        let variableCount = try input.int("particle variable count")
        guard (0...2000).contains(variableCount) else {
          throw input.malformed("Too many particle variables")
        }
        guard Int64(particleCount) * Int64(variableCount) <= 20_000 else {
          throw input.malformed("Particle definition exceeds 20000 units of runtime state")
        }
        var variableIDs: [Int] = []
        var initializationEquations: [[UInt32]] = []
        variableIDs.reserveCapacity(variableCount)
        initializationEquations.reserveCapacity(variableCount)
        for _ in 0..<variableCount {
          variableIDs.append(try input.int("particle variable id"))
          let length = try input.int("particle expression length")
          guard (0...32).contains(length) else {
            throw input.malformed("Particle expression is too long")
          }
          initializationEquations.append(
            try (0..<length).map { _ in try input.word("particle expression word") })
        }
        guard !particleDefinitions.contains(where: { $0.id == particleID }) else {
          throw input.malformed("Duplicate particle system \(particleID)")
        }
        particleDefinitions.append(
          ParsedParticleDefinition(
            id: particleID, particleCount: particleCount, variableIDs: variableIDs,
            initializationEquations: initializationEquations, offset: opcodeOffset))
      case NativeSwiftWireOpcode.particleLoop:  // Particle loop
        // ParticlesLoop.read: an id, one length-prefixed expression for the loop itself, then a
        // variable count and a length-prefixed expression per variable. Same bounds as above.
        let particleID = try input.int("particle loop id")
        let loopLength = try input.int("particle loop expression length")
        guard (0...32).contains(loopLength) else {
          throw input.malformed("Particle loop expression is too long")
        }
        let restartEquation = try (0..<loopLength).map {
          _ in try input.word("particle loop expression word")
        }
        let loopVariables = try input.int("particle loop variable count")
        guard (0...2000).contains(loopVariables) else {
          throw input.malformed("Too many particle loop variables")
        }
        var updateEquations: [[UInt32]] = []
        updateEquations.reserveCapacity(loopVariables)
        for _ in 0..<loopVariables {
          let length = try input.int("particle loop variable expression length")
          guard (0...32).contains(length) else {
            throw input.malformed("Particle loop variable expression is too long")
          }
          updateEquations.append(
            try (0..<length).map { _ in try input.word("particle loop variable word") })
        }
        if let definition = particleDefinitions.first(where: { $0.id == particleID }) {
          let work =
            Int64(definition.particleCount)
            * Int64(1 + updateEquations.reduce(0) { $0 + $1.count })
          guard work <= 20_000 else {
            throw input.malformed("Particle loop exceeds 20000 units of work per frame")
          }
        }
        particleOperations.append(
          .loop(
            ParsedParticleLoop(
              id: particleID, restartEquation: restartEquation, updateEquations: updateEquations,
              offset: opcodeOffset)))
      case NativeSwiftWireOpcode.particleCompare:
        // ParticlesCompare.read: an id, a 16-bit flags field, the index range's two float words,
        // a length-prefixed condition, then two counted sets of length-prefixed equations. The
        // reader's own bounds are kept: at most 46 words per expression and 2000 equations per
        // set; a negative length throws there too. It is a container, closed by CONTAINER_END,
        // whose body the reference paints once per particle it changes.
        let particleID = try input.int("particle compare id")
        let flags = Int(try input.u16("particle compare flags"))
        let minimumWord = try input.word("particle compare minimum")
        let maximumWord = try input.word("particle compare maximum")
        func expression(_ label: String) throws -> [UInt32] {
          let length = try input.count("\(label) length", maximum: 46)
          return try (0..<length).map { _ in try input.word("\(label) word") }
        }
        let condition = try expression("particle compare expression")
        var equationSets: [[[UInt32]]] = []
        for which in ["first", "second"] {
          let count = try input.count("particle compare \(which) equation count", maximum: 2000)
          equationSets.append(
            try (0..<count).map { _ in try expression("particle compare \(which) equation") })
        }
        let compare = ParsedParticleCompare(
          id: particleID, flags: flags, minimumWord: minimumWord, maximumWord: maximumWord,
          condition: condition, firstEquations: equationSets[0], secondEquations: equationSets[1],
          offset: opcodeOffset)
        // The reference dereferences the system, the condition of the one-particle form, and one
        // first equation per variable (and one second equation per variable when it compares
        // pairs) unconditionally, and fails on any of them missing; so does this decoder, before
        // the first frame rather than during one.
        guard let definition = particleDefinitions.first(where: { $0.id == particleID }) else {
          throw input.malformed("Particle compare names undefined particle system \(particleID)")
        }
        let variableCount = definition.variableIDs.count
        guard compare.comparesPairs || !condition.isEmpty else {
          throw input.malformed("Particle compare has no condition")
        }
        guard compare.firstEquations.count == variableCount,
          !compare.comparesPairs || compare.secondEquations.count == variableCount
        else {
          throw input.malformed(
            "Particle compare equations do not match \(variableCount) variables")
        }
        // A bound that is a reference may select the whole system; a literal one is what it says.
        func literalBound(_ word: UInt32, negative: Int) -> Int {
          guard NativeSwiftFloatExpression.referenceID(word) == nil else { return negative }
          let value = Float(bitPattern: word)
          guard value >= 0 else { return value.isNaN ? 0 : negative }
          return min(Int(min(value, Float(Int32.max))), definition.particleCount)
        }
        let selected = Int64(
          max(
            0,
            literalBound(maximumWord, negative: definition.particleCount)
              - literalBound(minimumWord, negative: 0)))
        let visits = compare.comparesPairs ? selected * (selected - 1) / 2 : selected
        let firstWords: Int = compare.firstEquations.reduce(0) { $0 + $1.count }
        let secondWords: Int = compare.secondEquations.reduce(0) { $0 + $1.count }
        let evaluations = Int64(1 + condition.count + firstWords + secondWords)
        guard visits * evaluations <= 20_000 else {
          throw input.malformed("Particle compare exceeds 20000 units of work per frame")
        }
        particleOperations.append(.compare(compare))
        modifierContainers.append(ParsedModifierContainer(node: nil, gesture: nil))
      case NativeSwiftWireOpcode.rootContentDescription:  // Root content description
        _ = try input.int("root content description id")
      case NativeSwiftWireOpcode.layoutCanvasContent:  // Canvas content
        // INT component id, the same shape as the content at 201, and the same role: the container
        // a canvas draws into.
        let node = ParsedNode(
          kind: .content, componentID: try input.int("canvas content component id"))
        node.isCanvasContent = true
        try begin(node)
      case NativeSwiftWireOpcode.layoutFitBox:  // Fit box
        // Component id, animation id, both positionings. A fit box scales its content to fit rather
        // than clipping it; laid out here as an ordinary box, so the content keeps its own size.
        let node = ParsedNode(kind: .box, componentID: try input.int("fit box component id"))
        node.componentKind = "FitBoxLayout"
        node.animationID = try input.int("fit box animation id")
        node.horizontalPositioning = try input.int("fit box horizontal positioning")
        node.verticalPositioning = try input.int("fit box vertical positioning")
        try begin(node)
      case NativeSwiftWireOpcode.layoutState:  // State layout
        // Component id, animation id, both positionings, then the id of the integer holding the
        // index of the child to show. Decoded as a box; the session then shows the branch the index
        // selects and marks the others gone (`stateBranches`, `stateIndex` in the snapshot).
        let node = ParsedNode(kind: .box, componentID: try input.int("state layout component id"))
        node.componentKind = "StateLayout"
        node.animationID = try input.int("state layout animation id")
        node.horizontalPositioning = try input.int("state layout horizontal positioning")
        node.verticalPositioning = try input.int("state layout vertical positioning")
        node.stateIndexID = try input.int("state layout index id")
        try begin(node)
      case NativeSwiftWireOpcode.layoutFlow:  // Flow layout
        // The row payload plus two ints: the maximum items per row and the maximum number of rows.
        // Children wrap onto further lines when they do not fit, so this is not the row it decodes
        // like; `flowMaximumItems`/`flowMaximumLines` bound the wrap.
        let node = ParsedNode(kind: .row, componentID: try input.int("flow component id"))
        node.componentKind = "FlowLayout"
        node.animationID = try input.int("flow animation id")
        node.horizontalPositioning = try input.int("flow horizontal positioning")
        node.verticalPositioning = try input.int("flow vertical positioning")
        node.spacingWord = try input.word("flow spacing")
        node.flowMaximumItems = try input.int("flow maximum items in each row")
        node.flowMaximumLines = try input.int("flow maximum lines")
        try begin(node)
      case NativeSwiftWireOpcode.modifierAlignBy:  // Align-by (baseline) modifier
        // FLOAT line, INT flags. It aligns a Row child by a text baseline; a child with no text has
        // no baseline, and the reference then leaves it at the row's own vertical positioning. That
        // is all this player does with it: baseline alignment of text children is not modelled yet.
        let node = try nodeTakingOperation(stack, input: input)
        node.alignByWord = try input.word("align by line")
        _ = try input.int("align by flags")
      case NativeSwiftWireOpcode.clickArea:  // Legacy click area
        let id = try input.int("click area id")
        let descriptionID = try input.int("click area content description id")
        let left = try input.word("click area left")
        let top = try input.word("click area top")
        let right = try input.word("click area right")
        let bottom = try input.word("click area bottom")
        let metadataID = try input.int("click area metadata id")
        clickAreas.append(
          ParsedClickArea(
            id: id, contentDescriptionID: descriptionID, left: left, top: top,
            right: right, bottom: bottom, metadataID: metadataID))
      case NativeSwiftWireOpcode.modifierZindex:  // Z-index modifier
        try nodeTakingOperation(stack, input: input).zIndexWord = try input.word("z-index")
      case NativeSwiftWireOpcode.modifierOffset:  // Offset modifier
        let node = try nodeTakingOperation(stack, input: input)
        let x = try input.word("offset x")
        let y = try input.word("offset y")
        node.offsetWords.append((x: x, y: y))
        node.pressSteps.append(.offset(x: x, y: y))
      case NativeSwiftWireOpcode.modifierVisibility:  // Visibility modifier
        // An id, not a value: the modifier names an integer the document updates, so visibility
        // follows that integer rather than being fixed when the document is written.
        try nodeTakingOperation(stack, input: input).visibilityID = try input.int("visibility id")
      case NativeSwiftWireOpcode.modifierScroll:  // Scroll modifier
        // INT direction, then position, max and notch max as float words.
        //
        // A *container* modifier: the opcode opens a list the matching 214 closes, so it has to be
        // pushed as one. Not doing that made the 214 pop the component the modifier belongs to, and
        // the component's own content was then attached to its *parent* — a scrolled row's children
        // arrived as siblings of the row, laid out by nobody. `row_scroll_basic` is the gold that
        // caught it.
        let node = try nodeTakingOperation(stack, input: input)
        let rawDirection = try input.int("scroll direction")
        guard let direction = NativeSwiftScrollDirection(rawValue: rawDirection) else {
          throw NativeSwiftCoreError.malformed(
            offset: opcodeOffset, reason: "Unknown scroll direction \(rawDirection)")
        }
        node.scrollDirection = direction
        node.layoutModifiers.append(.scroll(direction))
        node.scrollPositionWord = try input.word("scroll position")
        node.scrollMaximumWord = try input.word("scroll maximum")
        node.scrollMaxID = node.scrollMaximumWord.flatMap(
          NativeSwiftFloatExpression.referenceID)
        node.scrollNotchMaxID = NativeSwiftFloatExpression.referenceID(
          try input.word("scroll notch maximum"))
        modifierContainers.append(
          ParsedModifierContainer(node: nil, gesture: nil, scrollOwner: node))
      case NativeSwiftWireOpcode.modifierMarquee:  // Marquee modifier
        // INT iterations, INT animation mode, then repeat delay, initial delay, spacing and velocity
        // as float words (`MarqueeModifierOperation`). A plain modifier, not a container: it lets
        // the component's content measure unbounded along x and scrolls it, on the clock, by the
        // distance it overflows the component.
        let node = try nodeTakingOperation(stack, input: input)
        node.marqueeIterations = try input.int("marquee iterations")
        node.marqueeAnimationMode = try input.int("marquee animation mode")
        node.marqueeRepeatDelayWord = try input.word(NativeSwiftWireField.marqueeRepeatDelay)
        node.marqueeInitialDelayWord = try input.word(NativeSwiftWireField.marqueeInitialDelay)
        node.marqueeSpacingWord = try input.word(NativeSwiftWireField.marqueeSpacing)
        node.marqueeVelocityWord = try input.word(NativeSwiftWireField.marqueeVelocity)
        hasMarquee = true
      case NativeSwiftWireOpcode.modifierBorder:  // Border modifier
        // INT flags, INT color id, two reserved ints, then width, corner radius and r/g/b/a as
        // float words, then INT shape type.
        let node = try nodeTakingOperation(stack, input: input)
        let flags = try input.int("border flags")
        let colorID = try input.int("border color id")
        _ = try input.int("border reserved 1")
        _ = try input.int("border reserved 2")
        let width = try input.word(NativeSwiftWireField.borderWidth)
        _ = try input.word("border corner")
        let usesColorID = flags & NativeSwiftModifierColorFlag.colorID != 0
        let red = try input.floatWord(
          "border red", requireLiteral: !usesColorID, opcode: opcode)
        let green = try input.floatWord(
          "border green", requireLiteral: !usesColorID, opcode: opcode)
        let blue = try input.floatWord(
          "border blue", requireLiteral: !usesColorID, opcode: opcode)
        let alpha = try input.floatWord(
          "border alpha", requireLiteral: !usesColorID, opcode: opcode)
        _ = try input.int("border shape type")
        node.borderARGB =
          !usesColorID ? argb(red: red, green: green, blue: blue, alpha: alpha) : nil
        node.borderColorID = usesColorID ? colorID : nil
        node.borderWidthWord = width
      case NativeSwiftWireOpcode.layoutCollapsibleRow:  // Collapsible row
        // The row half of the same family as 233, and the same wire shape as the row at 203.
        let node = ParsedNode(
          kind: .row, componentID: try input.int("collapsible row component id"))
        node.componentKind = "CollapsibleRowLayout"
        node.animationID = try input.int("collapsible row animation id")
        node.horizontalPositioning = try input.int("collapsible row horizontal positioning")
        node.verticalPositioning = try input.int("collapsible row vertical positioning")
        node.spacingWord = try input.word("collapsible row spacing")
        node.isCollapsible = true
        try begin(node)
      case NativeSwiftWireOpcode.modifierCollapsiblePriority:  // Collapsible priority modifier
        // INT orientation, FLOAT priority. It orders which children a collapsible container drops
        // first. Upstream's own `apply` is empty because it is layout input rather than a drawing
        // instruction — but it is not inert: it decides the order the container hides children in.
        let orientation = try input.int("collapsible priority orientation")
        let priority = try input.word(NativeSwiftWireField.collapsiblePriority)
        let node = try nodeTakingOperation(stack, input: input)
        node.collapsiblePriorityOrientation = orientation
        node.collapsiblePriorityWord = priority
      case NativeSwiftWireOpcode.layoutCollapsibleColumn:  // Collapsible column
        // Same wire shape as the column at 204 -- component id, animation id, both positionings,
        // then a float spacing -- because upstream's CollapsibleColumnLayout extends ColumnLayout
        // and inherits its payload.
        //
        // What it does NOT inherit is the behaviour: a collapsible column hides the children that do
        // not fit its height, in the order a CollapsiblePriority modifier gives them. The decision
        // lives in `NativeSwiftCollapsible` and both renderers apply it.
        let node = ParsedNode(
          kind: .column, componentID: try input.int("collapsible column component id"))
        node.componentKind = "CollapsibleColumnLayout"
        node.animationID = try input.int("collapsible column animation id")
        node.horizontalPositioning = try input.int("collapsible column horizontal positioning")
        node.verticalPositioning = try input.int("collapsible column vertical positioning")
        node.spacingWord = try input.word("collapsible column spacing")
        node.isCollapsible = true
        try begin(node)
      case NativeSwiftWireOpcode.layoutCanvas:  // Canvas
        let node = ParsedNode(kind: .canvas, componentID: try input.int("canvas component id"))
        node.componentKind = "CanvasLayout"
        node.animationID = try input.int("canvas animation id")
        try begin(node)
      case NativeSwiftWireOpcode.matrixRotate:  // Matrix rotate
        let words = try (0..<3).map { _ in try input.word("matrix rotate value") }
        try drawingNode().commands.append(
          ParsedDrawCommand(kind: NativeSwiftDrawKind.matrixRotate, words: words, paint: paint))
      case NativeSwiftWireOpcode.matrixScale:  // Matrix scale
        let words = try (0..<4).map { _ in try input.word("matrix scale value") }
        try drawingNode().commands.append(
          ParsedDrawCommand(kind: NativeSwiftDrawKind.matrixScale, words: words, paint: paint))
      case NativeSwiftWireOpcode.matrixTranslate:  // Matrix translate
        let words = try (0..<2).map { _ in try input.word("matrix translate value") }
        try drawingNode().commands.append(
          ParsedDrawCommand(kind: NativeSwiftDrawKind.matrixTranslate, words: words, paint: paint))
      case NativeSwiftWireOpcode.matrixSkew:  // Matrix skew
        let words = try (0..<2).map { _ in try input.word("matrix skew value") }
        try drawingNode().commands.append(
          ParsedDrawCommand(kind: NativeSwiftDrawKind.matrixSkew, words: words, paint: paint))
      case NativeSwiftWireOpcode.layoutText:  // Text layout
        let node = ParsedNode(kind: .text, componentID: try input.int("text component id"))
        node.componentKind = "TextLayout"
        node.animationID = try input.int("text animation id")
        let textID = try input.int(NativeSwiftWireField.textID)
        let color = UInt32(bitPattern: Int32(try input.int("text color")))
        let size = try input.word(NativeSwiftWireField.textSize)
        let style = try input.int("text style")
        let weight = try input.word("text weight")
        let familyID = try input.int("text family id")
        let alignmentAndFlags = try input.int("text alignment")
        let flags =
          UInt32(bitPattern: Int32(alignmentAndFlags)) >> NativeSwiftTextAlignment.flagsShift
        // The dynamic-colour flag makes `color` the id of a colour (a named colour, a theme pair, an
        // expression) rather than ARGB, resolved like CoreText's colour id. Any other flag is a
        // feature this player does not have.
        let usesColorID = flags & NativeSwiftTextLayoutFlag.dynamicColor != 0
        guard flags & ~NativeSwiftTextLayoutFlag.dynamicColor == 0 else {
          throw NativeSwiftCoreError.unsupported(
            opcode: opcode, offset: opcodeOffset, reason: "text layout flags")
        }
        // An overflow outside the five AndroidX defines renders as clip there, rather than refusing
        // the document; `text_style_and_layout_text` writes 0.
        let wireOverflow = try input.int("text overflow")
        let overflow =
          (NativeSwiftTextOverflow.clip...NativeSwiftTextOverflow.middleEllipsis).contains(
            wireOverflow)
          ? wireOverflow : NativeSwiftTextOverflow.clip
        let maximumLines = try input.int("text maximum lines")
        // `size` is no longer checked here: it may be a reference, and `resolvedFloat` applies the
        // same `> 0` rule once there is a number to apply it to.
        // An alignment outside 1...6 lays out as `start`, as `CoreText` resolves it: AndroidX's
        // `TextLayout` leaves `textAlign` at 0 when the document never set one.
        let alignment = NativeSwiftTextAlignment(wireValue: alignmentAndFlags)
        guard (0...3).contains(style), maximumLines > 0
        else { throw input.malformed("Invalid text layout values") }
        let colorID = usesColorID ? Int(Int32(bitPattern: color)) : nil
        node.text = ParsedText(
          textID: textID, colorARGB: colorID.flatMap { colors[$0] } ?? color, colorID: colorID,
          sizeWord: size, style: style,
          weightWord: weight,
          familyID: familyID, alignment: alignment, overflow: overflow,
          maximumLines: maximumLines)
        try begin(node)
      case NativeSwiftWireOpcode.layoutImage:  // Image layout
        let node = ParsedNode(kind: .image, componentID: try input.int("image component id"))
        node.componentKind = "ImageLayout"
        node.animationID = try input.int("image animation id")
        let imageID = try input.int("image bitmap id")
        let scaleType = try input.int("image scale type")
        let alpha = try input.word("image alpha")
        guard let bitmap = images[imageID] else {
          throw input.malformed("Missing bitmap \(imageID)")
        }
        guard (0...7).contains(scaleType) else { throw input.malformed("Invalid image scale type") }
        let source: [UInt32] = [
          0, 0, Float(bitmap.width).bitPattern, Float(bitmap.height).bitPattern,
        ]
        node.commands.append(
          ParsedDrawCommand(
            kind: NativeSwiftDrawKind.bitmap, words: [], paint: paint,
            image: ParsedImageDraw(
              imageID: imageID, source: source, destination: source, scaleType: scaleType,
              scaleFactor: Float(1).bitPattern, contentDescriptionID: 0), alphaWord: alpha))
        try begin(node)
      case NativeSwiftWireOpcode.hostNamedAction:  // Host named action
        let action = ParsedNamedAction(
          nameTextID: try input.int("host action name text id"),
          valueType: try input.int("host action value type"),
          valueID: try input.int("host action value id"))
        guard let container = actionContainer() else {
          throw input.malformed("Host named action is outside a click modifier")
        }
        // A RUN_ACTION body never runs a host action; see `ParsedRunAction`.
        if case .runAction = container.actionSink { break }
        appendAction(.named(action), to: container)
      case NativeSwiftWireOpcode.valueIntegerExpressionChangeAction:
        // Integer expression change action
        let targetID = try input.longAsInt("integer action target id")
        let expressionID = try input.longAsInt("integer action expression id")
        guard let container = actionContainer() else {
          throw input.malformed("Integer action is outside a click modifier")
        }
        guard integerExpressions[expressionID] != nil || integers[expressionID] != nil else {
          throw input.malformed("Missing integer action expression \(expressionID)")
        }
        appendAction(
          .integerExpression(targetID: targetID, expressionID: expressionID), to: container)
      case NativeSwiftWireOpcode.valueFloatExpressionChangeAction:
        // Float expression change action
        // How a document mutates its own state: `score = score + 1`. Two ints, not longs -- the
        // integer-expression sibling at 218 reads longs, and the widths are not interchangeable.
        let targetID = try input.int("float action target id")
        let expressionID = try input.int("float action expression id")
        guard let container = actionContainer() else {
          throw input.malformed("Float action is outside a click modifier")
        }
        guard floatExpressions[expressionID] != nil else {
          throw input.malformed("Missing float action expression \(expressionID)")
        }
        appendAction(
          .floatExpression(targetID: targetID, expressionID: expressionID), to: container)
      case NativeSwiftWireOpcode.valueIntegerChangeAction:  // Integer value change action
        let targetID = try input.int("integer value action target id")
        let value = try input.int("integer value action value")
        guard let container = actionContainer() else {
          throw input.malformed("Integer value action is outside a click modifier")
        }
        appendAction(.integerValue(targetID: targetID, value: value), to: container)
      case NativeSwiftWireOpcode.containerEnd:  // Container end
        if let scope = functionScope, modifierContainers.last?.isFunctionBody == true {
          functions[scope.id] = ParsedFunction(
            id: scope.id, argumentIDs: scope.argumentIDs, expressions: scope.expressions,
            expressionPositions: scope.expressionPositions, commands: scope.body.commands,
            offset: scope.offset)
          paint = scope.outerPaint
          functionScope = nil
        }
        if !modifierContainers.isEmpty {
          if let scope = impulseScopes.last, scope.depth == modifierContainers.count {
            impulseScopes.removeLast()
            if scope.segment >= 0 {
              impulseTrailingProcess[scope.impulse] = scope.segment
            } else {
              impulses[scope.impulse].processSegment = impulseTrailingProcess[scope.impulse]
            }
          }
          modifierContainers.removeLast()
        } else {
          // Modern AndroidX documents carry a final document-level terminator after the root.
          if stack.isEmpty, input.isAtEnd {
            definitionEnds.balanced = false
            break
          }
          guard !stack.isEmpty else { throw input.malformed("Unmatched container end") }
          let closed = stack.removeLast().node
          if closed.roundedClip != .none {
            closed.settleRoundedClip(lastBackground: backgroundsAfterClips.removeLast())
          }
        }
      case NativeSwiftWireOpcode.modifierWidthIn:  // Minimum/maximum width
        let node = try nodeTakingSize(stack, input: input)
        node.minimumWidthWord = try input.word(NativeSwiftWireField.minimumWidth)
        node.maximumWidthWord = try input.word(NativeSwiftWireField.maximumWidth)
        node.layoutModifiers.append(
          .constraint(
            horizontal: true, required: false, minimumWord: node.minimumWidthWord,
            maximumWord: node.maximumWidthWord))
      case NativeSwiftWireOpcode.modifierHeightIn:  // Minimum/maximum height
        let node = try nodeTakingSize(stack, input: input)
        node.minimumHeightWord = try input.word(NativeSwiftWireField.minimumHeight)
        node.maximumHeightWord = try input.word(NativeSwiftWireField.maximumHeight)
        node.layoutModifiers.append(
          .constraint(
            horizontal: false, required: false, minimumWord: node.minimumHeightWord,
            maximumWord: node.maximumHeightWord))
      case NativeSwiftWireOpcode.modifierDimensionConstraints:  // Dimension constraints
        // A BYTE type, then the minimum and maximum, each -1 when not applied. Only the *required*
        // types constrain a component outside the compositional measure: AndroidX's
        // `applyWidthConstraint` and `applyHeightConstraint` clamp for those alone, and the plain
        // horizontal and vertical ones only take part in measure version 5's modifier chain.
        let node = try nodeTakingSize(stack, input: input)
        let type = try input.u8("dimension constraints type")
        typealias ConstraintType = NativeSwiftDimensionConstraintType
        guard (ConstraintType.horizontal...ConstraintType.requiredVertical).contains(type) else {
          throw input.malformed("Unknown dimension constraints type \(type)")
        }
        let minimumWord = try input.word("dimension constraints minimum")
        let maximumWord = try input.word("dimension constraints maximum")
        node.layoutModifiers.append(
          .constraint(
            horizontal: type == ConstraintType.horizontal
              || type == ConstraintType.requiredHorizontal,
            required: type == ConstraintType.requiredHorizontal
              || type == ConstraintType.requiredVertical,
            minimumWord: minimumWord, maximumWord: maximumWord))
        switch type {
        case ConstraintType.requiredHorizontal:
          if minimumWord != nativeSwiftNegativeOneWord { node.minimumWidthWord = minimumWord }
          if maximumWord != nativeSwiftNegativeOneWord { node.maximumWidthWord = maximumWord }
        case ConstraintType.requiredVertical:
          if minimumWord != nativeSwiftNegativeOneWord { node.minimumHeightWord = minimumWord }
          if maximumWord != nativeSwiftNegativeOneWord { node.maximumHeightWord = maximumWord }
        default:
          break
        }
      case NativeSwiftWireOpcode.coreText:  // CoreText
        let textID = try input.int("core text id")
        let own = try textProperties("CoreText")
        // A named style supplies defaults; the text's own properties override them.
        var properties = ParsedTextProperties()
        if let styleID = own.integers[NativeSwiftTextProperty.textStyleID], styleID != -1 {
          properties = try inheritedTextProperties(styleID)
        }
        properties.integers.merge(own.integers) { _, own in own }
        properties.floats.merge(own.floats) { _, own in own }
        properties.arrays.merge(own.arrays) { _, own in own }
        let integers = properties.integers
        let floats = properties.floats
        let componentID = integers[NativeSwiftTextProperty.componentID] ?? -(textID + 1)
        let node = ParsedNode(kind: .text, componentID: componentID)
        node.componentKind = "CoreText"
        let color =
          integers[NativeSwiftTextProperty.colorID].flatMap { colors[$0] }
          ?? UInt32(bitPattern: Int32(integers[NativeSwiftTextProperty.color] ?? -16_777_216))
        node.text = ParsedText(
          textID: textID, colorARGB: color, colorID: integers[NativeSwiftTextProperty.colorID],
          sizeWord: floats[NativeSwiftTextProperty.fontSize] ?? Float(36).bitPattern,
          style: integers[NativeSwiftTextProperty.fontStyle] ?? NativeSwiftFontStyle.normal,
          weightWord: floats[NativeSwiftTextProperty.fontWeight] ?? Float(400).bitPattern,
          familyID: integers[NativeSwiftTextProperty.fontFamily] ?? -1,
          alignment: integers[NativeSwiftTextProperty.textAlign].map(
            NativeSwiftTextAlignment.init(wireValue:)) ?? .left,
          overflow: integers[NativeSwiftTextProperty.overflow] ?? NativeSwiftTextOverflow.clip,
          maximumLines: integers[NativeSwiftTextProperty.maxLines] ?? Int.max,
          autosize: integers[NativeSwiftTextProperty.autosize].flatMap {
            $0 != 0
              ? (
                minimumWord: floats[NativeSwiftTextProperty.minFontSize],
                maximumWord: floats[NativeSwiftTextProperty.maxFontSize]
              ) : nil
          },
          fontSettingTagIDs: properties.arrays[NativeSwiftTextProperty.fontAxis] ?? [],
          fontSettingValueWords: (properties.arrays[NativeSwiftTextProperty.fontAxisValues] ?? [])
            .map { UInt32(truncatingIfNeeded: $0) })
        try begin(node)
      case NativeSwiftWireOpcode.accessibilitySemantics:  // Accessibility semantics
        // Outside any component the semantics describe the document itself, beside its root
        // content description; they attach to the root once there is one. Refusing them refused
        // every document that describes itself this way.
        let node = stack.last?.node
        let contentDescriptionID = try input.int("content description id")
        let role = try input.u8("semantic role")
        let textID = try input.int("semantic text id")
        let stateDescriptionID = try input.int("state description id")
        let mode = try input.u8("semantic mode")
        let enabled = try input.u8("semantic enabled")
        let clickable = try input.u8("semantic clickable")
        // Out-of-range values degrade this metadata rather than rejecting the document. These
        // fields describe a component to a screen reader and contribute nothing to the painted
        // frame, and the operation is fixed-width, so a value this player does not recognise costs
        // no sync and tells us nothing about the rest of the stream. The reference player reads all
        // four without validating any of them.
        //
        // The catalog sheet writes role 255 for "no role", which a `role <= 9` guard rejected -- and
        // with it the whole document, including everything it draws. `icon`, `button-compact` and
        // `button-loading` were refused on that alone. -1 is the unspecified role the UIKit side
        // already falls back to, so an unrecognised one resolves there too.
        typealias Role = NativeSwiftAccessibilityRole
        typealias Mode = NativeSwiftAccessibilityMode
        let semantics = ParsedAccessibility(
          contentDescriptionID: contentDescriptionID,
          role: role <= Role.unknown ? role : Role.unspecified, textID: textID,
          stateDescriptionID: stateDescriptionID, mode: mode <= Mode.merge ? mode : Mode.set,
          isEnabled: enabled != 0, isClickable: clickable != 0)
        if let node { node.accessibility = semantics } else { documentAccessibility = semantics }
        #if os(macOS)
          node?.hasOnlySizes = false
        #endif
        accessibilityRecords.append(semantics)
      case NativeSwiftWireOpcode.rootContentBehavior:
        // How a host should scroll, align and size the root. The native hosts already fit the
        // document to their view, so the four fields are read and validated but steer nothing yet;
        // refusing the operation refused every document that declared it, drawing included.
        for field in ["scroll", "alignment", "sizing", "mode"] {
          _ = try input.int("root content behavior \(field)")
        }
      case NativeSwiftWireOpcode.dataBoolean:
        let id = try input.int("boolean constant id")
        switch try input.u8("boolean constant value") {
        case 0: booleanConstants[id] = false
        case 1: booleanConstants[id] = true
        case let value: throw input.malformed("Invalid boolean byte \(value)")
        }
      case NativeSwiftWireOpcode.dataLong:
        let id = try input.int("long constant id")
        let high = UInt64(try input.word("long constant high word"))
        let low = UInt64(try input.word("long constant low word"))
        longConstants[id] = Int64(bitPattern: high << 32 | low)
      case NativeSwiftWireOpcode.attributeTime:
        let outputID = try input.int("time attribute output id")
        let timeID = try input.int("time attribute time id")
        let type = try input.signedU16("time attribute type")
        let count = try input.signedU16("time attribute argument count")
        guard (0...32).contains(count) else {
          throw input.malformed("Invalid time argument count \(count)")
        }
        let arguments = try (0..<count).map { _ in try input.int("time attribute argument") }
        let attribute = ParsedTimeAttribute(
          outputID: outputID, timeID: timeID, type: type & 0xff, argumentIDs: arguments)
        timeAttributes.append(attribute)
        resolutionSteps.append(.timeAttribute(attribute))
      case NativeSwiftWireOpcode.debugMessage:
        // A diagnostic for the host's log. AndroidX prints it and changes nothing else; this core
        // has no log channel, so reading it past is the whole of its effect.
        _ = try input.int("debug message text id")
        _ = try input.word("debug message value")
        _ = try input.int("debug message flags")
      case NativeSwiftWireOpcode.dataSound:
        let id = try input.int("sound data id")
        sounds[id] = .data(try input.data("sound data", maximum: maximumSoundBytes))
      case NativeSwiftWireOpcode.playSound:
        let id = try input.int("play sound id")
        if let container = actionContainer(),
          container.gesture != nil || container.actionSink != nil
        {
          // A RUN_ACTION body plays no sound; see `ParsedRunAction`.
          if case .runAction = container.actionSink { break }
          appendAction(.playSound(id: id), to: container)
        } else {
          frameEffects.append(
            ParsedFrameEffect(
              action: .playSound(id: id),
              impulseGate: impulseScope.map {
                ParsedImpulseGate(impulse: $0.impulse, segment: $0.segment)
              }))
        }
      case NativeSwiftWireOpcode.soundExpression:
        let id = try input.int("sound expression id")
        for field in ["left volume", "right volume", "rate"] {
          _ = try input.word("sound expression \(field)")
        }
        let count = try input.count(
          "sound expression parameter count", maximum: maximumSoundParameters)
        sounds[id] = .expression(
          try (0..<count).map { _ in
            try input.word("sound expression parameter")
          })
      case NativeSwiftWireOpcode.impulseStart:
        // A window of time on the animation clock. Its children run once, on the first frame
        // inside the window; a trailing IMPULSE_PROCESS runs on every frame after that until the
        // window closes. Draw commands inside carry that gate; see `impulseAllows`.
        guard impulseScopes.isEmpty else {
          throw NativeSwiftCoreError.unsupported(
            opcode: opcode, offset: opcodeOffset, reason: "nested impulses are not migrated")
        }
        let duration = try input.word("impulse duration")
        let startAt = try input.word("impulse start")
        impulses.append(
          ParsedImpulse(durationWord: duration, startAtWord: startAt, processSegment: nil))
        modifierContainers.append(ParsedModifierContainer(node: nil, gesture: nil))
        impulseScopes.append(
          ImpulseScope(impulse: impulses.count - 1, segment: -1, depth: modifierContainers.count))
      case NativeSwiftWireOpcode.impulseProcess:
        guard let scope = impulseScopes.last, scope.segment == -1 else {
          throw input.malformed("ImpulseProcess outside an ImpulseStart")
        }
        let segment = impulseSegmentCounts[scope.impulse, default: 0]
        impulseSegmentCounts[scope.impulse] = segment + 1
        modifierContainers.append(ParsedModifierContainer(node: nil, gesture: nil))
        impulseScopes.append(
          ImpulseScope(impulse: scope.impulse, segment: segment, depth: modifierContainers.count))
      case NativeSwiftWireOpcode.wakeIn:
        // Asks the host to resolve the document again after this many seconds.
        wakeWords.append(try input.word("wake in seconds"))
      case NativeSwiftWireOpcode.valueFloatChangeAction,
        NativeSwiftWireOpcode.valueStringChangeAction,
        NativeSwiftWireOpcode.hostAction, NativeSwiftWireOpcode.hostMetadataAction,
        NativeSwiftWireOpcode.hapticFeedback:
        // Actions run when the click modifier that encloses them fires. Outside one there is
        // nothing to fire them, and the reference leaves them inert rather than rejecting the
        // document. RUN_ACTION does not dispatch host effects, and EVENT_ACTION does not run
        // haptics, matching the reference's action container rules.
        let container = actionContainer()
        let action: ParsedAction?
        switch opcode {
        case NativeSwiftWireOpcode.valueFloatChangeAction:
          action = .floatValue(
            targetID: try input.int("float value action target id"),
            value: try input.word("float value action value"))
        case NativeSwiftWireOpcode.valueStringChangeAction:
          action = .textValue(
            targetID: try input.int("text value action target id"),
            textID: try input.int("text value action text id"))
        case NativeSwiftWireOpcode.hostAction:
          action = .hostAction(id: try input.int("host action id"))
        case NativeSwiftWireOpcode.hostMetadataAction:
          let id = try input.int("host metadata action id")
          action = .hostMetadataAction(
            id: id, textID: try input.int("host metadata action text id"))
        default:
          action = .haptic(type: try input.int("haptic feedback type"))
        }
        guard let container, container.gesture != nil || container.actionSink != nil else {
          if opcode == NativeSwiftWireOpcode.hapticFeedback, let action {
            frameEffects.append(
              ParsedFrameEffect(
                action: action,
                impulseGate: impulseScope.map {
                  ParsedImpulseGate(impulse: $0.impulse, segment: $0.segment)
                }))
          }
          break
        }
        if let action {
          switch container.actionSink {
          case .runAction
          where opcode == NativeSwiftWireOpcode.hostAction
            || opcode == NativeSwiftWireOpcode.hostMetadataAction
            || opcode == NativeSwiftWireOpcode.hapticFeedback:
            break
          case .eventHandler where opcode == NativeSwiftWireOpcode.hapticFeedback:
            break
          default:
            appendAction(action, to: container)
          }
          break
        }
      case NativeSwiftWireOpcode.eventAction:
        // EventActionOperation.read: a payload version (0 is the only one), the event type, the
        // event metadata it filters on, 16 bits of common flags and 16 of the handler's own.
        // Unless the common flags rule them out, a counted list of data ids and a length-prefixed
        // condition follow. It is a container, closed by CONTAINER_END, of the actions the handler
        // runs. The reference does not bound the data-id count; this decoder bounds it like other
        // lists.
        let version = try input.int("event action version")
        guard version == NativeSwiftEventActionWire.version else {
          throw NativeSwiftCoreError.unsupported(
            opcode: opcode, offset: opcodeOffset, reason: "event action version \(version)")
        }
        let type = try input.int("event action type")
        let filter = try input.int("event action filter")
        let commonFlags = Int(try input.u16("event action common flags"))
        let flags = Int(try input.u16("event action flags"))
        var dataIDs: [Int] = []
        if commonFlags & NativeSwiftEventActionWire.flagNoData == 0 {
          let count = try input.count("event action data count", maximum: maximumProperties)
          dataIDs = try (0..<count).map { _ in try input.int("event action data id") }
        }
        var condition: [UInt32]?
        if commonFlags & NativeSwiftEventActionWire.flagUnconditional == 0 {
          let length = try input.count("event action condition length", maximum: 32)
          condition = try (0..<length).map { _ in try input.word("event action condition word") }
        }
        eventHandlers.append(
          ParsedEventHandler(
            type: type, filter: filter, flags: flags, dataIDs: dataIDs, condition: condition,
            offset: opcodeOffset))
        modifierContainers.append(
          ParsedModifierContainer(
            node: nil, gesture: nil, actionSink: .eventHandler(eventHandlers.count - 1)))
      case NativeSwiftWireOpcode.runAction:
        // RunActionOperation.read: no payload. A container, closed by CONTAINER_END, of actions
        // run on every paint; see `ParsedRunAction`.
        runActions.append(ParsedRunAction(followsComponent: componentSeen))
        modifierContainers.append(
          ParsedModifierContainer(
            node: nil, gesture: nil, actionSink: .runAction(runActions.count - 1)))
      case NativeSwiftWireOpcode.textStyle:
        let style = try textProperties("TextStyle")
        // A style names itself with the property that names a component in CoreText.
        guard let styleID = style.integers[NativeSwiftTextProperty.componentID] else {
          throw input.malformed("TextStyle declares no style id")
        }
        textStyles[styleID] = style
      case NativeSwiftWireOpcode.idLookup:
        let lookup = ParsedIdLookup(
          outputID: try input.int("id lookup output id"),
          listID: try input.int("id lookup list id"),
          index: try input.word("id lookup index"))
        idLookups.append(lookup)
        resolutionSteps.append(.idLookup(lookup))
      case NativeSwiftWireOpcode.textLength:
        let length = ParsedTextLength(
          outputID: try input.int("text length output id"),
          textID: try input.int("text length text id"))
        resolutionSteps.append(.textLength(length))
      case NativeSwiftWireOpcode.textSubtext:
        let subtext = ParsedTextTransform(
          outputID: try input.int("text subtext output id"),
          textID: try input.int("text subtext source id"),
          start: try input.word("text subtext start"),
          length: try input.word("text subtext length"),
          operation: NativeSwiftTextTransformOperation.identity)
        appendTextOperation(.subtext(subtext))
      case NativeSwiftWireOpcode.attributeText:
        let outputID = try input.int("text attribute output id")
        let textID = try input.int("text attribute text id")
        let type = try input.signedU16("text attribute type")
        _ = try input.u16("text attribute reserved")
        // Selectors 0-5 read the text's bounds under the current paint, which is host metrics
        // this core does not have yet, and leave the output as it was; 6 is its length.
        if type & 0xff == NativeSwiftTextAttributeType.length {
          let length = ParsedTextLength(outputID: outputID, textID: textID)
          resolutionSteps.append(.textLength(length))
        }
      case NativeSwiftWireOpcode.textMeasure:
        // Bounds under the current paint are host text metrics, which this core does not have yet.
        // The operation is read and its output left as it was, which is what the reference does
        // for a selector it cannot serve, rather than refusing everything else the document draws.
        _ = try input.int("text measure output id")
        _ = try input.int("text measure text id")
        // Known selectors run `measureWidth...measureBottom`. An unknown one is not malformed: the
        // reference's `TextMeasure.paint` has no default branch and leaves the output untouched,
        // which is also all this core does for the known ones until it has host metrics.
        _ = try input.int("text measure type")
      case NativeSwiftWireOpcode.theme:
        // Operations after a THEME belong to that theme until the next one. A host that requests
        // no theme — the only kind this player is today — shows every theme's operations, as the
        // reference does for THEME_UNSPECIFIED, so the marker is read and scopes nothing yet.
        _ = try input.int("theme")
      case NativeSwiftWireOpcode.drawArc:  // Draw arc
        let words = try (0..<6).map { _ in try input.word("draw arc value") }
        try drawingNode().commands.append(
          ParsedDrawCommand(kind: NativeSwiftDrawKind.arc, words: words, paint: paint))
      case NativeSwiftWireOpcode.layoutCompute:
        // INT type, INT bounds id, BOOLEAN animateChanges, then a container body up to its
        // ContainerEnd. The reference makes it a modifier of the component whose operations it
        // sits among; anywhere else — top level, an action body — it is an inert container.
        let type = try input.int("layout compute type")
        let boundsID = try input.int("layout compute bounds id")
        let animateChanges = try input.u8("layout compute animate changes") != 0
        let steps = try readLayoutComputeBody()
        if let opened = stack.last, opened.expansionDepth == suspendedInputs.count,
          opened.modifierDepth == modifierContainers.count
        {
          let owner = opened.node
          owner.layoutComputes.append(
            ParsedLayoutCompute(
              type: type, boundsID: boundsID, animateChanges: animateChanges, steps: steps))
          #if os(macOS)
            owner.hasOnlySizes = false
          #endif
        }
      case NativeSwiftWireOpcode.macroBlock:
        // A MacroBlock is a MacroCall's slot argument, and the call captures its own. One read
        // here is outside any call: the reference keeps it as a container whose `apply` does
        // nothing, so nothing in it draws or lays out. Its body is walked (bounded, and counted
        // in the census) and dropped.
        _ = try input.int(NativeSwiftWireField.macroBlockIndex)
        _ = try captureMacroBody()
      default:
        throw NativeSwiftCoreError.unsupported(
          opcode: opcode, offset: opcodeOffset, reason: "operation family not migrated")
      }
      if let impulseScope {
        let structural = [
          NativeSwiftWireOpcode.impulseStart, NativeSwiftWireOpcode.impulseProcess,
          NativeSwiftWireOpcode.containerEnd,
        ].contains(opcode)
        if impulseScope.segment == -1, !structural {
          impulseTrailingProcess.removeValue(forKey: impulseScope.impulse)
        }
        // An impulse gates what it draws. Anything else inside one — state, layout, a wake —
        // would run on every frame here rather than only in its window, so it is refused rather
        // than run at the wrong time.
        if impulseDrawTargets.isEmpty, frameEffects.count == frameEffectCountBeforeOperation,
          !structural
        {
          throw NativeSwiftCoreError.unsupported(
            opcode: opcode, offset: opcodeOffset,
            reason: "only drawing is migrated inside an impulse")
        }
        let gate = ParsedImpulseGate(impulse: impulseScope.impulse, segment: impulseScope.segment)
        for target in impulseDrawTargets {
          for index in target.count..<target.node.commands.count {
            target.node.commands[index].impulseGate = gate
          }
        }
        impulseDrawTargets.removeAll()
      }
      spans.append(
        NativeSwiftOperationSpan(
          opcode: opcode, offset: opcodeOffset, endOffset: input.offset))
    }
    guard impulseScopes.isEmpty else { throw input.malformed("Unclosed impulse") }
    guard functionScope == nil else { throw input.malformed("Unclosed FloatFunctionDefine") }
    guard stack.isEmpty else { throw input.malformed("Unclosed layout container") }
    if !modifierContainers.isEmpty { definitionEnds.balanced = false }
    if definitionEnds.requiresBalance, definitionEnds.consumed > 0, !definitionEnds.balanced {
      throw input.malformed("Definition ends leave the document unbalanced")
    }
    // A *data-only* document declares expressions, colours and text with nothing to draw, so it
    // carries no root component at all. A renderer handed one has been given something it cannot
    // paint and refusing it is right — but a conformance run still has to answer the scalar probes
    // those documents assert, so it asks for this mode and gets an empty root of the document's own
    // size. The strict path is the default and stays that way.
    let decodedRoot: ParsedNode?
    if let root {
      decodedRoot = root
    } else if toleratingRootlessData {
      decodedRoot = ParsedNode(
        kind: NativeSwiftNodeSnapshot.Kind.root, componentID: decoderMadeRootID)
    } else {
      decodedRoot = nil
    }
    guard let root = decodedRoot, root.kind == .root else {
      throw input.malformed("Missing root component")
    }
    if let documentAccessibility, root.accessibility == nil {
      root.accessibility = documentAccessibility
    }
    // A clock reference can hide in a float expression, in a text-from-float conversion, in a colour
    // expression's channels, or in any word a node kept — a draw command, a dimension, a path
    // argument. Scanning only the expressions left a document whose clock display converted
    // `TIME_IN_SEC` straight to text without ever asking for another frame.
    func references(where isTarget: (Int) -> Bool, in words: [UInt32]) -> Bool {
      words.contains { NativeSwiftFloatExpression.referenceID($0).map(isTarget) ?? false }
    }
    // Actions, handler conditions and functions read when a tap or an event runs them, so they
    // count for a value read on demand (a scroll's extents), not for a clock that needs frames.
    func readWhenRun(where isTarget: (Int) -> Bool) -> Bool {
      eventHandlers.contains { handler in
        references(where: isTarget, in: handler.condition ?? [])
          || handler.actions.contains { $0.reads(where: isTarget) }
      }
        || runActions.contains { $0.actions.contains { $0.reads(where: isTarget) } }
        || functions.values.contains { function in
          function.expressions.contains { references(where: isTarget, in: $0.words) }
            || function.commands.contains { references(where: isTarget, in: $0.words) }
        }
    }
    func references(
      where isTarget: (Int) -> Bool, includingReadsWhenRun: Bool = false,
      countingScrollExtents: Bool = true
    ) -> Bool {
      if root.references(
        where: isTarget, includingReadsWhenRun: includingReadsWhenRun,
        countingScrollExtents: countingScrollExtents)
      {
        return true
      }
      if includingReadsWhenRun, readWhenRun(where: isTarget) { return true }
      if expressions.contains(where: { references(where: isTarget, in: $0.words) }) { return true }
      // Steps, not `integerExpressions` (last per id): a shadowed expression at a reused id runs.
      if resolutionSteps.contains(where: { step in
        guard case .integerExpression(_, let expression) = step else { return false }
        return NativeSwiftIntegerExpression.references(
          where: isTarget, mask: expression.mask, tokens: expression.tokens)
      }) {
        return true
      }
      if textOperations.contains(where: { operation in
        switch operation {
        case .fromFloat(let op): return references(where: isTarget, in: [op.value])
        case .merge: return false
        case .lookupInt(let op): return isTarget(op.indexID)
        case .lookup(let op): return references(where: isTarget, in: [op.index])
        case .transform(let op), .subtext(let op):
          return references(where: isTarget, in: [op.start, op.length])
        }
      }) {
        return true
      }
      if idLookups.contains(where: { references(where: isTarget, in: [$0.index]) }) { return true }
      if floatListUpdates.values.contains(where: { updates in
        updates.contains { references(where: isTarget, in: [$0.index, $0.value]) }
      }) {
        return true
      }
      if matrixVectorMath.contains(where: { references(where: isTarget, in: $0.inputWords) }) {
        return true
      }
      if matrixExpressions.values.contains(where: { references(where: isTarget, in: $0.words) }) {
        return true
      }
      if floatLists.values.contains(where: { references(where: isTarget, in: $0) }) { return true }
      if dynamicFloatLists.values.contains(where: { list in
        references(where: isTarget, in: [list.lengthWord])
          || list.updates.contains { references(where: isTarget, in: [$0.index, $0.value]) }
      }) {
        return true
      }
      if clickAreas.contains(where: {
        references(where: isTarget, in: [$0.left, $0.top, $0.right, $0.bottom])
      }) {
        return true
      }
      if references(where: isTarget, in: wakeWords) { return true }
      return colorExpressions.contains { references(where: isTarget, in: $0.floatWords) }
    }
    // A moving clock means the frame has to be re-resolved continuously.
    let continuousClockIDs: Set<Int> = [
      NativeSwiftSystemVariables.continuousSeconds, NativeSwiftSystemVariables.animationTime,
    ]
    // A time attribute measured from now, or from load, moves with the clock by itself; the
    // reference (`RcPlayerPreprocess`) asks for continuous frames for exactly those four types,
    // reading the type's low byte.
    let continuousTimeTypes: Set<Int> = [
      NativeSwiftTimeAttributeType.fromNowSeconds, NativeSwiftTimeAttributeType.fromNowMinutes,
      NativeSwiftTimeAttributeType.fromNowHours, NativeSwiftTimeAttributeType.fromLoadSeconds,
    ]
    let needsContinuousFrames =
      references(where: continuousClockIDs.contains)
      || timeAttributes.contains { continuousTimeTypes.contains($0.type & 0xFF) }
    // The discrete wall-clock fields are constant within a second, so a document that reads one has
    // to be re-resolved at least once a second or its clock freezes on the first frame.
    let discreteWallClockIDs: Set<Int> = [
      NativeSwiftSystemVariables.timeInSeconds, NativeSwiftSystemVariables.timeInMinutes,
      NativeSwiftSystemVariables.timeInHours, NativeSwiftSystemVariables.calendarMonth,
      NativeSwiftSystemVariables.offsetToUTC, NativeSwiftSystemVariables.weekDay,
      NativeSwiftSystemVariables.dayOfMonth, NativeSwiftSystemVariables.dayOfYear,
      NativeSwiftSystemVariables.year, NativeSwiftSystemVariables.epochSecond,
    ]
    let needsWallClockRefresh =
      references(where: discreteWallClockIDs.contains)
      || timeAttributes.contains { longConstants[$0.timeID] == nil }
    // Which draw commands read a component-value binding is fixed by now; settle it once here
    // rather than on every frame. The walk is iterative: the tree is up to `maximumNestingDepth`
    // deep and decode may run on a small secondary-thread stack.
    let componentValueIDs = Set(componentValues.map(\.valueID))
    if !componentValueIDs.isEmpty {
      var pending = [root]
      while let node = pending.popLast() {
        for index in node.commands.indices {
          node.commands[index].markComponentGeometry(componentValueIDs)
        }
        pending.append(contentsOf: node.children)
      }
    }
    let floatExpressionsReadForward = ParsedResolutionStep.floatExpressionsReadForward(
      resolutionSteps)
    // Particle equations and impulse windows read values each frame too, though no clock scan
    // counts them: a particle system or an impulse already asks for its own frames.
    let particleEquations =
      particleDefinitions.flatMap(\.initializationEquations)
      + particleOperations.flatMap { operation -> [[UInt32]] in
        switch operation {
        case .loop(let loop): [loop.restartEquation] + loop.updateEquations
        case .compare(let compare):
          [[compare.minimumWord, compare.maximumWord], compare.condition]
            + compare.firstEquations + compare.secondEquations
        }
      }
    func readByParticlesOrImpulses(where isTarget: (Int) -> Bool) -> Bool {
      particleEquations.contains { references(where: isTarget, in: $0) }
        || impulses.contains {
          references(where: isTarget, in: [$0.durationWord, $0.startAtWord])
        }
    }
    let scrolls = NativeSwiftScrollExtents.scrolls(in: root)
    // A named variable is read from outside: a host asks for it by name, as the conformance
    // corpus's value probes do. AndroidX's `ScrollModifierOperation.layout` loads the extents
    // whether or not anything reads them, so a named one has to be there when asked.
    let namedIDs = Set(namedVariables.values.map(\.id))
    let measuredScrolls = NativeSwiftScrollExtents.measured(scrolls) { isTarget in
      namedIDs.contains(where: isTarget)
        || references(where: isTarget, includingReadsWhenRun: true, countingScrollExtents: false)
        || readByParticlesOrImpulses(where: isTarget)
    }
    let sizeBoundComponentIDs = Set(componentValues.map(\.componentID))
    let boundComponentIDs = sizeBoundComponentIDs.union(measuredScrolls.map(\.componentID))
    #if os(macOS)
      // The place of a read component is made of the views around it.
      for componentID in boundComponentIDs { nodes[componentID]?.keepViewsAround() }
    #endif
    return ParsedDocument(
      width: width, height: height, density: density, densityBehavior: densityBehavior,
      declaredMeasureVersion: measureVersion, root: root, nodes: nodes, texts: texts,
      floats: floats,
      colors: colors, integers: integers, numericConstants: numericConstants,
      resolutionSteps: resolutionSteps, integerExpressions: integerExpressions,
      namedVariables: namedVariables, expressions: expressions,
      floatExpressions: floatExpressions,
      componentValues: componentValues, longConstants: longConstants,
      booleanConstants: booleanConstants, timeAttributes: timeAttributes, images: images,
      sounds: sounds, clickAreas: clickAreas,
      frameEffects: frameEffects,
      textProducers: ParsedTextOperation.producers(
        of: textOperations, idLists: idLists, excluding: scopedTextOutputs),
      idLists: idLists, floatLists: floatLists,
      floatListUpdates: floatListUpdates, dynamicFloatLists: dynamicFloatLists,
      dataMaps: dataMaps, propertyBundles: propertyBundles,
      contentParentComponentIDs: contentParentComponentIDs,
      matrixConstants: matrixConstants, matrixExpressions: matrixExpressions,
      animationSpecs: animationSpecs,
      animationSpecOrder: animationSpecOrder,
      pathIDs: pathIDs, pathTweenIDs: pathTweenIDs,
      accessibilityRecords: accessibilityRecords,
      shaderUniformNames: shaderUniformNames, conditionalTraces: conditionalTraces,
      impulses: impulses, wakeWords: wakeWords,
      particleDefinitions: particleDefinitions, particleOperations: particleOperations,
      eventHandlers: eventHandlers, runActions: runActions, functions: functions,
      needsContinuousFrames: needsContinuousFrames,
      hasMarquee: hasMarquee,
      needsWallClockRefresh: needsWallClockRefresh,
      linkedOperationCount: 1 + linkedTopLevelOperationCount,
      operationCensus: operationCensus,
      // A component offscreen buffer is not an image a host loads; it is drawn into.
      imageSnapshots: images.values.filter { !$0.isComponentOffscreenBuffer }
        .sorted { $0.id < $1.id }.map(\.snapshot),
      boundComponentIDs: boundComponentIDs,
      sizeBoundComponentIDs: sizeBoundComponentIDs,
      measuredScrollIDs: Set(measuredScrolls.map(\.componentID)),
      scrollsWithExtents: scrolls,
      floatExpressionsReadForward: floatExpressionsReadForward,
      layoutReadsComponentValues: !componentValueIDs.isEmpty
        && root.references(where: componentValueIDs.contains))
  }

  /// AndroidX `DrawBitmapInt`: an integer source rectangle of the bitmap drawn into an integer
  /// destination rectangle (`PaintContext.drawBitmap(int, int...)`), stretched to fill it.
  ///
  /// The id word is read as `PaintOperation.getId` reads it when the operation paints: with the
  /// dereference bit set, its low sixteen bits are an integer variable naming the bitmap, followed
  /// each frame; otherwise a literal id, looked up whole first as a path id is. A function of its
  /// own rather than a case of `decodePass`, whose frame every local of every case adds to.
  private static func intBitmapDraw(
    input: inout WireReader, images: [Int: ParsedImageResource], paint: ParsedPaint
  ) throws -> ParsedDrawCommand {
    let imageWord = try input.int("int bitmap image id")
    let source = try (0..<4).map { _ in Float(try input.int("int bitmap source")).bitPattern }
    let destination = try (0..<4).map { _ in
      Float(try input.int("int bitmap destination")).bitPattern
    }
    let descriptionID = try input.int("int bitmap content description id")
    var imageID = 0
    var imageIDVariable: Int?
    if imageWord & NativeSwiftPaintOperationID.pointerDereference != 0 {
      imageIDVariable = imageWord & NativeSwiftPaintOperationID.valueMask
    } else {
      imageID =
        images[imageWord] != nil ? imageWord : imageWord & NativeSwiftPaintOperationID.valueMask
      guard let bitmap = images[imageID] else {
        throw input.malformed("Missing bitmap \(imageID)")
      }
      guard bitmap.width > 0, bitmap.height > 0 else {
        throw input.malformed("Invalid bitmap dimensions")
      }
    }
    return ParsedDrawCommand(
      kind: NativeSwiftDrawKind.bitmap, words: [], paint: paint,
      image: ParsedImageDraw(
        imageID: imageID, source: source, destination: destination,
        scaleType: NativeSwiftImageScaleType.fillBounds, scaleFactor: Float(1).bitPattern,
        contentDescriptionID: descriptionID, imageIDVariable: imageIDVariable))
  }

  private static func applyPaint(_ words: [Int], to paint: inout ParsedPaint, input: WireReader)
    throws
  {
    var index = 0
    while index < words.count {
      let command = words[index]
      index += 1
      let encodedCommand = UInt32(bitPattern: Int32(command))
      let type = Int(encodedCommand & 0xffff)
      let highBits = Int(encodedCommand >> 16)
      let argumentCount: Int
      if type == NativeSwiftPaintCommand.gradient {
        guard index < words.count else { throw input.malformed("Truncated paint gradient") }
        let colorCount = words[index] & 0xff
        guard (1...255).contains(colorCount), index + 1 + colorCount < words.count else {
          throw input.malformed("Invalid paint gradient")
        }
        let stopCount = words[index + 1 + colorCount]
        guard stopCount == 0 || stopCount == colorCount else {
          throw input.malformed("Invalid paint gradient stops")
        }
        argumentCount =
          1 + colorCount + 1 + stopCount
          + (highBits == NativeSwiftPaintGradientKind.linear
            ? 5
            : (highBits == NativeSwiftPaintGradientKind.radial ? 4 : 2))
      } else {
        switch type {
        case NativeSwiftPaintCommand.textSize, NativeSwiftPaintCommand.color,
          NativeSwiftPaintCommand.strokeWidth, NativeSwiftPaintCommand.shader,
          NativeSwiftPaintCommand.alpha, NativeSwiftPaintCommand.colorFilter,
          NativeSwiftPaintCommand.typeface, NativeSwiftPaintCommand.colorID,
          NativeSwiftPaintCommand.colorFilterID, NativeSwiftPaintCommand.shaderMatrix,
          NativeSwiftPaintCommand.strokeMiter, NativeSwiftPaintCommand.fallbackTypeface:
          argumentCount = 1
        case NativeSwiftPaintCommand.texture: argumentCount = 3
        case NativeSwiftPaintCommand.strokeCap, NativeSwiftPaintCommand.style,
          NativeSwiftPaintCommand.imageFilterQuality, NativeSwiftPaintCommand.antiAlias,
          NativeSwiftPaintCommand.strokeJoin, NativeSwiftPaintCommand.filterBitmap,
          NativeSwiftPaintCommand.blendMode, NativeSwiftPaintCommand.clearColorFilter:
          argumentCount = 0
        case NativeSwiftPaintCommand.fontAxis: argumentCount = highBits * 2
        case NativeSwiftPaintCommand.pathEffect: argumentCount = highBits
        default:
          throw NativeSwiftCoreError.unsupported(
            opcode: NativeSwiftWireOpcode.paintValues, offset: input.offset,
            reason: "paint command \(type)")
        }
      }
      guard index + argumentCount <= words.count else { throw input.malformed("Truncated paint") }
      switch type {
      case NativeSwiftPaintCommand.textSize:
        paint.textSize = UInt32(bitPattern: Int32(words[index]))
      case NativeSwiftPaintCommand.color:
        paint.colorARGB = UInt32(bitPattern: Int32(words[index]))
        paint.colorID = nil
      case NativeSwiftPaintCommand.strokeWidth:
        paint.strokeWidth = UInt32(bitPattern: Int32(words[index]))
      case NativeSwiftPaintCommand.strokeCap:
        paint.strokeCap = NativeSwiftStrokeCap(wireValue: highBits)
      case NativeSwiftPaintCommand.style:
        paint.isStroke = highBits == NativeSwiftPaintStyle.stroke
      case NativeSwiftPaintCommand.alpha:
        paint.alpha = UInt32(bitPattern: Int32(words[index]))
      case NativeSwiftPaintCommand.strokeJoin:
        paint.strokeJoin = NativeSwiftStrokeJoin(wireValue: highBits)
      case NativeSwiftPaintCommand.blendMode:
        paint.blendMode = NativeSwiftPaintBlendMode(wireValue: highBits)
      case NativeSwiftPaintCommand.imageFilterQuality:
        // Image filter quality: 0 none, 1 low, 2 medium, 3 high. Anything else is the reference's
        // low fallback.
        paint.filterQuality =
          (NativeSwiftPaintFilterQuality.none...NativeSwiftPaintFilterQuality.high).contains(
            highBits)
          ? highBits : NativeSwiftPaintFilterQuality.low
      case NativeSwiftPaintCommand.filterBitmap:
        // The legacy filter-bitmap flag: non-zero asks for filtering, which is low quality.
        paint.filterQuality =
          highBits != 0 ? NativeSwiftPaintFilterQuality.low : NativeSwiftPaintFilterQuality.none
      case NativeSwiftPaintCommand.colorID:
        paint.colorID = words[index]
      case NativeSwiftPaintCommand.colorFilter:
        paint.colorFilterARGB = UInt32(bitPattern: Int32(words[index]))
        paint.colorFilterID = nil
        paint.colorFilterMode = NativeSwiftPaintBlendMode(wireValue: highBits)
        paint.colorFilterOffset = input.offset
      case NativeSwiftPaintCommand.colorFilterID:
        paint.colorFilterID = words[index]
        paint.colorFilterARGB = nil
        paint.colorFilterMode = NativeSwiftPaintBlendMode(wireValue: highBits)
        paint.colorFilterOffset = input.offset
      case NativeSwiftPaintCommand.clearColorFilter:
        paint.colorFilterARGB = nil
        paint.colorFilterID = nil
        paint.colorFilterMode = nil
      case NativeSwiftPaintCommand.texture:
        // A texture shader replaces whatever shader the paint carried, exactly as setting a
        // gradient does; both fields used to persist together, and the renderer's texture branch
        // then drew the texture a second time where the document asked for a gradient scrim.
        paint.textureImageID = words[index]
        paint.textureTileModeX = words[index + 1] & 0xf
        paint.textureTileModeY = (words[index + 1] >> 16) & 0xf
        paint.gradient = nil
      case NativeSwiftPaintCommand.shaderMatrix:
        // The local matrix of the shader currently installed: a NaN-encoded MatrixAccess id, or 0
        // to clear it.
        paint.shaderMatrixID = NativeSwiftMatrixExpression.referenceID(
          word: UInt32(bitPattern: Int32(words[index])))
      case NativeSwiftPaintCommand.gradient:
        // Layout, matching the reference player: a meta word carrying the colour count and the
        // colour-ID register, that many colour words, a stop count, that many stop words, and then
        // the coordinates the gradient kind calls for — linear four and a tile mode, radial three
        // and a tile mode, sweep two and none. The bounds were checked when `argumentCount` was
        // computed above.
        let meta = words[index]
        let colorCount = meta & 0xff
        let stopCount = words[index + 1 + colorCount]
        let coordinateStart = index + 2 + colorCount + stopCount
        let coordinateCount =
          highBits == NativeSwiftPaintGradientKind.linear
          ? 4
          : (highBits == NativeSwiftPaintGradientKind.radial ? 3 : 2)
        let word = { (offset: Int) in UInt32(bitPattern: Int32(words[offset])) }
        paint.gradient = ParsedGradient(
          kind: highBits,
          colorWords: Array(words[(index + 1)..<(index + 1 + colorCount)]),
          colorRegister: (meta >> 16) & 0xffff,
          stopWords: (0..<stopCount).map { word(index + 2 + colorCount + $0) },
          coordinateWords: (0..<coordinateCount).map { word(coordinateStart + $0) },
          // Only linear and radial reserve a tile-mode word in `argumentCount`; an unknown kind is
          // sized like a sweep, so reading one past its coordinates would index past the words.
          tileMode:
            highBits == NativeSwiftPaintGradientKind.linear
            || highBits == NativeSwiftPaintGradientKind.radial
            ? words[coordinateStart + coordinateCount] : 0)
        paint.textureImageID = nil
        paint.textureTileModeX = 0
        paint.textureTileModeY = 0
      default: break
      }
      index += argumentCount
    }
  }

  /// A component whose end has not been read, with the expansion and modifier-container depths it
  /// opened at. An operation read at exactly those depths is one of its direct children; anything
  /// in a conditional, macro, canvas, impulse or modifier body is not.
  private struct OpenComponent {
    let node: ParsedNode
    let expansionDepth: Int
    let modifierDepth: Int
  }

  /// The open component, marked as having an operation of its own.
  private static func nodeTakingOperation(
    _ stack: [OpenComponent], input: WireReader
  ) throws -> ParsedNode {
    let node = try nodeTakingSize(stack, input: input)
    #if os(macOS)
      node.hasOnlySizes = false
    #endif
    return node
  }

  /// As `nodeTakingOperation`, for one that only gives the component a size or a padding.
  private static func nodeTakingSize(
    _ stack: [OpenComponent], input: WireReader
  ) throws -> ParsedNode {
    guard let node = stack.last?.node else { throw input.malformed("Modifier has no component") }
    node.hasOwnOperations = true
    return node
  }

  private static func argb(red: Float, green: Float, blue: Float, alpha: Float) -> UInt32 {
    func channel(_ value: Float) -> UInt32 {
      UInt32((min(max(value, 0), 1) * 255).rounded())
    }
    return channel(alpha) << 24 | channel(red) << 16 | channel(green) << 8 | channel(blue)
  }
}

/// A modifier that measure version 5 (`CompositionalMeasurePolicy`) evaluates, as declared.
enum ParsedLayoutModifier {
  /// `WidthModifierOperation` or `HeightModifierOperation`.
  case dimension(horizontal: Bool, type: Int, word: UInt32)
  /// `WidthInModifierOperation`, `HeightInModifierOperation` or
  /// `DimensionConstraintsModifierOperation`; -1 marks a bound that is not applied.
  case constraint(horizontal: Bool, required: Bool, minimumWord: UInt32, maximumWord: UInt32)
  case padding(ParsedInsetWords)
  case scroll(NativeSwiftScrollDirection)

  fileprivate var isPadding: Bool {
    if case .padding = self { true } else { false }
  }

  /// Whether what follows it can be larger than the box.
  fileprivate var isRequiredSize: Bool {
    if case .constraint(_, required: true, _, _) = self { true } else { false }
  }
}

/// A modifier that moves or cuts where a press handler answers, or a handler itself, in wire
/// order: what `NativeSwiftPressRegion` is built from.
enum ParsedPressStep {
  case padding(ParsedInsetWords)
  case offset(x: UInt32, y: UInt32)
  /// `chainPosition` counts the layout modifiers written before it (`NativeSwiftChainFrames`).
  case clip(chainPosition: Int)
  case handler(NativeSwiftGestureKind, chainPosition: Int)

  fileprivate var isClip: Bool {
    if case .clip = self { true } else { false }
  }

  fileprivate var isOffset: Bool {
    if case .offset = self { true } else { false }
  }
}

/// One component of a decoded document.
///
/// Ownership: a node is built and mutated only while `NativeSwiftDocumentDecoder.decode` runs --
/// every setter is `fileprivate`, so nothing outside this file can write one -- and is effectively
/// immutable once `decode` returns its `ParsedDocument`. That is what lets `detachedCopy` share the
/// tree between sessions and threads without copying it.
///
/// It stays a class rather than a struct because the decoder attaches children through an open
/// stack of parents and records every node in an id table as it goes, and the frame resolver walks
/// `parent` links upwards when it measures a fill; a value type would need that whole construction
/// rewritten around indices.
///
/// What a frame reads as a whole table has its exclusivity checks off: only the decoder writes it.
final class ParsedNode {
  let kind: NativeSwiftNodeSnapshot.Kind
  let componentID: Int
  /// Every component that has a parent is one of its `children` for as long as the document lives,
  /// so the parent is there without the cost of a `weak` reference in each one.
  fileprivate(set) unowned var parent: ParsedNode?
  @exclusivity(unchecked) fileprivate(set) var children: [ParsedNode] = []
  @exclusivity(unchecked) fileprivate(set) var commands: [ParsedDrawCommand] = []
  fileprivate(set) var isClickable = false
  @exclusivity(unchecked)
  fileprivate(set) var actions: [NativeSwiftGestureKind: [ParsedAction]] = [:]
  fileprivate(set) var accessibility: ParsedAccessibility?
  fileprivate(set) var widthType = NativeSwiftDimensionType.wrap
  fileprivate(set) var widthWord: UInt32 = 0
  fileprivate(set) var heightType = NativeSwiftDimensionType.wrap
  fileprivate(set) var heightWord: UInt32 = 0
  fileprivate(set) var paddingWords = ParsedInsetWords()
  /// The size-affecting modifiers in declaration order, which measure version 5 evaluates as a
  /// chain; the collapsed fields above are what earlier versions read.
  @exclusivity(unchecked) fileprivate(set) var layoutModifiers: [ParsedLayoutModifier] = []
  /// The align-by modifier's line, as a wire float word.
  fileprivate(set) var alignByWord: UInt32?
  fileprivate(set) var minimumWidthWord: UInt32 = 0
  fileprivate(set) var maximumWidthWord: UInt32 = nativeSwiftNegativeOneWord
  fileprivate(set) var minimumHeightWord: UInt32 = 0
  fileprivate(set) var maximumHeightWord: UInt32 = nativeSwiftNegativeOneWord
  // Four words rather than one: a rounded clip states a radius per corner, and the maximum of four
  // references is not itself a word, so the reduction has to wait until they resolve.
  fileprivate(set) var cornerRadiusWords: [UInt32] = []
  /// Set by MODIFIER_CLIP_RECT, which clips a component to its own laid-out bounds and carries no
  /// payload to say so. Separate from `cornerRadiusWords` because a square clip is not a zero-radius
  /// rounded clip: the rounded modifier states radii, this one states nothing at all.
  fileprivate(set) var clipsToBounds = false
  @exclusivity(unchecked) fileprivate(set) var graphicsLayer: [Int: Float] = [:]
  /// Every offset modifier's x and y, in chain order. AndroidX places the component by their sum
  /// (`ComponentModifiers.getOffsetBeforeDrawContent`), as its press regions read them.
  @exclusivity(unchecked) fileprivate(set) var offsetWords: [(x: UInt32, y: UInt32)] = []
  fileprivate(set) var zIndexWord: UInt32?
  fileprivate(set) var visibilityID: Int?
  fileprivate(set) var backgroundARGB: UInt32?
  fileprivate(set) var backgroundColorID: Int?
  fileprivate(set) var borderARGB: UInt32?
  fileprivate(set) var borderColorID: Int?
  fileprivate(set) var borderWidthWord: UInt32 = 0
  fileprivate(set) var horizontalPositioning = NativeSwiftPositioning.start
  fileprivate(set) var verticalPositioning = NativeSwiftPositioning.top
  fileprivate(set) var animationID: Int?
  fileprivate(set) var animationSpecID: Int?
  /// The adopted spec itself: two components may each carry a spec under the same id, and the
  /// document-wide table keeps only the last one read.
  fileprivate(set) var animationSpec: NativeSwiftAnimationSpec?
  fileprivate(set) var spacingWord: UInt32 = 0
  /// The AndroidX class name of the operation that produced this node, for the conformance corpus's
  /// `tree` probe. Empty for a structural wrapper, which the corpus never names.
  fileprivate(set) var componentKind = ""
  /// Set on a `CanvasContent` (207): a content node, like the one at 201, but the one whose
  /// presence makes a `CanvasLayout` fill its children rather than lay them out as a box.
  fileprivate(set) var isCanvasContent = false
  /// Set by the scroll modifier (226).
  fileprivate(set) var scrollDirection: NativeSwiftScrollDirection?
  /// The scroll position and maximum as wire float words: a constant or a variable reference.
  fileprivate(set) var scrollPositionWord: UInt32?
  fileprivate(set) var scrollMaximumWord: UInt32?
  /// The variables a host's layout fills: how far the scroll may travel, and the content's length
  /// (AndroidX's notch maximum).
  fileprivate(set) var scrollMaxID: Int?
  fileprivate(set) var scrollNotchMaxID: Int?
  /// Set when a touch expression drags this scroll; its travel stops where the last child starts.
  fileprivate(set) var scrollHasTouchExpression = false
  /// The touch expression dragging this scroll, which decides how a release settles. Decoding sets
  /// it; it is read-only afterwards.
  fileprivate(set) var scrollTouchExpression: NativeSwiftScrollTouchExpression?
  /// Set by the marquee modifier (228). The float fields stay words so a variable resolves with the
  /// frame's values; `marqueeVelocityWord` being set is what marks the node as a marquee.
  fileprivate(set) var marqueeIterations = 0
  fileprivate(set) var marqueeAnimationMode = 0
  fileprivate(set) var marqueeRepeatDelayWord: UInt32 = 0
  fileprivate(set) var marqueeInitialDelayWord: UInt32 = 0
  fileprivate(set) var marqueeSpacingWord: UInt32 = 0
  fileprivate(set) var marqueeVelocityWord: UInt32?
  /// Set by `StateLayout` (217): the integer holding the index of the child to show.
  fileprivate(set) var stateIndexID: Int?
  /// Set by `FlowLayout` (240): children wrap onto further lines, at most this many per line and
  /// this many lines in total. Both default to unlimited.
  fileprivate(set) var flowMaximumItems: Int?
  fileprivate(set) var flowMaximumLines: Int?
  /// Set by the collapsible row/column family; see `NativeSwiftCollapsible`.
  fileprivate(set) var isCollapsible = false
  /// A `CollapsiblePriority` modifier's payload, held as a word so it resolves with the frame's
  /// values like every other float field.
  fileprivate(set) var collapsiblePriorityWord: UInt32?
  fileprivate(set) var collapsiblePriorityOrientation: Int?
  fileprivate(set) var text: ParsedText?
  fileprivate(set) var custom: ParsedCustom?
  /// The component's `LayoutComputeOperation` modifiers, in wire order.
  @exclusivity(unchecked) fileprivate(set) var layoutComputes: [ParsedLayoutCompute] = []
  /// Paddings, offsets, clips and press handlers in wire order, for `NativeSwiftPressRegion`.
  @exclusivity(unchecked) fileprivate(set) var pressSteps: [ParsedPressStep] = []
  /// What the rounded clip cuts; settled once the component is read to its end.
  @exclusivity(unchecked) fileprivate(set) var roundedClip = NativeSwiftRoundedClip.none
  /// Whether a modifier or an action was written on the component itself.
  fileprivate(set) var hasOwnOperations = false
  /// A `LayoutContent` with no operation of its own.
  var onlyHoldsChildren: Bool {
    kind == .content && !isCanvasContent && !hasOwnOperations && accessibility == nil
      && layoutComputes.isEmpty
  }
  #if os(macOS)
    /// As `NativeSwiftNodeSnapshot.mayOnlyAlign`, which only the Mac's player reads; the player
    /// counts the children.
    var mayOnlyAlign: Bool { hasOnlySizes && !keepsViewsAround }
    /// Whether this is a box that has been given sizes and paddings only.
    fileprivate var hasOnlySizes = false
    /// Whether this component and all around it have been told to keep their views.
    private var keepsViewsAround = false

    /// This component and every one around it keep their views.
    fileprivate func keepViewsAround() {
      guard !keepsViewsAround else { return }
      keepsViewsAround = true
      parent?.keepViewsAround()
    }
  #endif

  init(kind: NativeSwiftNodeSnapshot.Kind, componentID: Int) {
    self.kind = kind
    self.componentID = componentID
  }

  /// Decides what the rounded clip cuts, once the component is read to its end. `lastBackground`
  /// counts the layout modifiers before the last background after the clip.
  fileprivate func settleRoundedClip(lastBackground: Int?) {
    // A wrapper and a state layout paint only their content, and a root's clip has no size.
    guard kind != .content, kind != .root, stateIndexID == nil,
      let step = pressSteps.firstIndex(where: \.isClip),
      step == pressSteps.lastIndex(where: \.isClip),
      case .clip(let position) = pressSteps[step],
      staysInTheBox(clipAt: position, step: step)
    else {
      roundedClip = .misplaced
      return
    }

    if !layoutModifiers[..<position].contains(where: \.isPadding) {
      roundedClip = .wholeBox
    } else if !canBeCutByOneLayer(from: position, to: lastBackground) {
      roundedClip = .misplaced
    }
  }

  /// Whether the clip lies inside the component's box where that box is drawn. Elsewhere it would
  /// show what the box hides, also over a parent whose own clip is not cut in its place.
  private func staysInTheBox(clipAt position: Int, step: Int) -> Bool {
    !layoutModifiers[..<position].contains(where: \.isRequiredSize)
      && !pressSteps[step...].contains(where: \.isOffset)
  }

  /// Whether the clip has four equal radii, and nothing of the component is drawn outside it or
  /// away from it.
  private func canBeCutByOneLayer(from clip: Int, to lastBackground: Int?) -> Bool {
    guard kind != .canvas, borderARGB == nil, borderColorID == nil,
      cornerRadiusWords.allSatisfy({ $0 == cornerRadiusWords[0] })
    else { return false }
    guard let lastBackground else { return true }

    // A background has no place of its own, so it is painted at the clip: right only where nothing
    // moves it from there.
    return !layoutModifiers[clip..<lastBackground].contains { $0.isPadding || $0.isRequiredSize }
  }
}
