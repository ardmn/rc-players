import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import RcWireOperations
import Testing

@testable import RcCreation

/// The written operations of a document's canvases, resolved as AndroidX's player looks them up.
struct CanvasSizeWire {
  /// A width or height `ComponentValue` naming a canvas, and where it stands.
  struct SizeValue {
    let index: Int
    let type: Int32
    let componentID: Int32
    let valueID: Int32
    /// The `CanvasContent` open around the value, if any.
    let enclosingContent: Int32?
    /// Whether the component it names had been read when the value was.
    let isFound: Bool
  }

  /// A drawing operation inside a `CanvasContent`, with every variable id its numbers depend on.
  struct Drawing {
    let index: Int
    let content: Int32
    let reads: Set<Int32>
  }

  /// `CanvasContent` ids in the order the document writes them.
  private(set) var contents: [Int32] = []
  private(set) var values: [SizeValue] = []
  private(set) var drawings: [Drawing] = []

  init(_ document: RemoteDocument) throws {
    let operations = try WireDocument.load(from: document.encode()).operations
    let canvasIDs = Self.canvasComponentIDs(operations)
    var open: [Int32?] = []
    var read: Set<Int32> = []
    var dependencies: [Int32: Set<Int32>] = [:]

    func resolved(_ numbers: [Float]) -> Set<Int32> {
      numbers.filter { !FloatExpressionOperator.isOperator($0) }.reduce(into: []) {
        valueIDs, number in
        let valueID = IdEncoding.idFromNanBits(Int32(bitPattern: number.bitPattern))
        guard valueID != IdEncoding.noId else { return }
        valueIDs.insert(valueID)
        valueIDs.formUnion(dependencies[valueID] ?? [])
      }
    }

    for (index, operation) in operations.enumerated() {
      let content = open.compactMap { $0 }.last
      switch operation {
      case .canvasContent(let canvas):
        contents.append(canvas.componentId)
        read.insert(canvas.componentId)
        open.append(canvas.componentId)
      case .canvasLayout(let layout):
        read.insert(layout.componentId)
        open.append(nil)
      case .layoutContent(let layoutContent):
        read.insert(layoutContent.componentId)
        open.append(nil)
      case .componentValue(let size)
      where canvasIDs.contains(size.componentId)
        && (size.type == ComponentValue.width || size.type == ComponentValue.height):
        values.append(
          SizeValue(
            index: index, type: size.type, componentID: size.componentId,
            valueID: size.valueId, enclosingContent: content,
            isFound: read.contains(size.componentId)))
      case .floatExpression(let expression):
        dependencies[expression.id] = resolved(expression.expression)
      case .drawRect(let rect):
        if let content {
          let numbers = [rect.left, rect.top, rect.right, rect.bottom]
          drawings.append(Drawing(index: index, content: content, reads: resolved(numbers)))
        }
      case .drawCircle(let circle):
        if let content {
          let numbers = [circle.centerX, circle.centerY, circle.radius]
          drawings.append(Drawing(index: index, content: content, reads: resolved(numbers)))
        }
      case .containerEnd:
        try #require(!open.isEmpty, "unbalanced containers at operation \(index)")
        open.removeLast()
      default:
        if operation.layoutComponentID != nil || operation.opensPlainContainer { open.append(nil) }
      }
    }
    try #require(open.isEmpty, "a container was left open")
  }

  /// The ids of every canvas's layout, of the `LayoutContent` it opens and of its `CanvasContent`.
  private static func canvasComponentIDs(_ operations: [WireOperation]) -> Set<Int32> {
    var componentIDs: Set<Int32> = []
    var isAfterCanvasLayout = false
    for operation in operations {
      switch operation {
      case .canvasLayout(let layout):
        componentIDs.insert(layout.componentId)
        isAfterCanvasLayout = true
      case .layoutContent(let content) where isAfterCanvasLayout:
        componentIDs.insert(content.componentId)
        isAfterCanvasLayout = false
      case .canvasContent(let content):
        componentIDs.insert(content.componentId)
      default:
        break
      }
    }
    return componentIDs
  }

  /// What breaks the placement rule for the canvas writing `content`, whose drawing reads `sizes`.
  func problems(content: Int32, reading sizes: Set<Int32>) -> [String] {
    let own = values.filter { $0.componentID == content }
    let ownIDs = Set(own.map(\.valueID))
    let drawn = drawings.filter { $0.content == content }
    var problems: [String] = []
    for type in [ComponentValue.width, ComponentValue.height] {
      let written = own.filter { $0.type == type }
      let name = type == ComponentValue.width ? "width" : "height"
      if written.count > 1 { problems.append("\(written.count) \(name) values") }
      guard sizes.contains(type) else { continue }
      guard let sizeValue = written.first else {
        problems.append("no \(name) value names content \(content)")
        continue
      }
      guard let first = drawn.first(where: { $0.reads.contains(sizeValue.valueID) }) else {
        problems.append("no drawing reads the \(name) value")
        continue
      }
      if sizeValue.index > first.index { problems.append("\(name) value after its first drawing") }
    }
    if sizes.isEmpty && !own.isEmpty { problems.append("a size value nothing reads") }
    let sizeIDs = Set(values.map(\.valueID))
    if drawn.contains(where: { !$0.reads.intersection(sizeIDs).isSubset(of: ownIDs) }) {
      problems.append("content \(content) draws with another canvas's size")
    }
    return problems
  }

  /// Values AndroidX would not resolve, or that stand outside the content they name.
  var misplacedValues: [String] {
    values.flatMap { value -> [String] in
      var problems: [String] = []
      if !value.isFound {
        problems.append("value \(value.valueID) stands before component \(value.componentID)")
      }
      if value.enclosingContent != value.componentID {
        problems.append(
          "value \(value.valueID) names \(value.componentID), stands in "
            + "\(value.enclosingContent.map(String.init) ?? "no content")")
      }
      return problems
    }
  }
}

extension WireOperation {
  /// The id of the component a layout operation opens; `LayoutContent` is not one of them.
  var layoutComponentID: Int32? {
    switch self {
    case .componentStart(let layout): layout.componentId
    case .rootLayout(let layout): layout.componentId
    case .boxLayout(let layout): layout.componentId
    case .rowLayout(let layout): layout.componentId
    case .columnLayout(let layout): layout.componentId
    case .stateLayout(let layout): layout.componentId
    case .fitBoxLayout(let layout): layout.componentId
    case .flowLayout(let layout): layout.componentId
    case .collapsibleRow(let layout): layout.componentId
    case .collapsibleColumn(let layout): layout.componentId
    case .textLayout(let layout): layout.componentId
    case .coreText(let layout): layout.componentId
    case .imageLayout(let layout): layout.componentId
    case .canvasLayout(let layout): layout.componentId
    case .canvasContent(let layout): layout.componentId
    default: nil
    }
  }

  /// Whether a `ContainerEnd` closes this operation although it opens no component.
  var opensPlainContainer: Bool {
    switch self {
    case .canvasOperations, .conditionalOperations, .loop, .clickModifier, .multiClickModifier,
      .touchModifier, .touchUpModifier, .touchCancelModifier, .scrollModifierOperation,
      .layoutCompute, .floatFunctionDefine, .runAction:
      true
    default: false
    }
  }
}

/// The scenes of a space test.
enum SceneSpace {
  /// Scenes covering every pair of axis values, then `randomCount` seeded ones.
  static func pairwiseAndRandom<Scene>(
    _ all: [Scene], randomCount: Int, seed: UInt64, axes: (Scene) -> [String]
  ) -> [Scene] {
    func pairs(_ scene: Scene) -> Set<String> {
      let values = axes(scene)
      var found: Set<String> = []
      for first in values.indices {
        for second in values.indices where second > first {
          found.insert("\(first):\(values[first])+\(second):\(values[second])")
        }
      }
      return found
    }
    let candidates = all.map { (scene: $0, pairs: pairs($0)) }
    var missing = candidates.reduce(into: Set<String>()) { $0.formUnion($1.pairs) }
    var chosen: [Scene] = []
    while !missing.isEmpty,
      let best = candidates.max(by: {
        $0.pairs.intersection(missing).count < $1.pairs.intersection(missing).count
      })
    {
      chosen.append(best.scene)
      missing.subtract(best.pairs)
    }
    var generator = SeededGenerator(state: seed)
    chosen += (0..<randomCount).compactMap { _ in all.randomElement(using: &generator) }
    return chosen
  }
}

/// SplitMix64, so the random scenes are the same on every run.
struct SeededGenerator: RandomNumberGenerator {
  var state: UInt64

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15  // lint-ok: SplitMix64
    var mixed = state
    mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9  // lint-ok: SplitMix64
    mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB  // lint-ok: SplitMix64
    return mixed ^ (mixed >> 31)  // lint-ok: SplitMix64
  }
}

/// A document played by the Swift player.
enum SessionDrawing {
  static func open(_ document: RemoteDocument) throws -> NativeSwiftDocumentSession {
    try NativeSwiftDocumentSession.open(data: document.encodedData())
  }

  /// The numbers of every command the session draws in `color`.
  static func drawn(
    _ session: NativeSwiftDocumentSession, _ color: RemoteColorValue,
    measured: [Int: NativeSwiftMeasuredSize] = [:]
  ) throws -> [[Float]] {
    func commands(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftDrawCommandSnapshot] {
      node.commands + node.children.flatMap(commands)
    }
    return try commands(session.snapshot(measuredComponents: measured).root)
      .filter { $0.colorARGB == UInt32(bitPattern: color.argb) }
      .map(\.values)
  }
}

/// The written rounded backgrounds of a document and the size values they draw with.
struct RoundedBackgroundWire {
  /// A width or height `ComponentValue`, and where it stands.
  struct SizeValue {
    let index: Int
    let type: Int32
    let writtenComponentID: Int32
    /// The component AndroidX binds it to: the owner of a `LayoutContent` it stands directly in.
    let boundComponentID: Int32
    let valueID: Int32
    /// The `LayoutContent` the value stands directly in: AndroidX lifts no nested one
    /// (Component.java:1794-1807).
    let directContent: Int32?
    let isAfterRoot: Bool
    /// Whether AndroidX had read the component it binds to.
    let isFound: Bool
  }

  /// A `DrawRoundRect` followed by `DrawContent` in a `CanvasOperations`.
  struct Background {
    let index: Int
    let ownerID: Int32?
    let contentID: Int32?
    let rect: DrawRoundRect
    let isPainted: Bool
    let canvasIndex: Int
  }

  /// A border modifier, and the components open around it, its own last.
  struct Border {
    let width: Float
    let componentIDs: [Int32]

    /// Whether it stands on a component inside the box that draws `background`.
    func isInside(_ background: Background) -> Bool {
      guard let ownerID = background.ownerID else { return false }
      return componentIDs.dropLast().contains(ownerID)
    }
  }

  private enum Open {
    case component(Int32)
    case content(id: Int32, owner: Int32?)
    case canvasOperations
    case other
  }

  private(set) var values: [SizeValue] = []
  private(set) var backgrounds: [Background] = []
  private(set) var borders: [Border] = []

  init(_ document: RemoteDocument) throws {
    try self.init(operations: WireDocument.load(from: document.encode()).operations)
  }

  init(operations: [WireOperation]) throws {
    var open: [Open] = []
    var read: Set<Int32> = []
    var isAfterRoot = false
    var isPainted = false
    var canvasIndex = 0
    var pending: Background?

    for (index, operation) in operations.enumerated() {
      let content = open.reversed().lazy.compactMap { entry -> (id: Int32, owner: Int32?)? in
        if case .content(let contentID, let owner) = entry { (contentID, owner) } else { nil }
      }.first
      switch operation {
      case .layoutContent(let layoutContent):
        let owner: Int32? = if case .component(let ownerID) = open.last { ownerID } else { nil }
        read.insert(layoutContent.componentId)
        open.append(.content(id: layoutContent.componentId, owner: owner))
      case .canvasOperations:
        isPainted = false
        canvasIndex = index
        open.append(.canvasOperations)
      case .paintData:
        isPainted = true
      case .drawRoundRect(let rect):
        if case .canvasOperations = open.last {
          pending = Background(
            index: index, ownerID: content?.owner, contentID: content?.id, rect: rect,
            isPainted: isPainted, canvasIndex: canvasIndex)
        }
      case .drawContent:
        if let background = pending { backgrounds.append(background) }
        pending = nil
      case .componentValue(let size)
      where size.type == ComponentValue.width || size.type == ComponentValue.height:
        var bound = size.componentId
        var directContent: Int32?
        if case .content(let contentID, let owner) = open.last {
          directContent = contentID
          bound = owner ?? bound
        }
        values.append(
          SizeValue(
            index: index, type: size.type, writtenComponentID: size.componentId,
            boundComponentID: bound, valueID: size.valueId, directContent: directContent,
            isAfterRoot: isAfterRoot, isFound: read.contains(bound)))
      case .borderModifierOperation(let border):
        let componentIDs = open.compactMap { entry -> Int32? in
          if case .component(let componentID) = entry { componentID } else { nil }
        }
        borders.append(Border(width: border.borderWidth, componentIDs: componentIDs))
      case .containerEnd:
        try #require(!open.isEmpty, "unbalanced containers at operation \(index)")
        open.removeLast()
        pending = nil
      default:
        if let componentID = operation.layoutComponentID {
          if case .rootLayout = operation { isAfterRoot = true }
          read.insert(componentID)
          open.append(.component(componentID))
        } else if operation.opensPlainContainer {
          open.append(.other)
        }
      }
    }
    try #require(open.isEmpty, "a container was left open")
  }

  /// The values the round rect's right and bottom name, `nil` where one names no size value.
  func sizeValues(of background: Background) -> (width: SizeValue?, height: SizeValue?) {
    func value(_ number: Float, _ type: Int32) -> SizeValue? {
      let valueID = IdEncoding.idFromNanBits(Int32(bitPattern: number.bitPattern))
      return values.first { $0.valueID == valueID && $0.type == type }
    }
    return (
      value(background.rect.right, ComponentValue.width),
      value(background.rect.bottom, ComponentValue.height)
    )
  }

  /// How many values of `type` AndroidX binds to the background's component.
  func valueCount(of background: Background, type: Int32) -> Int {
    values.filter {
      $0.type == type
        && ($0.boundComponentID == background.ownerID
          || $0.boundComponentID == background.contentID)
    }.count
  }

  /// Whether the value names the component the background belongs to.
  static func names(_ value: SizeValue, componentOf background: Background) -> Bool {
    value.writtenComponentID == background.ownerID
      || value.writtenComponentID == background.contentID
  }

  /// What breaks the placement rule for `background`.
  func problems(of background: Background) -> [String] {
    var problems: [String] = []
    if background.ownerID == nil { problems.append("stands in no component's LayoutContent") }
    if background.rect.left != 0 || background.rect.top != 0 {
      problems.append("does not start at 0, 0")
    }
    if !background.isPainted { problems.append("no PaintData before it") }
    let bound = sizeValues(of: background)
    let sides = [
      ("width", ComponentValue.width, bound.width),
      ("height", ComponentValue.height, bound.height),
    ]
    for (name, type, sizeValue) in sides {
      let count = valueCount(of: background, type: type)
      if count != 1 { problems.append("\(count) \(name) values") }
      guard let sizeValue else {
        problems.append("its \(name) is no \(name) value")
        continue
      }
      if !Self.names(sizeValue, componentOf: background) {
        problems.append("\(name) value names another component")
      }
      if sizeValue.directContent != background.contentID {
        problems.append("\(name) value stands outside its component")
      }
      if !sizeValue.isAfterRoot { problems.append("\(name) value before the root") }
      if !sizeValue.isFound { problems.append("\(name) value before its component is read") }
      if sizeValue.index > background.canvasIndex {
        problems.append("\(name) value after CanvasOperations")
      }
    }
    return problems.map { "background at \(background.index): \($0)" }
  }
}
