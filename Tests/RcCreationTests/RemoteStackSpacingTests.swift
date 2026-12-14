import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import RcWireOperations
import Testing

@testable import RcCreation

/// A spacer keeps SwiftUI's minimum length along its stack.
@Suite struct RemoteStackSpacingTests {
  /// SwiftUI's `Spacer()` minimum length when `minLength` is `nil`: the system's default spacing
  /// (Apple, `Spacer.init(minLength:)`), 8 points as rendered on iOS 27.2.
  private static let swiftUISpacerMinLength: Float = 8
  /// An explicit minimum length unlike any SwiftUI default.
  private static let explicitLength: Float = 6
  /// A display scale other than 1, so points and pixels differ.
  private static let retinaDisplayScale = 2.0
  /// AndroidX `widthIn`'s open maximum: `Float.MAX_VALUE` (`WidthInModifier.kt:34` at
  /// eea249910d72).
  private static let androidXOpenMaximum = Float.greatestFiniteMagnitude

  @Test func aSpacerKeepsTheDefaultMinimumAlongItsStack() throws {
    let row = RemoteHStack { RemoteSpacer() }
    let column = RemoteVStack { RemoteSpacer() }

    #expect(try spacerMinimum(row) == (Self.swiftUISpacerMinLength, 0))
    #expect(try spacerMinimum(column) == (0, Self.swiftUISpacerMinLength))
  }

  @Test func aSpacerKeepsAnExplicitMinimum() throws {
    let explicit = RemoteHStack { RemoteSpacer(minLength: Double(Self.explicitLength)) }
    let none = RemoteHStack { RemoteSpacer(minLength: 0) }

    #expect(try spacerMinimum(explicit) == (Self.explicitLength, 0))
    #expect(try spacerMinimum(none) == (0, 0))
  }

  @Test func aSpacerMinimumIsWrittenInDocumentPixels() throws {
    let spacer = RemoteZStack { RemoteSpacer(minLength: Double(Self.explicitLength)) }
    let pixels = Self.explicitLength * Float(Self.retinaDisplayScale)

    let minimum = try spacerMinimum(spacer, displayScale: Self.retinaDisplayScale)

    #expect(minimum == (pixels, pixels))
    #expect(
      try densityBehavior(spacer, displayScale: Self.retinaDisplayScale)
        == Int(HeaderConstants.densityBehaviorPixels))
  }

  @Test func aDocumentWithoutAMinimumKeepsTheDefaultDensityBehavior() throws {
    let noMinimum = RemoteHStack { RemoteSpacer(minLength: 0) }

    #expect(try densityBehavior(noMinimum) == Int(HeaderConstants.densityBehaviorLegacy))
  }

  @Test func aSpacerMinimumLeavesItsMaximumOpenAsAndroidXDoes() throws {
    let row = RemoteHStack { RemoteSpacer() }
    let column = RemoteVStack { RemoteSpacer() }

    let operations =
      try WireDocument.load(from: document(row).encode()).operations
      + WireDocument.load(from: document(column).encode()).operations
    let maxima = operations.compactMap { operation -> Float? in
      switch operation {
      case .widthInModifierOperation(let width): width.max
      case .heightInModifierOperation(let height): height.max
      default: nil
      }
    }

    #expect(maxima == [Self.androidXOpenMaximum, Self.androidXOpenMaximum])
  }

  @Test func aSpacerInitializerReferenceTakesNoArguments() throws {
    let makeSpacer: () -> RemoteSpacer = RemoteSpacer.init

    #expect(try spacerMinimum(RemoteHStack { makeSpacer() }) == (Self.swiftUISpacerMinLength, 0))
  }

  @Test func aSpacerOutsideAStackKeepsItsMinimumOnBothAxes() throws {
    let spacer = RemoteZStack { RemoteSpacer() }

    #expect(try spacerMinimum(spacer) == (Self.swiftUISpacerMinLength, Self.swiftUISpacerMinLength))
  }

  @Test func aNonFiniteMinimumIsRejected() {
    let nonFiniteMinimum = RemoteHStack { RemoteSpacer(minLength: .nan) }

    #expect(throws: RemoteEncodingError.nonFiniteValue) { try document(nonFiniteMinimum).encode() }
  }

  /// `container` as a document's only view.
  private func document(_ container: some RemoteView, displayScale: Double = 1) -> RemoteDocument {
    RemoteDocument(width: 200, height: 200, displayScale: displayScale) { container }
  }

  /// The least width and height the spacer in the document's only container may take, in
  /// document pixels.
  private func spacerMinimum(_ container: some RemoteView, displayScale: Double = 1) throws
    -> (width: Float, height: Float)
  {
    let session = try NativeSwiftDocumentSession.open(
      data: document(container, displayScale: displayScale).encodedData())
    let root = try #require(children(of: try session.snapshot().root).first)
    let spacer = try #require(children(of: root).first)
    return (spacer.minimumWidth, spacer.minimumHeight)
  }

  /// The density behavior the document's header declares.
  private func densityBehavior(_ container: some RemoteView, displayScale: Double = 1) throws
    -> Int
  {
    let session = try NativeSwiftDocumentSession.open(
      data: document(container, displayScale: displayScale).encodedData())
    return try session.snapshot().densityBehavior
  }

  private func children(of node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
    node.children.flatMap { child in child.kind == .content ? children(of: child) : [child] }
  }
}
