#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcCreation
  @_spi(RemoteComposeController) import RcNativePlayerCore
  import RcNativePlayerUIKit
  import RcWireOperations
  import SwiftUI
  import Testing

  /// The input matrix of `frame(..., alignment:)`, one test a cell, against live SwiftUI.
  @MainActor @Suite struct RemoteFrameAlignmentRenderTests {
    private static let childWidth = 40.0
    private static let childHeight = 20.0
    private static let frameWidth = 100.0
    private static let frameHeight = 60.0

    /// Child C of the matrix: red 40x20.
    private var child: some RemoteView {
      Paint.red.remote.frame(
        width: RemoteFloat(Self.childWidth), height: RemoteFloat(Self.childHeight))
    }

    private var swiftUIChild: some View {
      Paint.red.swiftUI.frame(width: Self.childWidth, height: Self.childHeight)
    }

    private func green(width: Double, height: Double) -> some RemoteView {
      Paint.green.remote.frame(width: RemoteFloat(width), height: RemoteFloat(height))
    }

    private func swiftUIGreen(width: Double, height: Double) -> some View {
      Paint.green.swiftUI.frame(width: width, height: height)
    }

    private func word(_ text: String) -> some RemoteView {
      RemoteText(text).font(.system(size: FrameCanvas.fontSize))
        .foregroundStyle(Paint.red.remote)
    }

    private func swiftUIWord(_ text: String) -> some View {
      Text(text).font(.system(size: FrameCanvas.fontSize)).foregroundStyle(Paint.red.swiftUI)
    }

    @available(macOS 13, *)
    @Test(arguments: FrameAlignmentCase.all)
    func a1AChildInAnExactFrame(_ alignment: FrameAlignmentCase) throws {
      let ours = try remotePicture {
        child.frame(width: 100, height: 60, alignment: alignment.remote)
          .background(Paint.blue.remote)
      }
      let expected = try swiftUIPicture {
        swiftUIChild.frame(width: 100, height: 60, alignment: alignment.swiftUI)
          .background(Paint.blue.swiftUI)
      }

      expectSameBoxes(ours, expected, [.red, .blue])
    }

    @available(macOS 13, *)
    @Test(arguments: [FrameAlignmentCase.leading, .center, .trailing])
    func a2TextAcrossTheWholeWidth(_ alignment: FrameAlignmentCase) throws {
      let ours = try remotePicture {
        word("Hi").frame(maxWidth: .infinity, alignment: alignment.remote)
          .background(Paint.blue.remote)
      }
      let expected = try swiftUIPicture {
        swiftUIWord("Hi").frame(maxWidth: .infinity, alignment: alignment.swiftUI)
          .background(Paint.blue.swiftUI)
      }

      expectSameBoxes(ours, expected, [.red, .blue], within: FrameCanvas.textTolerance)
    }

    @available(macOS 13, *)
    @Test func a3TextInTheWholeDocumentsCorner() throws {
      let ours = try remotePicture {
        word("Hi")
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
          .background(Paint.blue.remote)
      }
      let expected = try swiftUIPicture {
        swiftUIWord("Hi")
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
          .background(Paint.blue.swiftUI)
      }

      expectSameBoxes(ours, expected, [.red, .blue], within: FrameCanvas.textTolerance)
    }

    @available(macOS 13, *)
    @Test func a4AFrameWithNoSizeChangesNothing() throws {
      let ours = try remotePicture {
        child.frame(alignment: .trailing).background(Paint.blue.remote)
      }
      let expected = try swiftUIPicture {
        swiftUIChild.frame(alignment: .trailing).background(Paint.blue.swiftUI)
      }

      expectSameBoxes(ours, expected, [.red, .blue])
    }

    @available(macOS 13, *)
    @Test func a5TextWrapsInTheFramesWidth() throws {
      let ours = try remotePicture {
        word("aaa bbb ccc ddd").frame(width: 60, alignment: .leading)
          .background(Paint.blue.remote)
      }
      let expected = try swiftUIPicture {
        swiftUIWord("aaa bbb ccc ddd").frame(width: 60, alignment: .leading)
          .background(Paint.blue.swiftUI)
      }

      #expect(ours.bands(of: .red) == expected.bands(of: .red))
      #expect(ours.bounds(of: .blue)?.width == expected.bounds(of: .blue)?.width)
    }

    // SwiftUI has no fraction: half of the 200-point document is a 100-point cap. K4 is AndroidX's.
    @available(macOS 13, *)
    @Test func a6TextWrapsInHalfTheWidth() throws {
      let long = "aaa bbb ccc ddd eee fff"
      let ours = try remotePicture {
        word(long).frame(maxWidth: .fraction(0.5), alignment: .leading)
          .background(Paint.blue.remote)
      }
      let expected = try swiftUIPicture {
        swiftUIWord(long).frame(maxWidth: 100, alignment: .leading)
          .background(Paint.blue.swiftUI)
      }

      #expect(ours.bands(of: .red) == expected.bands(of: .red))
      #expect(ours.bounds(of: .blue)?.width == expected.bounds(of: .blue)?.width)
    }

    @available(macOS 13, *)
    @Test func b1AColumnAcrossTheWholeWidth() throws {
      let ours = try remotePicture {
        RemoteVStack(spacing: 0) {
          child
          green(width: 60, height: 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      let expected = try swiftUIPicture {
        VStack(spacing: 0) {
          swiftUIChild
          swiftUIGreen(width: 60, height: 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }

      expectSameBoxes(ours, expected, [.red, .green])
    }

    @available(macOS 13, *)
    @Test func b2ARowAcrossTheWholeWidth() throws {
      let ours = try remotePicture {
        RemoteHStack {
          child
          green(width: 60, height: 10)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
      }
      let expected = try swiftUIPicture {
        HStack(spacing: 0) {
          swiftUIChild
          swiftUIGreen(width: 60, height: 10)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
      }

      expectSameBoxes(ours, expected, [.red, .green])
    }

    @available(macOS 13, *)
    @Test func b3ARowOverTheWholeHeight() throws {
      let ours = try remotePicture {
        RemoteHStack {
          child
          green(width: 60, height: 10)
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
        .background(Paint.blue.remote)
      }
      let expected = try swiftUIPicture {
        HStack(spacing: 0) {
          swiftUIChild
          swiftUIGreen(width: 60, height: 10)
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
        .background(Paint.blue.swiftUI)
      }

      expectSameBoxes(ours, expected, [.red, .green, .blue])
    }

    @available(macOS 13, *)
    @Test func c1AColorFillsTheFreeAxis() throws {
      let ours = try remotePicture { Paint.red.remote.frame(width: 50, alignment: .leading) }
      let expected = try swiftUIPicture {
        Paint.red.swiftUI.frame(width: 50, alignment: .leading)
      }

      expectSameBoxes(ours, expected, [.red])
    }

    @available(macOS 13, *)
    @Test func c2AColorKeepsItsOwnFrameInsideAnother() throws {
      let ours = try remotePicture {
        Paint.red.remote.frame(height: 20).frame(width: 50, height: 60, alignment: .bottom)
      }
      let expected = try swiftUIPicture {
        Paint.red.swiftUI.frame(height: 20).frame(width: 50, height: 60, alignment: .bottom)
      }

      expectSameBoxes(ours, expected, [.red])
    }

    @available(macOS 13, *)
    @Test func c3AFramedImageIsAligned() throws {
      let image = try Self.redImage()
      let ours = try remotePicture {
        image.remote.frame(width: 40, height: 20)
          .frame(width: 100, height: 60, alignment: .trailing)
      }
      let expected = try swiftUIPicture {
        image.swiftUI.resizable().frame(width: 40, height: 20)
          .frame(width: 100, height: 60, alignment: .trailing)
      }

      expectSameBoxes(ours, expected, [.red])
    }

    @Test func c4AnImageDirectlyInAFrameIgnoresTheAlignment() throws {
      let image = try Self.redImage()

      let ours = try remotePicture {
        image.remote.frame(width: 60, height: 60, alignment: .topLeading)
      }
      let expected = try remotePicture { image.remote.frame(width: 60, height: 60) }

      expectSameBoxes(ours, expected, [.red])
    }

    @available(macOS 13, *)
    @Test func c4AnImageWithAFreeHeightIsAlignedAcrossTheWholeWidth() throws {
      let image = try Self.redImage()
      let ours = try remotePicture {
        image.remote.frame(maxWidth: .infinity, alignment: .trailing)
      }
      let expected = try swiftUIPicture {
        image.swiftUI.frame(maxWidth: .infinity, alignment: .trailing)
      }

      expectSameBoxes(ours, expected, [.red])
    }

    @available(macOS 13, *)
    @Test func c4AnImageWithAFreeHeightIsAlignedInAnExactWidth() throws {
      let image = try Self.redImage()
      let ours = try remotePicture {
        image.remote.frame(width: 60, alignment: .leading)  // lint-ok: matrix width
      }
      let expected = try swiftUIPicture {
        image.swiftUI.frame(width: 60, alignment: .leading)  // lint-ok: matrix width
      }

      expectSameBoxes(ours, expected, [.red])
    }

    /// The frames a spacer can have, inner first.
    enum SpacerFrames: CaseIterable { case alignedOutside, alignedInside, aligned }

    @available(macOS 13, *)
    @Test(arguments: SpacerFrames.allCases)
    func c5AFramedSpacerLeavesTheRestOfItsRow(_ frames: SpacerFrames) throws {
      let ours = try remotePicture {
        RemoteHStack {
          child
          switch frames {
          case .alignedOutside:
            RemoteSpacer().frame(height: 10).frame(height: 20, alignment: .top)
          case .alignedInside:
            RemoteSpacer().frame(height: 10, alignment: .top).frame(height: 20)
          case .aligned: RemoteSpacer().frame(height: 20, alignment: .top)
          }
          green(width: 20, height: 20)  // lint-ok: matrix sibling
        }
      }
      let expected = try swiftUIPicture {
        HStack(spacing: 0) {
          swiftUIChild
          switch frames {
          case .alignedOutside: Spacer().frame(height: 10).frame(height: 20, alignment: .top)
          case .alignedInside: Spacer().frame(height: 10, alignment: .top).frame(height: 20)
          case .aligned: Spacer().frame(height: 20, alignment: .top)
          }
          swiftUIGreen(width: 20, height: 20)  // lint-ok: matrix sibling
        }
      }

      expectSameBoxes(ours, expected, [.red, .green])
    }

    @available(macOS 13, *)
    @Test(arguments: SpacerFrames.allCases)
    func c5AFramedSpacerLeavesTheRestOfItsColumn(_ frames: SpacerFrames) throws {
      let ours = try remotePicture {
        RemoteVStack(alignment: .leading, spacing: 0) {
          child
          switch frames {
          case .alignedOutside:
            RemoteSpacer().frame(width: 10).frame(width: 30, alignment: .leading)
          case .alignedInside:
            RemoteSpacer().frame(width: 10, alignment: .leading).frame(width: 30)
          case .aligned: RemoteSpacer().frame(width: 30, alignment: .leading)
          }
          green(width: 20, height: 20)  // lint-ok: matrix sibling
        }
      }
      let expected = try swiftUIPicture {
        VStack(alignment: .leading, spacing: 0) {
          swiftUIChild
          switch frames {
          case .alignedOutside: Spacer().frame(width: 10).frame(width: 30, alignment: .leading)
          case .alignedInside: Spacer().frame(width: 10, alignment: .leading).frame(width: 30)
          case .aligned: Spacer().frame(width: 30, alignment: .leading)
          }
          swiftUIGreen(width: 20, height: 20)  // lint-ok: matrix sibling
        }
      }

      expectSameBoxes(ours, expected, [.red, .green])
    }

    @available(macOS 13, *)
    @Test func c5AFramedSpacerKeepsToItsRow() throws {
      let ours = try remotePicture {
        RemoteHStack {
          child
          RemoteSpacer().frame(width: 30, alignment: .leading)
          green(width: 20, height: 20)
        }
        .background(Paint.blue.remote)
      }
      let expected = try swiftUIPicture {
        HStack(spacing: 0) {
          swiftUIChild
          Spacer().frame(width: 30, alignment: .leading)
          swiftUIGreen(width: 20, height: 20)
        }
        .background(Paint.blue.swiftUI)
      }

      expectSameBoxes(ours, expected, [.red, .green, .blue])
    }

    @available(macOS 13, *)
    @Test func c6ACanvasFillsTheFrame() throws {
      let ours = try remotePicture {
        RemoteCanvas { context, size in
          context.fill(
            .rect(RemoteRect(x: 0, y: 0, width: size.width, height: size.height)),
            with: Paint.red.remote)
        }
        .frame(width: 50, height: 50, alignment: .trailing)
      }
      let expected = try swiftUIPicture {
        Canvas { context, size in
          context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Paint.red.swiftUI))
        }
        .frame(width: 50, height: 50, alignment: .trailing)
      }

      expectSameBoxes(ours, expected, [.red])
    }

    @available(macOS 13, *)
    @Test func d1PaddingInsideTheFrameIsAlignedWithTheText() throws {
      let ours = try remotePicture {
        word("Hi").padding(10).frame(width: 100, height: 60, alignment: .bottomTrailing)
      }
      let expected = try swiftUIPicture {
        swiftUIWord("Hi").padding(10).frame(width: 100, height: 60, alignment: .bottomTrailing)
      }

      expectSameBoxes(ours, expected, [.red], within: FrameCanvas.textTolerance)
    }

    @available(macOS 13, *)
    @Test func d2AnAlignedFrameInsideAnother() throws {
      let ours = try remotePicture {
        child.frame(width: 60, height: 40, alignment: .topLeading)
          .background(Paint.green.remote)
          .frame(width: 100, height: 60, alignment: .bottomTrailing)
          .background(Paint.blue.remote)
      }
      let expected = try swiftUIPicture {
        swiftUIChild.frame(width: 60, height: 40, alignment: .topLeading)
          .background(Paint.green.swiftUI)
          .frame(width: 100, height: 60, alignment: .bottomTrailing)
          .background(Paint.blue.swiftUI)
      }

      expectSameBoxes(ours, expected, [.red, .green, .blue])
    }

    @available(macOS 13, *)
    @Test func d3ARoundedBackgroundInsideTheFrameHugsTheText() throws {
      let ours = try remotePicture {
        word("Hi").background(Paint.green.remote, in: .roundedRectangle(cornerRadius: 4))
          .frame(maxWidth: .infinity, alignment: .trailing)
      }
      let expected = try swiftUIPicture {
        swiftUIWord("Hi")
          .background(Paint.green.swiftUI, in: RoundedRectangle(cornerRadius: 4))
          .frame(maxWidth: .infinity, alignment: .trailing)
      }

      expectSameBoxes(ours, expected, [.green, .red], within: FrameCanvas.textTolerance)
    }

    @available(macOS 13, *)
    @Test func d4ARoundedBackgroundOutsideTheFrameCoversIt() throws {
      let ours = try remotePicture {
        word("Hi").frame(width: 100, height: 60, alignment: .trailing)
          .background(Paint.green.remote, in: .roundedRectangle(cornerRadius: 4))
      }
      let expected = try swiftUIPicture {
        swiftUIWord("Hi").frame(width: 100, height: 60, alignment: .trailing)
          .background(Paint.green.swiftUI, in: RoundedRectangle(cornerRadius: 4))
      }

      expectSameBoxes(ours, expected, [.green, .red], within: FrameCanvas.textTolerance)
    }

    @available(macOS 13, *)
    @Test func d5APlainFrameOutsideKeepsTheInnerFramesWidth() throws {
      let ours = try remotePicture {
        child.frame(width: 60, alignment: .trailing)
          .background(Paint.green.remote)
          .frame(maxWidth: .infinity)
      }
      let expected = try swiftUIPicture {
        swiftUIChild.frame(width: 60, alignment: .trailing)
          .background(Paint.green.swiftUI)
          .frame(maxWidth: .infinity)
      }

      expectSameBoxes(ours, expected, [.red, .green])
    }

    @available(macOS 13, *)
    @Test func d6APlainFrameOutsideCentersTheAlignedFrame() throws {
      let ours = try remotePicture {
        child.frame(width: 60, height: 40, alignment: .topLeading)
          .background(Paint.green.remote)
          .frame(width: 100, height: 60)
          .background(Paint.blue.remote)
      }
      let expected = try swiftUIPicture {
        swiftUIChild.frame(width: 60, height: 40, alignment: .topLeading)
          .background(Paint.green.swiftUI)
          .frame(width: 100, height: 60)
          .background(Paint.blue.swiftUI)
      }

      expectSameBoxes(ours, expected, [.red, .green, .blue])
    }

    @available(macOS 13, *)
    @Test func e1EachViewOfAForEachHasItsOwnFrame() throws {
      let heights = [20.0, 30]
      let ours = try remotePicture {
        RemoteVStack(spacing: 0) {
          RemoteForEach(heights) { height in
            Paint.red.remote.frame(width: 40, height: RemoteFloat(height))
          }
          .frame(width: 100, alignment: .trailing)
          .background(Paint.blue.remote)
        }
      }
      let expected = try swiftUIPicture {
        VStack(spacing: 0) {
          ForEach(heights, id: \.self) { height in
            Paint.red.swiftUI.frame(width: 40, height: height)
          }
          .frame(width: 100, alignment: .trailing)
          .background(Paint.blue.swiftUI)
        }
      }

      expectSameBoxes(ours, expected, [.red, .blue])
    }

    @available(macOS 13, *)
    @Test func e2AFrameKeepsTheRowsSpacing() throws {
      let ours = try remotePicture {
        RemoteHStack(spacing: 10) {
          child
          green(width: 20, height: 20).frame(width: 60, alignment: .trailing).background(
            Paint.blue.remote)
        }
      }
      let expected = try swiftUIPicture {
        HStack(spacing: 10) {
          swiftUIChild
          swiftUIGreen(width: 20, height: 20).frame(width: 60, alignment: .trailing)
            .background(Paint.blue.swiftUI)
        }
      }

      expectSameBoxes(ours, expected, [.red, .green, .blue])
    }

    // A weighted neighbour is SwiftUI's flexible colour; in a box, as a colour paints the row's gap.
    @available(macOS 13, *)
    @Test func e2TwoAlignedFramesKeepTheSpacingBesideAWeightedNeighbour() throws {
      let ours = try remotePicture {
        RemoteHStack(spacing: 10) {
          green(width: 20, height: 20).frame(width: 60, alignment: .trailing)  // lint-ok: matrix frame
            .background(Paint.blue.remote)
          RemoteZStack { Paint.red.remote.frame(height: 20) }.flexWeight(1)
          green(width: 20, height: 20).frame(width: 40, alignment: .leading)  // lint-ok: matrix sibling
        }
      }
      let expected = try swiftUIPicture {
        HStack(spacing: 10) {
          swiftUIGreen(width: 20, height: 20).frame(width: 60, alignment: .trailing)  // lint-ok: matrix frame
            .background(Paint.blue.swiftUI)
          Paint.red.swiftUI.frame(height: 20)
          swiftUIGreen(width: 20, height: 20).frame(width: 40, alignment: .leading)  // lint-ok: matrix sibling
        }
      }

      expectSameBoxes(ours, expected, [.red, .green, .blue])
    }

    /// C in a box of its own: a frame on a colour alone has no background around it.
    private var boxedChild: some RemoteView { RemoteZStack { child } }

    // SwiftUI has no flex weight: the share is the same frame's without `alignment:`.
    @Test func e3AFlexibleFrameInARowKeepsItsShare() throws {
      let ours = try remotePicture {
        RemoteHStack {
          boxedChild.frame(height: 40, alignment: .bottomTrailing)
            .background(Paint.blue.remote).flexWeight(1)
          green(width: 20, height: 20).flexWeight(1)
        }
      }
      let unaligned = try remotePicture {
        RemoteHStack {
          boxedChild.frame(height: 40).background(Paint.blue.remote).flexWeight(1)
          green(width: 20, height: 20).flexWeight(1)
        }
      }

      try expectChildAtBottomTrailing(ours, shareOf: unaligned)
    }

    @Test func e3AFlexibleFrameInAColumnKeepsItsShare() throws {
      let ours = try remotePicture {
        RemoteVStack(spacing: 0) {
          boxedChild.frame(width: 100, alignment: .bottomTrailing)
            .background(Paint.blue.remote).flexWeight(1)
          green(width: 20, height: 20).flexWeight(1)
        }
      }
      let unaligned = try remotePicture {
        RemoteVStack(spacing: 0) {
          boxedChild.frame(width: 100).background(Paint.blue.remote).flexWeight(1)
          green(width: 20, height: 20).flexWeight(1)
        }
      }

      try expectChildAtBottomTrailing(ours, shareOf: unaligned)
    }

    private func expectChildAtBottomTrailing(
      _ ours: ScenePicture, shareOf unaligned: ScenePicture,
      sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
      expectSameBoxes(ours, unaligned, [.blue, .green], sourceLocation: sourceLocation)
      let share = try #require(unaligned.bounds(of: .blue), sourceLocation: sourceLocation)
      let expected = CGRect(
        x: share.maxX - Self.childWidth, y: share.maxY - Self.childHeight,
        width: Self.childWidth, height: Self.childHeight)
      let box = ours.bounds(of: .red)
      #expect(
        isSame(box, expected, within: FrameCanvas.boxTolerance),
        "ours \(describe(box)), expected \(describe(expected))", sourceLocation: sourceLocation)
    }

    /// C's box at the bottom trailing of the matrix's 100x60 frame.
    private var childAtBottomTrailing: CGRect {
      CGRect(
        x: Self.frameWidth - Self.childWidth, y: Self.frameHeight - Self.childHeight,
        width: Self.childWidth, height: Self.childHeight)
    }

    private func expectBox(
      of paint: Paint, in picture: ScenePicture, _ expected: CGRect,
      sourceLocation: SourceLocation = #_sourceLocation
    ) {
      let box = picture.bounds(of: paint)
      #expect(
        isSame(box, expected, within: FrameCanvas.boxTolerance),
        "ours \(describe(box)), expected \(describe(expected))", sourceLocation: sourceLocation)
    }

    @Test func e4ASwitchAsContentIsAligned() throws {
      let isOn = RemoteVariable("isOn", default: true)

      let ours = try remotePicture {
        RemoteSwitch(isOn) { _ in child }
          .frame(width: 100, height: 60, alignment: .bottomTrailing)
      }

      expectBox(of: .red, in: ours, childAtBottomTrailing)
    }

    @Test func e4ACustomViewAsContentIsAligned() throws {
      struct FramedChild: RemoteView {
        var body: some RemoteView { Paint.red.remote.frame(width: 40, height: 20) }
      }

      let ours = try remotePicture {
        FramedChild().frame(width: 100, height: 60, alignment: .bottomTrailing)
      }

      expectBox(of: .red, in: ours, childAtBottomTrailing)
    }

    // The scroll view has its own frame: the matrix does not say where one that fills goes.
    @Test func e4AScrollViewAsContentIsAligned() throws {
      let ours = try remotePicture {
        RemoteScrollView { child }.frame(width: 40, height: 20)
          .frame(width: 100, height: 60, alignment: .bottomTrailing)
      }

      expectBox(of: .red, in: ours, childAtBottomTrailing)
    }

    // The button's own size and padding are read from the unframed button.
    @Test func e4AButtonAsContentIsAligned() throws {
      func button() -> some RemoteView {
        RemoteButton(action: .host(id: 1)) { child }
      }
      let inARow = try remotePicture {
        RemoteHStack {
          button()
          green(width: 10, height: 10)
        }
      }
      let inAColumn = try remotePicture {
        RemoteVStack(alignment: .leading, spacing: 0) {
          button()
          green(width: 10, height: 10)
        }
      }
      let width = try #require(inARow.bounds(of: .green)).minX
      let height = try #require(inAColumn.bounds(of: .green)).minY
      let unframed = try #require(inARow.bounds(of: .red))
      let topInButton = try #require(inAColumn.bounds(of: .red)).minY

      let ours = try remotePicture {
        button().frame(width: 100, height: 60, alignment: .bottomTrailing)
      }

      expectBox(
        of: .red, in: ours,
        CGRect(
          x: unframed.minX + Self.frameWidth - width,
          y: topInButton + Self.frameHeight - height,
          width: unframed.width, height: unframed.height))
    }

    @available(macOS 13, *)
    @Test func f1TheChildFollowsAWidthThatChanges() throws {
      let narrow = 100.0
      let wide = 150.0
      let width = RemoteVariable("width", default: narrow)
      let player = try LivePlayer {
        RemoteVStack(alignment: .leading, spacing: 0) {
          child.frame(width: RemoteFloat(width), alignment: .trailing)
            .background(Paint.blue.remote)
          RemoteButton("widen", action: .set(width, to: wide))
          RemoteButton("narrow", action: .set(width, to: narrow))
        }
      }
      defer { player.close() }
      func expectChildAtTheEdge(
        of frameWidth: Double, sourceLocation: SourceLocation = #_sourceLocation
      ) throws {
        let expected = try swiftUIPicture {
          swiftUIChild.frame(width: frameWidth, alignment: .trailing)
            .background(Paint.blue.swiftUI)
        }
        expectSameBoxes(
          try player.picture(), expected, [.red, .blue], sourceLocation: sourceLocation)
      }

      try expectChildAtTheEdge(of: narrow)
      try player.press("widen")
      try expectChildAtTheEdge(of: wide)
      try player.press("narrow")
      try expectChildAtTheEdge(of: narrow)
    }

    @available(macOS 13, *)
    @Test func f2HiddenBeforeTheFrameKeepsTheBackground() throws {
      let ours = try remotePicture {
        child.hidden().frame(width: 100, height: 60, alignment: .trailing)
          .background(Paint.blue.remote)
      }
      let expected = try swiftUIPicture {
        swiftUIChild.hidden().frame(width: 100, height: 60, alignment: .trailing)
          .background(Paint.blue.swiftUI)
      }

      expectSameBoxes(ours, expected, [.red, .blue])
    }

    @available(macOS 13, *)
    @Test func f2HiddenAfterTheFrameShowsNothingAndKeepsTheSpace() throws {
      let ours = try remotePicture {
        RemoteVStack(spacing: 0) {
          child.frame(width: 100, height: 60, alignment: .trailing)
            .background(Paint.blue.remote).hidden()
          green(width: 20, height: 20)
        }
      }
      let expected = try swiftUIPicture {
        VStack(spacing: 0) {
          swiftUIChild.frame(width: 100, height: 60, alignment: .trailing)
            .background(Paint.blue.swiftUI).hidden()
          swiftUIGreen(width: 20, height: 20)
        }
      }

      expectSameBoxes(ours, expected, [.red, .blue, .green])
    }

    /// A point of the matrix's frame that C does not cover, in points.
    private static let emptyPartOfTheFrame = CGPoint(x: 10, y: 30)

    @Test func f3ATapAfterTheFrameRunsOnItsEmptyPart() throws {
      let receivers = try tapReceivers(at: Self.emptyPartOfTheFrame) {
        child.frame(width: 100, height: 60, alignment: .trailing)
          .background(Paint.blue.remote)
          .onTapGesture(.host(id: 1))
      }

      #expect(receivers > 0)
    }

    // F4 is in `RemoteFrameAlignmentTests`: it needs no rendering.

    @available(macOS 13, *)
    @Test func f5AGoneViewLeavesNoFrame() throws {
      let shown = false
      let ours = try remotePicture {
        RemoteVStack(spacing: 0) {
          child.visible(if: RemoteBool(shown))
            .frame(width: 100, height: 60, alignment: .trailing)
            .background(Paint.blue.remote)
          green(width: 20, height: 20)
        }
      }
      let expected = try swiftUIPicture {
        VStack(spacing: 0) {
          if shown {
            swiftUIChild.frame(width: 100, height: 60, alignment: .trailing)
              .background(Paint.blue.swiftUI)
          }
          swiftUIGreen(width: 20, height: 20)
        }
      }

      expectSameBoxes(ours, expected, [.red, .blue, .green])
    }

    /// The ways other than a condition to remove a view.
    enum Removal: CaseIterable { case value, variable }

    @available(macOS 13, *)
    @Test(arguments: Removal.allCases)
    func f5AViewRemovedByItsVisibilityLeavesNoFrame(_ removal: Removal) throws {
      @RemoteViewBuilder func removed() -> some RemoteView {
        switch removal {
        case .value: child.visibility(.gone)
        case .variable: child.visibility(RemoteVariable("visibility", default: .gone))
        }
      }
      let ours = try remotePicture {
        RemoteVStack(spacing: 0) {
          removed().frame(width: 100, height: 60, alignment: .trailing)  // lint-ok: matrix frame
            .background(Paint.blue.remote)
          green(width: 20, height: 20)  // lint-ok: matrix sibling
        }
      }
      let expected = try swiftUIPicture {
        VStack(spacing: 0) { swiftUIGreen(width: 20, height: 20) }  // lint-ok: matrix sibling
      }

      expectSameBoxes(ours, expected, [.red, .blue, .green])
    }

    // AndroidX plays a value that is no visibility as gone
    // (`ComponentVisibilityOperation.java:133-142` at 4cd983e99fe1).
    @available(macOS 13, *)
    @Test(arguments: [-1, 0, 1, 2, 5])
    func f5TheFrameIsThereOnlyWhileItsViewIsShownOrHidden(value: Int) throws {
      let visibility = RemoteVariable("visibility", default: RemoteVisibility.visible)
      let ours = try remotePicture(namedValues: [visibility.name: .integer(value)]) {
        RemoteVStack(spacing: 0) {
          child.visibility(visibility)
            .frame(width: 100, height: 60, alignment: .trailing)  // lint-ok: matrix frame
            .background(Paint.blue.remote)
          green(width: 20, height: 20)  // lint-ok: matrix sibling
        }
      }
      let isShown = value == Int(ComponentVisibility.visible)
      let isHidden = value == Int(ComponentVisibility.invisible)
      let expected = try swiftUIPicture {
        VStack(spacing: 0) {
          if isShown || isHidden {
            swiftUIChild.opacity(isHidden ? 0 : 1)
              .frame(width: 100, height: 60, alignment: .trailing)  // lint-ok: matrix frame
              .background(Paint.blue.swiftUI)
          }
          swiftUIGreen(width: 20, height: 20)  // lint-ok: matrix sibling
        }
      }

      expectSameBoxes(ours, expected, [.red, .blue, .green])
    }

    @available(macOS 13, *)
    @Test func f6AZIndexInsideTheFramePutsItOnTop() throws {
      let ours = try remotePicture {
        RemoteZStack(alignment: .topLeading) {
          child.zIndex(1).frame(width: 100, height: 60, alignment: .topLeading)
          green(width: 30, height: 40)
        }
      }
      let expected = try swiftUIPicture {
        ZStack(alignment: .topLeading) {
          swiftUIChild.zIndex(1).frame(width: 100, height: 60, alignment: .topLeading)
          swiftUIGreen(width: 30, height: 40)
        }
      }

      // K6: the AppKit player does not apply `zIndex`, with or without a frame.
      expectBox(of: .red, in: ours, CGRect(x: 30, y: 0, width: 10, height: 20))
      expectBox(of: .green, in: ours, CGRect(x: 0, y: 0, width: 30, height: 40))
      withKnownIssue {
        expectSameBoxes(ours, expected, [.red, .green])
      }
    }

    @Test func f7ALabelAfterTheFrameIsOnOneElement() throws {
      let document = remoteDocument {
        child.frame(width: 100, height: 60, alignment: .trailing).accessibilityLabel("Framed")
      }
      let session = try NativeSwiftDocumentSession.open(data: document.encodedData())
      func labels(_ node: NativeSwiftNodeSnapshot) -> [String] {
        (node.accessibility?.contentDescription.map { [$0] } ?? [])
          + node.children.flatMap(labels)
      }

      let found = labels(try session.snapshot().root)

      #expect(found == ["Framed"])
    }

    /// The player's elements for `view` in the matrix's frame, with `alignment:` and without,
    /// with `modifiers` applied outside the frame.
    private func elements<Content: RemoteView, Modified: RemoteView>(
      of view: Content,
      _ modifiers: (RemoteModifiedContent<Content>) -> Modified
    ) throws -> (aligned: [LivePlayer.Element], unaligned: [LivePlayer.Element]) {
      func pressed(_ framed: RemoteModifiedContent<Content>) throws -> [LivePlayer.Element] {
        let player = try LivePlayer { modifiers(framed) }
        defer { player.close() }
        return player.pressedElements()
      }
      return (
        try pressed(view.frame(width: 100, alignment: .trailing)),
        try pressed(view.frame(width: 100))
      )
    }

    private var deleteButton: RemoteButton<RemoteText> {
      RemoteButton("Delete", action: .host(id: 1))
    }

    private func actingButton(_ label: String) -> LivePlayer.Element {
      LivePlayer.Element(role: NSAccessibility.Role.button.rawValue, label: label, acts: true)
    }

    // The player reads a merged button's text after its label, with or without a frame.
    @Test func f7ALabelAfterAFramedButtonNamesTheButton() throws {
      let found = try elements(of: deleteButton) { $0.accessibilityLabel("Remove") }

      #expect(found.unaligned == [actingButton("Remove, Delete")])
      #expect(found.aligned == found.unaligned)
    }

    @Test func f7AValueAndARoleAfterAFramedButtonAreTheButtons() throws {
      let found = try elements(of: deleteButton) {
        $0.accessibilityValue("off").accessibilityRole(.toggle)
      }

      #expect(found.unaligned.map(\.acts) == [true])
      #expect(found.aligned == found.unaligned)
    }

    @Test func f7AFramedButtonWithIgnoredChildrenStillActs() throws {
      let found = try elements(of: deleteButton) { $0.accessibilityElement(children: .ignore) }

      #expect(found.unaligned.map(\.acts) == [true])
      #expect(found.aligned == found.unaligned)
    }

    // The box acts and hides the text, so its label is read alone, as SwiftUI reads it.
    @Test func f7ATapAndALabelAfterAFrameAreOneElementThatActs() throws {
      let found = try elements(of: RemoteText("Delete")) {
        $0.onTapGesture(.host(id: 1)).accessibilityLabel("Remove")
      }

      #expect(found.unaligned.map(\.acts) == [true])
      #expect(found.aligned == [actingButton("Remove")])
    }

    @Test func f8ATapBeforeTheFrameDoesNotRunOnItsEmptyPart() throws {
      func content() -> some RemoteView {
        child.onTapGesture(.host(id: 1)).frame(width: 100, height: 60, alignment: .trailing)
          .background(Paint.blue.remote)
      }
      let pointOnTheChild = CGPoint(x: 80, y: 30)
      #expect(try tapReceivers(at: pointOnTheChild, content) > 0)

      let receivers = try tapReceivers(at: Self.emptyPartOfTheFrame, content)

      #expect(receivers == 0)
    }

    /// The click recognizers that attempt a press at `point`, as `NativeNestedClickTests` asks
    /// them: a window that is not on screen recognizes no gestures.
    private func tapReceivers(
      at point: CGPoint, @RemoteViewBuilder _ content: () -> some RemoteView
    ) throws -> Int {
      let live = try LivePlayer(content)
      defer { live.close() }
      let player = live.view
      let window = live.window
      let inPlayer = CGPoint(
        x: point.x * FrameCanvas.pixelsPerPoint, y: point.y * FrameCanvas.pixelsPerPoint)
      let press = try #require(
        NSEvent.mouseEvent(
          with: .leftMouseDown, location: player.convert(inPlayer, to: nil), modifierFlags: [],
          timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1,
          clickCount: 1, pressure: 1))
      let hit = try #require(player.hitTest(player.convert(inPlayer, to: player.superview)))
      return sequence(first: hit, next: \.superview).prefix { $0 !== player }
        .flatMap { view in
          view.gestureRecognizers.filter { recognizer in
            recognizer is NSClickGestureRecognizer
              && recognizer.delegate?.gestureRecognizer?(
                recognizer, shouldAttemptToRecognizeWith: press) ?? true
          }
        }
        .count
    }

    // K1: the player shrinks a child larger than its frame, SwiftUI lets it spill out.
    @available(macOS 13, *)
    @Test func k1AChildLargerThanItsFrame() throws {
      let ours = try remotePicture {
        RemoteZStack { child }.frame(width: 20, height: 10, alignment: .center).padding(40)
      }
      let expected = try swiftUIPicture {
        swiftUIChild.frame(width: 20, height: 10, alignment: .center).padding(40)
      }

      expectBox(of: .red, in: ours, CGRect(x: 40, y: 40, width: 20, height: 10))
      withKnownIssue {
        expectSameBoxes(ours, expected, [.red])
      }
    }

    // K2: an image is written with a scale type and no alignment.
    @available(macOS 13, *)
    @Test func k2ALetterboxedImage() throws {
      let image = try Self.redImage()
      let ours = try remotePicture {
        image.remote.scaledToFit().frame(width: 60, height: 60, alignment: .topLeading)
      }
      let expected = try swiftUIPicture {
        image.swiftUI.resizable().scaledToFit().frame(width: 60, height: 60, alignment: .topLeading)
      }

      expectBox(of: .red, in: ours, CGRect(x: 0, y: 15, width: 60, height: 30))
      withKnownIssue {
        expectSameBoxes(ours, expected, [.red])
      }
    }

    /// A red 40x20 pixel image in both libraries.
    private static func redImage() throws -> (remote: RemoteImage, swiftUI: SwiftUI.Image) {
      let width = Int(childWidth)
      let height = Int(childHeight)
      let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
      let context = try #require(
        CGContext(
          data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
          space: space,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
      context.fill(CGRect(x: 0, y: 0, width: width, height: height))
      let bitmap = try #require(context.makeImage())
      let png = try #require(
        NSBitmapImageRep(cgImage: bitmap).representation(using: .png, properties: [:]))
      return (
        RemoteImage(png: [UInt8](png), pixelWidth: width, pixelHeight: height),
        SwiftUI.Image(decorative: bitmap, scale: FrameCanvas.pixelsPerPoint)
      )
    }
  }
#endif
