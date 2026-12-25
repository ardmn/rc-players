@_spi(RemoteComposeController) import RcNativePlayerCore
import RcWireOperations
import Testing

@testable import RcCreation

/// A rounded background: where its size is written, and what the Swift player draws.
@Suite struct RemoteRoundedBackgroundSizeTests {
  /// The modifier orders around a 24x40 frame, with the box each leaves under the background.
  enum Order: CaseIterable {
    case frame, paddingAroundFrame, frameAroundPadding, paddingOutsideBackground

    var box: [Float] {
      switch self {
      case .paddingAroundFrame:
        [frameWidth + 2 * paddingLength, frameHeight + 2 * paddingLength]
      case .frame, .frameAroundPadding, .paddingOutsideBackground: [frameWidth, frameHeight]
      }
    }
  }

  private static let documentSide = 100.0
  private static let pixelsPerPoint = 1.0
  private static let frameWidth: Float = 24
  private static let frameHeight: Float = 40
  private static let otherFrameWidth: Float = 56
  private static let paddingLength: Float = 3
  private static let cornerRadius: Float = 5
  private static let resizedDocument = NativeSwiftMeasuredSize(width: 160, height: 80)

  // MARK: Written operations

  @Test func theSizeValuesStandInsideTheBackgroundsComponent() throws {
    let document = Self.document { Self.framedWithBackground(.red) }

    let wire = try RoundedBackgroundWire(document)

    let background = try #require(wire.backgrounds.first)
    let content = try #require(background.contentID)
    let values = wire.sizeValues(of: background)
    #expect(
      [values.width?.enclosingContent, values.height?.enclosingContent] == [content, content])
  }

  @Test func noSizeValueStandsBeforeTheRoot() throws {
    let document = Self.document { Self.framedWithBackground(.red) }

    let wire = try RoundedBackgroundWire(document)

    try #require(!wire.values.isEmpty)
    #expect(wire.values.allSatisfy { $0.isAfterRoot })
  }

  @Test func theSizeValuesStandBeforeTheDrawingThatReadsThem() throws {
    let document = Self.document { Self.framedWithBackground(.red) }

    let wire = try RoundedBackgroundWire(document)

    let background = try #require(wire.backgrounds.first)
    let values = wire.sizeValues(of: background)
    let width = try #require(values.width)
    let height = try #require(values.height)
    #expect(width.isFound && height.isFound)
    #expect(width.index < background.index && height.index < background.index)
  }

  @Test func eachSizeValueIsWrittenOncePerBackground() throws {
    let document = Self.document { Self.framedWithBackground(.red) }

    let wire = try RoundedBackgroundWire(document)

    let background = try #require(wire.backgrounds.first)
    #expect(wire.valueCount(of: background, type: ComponentValue.width) == 1)
    #expect(wire.valueCount(of: background, type: ComponentValue.height) == 1)
    #expect(wire.values.count == 2)
  }

  @Test func twoBackgroundsEachNameTheirOwnComponent() throws {
    let document = Self.document {
      RemoteVStack {
        Self.framedWithBackground(.red)
        Self.framedWithBackground(.blue)
      }
    }

    let wire = try RoundedBackgroundWire(document)

    try #require(wire.backgrounds.count == 2)
    #expect(Set(wire.backgrounds.compactMap(\.ownerID)).count == 2)
    for background in wire.backgrounds {
      let values = wire.sizeValues(of: background)
      let width = try #require(values.width)
      let height = try #require(values.height)
      #expect(RoundedBackgroundWire.names(width, componentOf: background))
      #expect(RoundedBackgroundWire.names(height, componentOf: background))
    }
  }

  // MARK: Swift player

  @Test(arguments: Order.allCases)
  func theRoundRectCoversTheBox(order: Order) throws {
    let width = RemoteFloat(Self.frameWidth)
    let height = RemoteFloat(Self.frameHeight)
    let padding = RemoteFloat(Self.paddingLength)
    let shape = Self.shape
    let view = RemoteColor.green
    let session = try SessionDrawing.open(
      Self.document {
        switch order {
        case .frame:
          view.frame(width: width, height: height).background(.red, in: shape)
        case .paddingAroundFrame:
          view.frame(width: width, height: height).padding(padding).background(.red, in: shape)
        case .frameAroundPadding:
          view.padding(padding).frame(width: width, height: height).background(.red, in: shape)
        case .paddingOutsideBackground:
          view.frame(width: width, height: height).background(.red, in: shape).padding(padding)
        }
      })

    let drawn = try SessionDrawing.drawn(session, .red)

    withKnownIssue("Before a host measures, the player leaves out padding around an exact size") {
      #expect(drawn == [Self.roundRect(order.box[0], order.box[1])])
    } when: {
      order == .paddingAroundFrame
    }
  }

  @Test func aBackgroundFollowsTheDocumentsNewSize() throws {
    let session = try SessionDrawing.open(
      Self.document {
        RemoteColor.green
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(.red, in: Self.shape)
      })
    let bound = try session.snapshot().sizeBoundComponents
    let measured = Dictionary(uniqueKeysWithValues: bound.map { ($0, Self.resizedDocument) })

    let drawn = try SessionDrawing.drawn(session, .red, measured: measured)

    #expect(drawn == [Self.roundRect(Self.resizedDocument.width, Self.resizedDocument.height)])
  }

  @Test func aBackgroundFollowsAFrameSideTheHostWrites() throws {
    let side = RemoteVariable("side", default: Double(Self.frameWidth))
    let session = try SessionDrawing.open(
      Self.document {
        RemoteColor.green
          .frame(width: RemoteFloat(side), height: RemoteFloat(Self.frameHeight))
          .background(.red, in: Self.shape)
      })
    try #require(
      try SessionDrawing.drawn(session, .red)
        == [Self.roundRect(Self.frameWidth, Self.frameHeight)])

    try #require(session.setFloat(Self.otherFrameWidth, for: side.name))

    #expect(
      try SessionDrawing.drawn(session, .red)
        == [Self.roundRect(Self.otherFrameWidth, Self.frameHeight)])
  }

  // MARK: Helpers

  private static var shape: RemoteShape {
    .roundedRectangle(cornerRadius: Double(cornerRadius))
  }

  private static func roundRect(_ width: Float, _ height: Float) -> [Float] {
    [0, 0, width, height, cornerRadius, cornerRadius]
  }

  private static func document(
    @RemoteViewBuilder _ content: () -> some RemoteView
  ) -> RemoteDocument {
    RemoteDocument(
      width: documentSide, height: documentSide, displayScale: pixelsPerPoint, content: content)
  }

  private static func framedWithBackground(_ color: RemoteColor) -> some RemoteView {
    RemoteColor.green
      .frame(width: RemoteFloat(frameWidth), height: RemoteFloat(frameHeight))
      .background(color, in: shape)
  }
}
