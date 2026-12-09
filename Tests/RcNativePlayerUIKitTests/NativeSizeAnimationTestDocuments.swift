import CoreGraphics
import Foundation
import RcNativePlayerTestDocuments
import Testing

@_spi(LayoutAnimation) @testable import RcNativePlayerCore

/// A host size other than `sizeAnimationDocumentSize` in both dimensions, for resizes and captures.
let sizeAnimationResizedViewport = CGSize(width: 200, height: 150)

/// Documents the size-animation host tests build beyond the AndroidX oracle fixtures, all
/// `sizeAnimationDocumentSize` large.
enum NativeSizeAnimationTestDocuments {
  /// The box in `boxFollowingAMeasuredWidth()` as wide as `NativeTestDocuments.boxID` measures.
  static let followingBoxID = 11
  /// The float named `measuredBoxWidthName`, which sets `NativeTestDocuments.boxID`'s width.
  static let hostWidthVariableID = 570
  /// The float a `ComponentValue` fills with `NativeTestDocuments.boxID`'s measured width.
  static let measuredWidthVariableID = 571
  /// The name a host writes `NativeTestDocuments.boxID`'s width under.
  static let measuredBoxWidthName = "boxWidth"
  /// `NativeTestDocuments.boxID`'s width until the host writes another.
  static let initialMeasuredBoxWidth: Float = 80
  /// The height of every box these documents hold: any height that shows them.
  static let boxHeight: Float = 10

  static let measuredCanvasID = 16
  static let measuredContentHeightVariableID = 577
  static let resizedMeasuredBoxSide: Float = 40
  static let slowFollowerMilliseconds: Float = 600
  static let paintTestTextID = 579
  static let paintTestTextName = "paintNote"

  /// A box drives both the sibling's target size and a fixed canvas's drawn rectangle.
  static func canvasDrawingAMeasuredSize(
    slowFollower: Bool = false, repeatsCanvasID: Bool = false
  ) -> Data {
    typealias Op = NativeSwiftWireOpcode
    let derivedWidthID = 578
    let sourceContentID = NativeTestDocuments.boxID + NativeTestWire.contentIDOffset
    let canvasSide = Float(sizeAnimationDocumentSize.width)
    return document { wire in
      wire.declareHostWidth(name: measuredBoxWidthName, initialWidth: initialMeasuredBoxWidth)
      wire.storeMeasuredWidth(of: NativeTestDocuments.boxID, in: measuredWidthVariableID)
      wire.u8(Op.componentValue).int(NativeSwiftComponentValueType.height)
        .int(sourceContentID).int(measuredContentHeightVariableID)
      // One direct reference (inherited height) and one through an expression (width).
      wire.u8(Op.dataFloat).int(derivedWidthID).float(floatReading(measuredWidthVariableID))
      wire.u8(Op.dataText).int(paintTestTextID).utf8("")
      wire.named(paintTestTextID, NativeTestWire.NamedType.string, paintTestTextName)
      wire.root {
        wire.box(
          id: NativeTestDocuments.boxID, size: floatReading(hostWidthVariableID),
          content: sourceContentID)
        wire.boxAtTheTopStart(id: followingBoxID) {
          wire.exactSize(width: floatReading(derivedWidthID), height: boxHeight)
          if slowFollower { wire.slowFollowerAnimation(milliseconds: slowFollowerMilliseconds) }
          wire.content(id: followingBoxID + NativeTestWire.contentIDOffset) {}
        }
        wire.canvas(id: measuredCanvasID, extent: canvasSide) {
          wire.u8(Op.drawRect).float(0).float(0)
            .float(floatReading(derivedWidthID)).float(
              floatReading(measuredContentHeightVariableID))
        }
        if repeatsCanvasID {
          wire.canvas(id: measuredCanvasID, extent: canvasSide) {
            wire.u8(Op.drawRect).float(0).float(0).float(boxHeight).float(boxHeight)
          }
        }
      }
    }
  }

  /// The circle text `canvasWritingAMeasuredWidth(_:)` draws, and the float it formats.
  static let circleTextID = 580
  static let circleNumberID = 581
  /// The circle's radius in `canvasWritingAMeasuredWidth(_:radiusGrowsAsTheBoxShrinks:)`.
  static let circleRadiusID = 582
  /// Digits in the `.peakingMidMotion` circle's number half-way through the motion.
  static let peakingNumberDigitsHalfWay = 3
  /// The `.peakingMidMotion` circle's text at both ends of the motion.
  static let peakingNumberTextAtTheEnds = "0"

  /// What the canvas in `canvasWritingAMeasuredWidth(_:)` writes on its circle, from the box's
  /// width `w`.
  enum CircleNumber {
    /// `w`: two digits at every width a motion between `initialMeasuredBoxWidth` and
    /// `resizedMeasuredBoxSide` shows.
    case width
    /// `max((w - resizedMeasuredBoxSide) * (initialMeasuredBoxWidth - w), 0)`: 0 at both ends of
    /// that motion and at the width estimated before layout, three digits half-way.
    case peakingMidMotion
  }

  /// A box as wide as `measuredBoxWidthName` and a canvas writing `number` on a circle, the
  /// frame's only text; `radiusGrowsAsTheBoxShrinks` starts the radius at 0 (not drawable).
  static func canvasWritingAMeasuredWidth(
    _ number: CircleNumber, radiusGrowsAsTheBoxShrinks: Bool = false
  ) -> Data {
    typealias Op = NativeSwiftWireOpcode
    let mostDigits = 3
    // AndroidX `TextFromFloat` packs the digits before the point above 16 bits, those after below.
    let digitsBeforeShift = 16
    let unpadded =
      NativeSwiftTextFormatter.Flag.padBeforeNone | NativeSwiftTextFormatter.Flag.padAfterNone
    // Any circle inside the canvas: the tests read its string, not its pixels.
    let circleCenter = Float(sizeAnimationDocumentSize.width) / 2
    let circle = (radius: circleCenter / 2, startAngle: Float(0), warp: Float(0))
    return document { wire in
      wire.declareHostWidth(name: measuredBoxWidthName, initialWidth: initialMeasuredBoxWidth)
      wire.storeMeasuredWidth(of: NativeTestDocuments.boxID, in: measuredWidthVariableID)
      let width = NativeTestDocuments.FloatWord.variable(measuredWidthVariableID)
      let words: [NativeTestDocuments.FloatWord] =
        switch number {
        case .width: [width]
        case .peakingMidMotion:
          [
            width, .literal(resizedMeasuredBoxSide), operation(NativeSwiftFloatOperator.sub),
            .literal(initialMeasuredBoxWidth), width, operation(NativeSwiftFloatOperator.sub),
            operation(NativeSwiftFloatOperator.mul), .literal(0),
            operation(NativeSwiftFloatOperator.max),
          ]
        }
      wire.u8(Op.animatedFloat).int(circleNumberID).int(words.count)
      for expressionWord in words { wire.int(expressionWord.bits) }
      wire.u8(Op.textFromFloat).int(circleTextID).float(floatReading(circleNumberID))
        .int(mostDigits << digitsBeforeShift).int(unpadded)
      if radiusGrowsAsTheBoxShrinks {
        let radiusWords: [NativeTestDocuments.FloatWord] = [
          .literal(initialMeasuredBoxWidth), width, operation(NativeSwiftFloatOperator.sub),
        ]
        wire.u8(Op.animatedFloat).int(circleRadiusID).int(radiusWords.count)
        for expressionWord in radiusWords { wire.int(expressionWord.bits) }
      }
      let radius = radiusGrowsAsTheBoxShrinks ? floatReading(circleRadiusID) : circle.radius
      wire.root {
        wire.box(
          id: NativeTestDocuments.boxID, size: floatReading(hostWidthVariableID),
          height: boxHeight)
        wire.canvas(id: measuredCanvasID, extent: Float(sizeAnimationDocumentSize.width)) {
          wire.u8(Op.drawTextOnCircle).int(circleTextID).float(circleCenter)
            .float(circleCenter).float(radius).float(circle.startAngle)
            .float(circle.warp).u8(NativeSwiftTextOnCircleAlignment.start)
            .u8(NativeSwiftTextOnCirclePlacement.outside)
        }
      }
    }
  }

  /// The `.peakingMidMotion` circle's number while the box shows `width`.
  static func peakingNumber(atWidth width: Float) -> Float {
    max((width - resizedMeasuredBoxSide) * (initialMeasuredBoxWidth - width), 0)
  }

  /// The commands canvas `measuredCanvasID` of `canvasWritingAMeasuredWidth(number,
  /// radiusGrowsAsTheBoxShrinks:)` draws while its box, laid out `initialMeasuredBoxWidth` wide,
  /// shows `shownWidth`.
  static func circleCommands(
    _ number: CircleNumber, shownWidth: Float, radiusGrowsAsTheBoxShrinks: Bool = false
  ) throws -> [NativeSwiftDrawCommandSnapshot] {
    func boxSize(width: Float) -> [Int: NativeSwiftMeasuredSize] {
      [NativeTestDocuments.boxID: NativeSwiftMeasuredSize(width: width, height: boxHeight)]
    }
    let session = try NativeSwiftDocumentSession.open(
      data: canvasWritingAMeasuredWidth(
        number, radiusGrowsAsTheBoxShrinks: radiusGrowsAsTheBoxShrinks))
    _ = try session.snapshot(measuredComponents: boxSize(width: initialMeasuredBoxWidth))
    let commands = try session.paintCommands(shownComponents: boxSize(width: shownWidth))
    return try #require(commands[measuredCanvasID])
  }

  /// The commands canvas `measuredCanvasID` of `canvasWritingAMeasuredWidth(number)` draws at its
  /// box's laid-out width `initialMeasuredBoxWidth`: the ones a frame accounts.
  static func laidOutCircleCommands(_ number: CircleNumber) throws
    -> [NativeSwiftDrawCommandSnapshot]
  {
    func canvas(in node: NativeSwiftNodeSnapshot) -> NativeSwiftNodeSnapshot? {
      node.componentID == measuredCanvasID
        ? node : node.children.lazy.compactMap(canvas(in:)).first
    }
    let session = try NativeSwiftDocumentSession.open(data: canvasWritingAMeasuredWidth(number))
    let snapshot = try session.snapshot(
      measuredComponents: [
        NativeTestDocuments.boxID: NativeSwiftMeasuredSize(
          width: initialMeasuredBoxWidth, height: boxHeight)
      ])
    return try #require(canvas(in: snapshot.root)).commands
  }

  /// The ImageLayout in `imageFadingWithAMeasuredWidth(png:)`, its bitmap and its alpha float.
  static let fadingImageID = 13
  static let fadingImageBitmapID = 583
  static let fadingImageAlphaVariableID = 584
  /// The box width at which that image is opaque: its alpha is the box's width over this one, so
  /// every width between `resizedMeasuredBoxSide` and `initialMeasuredBoxWidth` is a distinct alpha.
  static let opaqueImageBoxWidth: Float = 100
  /// The image's side: any that shows it.
  static let fadingImageSide: Float = 20
  /// How far a shown alpha may be from `fadingImageAlpha(atBoxWidth:)`: the core divides the
  /// width as a `Float`, which a `CGFloat` width loses digits to.
  static let fadingImageAlphaTolerance: CGFloat = 1e-4

  /// The alpha `imageFadingWithAMeasuredWidth(png:)`'s image has while its box measures `width`.
  static func fadingImageAlpha(atBoxWidth width: CGFloat) -> CGFloat {
    width / CGFloat(opaqueImageBoxWidth)
  }

  /// Box `NativeTestDocuments.boxID` as wide as the float named `measuredBoxWidthName`, and
  /// ImageLayout `fadingImageID` showing `png`, a 1×1 PNG, at `fadingImageAlpha(atBoxWidth:)` of
  /// the box's measured width.
  static func imageFadingWithAMeasuredWidth(png: Data) -> Data {
    typealias Op = NativeSwiftWireOpcode
    let alphaWords: [NativeTestDocuments.FloatWord] = [
      .variable(measuredWidthVariableID), .literal(opaqueImageBoxWidth),
      operation(NativeSwiftFloatOperator.div),
    ]
    return document { wire in
      wire.declareHostWidth(name: measuredBoxWidthName, initialWidth: initialMeasuredBoxWidth)
      wire.storeMeasuredWidth(of: NativeTestDocuments.boxID, in: measuredWidthVariableID)
      wire.u8(Op.animatedFloat).int(fadingImageAlphaVariableID).int(alphaWords.count)
      for expressionWord in alphaWords { wire.int(expressionWord.bits) }
      wire.inlinePNG(id: fadingImageBitmapID, png, width: 1, height: 1)
      wire.root {
        wire.box(
          id: NativeTestDocuments.boxID, size: floatReading(hostWidthVariableID),
          height: boxHeight)
        wire.u8(Op.layoutImage).int(fadingImageID).int(NativeTestWire.noLayoutAnimation)
          .int(fadingImageBitmapID).int(NativeSwiftImageScaleType.fit)
          .float(floatReading(fadingImageAlphaVariableID))
        wire.exactSize(width: fadingImageSide, height: fadingImageSide)
        wire.end()
      }
    }
  }

  private static func operation(_ floatOperator: Int) -> NativeTestDocuments.FloatWord {
    .raw(NativeSwiftFloatExpression.operatorWord(floatOperator))
  }

  /// Box `NativeTestDocuments.boxID` as wide as the float named `measuredBoxWidthName`, and box
  /// `followingBoxID` as wide as the first one measures.
  static func boxFollowingAMeasuredWidth() -> Data {
    document { wire in
      wire.declareHostWidth(name: measuredBoxWidthName, initialWidth: initialMeasuredBoxWidth)
      wire.storeMeasuredWidth(of: NativeTestDocuments.boxID, in: measuredWidthVariableID)
      wire.root {
        wire.box(
          id: NativeTestDocuments.boxID, size: floatReading(hostWidthVariableID),
          height: boxHeight)
        wire.box(id: followingBoxID, size: floatReading(measuredWidthVariableID), height: boxHeight)
      }
    }
  }

  /// Box `NativeTestDocuments.boxID` as wide as the float named `measuredBoxWidthName` and shown
  /// as the integer named `NativeTestDocuments.shownName` says, visible at first.
  static func boxWithAHostWidthAndVisibility() -> Data {
    document { wire in
      wire.declareHostWidth(name: measuredBoxWidthName, initialWidth: initialMeasuredBoxWidth)
      wire.declareNamedInteger(
        visibilityVariableID, name: NativeTestDocuments.shownName,
        initialValue: NativeSwiftVisibility.visible)
      wire.root {
        wire.box(
          id: NativeTestDocuments.boxID, size: floatReading(hostWidthVariableID),
          visibility: visibilityVariableID, height: boxHeight)
      }
    }
  }

  /// The float named `boxHeightName`, which sets the box's height in `boxWithAHostHeight()` and
  /// the text's in `textWithAHostHeight()`.
  static let hostHeightVariableID = 575
  /// The name a host writes the box's height under in `boxWithAHostHeight()`.
  static let boxHeightName = "boxHeight"

  /// Box `NativeTestDocuments.boxID`, `boxHeight` wide and as tall as the float named
  /// `boxHeightName` (`boxHeight` until written): a wrapping player is as tall as the box.
  static func boxWithAHostHeight() -> Data {
    document { wire in
      wire.declareNamedFloat(hostHeightVariableID, name: boxHeightName, initialValue: boxHeight)
      wire.root {
        wire.box(
          id: NativeTestDocuments.boxID, size: boxHeight,
          height: floatReading(hostHeightVariableID))
      }
    }
  }

  /// Box `NativeTestDocuments.boxID` as wide as the float named `measuredBoxWidthName` and as
  /// tall as the root.
  static func boxWithAHostWidthFillingTheHeight() -> Data {
    document { wire in
      wire.declareHostWidth(name: measuredBoxWidthName, initialWidth: initialMeasuredBoxWidth)
      wire.root {
        wire.boxFillingTheHeight(
          id: NativeTestDocuments.boxID, width: floatReading(hostWidthVariableID))
      }
    }
  }

  /// The integer that shows or hides the box in `boxWithAHostWidthAndVisibility()`.
  static let visibilityVariableID = 573

  /// The StateLayout in `boxBesideAStateLayout()`.
  static let stateLayoutID = 20
  /// The integer that picks the StateLayout's branch, and its name.
  static let stateIndexVariableID = 572
  static let stateIndexName = "branch"

  /// Box `boxID`, as wide as the oracle write (`initialWidth` until then), beside a StateLayout
  /// whose branch `i`, picked by `stateIndexName`, is a square of side `branchSides[i]`.
  static func boxBesideAStateLayout(
    initialWidth: Float, branchSides: [Float] = stateBranchSides
  ) -> Data {
    document { wire in
      wire.declareHostWidth(name: sizeAnimationHostValueName, initialWidth: initialWidth)
      wire.declareNamedInteger(
        stateIndexVariableID, name: stateIndexName, initialValue: firstStateBranch)
      wire.root {
        wire.box(
          id: NativeTestDocuments.boxID, size: floatReading(hostWidthVariableID),
          height: boxHeight)
        wire.stateLayout(id: stateLayoutID, branchIndexVariableID: stateIndexVariableID) {
          for (branch, side) in branchSides.enumerated() {
            wire.box(id: stateLayoutID + 1 + branch, size: side)
          }
        }
      }
    }
  }

  /// The fixed-size box holding the moving box in `boxInAFixedBoxBesideACanvas(initialWidth:)`.
  static let fixedContainerID = 30

  /// Box `boxID`, as wide as the oracle write (`initialWidth` until then), inside box
  /// `fixedContainerID` of the document's size, beside canvas `measuredCanvasID` drawing `boxID`'s
  /// measured width: a frame that changes no value reuses the resolved document.
  static func boxInAFixedBoxBesideACanvas(initialWidth: Float) -> Data {
    let side = Float(sizeAnimationDocumentSize.width)
    return document { wire in
      wire.declareHostWidth(name: sizeAnimationHostValueName, initialWidth: initialWidth)
      wire.storeMeasuredWidth(of: NativeTestDocuments.boxID, in: measuredWidthVariableID)
      wire.root {
        wire.boxAtTheTopStart(id: fixedContainerID) {
          wire.exactSize(width: side, height: side)
          wire.content(id: fixedContainerID + NativeTestWire.contentIDOffset) {
            wire.box(
              id: NativeTestDocuments.boxID, size: floatReading(hostWidthVariableID),
              height: boxHeight)
          }
        }
        wire.canvas(id: measuredCanvasID, extent: side) {
          wire.u8(NativeSwiftWireOpcode.drawRect).float(0).float(0)
            .float(floatReading(measuredWidthVariableID)).float(boxHeight)
        }
      }
    }
  }

  /// The StateLayout's two branches, as squares of these sides: any two sizes.
  static let stateBranchSides: [Float] = [10, 20]
  /// Two branches of one size, so a switch changes no StateLayout bounds.
  static let sameSizeStateBranchSides: [Float] = [10, 10]
  /// The branch the StateLayout shows until the host picks another.
  private static let firstStateBranch = 0

  /// Box `NativeTestDocuments.boxID` as wide as the last touch's x.
  static func boxAsWideAsTheTouch() -> Data {
    document { wire in
      wire.root {
        wire.box(
          id: NativeTestDocuments.boxID, size: floatReading(NativeSwiftSystemVariables.touchX),
          height: boxHeight)
      }
    }
  }

  /// The text in `textWithAHostWidth()`, and its words: more than one fits on a line only at the
  /// initial width.
  static let textID = 12
  static let textStringID = 574
  static let wrappingText = "MMMM MMMM MMMM MMMM"
  /// Four Hebrew words, as `wrappingText` four Latin ones.
  static let rightToLeftWrappingText = "שלום שלום שלום שלום"
  /// One Hebrew word: a one run narrower than `narrowerTextBoxWidth`.
  static let rightToLeftWord = "שלום"
  /// A width narrower than `initialMeasuredBoxWidth`, where `wrappingText` takes a word a line.
  static let narrowerTextBoxWidth: Float = 40
  /// A width wider than `initialMeasuredBoxWidth`, still inside the document.
  static let widerTextBoxWidth = Float(sizeAnimationDocumentSize.width)
  /// The padding on every side of a padded text: any that leaves its lines room.
  static let textPadding: Float = 7

  /// Text `textID` showing `text` in `alignment` and `overflow` on up to `maximumLines` lines, as
  /// wide as `measuredBoxWidthName` and `textBoxHeight` tall, with `padding` on every side.
  static func textWithAHostWidth(
    alignment: NativeSwiftTextAlignment = .left, overflow: Int = NativeSwiftTextOverflow.clip,
    maximumLines: Int = wrappingTextLines, text: String = wrappingText, padding: Float = 0
  ) -> Data {
    document { wire in
      wire.declareHostWidth(name: measuredBoxWidthName, initialWidth: initialMeasuredBoxWidth)
      wire.u8(NativeSwiftWireOpcode.dataText).int(textStringID).utf8(text)
        .named(textStringID, NativeTestWire.NamedType.string, measuredTextName)
      wire.declareNamedFloat(
        textSizeVariableID, name: measuredTextSizeName, initialValue: NativeTestWire.textSize)
      wire.root {
        wire.text(
          id: textID, stringID: textStringID, alignment: alignment, overflow: overflow,
          maximumLines: maximumLines, fontSize: floatReading(textSizeVariableID))
        wire.exactSize(width: floatReading(hostWidthVariableID), height: textBoxHeight)
        if padding != 0 { wire.padding(padding) }
        wire.end()
      }
    }
  }

  /// Text `textID` showing `wrappingText` on lines, `initialMeasuredBoxWidth` wide and as tall as
  /// the float named `boxHeightName`, `textBoxHeight` until written.
  static func textWithAHostHeight() -> Data {
    document { wire in
      wire.declareNamedFloat(hostHeightVariableID, name: boxHeightName, initialValue: textBoxHeight)
      wire.u8(NativeSwiftWireOpcode.dataText).int(textStringID).utf8(wrappingText)
      wire.root {
        wire.text(
          id: textID, stringID: textStringID, alignment: .left,
          overflow: NativeSwiftTextOverflow.clip, maximumLines: wrappingTextLines,
          fontSize: NativeTestWire.textSize)
        wire.exactSize(width: initialMeasuredBoxWidth, height: floatReading(hostHeightVariableID))
        wire.end()
      }
    }
  }

  /// A height that hides a box once it settles.
  static let noHeight: Float = 0

  // The larger run fits the parent's proposal, which exceeds the text's intrinsic width.
  static let shorterIntrinsicText = "MM"
  static let longerIntrinsicText = "MMMMM"

  enum IntrinsicTextParent: CaseIterable {
    case box
    case row
  }

  static func intrinsicWidthText(in parent: IntrinsicTextParent) -> Data {
    document { wire in
      wire.u8(NativeSwiftWireOpcode.dataText).int(textStringID).utf8(shorterIntrinsicText)
        .named(textStringID, NativeTestWire.NamedType.string, measuredTextName)
      wire.root {
        let parentID = NativeTestDocuments.boxID
        let opcode =
          parent == .box ? NativeSwiftWireOpcode.layoutBox : NativeSwiftWireOpcode.layoutRow
        wire.u8(opcode).int(parentID).int(NativeTestWire.noLayoutAnimation)
          .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top)
        if parent == .row { wire.float(0) }
        wire.exactSize(width: Float(sizeAnimationDocumentSize.width), height: textBoxHeight)
        wire.content(id: parentID + NativeTestWire.contentIDOffset) {
          wire.text(
            id: textID, stringID: textStringID, alignment: .left,
            overflow: NativeSwiftTextOverflow.visible, maximumLines: wrappingTextLines,
            fontSize: NativeTestWire.textSize)
          wire.u8(NativeSwiftWireOpcode.modifierHeight)
            .int(NativeSwiftDimensionType.exact).float(textBoxHeight)
          wire.end()
        }
        wire.end()
      }
    }
  }

  static let measuredTextName = "text"
  static let measuredTextSizeName = "textSize"
  private static let textSizeVariableID = 581

  /// The 60 Hz frame the text tests write a width on, and one two frames later: inside the
  /// default 300 ms motion.
  static let textWidthWriteFrame = 1
  static let textMidAnimationFrame = 3
  /// A width the text lays out its lines in only as AndroidX's one run (TextLayout.java:532).
  static let noWidth: Float = 0

  /// The lines `wrappingText` may take: one per word.
  static let wrappingTextLines = 4
  /// Tall enough for `wrappingText` on `wrappingTextLines` lines at `NativeTestWire.text`'s 16 pt.
  static let textBoxHeight: Float = 80

  /// The FitBox in `fitBoxWithAHostWidth()`, and its one alternative.
  static let fitBoxID = 13
  static let fitBoxContentID = 14
  /// The alternative's width: it fits at `initialMeasuredBoxWidth`, not at a narrower FitBox.
  static let fitBoxContentWidth: Float = 60
  /// The FitBox's content area: an id no component in the document uses.
  private static let fitBoxContentAreaID = 113

  /// FitBox `fitBoxID`, as wide as the float named `measuredBoxWidthName`, holding one box
  /// `fitBoxContentWidth` wide: narrower than that, nothing fits and the FitBox hides itself.
  static func fitBoxWithAHostWidth() -> Data {
    document { wire in
      wire.declareHostWidth(name: measuredBoxWidthName, initialWidth: initialMeasuredBoxWidth)
      wire.root {
        wire.fitBox(id: fitBoxID) {
          wire.exactSize(width: floatReading(hostWidthVariableID), height: boxHeight)
          wire.content(id: fitBoxContentAreaID) {
            wire.box(id: fitBoxContentID, size: fitBoxContentWidth, height: boxHeight)
          }
        }
      }
    }
  }

  /// The box filling `NativeTestDocuments.boxID` in `boxWithAFillingChild(initialWidth:graphicsLayer:)`.
  static let fillingChildID = 15
  /// One graphics-layer attribute: its `NativeSwiftGraphicsLayerAttribute` id and float value.
  typealias GraphicsLayerAttribute = (id: Int, value: Float)

  /// Box `NativeTestDocuments.boxID`, as wide as the float named `measuredBoxWidthName`
  /// (`initialWidth` until written) and `boxHeight` tall, drawn through `graphicsLayer` (none when
  /// empty), holding box `fillingChildID` that fills it.
  static func boxWithAFillingChild(
    initialWidth: Float = initialMeasuredBoxWidth, graphicsLayer: [GraphicsLayerAttribute] = []
  ) -> Data {
    document { wire in
      wire.declareHostWidth(name: measuredBoxWidthName, initialWidth: initialWidth)
      wire.root {
        wire.boxAtTheTopStart(id: NativeTestDocuments.boxID) {
          wire.exactSize(width: floatReading(hostWidthVariableID), height: boxHeight)
          if !graphicsLayer.isEmpty { wire.graphicsLayer(graphicsLayer) }
          wire.content(id: NativeTestDocuments.boxID + NativeTestWire.contentIDOffset) {
            wire.box(
              id: fillingChildID, size: NativeTestWire.wholeParentFraction,
              sizeType: NativeSwiftDimensionType.fill)
          }
        }
      }
    }
  }

  /// The float named `offsetXName`, the x offset of the box in `boxWithAHostWidthAndOffset()`.
  static let hostOffsetXVariableID = 576
  /// The name a host writes that box's x offset under; 0 until written.
  static let offsetXName = "offsetX"

  /// Box `NativeTestDocuments.boxID` as wide as the float named `measuredBoxWidthName`,
  /// `boxHeight` tall, offset right by the float named `offsetXName`.
  static func boxWithAHostWidthAndOffset() -> Data {
    document { wire in
      wire.declareHostWidth(name: measuredBoxWidthName, initialWidth: initialMeasuredBoxWidth)
      wire.declareNamedFloat(hostOffsetXVariableID, name: offsetXName, initialValue: 0)
      wire.root {
        wire.boxAtTheTopStart(id: NativeTestDocuments.boxID) {
          wire.exactSize(width: floatReading(hostWidthVariableID), height: boxHeight)
          wire.offset(x: floatReading(hostOffsetXVariableID), y: 0)
          wire.content(id: NativeTestDocuments.boxID + NativeTestWire.contentIDOffset) {}
        }
      }
    }
  }

  /// A `sizeAnimationDocumentSize` document whose body `writeBody` writes.
  private static func document(_ writeBody: (NativeTestWire) -> Void) -> Data {
    let wire = NativeTestWire()
    wire.header(
      width: Int(sizeAnimationDocumentSize.width), height: Int(sizeAnimationDocumentSize.height))
    writeBody(wire)
    return wire.data
  }

  /// A float that stands for variable `variableID`'s value wherever the wire takes a float.
  private static func floatReading(_ variableID: Int) -> Float {
    Float(bitPattern: NativeSwiftFloatExpression.referenceWord(UInt32(variableID)))
  }
}

/// The wire operations the size-animation documents are made of, named after what they declare.
extension NativeTestWire {
  /// The animation id of a component without a layout animation of its own.
  fileprivate static let noLayoutAnimation = -1
  /// `NativeTestWire.text`'s size, style (normal), weight and font family (none).
  fileprivate static let textSize: Float = 16
  fileprivate static let normalTextStyle = 0
  fileprivate static let normalTextWeight: Float = 400
  fileprivate static let noFontFamily = -1
  /// A fill modifier's fraction of its parent that fills all of it.
  fileprivate static let wholeParentFraction: Float = 1
  /// How far a component's content area id is from its own, as `NativeTestWire.box` numbers it.
  fileprivate static let contentIDOffset = 100

  /// Declares the float `NativeSizeAnimationTestDocuments.hostWidthVariableID`, named `name` for
  /// the host to write, at `initialWidth`.
  fileprivate func declareHostWidth(name: String, initialWidth: Float) {
    declareNamedFloat(
      NativeSizeAnimationTestDocuments.hostWidthVariableID, name: name, initialValue: initialWidth)
  }

  /// A black text component `id` showing string `stringID` in `NativeTestWire.text`'s style;
  /// its modifiers follow, then `end()`.
  fileprivate func text(
    id: Int, stringID: Int, alignment: NativeSwiftTextAlignment, overflow: Int, maximumLines: Int,
    fontSize: Float
  ) {
    u8(NativeSwiftWireOpcode.layoutText).int(id).int(Self.noLayoutAnimation).int(stringID)
      .int(NativeTestDocuments.opaqueBlack)
    float(fontSize).int(Self.normalTextStyle).float(Self.normalTextWeight)
      .int(Self.noFontFamily).int(alignment.rawValue).int(overflow).int(maximumLines)
  }

  /// Declares the float `variableID`, named `name` for the host to write, at `initialValue`.
  fileprivate func declareNamedFloat(_ variableID: Int, name: String, initialValue: Float) {
    u8(NativeSwiftWireOpcode.dataFloat).int(variableID).float(initialValue)
      .named(variableID, NamedType.float, name)
  }

  /// Declares the integer `variableID`, named `name` for the host to write, at `initialValue`.
  fileprivate func declareNamedInteger(_ variableID: Int, name: String, initialValue: Int) {
    u8(NativeSwiftWireOpcode.dataInt).int(variableID).int(initialValue)
      .named(variableID, NamedType.int, name)
  }

  /// Makes layout store component `componentID`'s measured width in float `variableID`.
  fileprivate func storeMeasuredWidth(of componentID: Int, in variableID: Int) {
    u8(NativeSwiftWireOpcode.componentValue).int(NativeSwiftComponentValueType.width)
      .int(componentID).int(variableID)
  }

  fileprivate func canvas(id: Int, extent: Float, drawing: () -> Void) {
    typealias Op = NativeSwiftWireOpcode
    u8(Op.layoutCanvas).int(id).int(Self.noLayoutAnimation)
    exactSize(width: extent, height: extent)
    u8(Op.canvasOperations)
    u8(Op.paintValues).int(2).int(Self.PaintKey.color).int(NativeTestDocuments.opaqueBlack)
    drawing()
    end()
    end()
  }

  /// A follower deliberately timed more slowly than the source's default motion.
  fileprivate func slowFollowerAnimation(milliseconds: Float) {
    u8(NativeSwiftWireOpcode.animationSpec)
      .int(1)
      .float(milliseconds)
      .int(Int(NativeSwiftFloatEasingType.cubicStandard.rawValue))
      .float(NativeSwiftAnimationSpec.default.visibilityDuration)
      .int(Int(NativeSwiftFloatEasingType.cubicStandard.rawValue))
      .int(NativeSwiftLayoutAnimation.fadeIn)
      .int(NativeSwiftLayoutAnimation.fadeOut)
  }

  /// The root component holding what `writeChildren` writes.
  fileprivate func root(_ writeChildren: () -> Void) {
    u8(NativeSwiftWireOpcode.layoutRoot).int(Self.rootComponentID)
    writeChildren()
    end()
  }

  /// A StateLayout at the top start showing the child the integer `branchIndexVariableID` picks.
  fileprivate func stateLayout(id: Int, branchIndexVariableID: Int, writeBranches: () -> Void) {
    u8(NativeSwiftWireOpcode.layoutState).int(id).int(Self.noLayoutAnimation)
      .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top).int(branchIndexVariableID)
    writeBranches()
    end()
  }

  /// A FitBox at the top start; `writeBody` writes its modifiers and its content area.
  fileprivate func fitBox(id: Int, writeBody: () -> Void) {
    u8(NativeSwiftWireOpcode.layoutFitBox).int(id).int(Self.noLayoutAnimation)
      .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top)
    writeBody()
    end()
  }

  /// A layout's content area `id` holding what `writeChildren` writes.
  fileprivate func content(id: Int, writeChildren: () -> Void) {
    u8(NativeSwiftWireOpcode.layoutContent).int(id)
    writeChildren()
    end()
  }

  /// A box at the top start; `writeBody` writes its modifiers and its content area.
  fileprivate func boxAtTheTopStart(id: Int, writeBody: () -> Void) {
    u8(NativeSwiftWireOpcode.layoutBox).int(id).int(Self.noLayoutAnimation)
      .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top)
    writeBody()
    end()
  }

  /// A padding modifier insetting the component's content by `inset` on every side.
  fileprivate func padding(_ inset: Float) {
    u8(NativeSwiftWireOpcode.modifierPadding).float(inset).float(inset).float(inset).float(inset)
  }

  /// An offset modifier moving the component by (`x`, `y`) when painted.
  fileprivate func offset(x: Float, y: Float) {
    u8(NativeSwiftWireOpcode.modifierOffset).float(x).float(y)
  }

  /// A graphics-layer modifier setting each of `attributes` to its float value.
  fileprivate func graphicsLayer(
    _ attributes: [NativeSizeAnimationTestDocuments.GraphicsLayerAttribute]
  ) {
    u8(NativeSwiftWireOpcode.modifierGraphicsLayer).int(attributes.count)
    for attribute in attributes {
      int(attribute.id | (NativeSwiftGraphicsLayerValueType.float << Self.graphicsLayerTypeShift))
        .float(attribute.value)
    }
  }

  /// Where a graphics-layer attribute tag keeps its data type, above the 10-bit attribute id
  /// (`RcGraphicsLayerModifier`, as NativeSwiftDocumentDecoder reads it).
  fileprivate static let graphicsLayerTypeShift = 10

  /// A box at the top start, `width` wide and as tall as its parent, with an empty content area.
  fileprivate func boxFillingTheHeight(id: Int, width: Float) {
    u8(NativeSwiftWireOpcode.layoutBox).int(id).int(Self.noLayoutAnimation)
      .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top)
    u8(NativeSwiftWireOpcode.modifierWidth).int(NativeSwiftDimensionType.exact).float(width)
    u8(NativeSwiftWireOpcode.modifierHeight).int(NativeSwiftDimensionType.fill)
      .float(Self.wholeParentFraction)
    content(id: id + Self.contentIDOffset) {}
    end()
  }

  /// Exact width and height modifiers.
  fileprivate func exactSize(width: Float, height: Float) {
    u8(NativeSwiftWireOpcode.modifierWidth).int(NativeSwiftDimensionType.exact).float(width)
    u8(NativeSwiftWireOpcode.modifierHeight).int(NativeSwiftDimensionType.exact).float(height)
  }

  /// Closes the innermost open component or content area.
  fileprivate func end() {
    u8(NativeSwiftWireOpcode.containerEnd)
  }
}
