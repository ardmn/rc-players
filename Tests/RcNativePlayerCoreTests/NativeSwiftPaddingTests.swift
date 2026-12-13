import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// AndroidX `LayoutComponent.computeModifierDefinedWidth`: paddings before the first size modifier
/// are outside an exact size; `updatePadding`: every padding adds to the insets.
@Suite struct NativeSwiftPaddingTests {
  /// The box the tests measure.
  private static let paddedBoxID = 5
  /// The value the box's measured width is published into.
  private static let widthID = 90
  /// The value the box's measured height is published into.
  private static let heightID = 91
  /// A row, its two boxes and a content wrapper between them, for the flattening test.
  private static let rowID = 20
  private static let rowBoxIDs = [21, 22]
  private static let wrapperID = 23
  /// The integer a state layout reads its shown branch from.
  private static let stateIndexID = 80
  /// A float a padding reads, and the name a host writes it by.
  private static let insetID = 70
  private static let insetName = "inset"
  /// A content id the layout does not read.
  private static let anonymousContentID = -1
  /// The exact size every padded box declares.
  private static let side: Float = 20

  /// The width and height a box laid out with `modifiers` publishes as its component values.
  private static func measuredSize(_ modifiers: (Writer) -> Void) throws -> (Float, Float) {
    let documentBytes = ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) {
      document in
      document.componentWidth(of: paddedBoxID, into: widthID)
      document.componentHeight(of: paddedBoxID, into: heightID)
      document.root { root in
        root.box(componentID: paddedBoxID) { box in
          modifiers(box)
          box.content(componentID: anonymousContentID) { _ in }
        }
        root.drawRect(widthFrom: widthID)
        root.drawRect(widthFrom: heightID)
      }
    }
    let drawn = try NativeSwiftDocumentSession.open(data: documentBytes)
      .snapshot(timeSeconds: 0).drawnWidths
    return (try #require(drawn.first), try #require(drawn.last))
  }

  @Test func aPaddingBeforeTheExactSizeIsAddedOutsideIt() throws {
    let (left, top, right, bottom): (Float, Float, Float, Float) = (8, 6, 3, 2)

    let (width, height) = try Self.measuredSize { box in
      box.padding(
        left: .literal(left), top: .literal(top), right: .literal(right),
        bottom: .literal(bottom))
      box.width(.literal(Self.side))
      box.height(.literal(Self.side))
    }

    #expect(width == left + Self.side + right)
    #expect(height == top + Self.side + bottom)
  }

  @Test func aPaddingAfterTheExactSizeStaysInsideIt() throws {
    let (leading, top): (Float, Float) = (8, 6)

    let (width, height) = try Self.measuredSize { box in
      box.width(.literal(Self.side))
      box.height(.literal(Self.side))
      box.padding(left: .literal(leading), top: .literal(top))
    }

    #expect(width == Self.side)
    #expect(height == Self.side)
  }

  /// Every padding written before the first width is outside it, however many there are; one
  /// written after the width stays inside.
  @Test func onlyThePaddingsBeforeTheFirstWidthAreOutsideIt() throws {
    let (leading, trailing): (Float, Float) = (8, 4)

    let (width, _) = try Self.measuredSize { box in
      box.padding(left: .literal(leading))
      box.padding(left: .literal(leading))
      box.width(.literal(Self.side))
      box.padding(right: .literal(trailing))
      box.height(.literal(Self.side))
    }

    #expect(width == 2 * leading + Self.side)
  }

  /// AndroidX stops at the first width modifier, and the first exact width is the one that sizes
  /// the box: a later width moves neither.
  @Test func aLaterWidthModifierDoesNotMoveTheBoundary() throws {
    let (outsideLeft, insideLeft): (Float, Float) = (8, 5)
    let laterWidth = 2 * Self.side

    let (width, _) = try Self.measuredSize { box in
      box.padding(left: .literal(outsideLeft))
      box.width(.literal(Self.side))
      box.padding(left: .literal(insideLeft))
      box.width(.literal(laterWidth))
      box.height(.literal(Self.side))
    }

    #expect(width == outsideLeft + Self.side)
  }

  /// The laid-out outer padding stops at the first width modifier too.
  @Test func theOuterPaddingStopsAtTheFirstWidthModifier() throws {
    let (outsideLeft, insideLeft): (Float, Float) = (8, 5)

    let insets = try Self.chainInsets { box in
      box.padding(left: .literal(outsideLeft))
      box.width(.literal(Self.side))
      box.padding(left: .literal(insideLeft))
      box.width(.literal(2 * Self.side))
    }

    #expect(insets.outerPadding.left == outsideLeft)
  }

  /// The height counts the paddings before its own modifier, whatever the width's position.
  @Test func theWidthAndHeightEachCountThePaddingsBeforeTheirOwnModifier() throws {
    let (left, top): (Float, Float) = (8, 6)

    let (width, height) = try Self.measuredSize { box in
      box.width(.literal(Self.side))
      box.padding(left: .literal(left), top: .literal(top))
      box.height(.literal(Self.side))
    }

    #expect(width == Self.side)
    #expect(height == top + Self.side)
  }

  @Test func aWrappingBoxWrapsItsContentAndEveryPadding() throws {
    let (outerLeft, innerLeft): (Float, Float) = (8, 5)
    let documentBytes = ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) {
      document in
      document.componentWidth(of: Self.paddedBoxID, into: Self.widthID)
      document.root { root in
        root.box(componentID: Self.paddedBoxID) { box in
          box.padding(left: .literal(outerLeft))
          box.padding(left: .literal(innerLeft))
          box.content(componentID: Self.anonymousContentID) { content in
            content.box(componentID: Self.paddedBoxID + 1) { child in
              child.width(.literal(Self.side))
            }
          }
        }
        root.drawRect(widthFrom: Self.widthID)
      }
    }

    let drawn = try NativeSwiftDocumentSession.open(data: documentBytes)
      .snapshot(timeSeconds: 0).drawnWidths

    #expect(drawn == [outerLeft + innerLeft + Self.side])
  }

  @Test func everyPaddingAddsToTheInsets() throws {
    let first = NativeSwiftInsets(left: 1, top: 2, right: 3, bottom: 4)
    let second = NativeSwiftInsets(left: 10, top: 20, right: 30, bottom: 40)
    let session = try ResolutionTestDocument.session(side: ResolutionTestDocument.largeSide) {
      document in
      document.root { root in
        root.box(componentID: Self.paddedBoxID) { box in
          for insets in [first, second] {
            box.padding(
              left: .literal(insets.left), top: .literal(insets.top),
              right: .literal(insets.right), bottom: .literal(insets.bottom))
          }
          box.content(componentID: Self.anonymousContentID) { _ in }
        }
      }
    }

    let box = try #require(
      try session.snapshot(timeSeconds: 0).root.node(withComponentID: Self.paddedBoxID))

    #expect(box.padding.left == first.left + second.left)
    #expect(box.padding.top == first.top + second.top)
    #expect(box.padding.right == first.right + second.right)
    #expect(box.padding.bottom == first.bottom + second.bottom)
  }

  /// A clock read by any padding, not only the last one written, keeps the frames coming.
  @Test func aClockInAnEarlierPaddingAsksForContinuousFrames() throws {
    let session = try ResolutionTestDocument.session(side: ResolutionTestDocument.largeSide) {
      document in
      document.root { root in
        root.box(componentID: Self.paddedBoxID) { box in
          box.padding(left: .variable(NativeSwiftSystemVariables.animationTime))
          box.padding(left: .literal(0))
          box.content(componentID: Self.anonymousContentID) { _ in }
        }
      }
    }

    #expect(try session.snapshot(timeSeconds: 0).needsContinuousFrames)
  }

  /// The width a row publishes when its content wrapper, holding two `side`-wide boxes, has
  /// left paddings `wrapperPaddings`.
  private static func rowWidth(wrapperPaddings: [Float]) throws -> [Float] {
    let documentBytes = ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) {
      document in
      document.componentWidth(of: Self.rowID, into: Self.widthID)
      document.root { root in
        root.row(componentID: Self.rowID) { row in
          row.content(componentID: Self.anonymousContentID) { rowContent in
            rowContent.container({ wrapper in
              for boxID in Self.rowBoxIDs {
                wrapper.box(componentID: boxID) { $0.width(.literal(Self.side)) }
              }
            }) { wrapper in
              wrapper.u8(NativeSwiftWireOpcode.layoutContent).int(Self.wrapperID)
              for padding in wrapperPaddings { wrapper.padding(left: .literal(padding)) }
            }
          }
        }
        root.drawRect(widthFrom: Self.widthID)
      }
    }
    return try NativeSwiftDocumentSession.open(data: documentBytes)
      .snapshot(timeSeconds: 0).drawnWidths
  }

  /// A content wrapper is measured through only when it is bare; a padding anywhere in its chain
  /// keeps it one child of the row, as wide as its widest box plus the padding.
  @Test func aContentWrapperWithAnEarlierPaddingIsNotFlattened() throws {
    let insetLeft: Float = 5

    let drawn = try Self.rowWidth(wrapperPaddings: [insetLeft, 0])

    #expect(drawn == [insetLeft + Self.side])
  }

  /// Paddings that cancel out leave the wrapper bare, as the host's structural test sums them:
  /// the row measures both boxes.
  @Test func aContentWrapperWhosePaddingsCancelIsFlattened() throws {
    let insetLeft: Float = 5

    let drawn = try Self.rowWidth(wrapperPaddings: [insetLeft, -insetLeft])

    #expect(drawn == [Float(Self.rowBoxIDs.count) * Self.side])
  }

  /// A state layout takes its branch's size and drops its own padding, the outer part with it.
  @Test func aStateLayoutHasNoOuterPadding() throws {
    let session = try ResolutionTestDocument.session(side: ResolutionTestDocument.largeSide) {
      document in
      document.integerConstant(Self.stateIndexID, 0)
      document.root { root in
        root.stateLayout(componentID: Self.paddedBoxID, indexID: Self.stateIndexID) { state in
          state.padding(left: .literal(8), top: .literal(6))
          state.width(.literal(Self.side))
          state.height(.literal(Self.side))
          state.content(componentID: Self.anonymousContentID) { content in
            content.box(componentID: Self.paddedBoxID + 1) { $0.width(.literal(Self.side)) }
          }
        }
      }
    }

    let state = try #require(
      try session.snapshot(timeSeconds: 0).root.node(withComponentID: Self.paddedBoxID))

    #expect(state.modifierChain.outerPadding.left == 0)
    #expect(state.modifierChain.outerPadding.top == 0)
  }

  /// A padding that reads a variable follows it: the host's write moves the size in the next
  /// frame.
  @Test func anOutsidePaddingFromAVariableFollowsTheHostsWrite() throws {
    let initialInset: Float = 8
    let hostInset = initialInset + Self.side
    let documentBytes = ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) {
      document in
      document.floatConstant(Self.insetID, initialInset)
      document.namedVariable(
        id: Self.insetID, type: NativeSwiftNamedVariableType.float, name: Self.insetName)
      document.componentWidth(of: Self.paddedBoxID, into: Self.widthID)
      document.root { root in
        root.box(componentID: Self.paddedBoxID) { box in
          box.padding(left: .variable(Self.insetID))
          box.width(.literal(Self.side))
          box.content(componentID: Self.anonymousContentID) { _ in }
        }
        root.drawRect(widthFrom: Self.widthID)
      }
    }
    let session = try NativeSwiftDocumentSession.open(data: documentBytes)
    #expect(try session.snapshot(timeSeconds: 0).drawnWidths == [initialInset + Self.side])

    #expect(session.setFloat(hostInset, for: Self.insetName))

    #expect(try session.snapshot(timeSeconds: 0).drawnWidths == [hostInset + Self.side])
  }

  /// The box's modifier chain insets, its modifiers written by `modifiers`.
  private static func chainInsets(_ modifiers: (Writer) -> Void) throws
    -> NativeSwiftModifierChainGeometry
  {
    try paddedBox(modifiers).modifierChain
  }

  /// The snapshot of a box laid out with `modifiers`, at time 0.
  private static func paddedBox(_ modifiers: (Writer) -> Void) throws -> NativeSwiftNodeSnapshot {
    let session = try ResolutionTestDocument.session(side: ResolutionTestDocument.largeSide) {
      document in
      document.root { root in
        root.box(componentID: Self.paddedBoxID) { box in
          modifiers(box)
          box.content(componentID: Self.anonymousContentID) { _ in }
        }
      }
    }
    return try #require(
      try session.snapshot(timeSeconds: 0).root.node(withComponentID: Self.paddedBoxID))
  }

  /// AndroidX `BorderModifierOperation` strokes a rectangle square, a circle with half the shorter
  /// side, to which an infinite radius clamps, and any other shape with its corner.
  @Test func aBorderPublishesTheCornerItsShapeDraws() throws {
    let corner: Float = 6
    let shapeAndroidXDoesNotName = NativeSwiftShapeType.roundedRectangle + 1
    func borderCorner(shape: Int) throws -> Float {
      try Self.paddedBox { $0.redBorder(width: 1, shape: shape, corner: .literal(corner)) }
        .borderCornerRadius
    }

    #expect(try borderCorner(shape: NativeSwiftShapeType.rectangle) == 0)
    #expect(try borderCorner(shape: NativeSwiftShapeType.roundedRectangle) == corner)
    #expect(try borderCorner(shape: NativeSwiftShapeType.circle) == .infinity)
    #expect(try borderCorner(shape: shapeAndroidXDoesNotName) == corner)
  }

  /// A clock read by a rounded border's corner keeps the frames coming.
  @Test func aClockInABorderCornerAsksForContinuousFrames() throws {
    let session = try ResolutionTestDocument.session(side: ResolutionTestDocument.largeSide) {
      document in
      document.root { root in
        root.box(componentID: Self.paddedBoxID) { box in
          box.redBorder(
            width: 1, shape: NativeSwiftShapeType.roundedRectangle,
            corner: .variable(NativeSwiftSystemVariables.animationTime))
          box.content(componentID: Self.anonymousContentID) { _ in }
        }
      }
    }

    #expect(try session.snapshot(timeSeconds: 0).needsContinuousFrames)
  }

  /// AndroidX `ComponentModifiers.paint`: each decoration is inset by the paddings before it.
  @Test func eachDecorationIsInsetByThePaddingsBeforeIt() throws {
    let first = NativeSwiftInsets(left: 1, top: 2, right: 3, bottom: 4)
    let second = NativeSwiftInsets(left: 10, top: 20, right: 30, bottom: 40)
    let both = NativeSwiftInsets(left: 11, top: 22, right: 33, bottom: 44)
    func pad(_ box: Writer, _ insets: NativeSwiftInsets) {
      box.padding(
        left: .literal(insets.left), top: .literal(insets.top), right: .literal(insets.right),
        bottom: .literal(insets.bottom))
    }

    let insets = try Self.chainInsets { box in
      box.redBorder(width: 1)
      pad(box, first)
      box.redBackground()
      pad(box, second)
      box.clip()
    }

    #expect(insets.border == NativeSwiftInsets())
    #expect(insets.background == first)
    #expect(insets.clips.map(\.inset) == [both])
  }

  /// A decoration written before the clip is painted before it, so the clip leaves it whole.
  @Test func onlyADecorationWrittenBeforeTheClipPrecedesIt() throws {
    // A padding first, as without one every inset is zero and the order cannot matter.
    let backgroundFirst = try Self.chainInsets { box in
      box.padding(left: .literal(Self.side))
      box.redBackground()
      box.clip()
      box.redBorder(width: 1)
    }
    let clipFirst = try Self.chainInsets { box in
      box.padding(left: .literal(Self.side))
      box.redBorder(width: 1)
      box.clip()
      box.redBackground()
    }
    // The last background is the one painted, and it follows the clip.
    let backgroundAgainAfterTheClip = try Self.chainInsets { box in
      box.padding(left: .literal(Self.side))
      box.redBackground()
      box.clip()
      box.redBackground()
    }

    #expect(backgroundFirst.clips.map(\.backgroundPrecedes) == [true])
    #expect(backgroundFirst.clips.map(\.borderPrecedes) == [false])
    #expect(clipFirst.clips.map(\.borderPrecedes) == [true])
    #expect(clipFirst.clips.map(\.backgroundPrecedes) == [false])
    #expect(backgroundAgainAfterTheClip.clips.map(\.backgroundPrecedes) == [false])
  }

  /// AndroidX applies every clip in chain order, each with its own shape at the bounds the
  /// paddings before it leave (`ComponentModifiers.paint`), so none replaces another.
  @Test func everyClipKeepsItsOwnShapeAndInset() throws {
    let radius: Float = 12
    let inset = NativeSwiftInsets(left: Self.side)

    let insets = try Self.chainInsets { box in
      box.roundedClip(radius: .literal(radius))
      box.padding(left: .literal(Self.side))
      box.clip()
      box.roundedClip(radius: .literal(radius))
    }

    #expect(
      insets.clips == [
        NativeSwiftModifierClip(cornerRadius: radius, isRounded: true),
        NativeSwiftModifierClip(inset: inset),
        NativeSwiftModifierClip(inset: inset, cornerRadius: radius, isRounded: true),
      ])
  }

  /// A clip with no padding anywhere is still listed: the host clips to the box for it.
  @Test func aClipWithNoPaddingIsListedAtTheBox() throws {
    let insets = try Self.chainInsets { $0.clip() }

    #expect(insets.clips == [NativeSwiftModifierClip()])
  }

  /// A clip that reads the clock keeps the frames coming even when a later clip follows it: AndroidX
  /// applies both (`ComponentModifiers.paint`).
  @Test func aClockInAnEarlierClipRadiusAsksForContinuousFrames() throws {
    let session = try ResolutionTestDocument.session(side: ResolutionTestDocument.largeSide) {
      document in
      document.root { root in
        root.box(componentID: Self.paddedBoxID) { box in
          box.roundedClip(radius: .variable(NativeSwiftSystemVariables.continuousSeconds))
          box.roundedClip(radius: .literal(Self.side))
          box.content(componentID: Self.anonymousContentID) { _ in }
        }
      }
    }

    #expect(try session.snapshot(timeSeconds: 0).needsContinuousFrames)
  }

  /// A component value read by an earlier clip's radius makes the layout read component values.
  @Test func aComponentValueInAnEarlierClipRadiusIsReadByLayout() throws {
    let documentBytes = ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) {
      document in
      document.componentWidth(of: Self.paddedBoxID, into: Self.widthID)
      document.root { root in
        root.box(componentID: Self.paddedBoxID) { box in
          box.roundedClip(radius: .variable(Self.widthID))
          box.roundedClip(radius: .literal(Self.side))
          box.content(componentID: Self.anonymousContentID) { _ in }
        }
      }
    }

    #expect(try NativeSwiftDocumentDecoder.decode(documentBytes).layoutReadsComponentValues)
  }

  /// `cornerRadius` keeps its published value: the last rounded clip's largest corner radius as
  /// written, zero or negative included, whatever clip rects follow it.
  @Test func theCornerRadiusIsTheLastRoundedClipsLargestRadius() throws {
    let (firstRadius, lastRadius) = (Self.side, Self.side / 2)
    let radiusBelowZero: Float = -1

    let rounded = try Self.paddedBox { box in
      box.roundedClip(radius: .literal(firstRadius))
      box.roundedClip(radius: .literal(lastRadius))
    }
    let roundedThenZero = try Self.paddedBox { box in
      box.roundedClip(radius: .literal(firstRadius))
      box.roundedClip(radius: .literal(0))
    }
    let negative = try Self.paddedBox { $0.roundedClip(radius: .literal(radiusBelowZero)) }
    let roundedThenRect = try Self.paddedBox { box in
      box.roundedClip(radius: .literal(firstRadius))
      box.clip()
    }
    let square = try Self.paddedBox { $0.clip() }

    #expect(rounded.cornerRadius == lastRadius)
    #expect(roundedThenZero.cornerRadius == 0)
    #expect(negative.cornerRadius == radiusBelowZero)
    #expect(roundedThenRect.cornerRadius == firstRadius)
    #expect(square.cornerRadius == 0)
  }

  /// `clipsToBounds` keeps its published value: whether the chain has a clip rect. A rounded clip
  /// with zero corners is not one.
  @Test func clipsToBoundsSaysTheChainHasAClipRect() throws {
    let roundedThenZero = try Self.paddedBox { box in
      box.roundedClip(radius: .literal(Self.side))
      box.roundedClip(radius: .literal(0))
    }
    let rounded = try Self.paddedBox { $0.roundedClip(radius: .literal(Self.side)) }
    let square = try Self.paddedBox { $0.clip() }

    #expect(!roundedThenZero.clipsToBounds)
    #expect(!rounded.clipsToBounds)
    #expect(square.clipsToBounds)
  }
}
