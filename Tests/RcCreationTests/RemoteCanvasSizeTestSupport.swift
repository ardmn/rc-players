import Foundation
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
      case .drawLine(let line):
        if let content {
          let numbers = [line.x1, line.y1, line.x2, line.y2]
          drawings.append(Drawing(index: index, content: content, reads: resolved(numbers)))
        }
      case .drawArc(let arc):
        if let content {
          let numbers = [
            arc.left, arc.top, arc.right, arc.bottom, arc.startAngle, arc.sweepAngle,
          ]
          drawings.append(Drawing(index: index, content: content, reads: resolved(numbers)))
        }
      case .containerEnd:
        try #require(!open.isEmpty, "unbalanced containers at operation \(index)")
        open.removeLast()
      case .componentStart, .rootLayout, .boxLayout, .rowLayout, .columnLayout,
        .stateLayout, .fitBoxLayout, .flowLayout, .collapsibleRow, .collapsibleColumn,
        .textLayout, .coreText, .imageLayout, .canvasOperations, .conditionalOperations, .loop,
        .clickModifier, .multiClickModifier, .touchModifier, .touchUpModifier,
        .touchCancelModifier, .scrollModifierOperation, .layoutCompute,
        .floatFunctionDefine, .runAction:
        open.append(nil)
      default:
        break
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
