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
      [values.width?.directContent, values.height?.directContent] == [content, content])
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

  @Test func aNestedSizeValueIsReported() throws {
    let box = WireOperation.boxLayout(
      BoxLayout(
        componentId: Self.boxID, animationId: IdEncoding.noId,
        horizontalPositioning: BoxLayout.center, verticalPositioning: BoxLayout.center))
    let width = Self.sizeValue(ComponentValue.width, valueID: Self.widthID)
    let height = Self.sizeValue(ComponentValue.height, valueID: Self.heightID)

    let wire = try RoundedBackgroundWire(operations: [
      .rootLayout(RootLayout(componentId: Self.rootID)), box,
      .layoutContent(LayoutContent(componentId: Self.contentID)),
      .conditionalOperations(ConditionalOperations()),
      width, height, .containerEnd(ContainerEnd()),
      .canvasOperations(CanvasOperations()), .paintData(PaintData(words: [])),
      .drawRoundRect(
        DrawRoundRect(
          left: 0, top: 0, right: Self.word(Self.widthID), bottom: Self.word(Self.heightID),
          radiusX: Self.cornerRadius, radiusY: Self.cornerRadius)),
      .drawContent(DrawContent()), .containerEnd(ContainerEnd()), .containerEnd(ContainerEnd()),
      .containerEnd(ContainerEnd()), .containerEnd(ContainerEnd()),
    ])

    let background = try #require(wire.backgrounds.first)
    let problems = wire.problems(of: background)
    #expect(problems.contains { $0.hasSuffix("width value stands outside its component") })
    #expect(problems.contains { $0.hasSuffix("height value stands outside its component") })
  }

  // MARK: Borders

  @Test func aBorderAfterARoundedBackgroundStandsInsideItsBox() throws {
    let document = Self.document { Self.framedWithBackground(.red).border(.blue, width: 2) }

    let wire = try RoundedBackgroundWire(document)

    let background = try #require(wire.backgrounds.first)
    #expect(wire.borders.map { $0.isInside(background) } == [true])
  }

  @Test func aBorderOnACustomViewStandsInsideItsBodysBackground() throws {
    let document = Self.document { Card().border(.blue, width: 2) }

    let wire = try RoundedBackgroundWire(document)

    let background = try #require(wire.backgrounds.first)
    #expect(wire.borders.map { $0.isInside(background) } == [true])
  }

  @Test func twoBordersStandInsideTheBoxInTheirOrder() throws {
    let document = Self.document {
      Self.framedWithBackground(.red).border(.blue, width: 2).border(.green, width: 4)
    }

    let wire = try RoundedBackgroundWire(document)

    let background = try #require(wire.backgrounds.first)
    #expect(wire.borders.map { $0.isInside(background) } == [true, true])
    // Outermost first, as SwiftUI applies them; both on one component.
    #expect(wire.borders.map(\.width) == [4, 2])
    #expect(Set(wire.borders.map(\.componentIDs)).count == 1)
  }

  @Test func aViewOfTwoViewsGetsOneBorder() throws {
    let document = Self.document { TwoViews().background(.red, in: Self.shape).border(.blue) }

    let wire = try RoundedBackgroundWire(document)

    let background = try #require(wire.backgrounds.first)
    #expect(wire.borders.map { $0.isInside(background) } == [true])
  }

  @Test func aBorderInARowWithSpacingStandsInsideItsBox() throws {
    let document = Self.document {
      RemoteHStack(spacing: 4) {
        Self.framedWithBackground(.red)
        Self.framedWithBackground(.blue).border(.green, width: 2)
      }
    }

    let wire = try RoundedBackgroundWire(document)

    try #require(wire.backgrounds.count == 2)
    let second = wire.backgrounds[1]
    #expect(wire.borders.map { $0.isInside(second) } == [true])
  }

  /// A modifier that leaves the background's box where it is, between it and the border.
  enum Between: CaseIterable {
    case tap, label, value, role, children, zIndex, visibility, condition
  }

  @Test(arguments: Between.allCases)
  func aBorderPassesAModifierThatKeepsTheBox(between: Between) throws {
    let flag = RemoteBool(RemoteVariable("flag", default: true))
    let shown = RemoteVariable<RemoteVisibility>("shown", default: .visible)
    let view = Self.framedWithBackground(.red)
    let document = Self.document {
      switch between {
      case .tap: view.onTapGesture(.host(id: 1)).border(.blue, width: 2)
      case .label: view.accessibilityLabel("Card").border(.blue, width: 2)
      case .value: view.accessibilityValue("on").border(.blue, width: 2)
      case .role: view.accessibilityRole(.image).border(.blue, width: 2)
      case .children: view.accessibilityElement(children: .ignore).border(.blue, width: 2)
      case .zIndex: view.zIndex(1).border(.blue, width: 2)
      case .visibility: view.visibility(shown).border(.blue, width: 2)
      case .condition: view.visible(if: flag).border(.blue, width: 2)
      }
    }

    let wire = try RoundedBackgroundWire(document)

    let background = try #require(wire.backgrounds.first)
    #expect(wire.borders.map { $0.isInside(background) } == [true])
  }

  @Test func eachViewOfABorderedPairKeepsTheModifiersInTheirOrder() throws {
    let wire = try RoundedBackgroundWire(
      Self.document { TwoCards().border(.blue, width: 2).padding(4) })

    #expect(wire.backgrounds.count == 2)
    #expect(
      zip(wire.borders, wire.backgrounds).allSatisfy { border, background in
        border.isInside(background)
      })
    #expect(wire.borders.count == 2)
  }

  @Test func aBorderOutsideAPaddingStaysAroundTheBackgroundsBox() throws {
    let document = Self.document {
      Self.framedWithBackground(.red).padding(4).border(.blue, width: 2)
    }

    let wire = try RoundedBackgroundWire(document)

    let ownerID = try #require(wire.backgrounds.first?.ownerID)
    let border = try #require(wire.borders.first)
    #expect(!border.componentIDs.contains(ownerID))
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

    try #require(drawn.count == 1)
    let expected = Self.roundRect(order.box[0], order.box[1])
    #expect(Self.originAndRadii(drawn[0]) == Self.originAndRadii(expected))
    withKnownIssue("Before a host measures, the player leaves out padding around an exact size") {
      #expect(drawn == [expected])
    } when: {
      order == .paddingAroundFrame
    }
  }

  @Test func aHostMeasurementGivesAPaddedFrameItsSize() throws {
    let session = try SessionDrawing.open(
      Self.document {
        RemoteColor.green
          .frame(width: RemoteFloat(Self.frameWidth), height: RemoteFloat(Self.frameHeight))
          .padding(RemoteFloat(Self.paddingLength))
          .background(.red, in: Self.shape)
      })
    let box = Order.paddingAroundFrame.box
    let size = NativeSwiftMeasuredSize(width: box[0], height: box[1])
    let bound = try session.snapshot().sizeBoundComponents
    let measured = Dictionary(uniqueKeysWithValues: bound.map { ($0, size) })

    let drawn = try SessionDrawing.drawn(session, .red, measured: measured)

    #expect(drawn == [Self.roundRect(box[0], box[1])])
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

  // Ids of a hand-written document: any distinct ones above the system variables.
  private static let rootID: Int32 = 101
  private static let boxID: Int32 = 102
  private static let contentID: Int32 = 103
  private static let widthID: Int32 = 104
  private static let heightID: Int32 = 105

  private struct Card: RemoteView {
    var body: some RemoteView { framedWithBackground(.red) }
  }

  private struct TwoCards: RemoteView {
    var body: some RemoteView {
      framedWithBackground(.red)
      framedWithBackground(.green)
    }
  }

  private struct TwoViews: RemoteView {
    var body: some RemoteView {
      RemoteColor.blue.frame(width: 4, height: 4)
      RemoteColor.green.frame(width: 4, height: 4)
    }
  }

  private static func word(_ valueID: Int32) -> Float {
    Float(bitPattern: UInt32(bitPattern: IdEncoding.asNanBits(valueID)))
  }

  private static func sizeValue(_ type: Int32, valueID: Int32) -> WireOperation {
    .componentValue(ComponentValue(type: type, componentId: contentID, valueId: valueID))
  }

  private static func originAndRadii(_ roundRect: [Float]) -> [Float] {
    [roundRect[0], roundRect[1], roundRect[4], roundRect[5]]
  }

  private static var shape: RemoteRoundedRectangle {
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
