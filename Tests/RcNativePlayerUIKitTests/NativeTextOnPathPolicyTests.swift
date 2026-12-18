import CoreGraphics
import Foundation
import RcNativePlayerTestDocuments
import Testing

@testable import RcNativePlayerCore

#if canImport(UIKit)
  import UIKit

  @testable import RcNativePlayerUIKit
#elseif canImport(AppKit)
  import AppKit

  @testable import RcNativePlayerUIKit
#endif

/// `DrawTextOnPath` (op 53) typesets its string as `DrawTextOnCircle` does, so the hosts' execution
/// policy charges it the same way: its string against the frame's text budget and its text size
/// against the finite-number check.
@MainActor @Suite struct NativeTextOnPathPolicyTests {
  private typealias Op = NativeSwiftWireOpcode
  private static let size = 200
  private static let textID = 7
  private static let pathID = 8
  private static let textSize: Float = 24

  /// A canvas drawing `text` along one horizontal line `drawCount` times.
  private static func document(text: String, drawCount: Int = 1) -> Data {
    let wire = NativeTestWire()
    wire.header(width: size, height: size)
    wire.u8(Op.dataText).int(textID).utf8(text)
    // AndroidX `PathData`: a NaN-boxed MOVE and a LINE that carries its start point.
    func command(_ token: Int) -> Int {
      Int(Int32(bitPattern: NativeTestWire.floatReferencePrefix | UInt32(token)))
    }
    let words: [Int] = [
      command(NativeSwiftPathCommand.move), Int(Float(10).bitPattern), Int(Float(100).bitPattern),
      command(NativeSwiftPathCommand.line), Int(Float(10).bitPattern), Int(Float(100).bitPattern),
      Int(Float(190).bitPattern), Int(Float(100).bitPattern),
    ]
    wire.u8(Op.dataPath).int(pathID).int(words.count)
    for word in words { wire.int(Int(Int32(truncatingIfNeeded: word))) }
    wire.u8(Op.layoutRoot).int(1)
    wire.u8(Op.layoutContent).int(2)
    wire.u8(Op.layoutCanvas).int(3).int(-1)
    for opcode in [Op.modifierWidth, Op.modifierHeight] {
      wire.u8(opcode).int(NativeSwiftDimensionType.exact).float(Float(size))
    }
    wire.u8(Op.canvasOperations)
    wire.u8(Op.paintValues).int(4)
    wire.int(NativeTestWire.PaintKey.textSize).float(textSize)
    wire.int(NativeTestWire.PaintKey.color).int(NativeTestDocuments.opaqueBlack)
    for _ in 0..<drawCount {
      wire.u8(Op.drawTextOnPath).int(textID).int(pathID).float(0).float(0)
    }
    wire.u8(Op.containerEnd).u8(Op.containerEnd).u8(Op.containerEnd).u8(Op.containerEnd)
    return wire.data
  }

  private static func commands(in node: NativeSwiftNodeSnapshot) -> [NativeSwiftDrawCommandSnapshot]
  {
    node.commands + node.children.flatMap(commands)
  }

  /// The policy reads a path's string and text size, as it reads a circle's.
  @Test func aPathsStringAndTextSizeAreTypeset() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.document(text: "ABC"))
    let command = try #require(
      Self.commands(in: try session.snapshot().root).first {
        $0.kind == NativeSwiftDrawKind.textOnPath
      })
    #expect(command.typesetStrings == ["ABC"])
    #expect(command.typesetTextSizes == [Self.textSize])
  }

  /// A path's string spends the frame's text budget; a string over it refuses the frame.
  @Test func thePathStringSpendsTheFrameTextBudget() throws {
    #if canImport(UIKit)
      let text = "ABC"
      let document = Self.document(text: text)
      func hostFrame(textBudget: Int) throws {
        let session = try NativeSwiftDocumentSession.open(data: document)
        let limits = try RemoteComposeNativeExecutionLimits(maximumTextBytes: textBudget)
        _ = try NativeDocument(
          frame: .init(session: session, snapshot: try session.snapshot(), wallClock: nil),
          timeSeconds: 0, limits: limits)
      }
      try hostFrame(textBudget: text.utf8.count)
      #expect(throws: RemoteComposeNativeLimitError.self) {
        try hostFrame(textBudget: text.utf8.count - 1)
      }
    #elseif canImport(AppKit)
      // The AppKit policy has the default limits and the decoder caps one text below them, so
      // the longest string the decoder takes is drawn until the frame no longer fits.
      let text = String(repeating: "x", count: nativeSwiftMaximumStringBytes)
      let drawsThatFit = RemoteComposeNativeExecutionLimits().maximumTextBytes / text.utf8.count
      func hostFrame(drawCount: Int) throws {
        _ = try NativeAppKitWindowController.renderPNG(
          data: Self.document(text: text, drawCount: drawCount), pixelWidth: Self.size,
          pixelHeight: Self.size, density: 1)
      }
      try hostFrame(drawCount: drawsThatFit)
      #expect(throws: RemoteComposeNativeLimitError.self) {
        try hostFrame(drawCount: drawsThatFit + 1)
      }
    #endif
  }
}
