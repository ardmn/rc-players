import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// Kotlin and AndroidX tests of component values, measurement and layout state, ported to the
/// one-pass session.
@Suite struct NativeSwiftComponentValueResolutionTests {
  private typealias Dimension = NativeSwiftDimensionType

  /// The box whose width the component-value tests measure, and the value that holds it.
  private static let (measuredBoxID, boxWidthID) = (5, 90)
  /// A content id the layout does not read.
  private static let anonymousContentID = -1

  /// A box with empty content, which the component-value tests measure.
  private static func measuredBox(_ root: Writer, sizedBy modifiers: (Writer) -> Void = { _ in }) {
    root.box(componentID: measuredBoxID) { box in
      modifiers(box)
      box.content(componentID: anonymousContentID) { _ in }
    }
  }

  /// Kotlin `RcValueOrderReferenceTest.aComponentValueIsPinnedUntilTheHostClearsItsWrite`.
  @Test func aComponentValueIsPinnedUntilTheHostClearsItsWrite() throws {
    let (widthName, boxSide, hostWrite): (String, Float, Float) = ("compWidth", 100, 999)
    let documentBytes = ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) {
      document in
      document.componentWidth(of: Self.measuredBoxID, into: Self.boxWidthID)
      document.namedVariable(
        id: Self.boxWidthID, type: NativeSwiftNamedVariableType.float, name: widthName)
      document.root { root in
        Self.measuredBox(root) { box in
          box.width(.literal(boxSide))
          box.height(.literal(boxSide))
        }
        root.drawRect(widthFrom: Self.boxWidthID)
      }
    }
    let session = try NativeSwiftDocumentSession.open(data: documentBytes)
    #expect(try session.snapshot(timeSeconds: 0).drawnWidths == [boxSide])

    #expect(session.setFloat(hostWrite, for: widthName))
    #expect(try session.snapshot(timeSeconds: 0).drawnWidths == [hostWrite])

    #expect(session.clearNamedValue(widthName))
    #expect(try session.snapshot(timeSeconds: 0).drawnWidths == [boxSide])
  }

  /// A measured width that moves re-evaluates the expressions over it in the same resolution
  /// (`publishComponentValues`).
  @Test func aMeasuredWidthThatMovesRefreshesTheExpressionsOverIt() throws {
    let doubledID = 91
    let anyHeight: Float = 10
    let measuredWidthPerFrame: [(time: Double, width: Float)] = [(0, 40), (1, 40), (2, 60)]
    let documentBytes = ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) {
      document in
      document.componentWidth(of: Self.measuredBoxID, into: Self.boxWidthID)
      document.floatExpression(doubledID, [.variable(Self.boxWidthID), .literal(2), .multiply])
      document.root { root in
        Self.measuredBox(root)
        root.drawRect(widthFrom: doubledID)
      }
    }
    let session = try NativeSwiftDocumentSession.open(data: documentBytes)

    var widths: [Float] = []
    for (time, width) in measuredWidthPerFrame {
      let measured = [Self.measuredBoxID: NativeSwiftMeasuredSize(width: width, height: anyHeight)]
      widths += try session.snapshot(timeSeconds: time, measuredComponents: measured).drawnWidths
    }
    #expect(widths == measuredWidthPerFrame.map { $0.width * 2 }, "\(widths)")
  }

  /// A moved measurement re-runs the steps (`reapplyResolutionSteps`), so its text is not a frame
  /// late.
  @Test func aTextOverAMeasuredWidthDrawsTheMeasurementInItsFrame() throws {
    let formattedID = 91
    let (measuredWidth, anyHeight): (Float, Float) = (40, 10)
    let documentBytes = ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) {
      document in
      document.componentWidth(of: Self.measuredBoxID, into: Self.boxWidthID)
      document.textFromFloat(
        formattedID, .variable(Self.boxWidthID), digits: textDigits(before: 2, after: 0), flags: 0)
      document.root { root in
        Self.measuredBox(root)
        root.drawText(formattedID)
      }
    }
    let session = try NativeSwiftDocumentSession.open(data: documentBytes)

    let measured = [
      Self.measuredBoxID: NativeSwiftMeasuredSize(width: measuredWidth, height: anyHeight)
    ]
    let drawn = try session.snapshot(timeSeconds: 0, measuredComponents: measured).drawnTexts
    #expect(drawn == ["\(Int(measuredWidth))"], "\(drawn)")
  }

  /// A `CanvasContent` reads its canvas's size, with or without a `LayoutContent` between them.
  @Test(arguments: [false, true])
  func aCanvasContentReadsItsOwnCanvasSizeBeforeMeasurement(hasLayoutContent: Bool) throws {
    let canvasSides: [Float] = [24, 40]
    let documentBytes = ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) {
      document in
      document.root { root in
        root.content(componentID: Self.anonymousContentID) { content in
          for (index, side) in canvasSides.enumerated() {
            Self.sizedCanvas(content, index: index, side: side, hasLayoutContent: hasLayoutContent)
          }
        }
      }
    }

    let widths = try NativeSwiftDocumentSession.open(data: documentBytes).snapshot().drawnWidths

    #expect(widths == canvasSides, "\(widths)")
  }

  /// A square canvas whose `CanvasContent` draws the width it reads from itself.
  private static func sizedCanvas(
    _ parent: Writer, index: Int, side: Float, hasLayoutContent: Bool
  ) {
    let firstCanvasID = 10
    let idsPerCanvas = 3
    let canvasID = firstCanvasID + idsPerCanvas * index
    let (layoutContentID, contentID, widthID) = (canvasID + 1, canvasID + 2, boxWidthID + index)
    func drawing(_ parent: Writer) {
      parent.canvasContent(componentID: contentID) { content in
        content.componentWidth(of: contentID, into: widthID)
        content.drawRect(widthFrom: widthID)
      }
    }
    parent.canvas(componentID: canvasID) { canvas in
      canvas.width(.literal(side))
      canvas.height(.literal(side))
      if hasLayoutContent {
        canvas.content(componentID: layoutContentID, drawing)
      } else {
        drawing(canvas)
      }
    }
  }

  // MARK: - Compose module: geometry and visibility

  /// The row the sibling-geometry tests lay out: a row holding canvas -6, which draws the width
  /// of canvas -8, then canvas -8, `width` wide.
  private static func siblingGeometryDocument(width: (Writer) -> Void) -> Data {
    let (rowWidth, rowHeight) = (100, 40)
    let (rootID, outerContentID, rowID, rowContentID) = (-2, -3, -4, -5)
    let (readingCanvasID, readingContentID, laterCanvasID) = (-6, -7, -8)
    let laterWidthID = 42
    return ResolutionTestDocument.data(width: rowWidth, height: rowHeight) { document in
      document.root(componentID: rootID) { root in
        root.content(componentID: outerContentID) { content in
          content.row(componentID: rowID) { row in
            row.width(.literal(Float(rowWidth)))
            row.height(.literal(Float(rowHeight)))
            row.content(componentID: rowContentID) { rowContent in
              rowContent.canvas(componentID: readingCanvasID) { canvas in
                canvas.content(componentID: readingContentID) { reading in
                  reading.componentWidth(of: laterCanvasID, into: laterWidthID)
                  reading.drawRect(widthFrom: laterWidthID)
                }
              }
              rowContent.canvas(componentID: laterCanvasID, width)
            }
          }
        }
      }
    }
  }

  /// `RcNativeSnapshotTest.settlesLaterSiblingGeometryBeforeResolvingEarlierCommands`: canvas -6
  /// draws the width of the later sibling -8, which is 30.
  @Test func anEarlierCanvasReadsALaterSiblingsWidth() throws {
    let laterWidth: Float = 30
    let documentBytes = Self.siblingGeometryDocument { $0.width(.literal(laterWidth)) }

    let widths = try NativeSwiftDocumentSession.open(data: documentBytes).snapshot().drawnWidths
    #expect(widths == [laterWidth], "\(widths)")
  }

  /// `RcNativeSnapshotTest.settlesCurrentFrameSizeExpressionBeforePublishingSiblingGeometry`: the
  /// later sibling's width is F50 = 30, an expression.
  @Test func anEarlierCanvasReadsALaterSiblingsComputedWidth() throws {
    let computedWidthID = 50
    let laterWidth: Float = 30
    let documentBytes = Self.siblingGeometryDocument { canvas in
      canvas.floatExpression(computedWidthID, [.literal(laterWidth)])
      canvas.width(.variable(computedWidthID))
    }

    let widths = try NativeSwiftDocumentSession.open(data: documentBytes).snapshot().drawnWidths
    #expect(widths == [laterWidth], "\(widths)")
  }

  /// `RcLayoutRenderTest.aVisibilityNamingTheLiteralVisibleIdShowsTheComponent`: an unset id
  /// below 42 reads as itself (`RcPlayerState.integer`), so id 1 is VISIBLE.
  @Test func aVisibilityNamingTheLiteralVisibleIDShowsTheComponent() throws {
    let boxID = 5
    let documentBytes = ResolutionTestDocument.data { document in
      document.root { root in
        root.box(componentID: boxID) {
          $0.u8(NativeSwiftWireOpcode.modifierVisibility).int(NativeSwiftVisibility.visible)
        }
      }
    }

    let root = try NativeSwiftDocumentSession.open(data: documentBytes).snapshot().root

    let box = try #require(root.node(withComponentID: boxID))
    withKnownIssue("an unset integer id below 42 reads 0, not itself") {
      #expect(box.visibility == NativeSwiftVisibility.visible, "Kotlin shows the box")
    }
  }

  /// A state layout reads a system id's integer view (`integerVariable`): WEEK_DAY >= 1 shows
  /// branch 1.
  @Test func aStateLayoutIndexedByASystemIDReadsItsIntegerView() throws {
    let (documentWidth, documentHeight) = (300, 200)
    let (rootID, stateID, firstBranchID, secondBranchID) = (-2, -3, -5, -6)
    let stateHeight: Float = 100
    let (firstBranchWidth, firstBranchHeight): (Float, Float) = (120, 80)
    let (secondBranchWidth, secondBranchHeight): (Float, Float) = (200, 150)
    /// Any wall clock: its weekday is at least 1, past the first branch.
    let anyEpochMillis: Int64 = 1_780_000_000_000
    let documentBytes = ResolutionTestDocument.data(width: documentWidth, height: documentHeight) {
      document in
      document.root(componentID: rootID) { root in
        root.stateLayout(componentID: stateID, indexID: NativeSwiftSystemVariables.weekDay) {
          state in
          state.height(.literal(stateHeight), type: Dimension.exactDp)
          state.box(componentID: firstBranchID) { branch in
            branch.width(.literal(firstBranchWidth), type: Dimension.exactDp)
            branch.height(.literal(firstBranchHeight), type: Dimension.exactDp)
          }
          state.box(componentID: secondBranchID) { branch in
            branch.width(.literal(secondBranchWidth), type: Dimension.exactDp)
            branch.height(.literal(secondBranchHeight), type: Dimension.exactDp)
          }
        }
      }
    }
    let clock = NativeSwiftWallClock(epochMillis: anyEpochMillis)
    #expect(clock.fields.isoDayOfWeek >= 1)

    let snapshot = try NativeSwiftDocumentSession.open(data: documentBytes)
      .snapshot(timeSeconds: 0, wallClock: clock)
    let state = try #require(snapshot.root.children.first)
    #expect(state.stateIndex == 1, "\(String(describing: state.stateIndex))")
  }
}

extension Writer {
  /// A row with no layout animation at the top start, no spacing between its children.
  fileprivate func row(componentID: Int, _ body: (Writer) -> Void) {
    let spacing: Float = 0
    container(body) {
      $0.u8(NativeSwiftWireOpcode.layoutRow).int(componentID)
        .int(ResolutionTestDocument.noLayoutAnimation)
        .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top).float(spacing)
    }
  }

  /// A state layout at the top start showing the child that `[indexID]` names.
  fileprivate func stateLayout(componentID: Int, indexID: Int, _ body: (Writer) -> Void) {
    container(body) {
      $0.u8(NativeSwiftWireOpcode.layoutState).int(componentID)
        .int(ResolutionTestDocument.noLayoutAnimation)
        .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top).int(indexID)
    }
  }
}
