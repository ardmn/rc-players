#if canImport(SwiftUI) && (os(iOS) || os(macOS))
  import Foundation
  import ImageIO
  import RcCreation
  @testable import RcNativePlayerUIKit
  import SwiftUI
  import Testing

  extension ParityStack: CustomTestStringConvertible {
    var testDescription: String { description }
  }

  /// The stack-spacing input matrix (R43): every case is described once, rendered by SwiftUI as
  /// the reference and by this platform's native player from the bytes RcCreation writes for it.
  @MainActor
  @Suite struct StackSpacingParityTests {
    private static let edgeTolerance = SwiftUILayoutParityTests.edgeTolerancePoints
    private static let coverageTolerance = SwiftUILayoutParityTests.coverageTolerance

    // MARK: Geometry matrix

    @available(iOS 16, macOS 13, *)
    @Test(arguments: StackSpacingMatrix.pairsBetweenSquares)
    func aPairBetweenSquaresSitsWhereSwiftUIPutsIt(_ stack: ParityStack) async throws {
      try await expectNativeMatchesSwiftUI(stack)
    }

    @available(iOS 16, macOS 13, *)
    @Test(arguments: StackSpacingMatrix.pairsBesideFlexibleMembers)
    func aPairBesideFlexibleMembersSitsWhereSwiftUIPutsIt(_ stack: ParityStack) async throws {
      try await expectNativeMatchesSwiftUI(stack)
    }

    @available(iOS 16, macOS 13, *)
    @Test(arguments: StackSpacingMatrix.pairsSpacedBetween)
    func aSpaceBetweenStackSharesTheRoomOverSwiftUIsGaps(_ stack: ParityStack) async throws {
      try await expectNativeMatchesSwiftUI(stack)
    }

    @available(iOS 16, macOS 13, *)
    @Test(arguments: RandomStackTrees.stacks)
    func aRandomNestedStackLaysOutAsSwiftUI(_ stack: ParityStack) async throws {
      try await expectNativeMatchesSwiftUI(stack)
    }

    // MARK: Conditionals

    @available(iOS 16, macOS 13, *)
    @Test(arguments: ConditionalMatrix.stacks)
    func aConditionalMemberSpacesAsSwiftUIsIf(_ stack: ParityStack) async throws {
      try await expectNativeMatchesSwiftUI(stack)
    }

    /// The probe fixture of the redesign: SwiftUI leaves one standard gap where an `if false`
    /// sits between two squares.
    @available(iOS 16, macOS 13, *)
    @Test func aHiddenMiddleMemberLeavesOneGap() async throws {
      let stack = ParityStack(
        axis: .vertical, spacing: nil, members: ConditionalShape.middle.members(shown: false))

      try await expectNativeMatchesSwiftUI(stack)
    }

    @available(iOS 16, macOS 13, *)
    @Test func aHiddenFirstMemberLeavesNoGapBeforeTheNext() async throws {
      let stack = ParityStack(
        axis: .vertical, spacing: nil, members: ConditionalShape.first.members(shown: false))

      try await expectNativeMatchesSwiftUI(stack)
    }

    #if os(macOS)
      /// A tap toggles a play-time `RemoteIf`; after each tap the stack must space as SwiftUI's
      /// `if` does for the Bool it now holds.
      @available(macOS 13, *)
      @Test(arguments: [0, 1, 2])
      func aToggledConditionalSpacesAsSwiftUIsIf(taps: Int) throws {
        let condition = ConditionalShape.middle
        let initiallyShown = true
        let shownAfterTaps = taps.isMultiple(of: 2) == initiallyShown
        let reference = ParityFixture(
          stack: ParityStack(
            axis: .vertical, spacing: nil, members: condition.members(shown: shownAfterTaps)))
        let toggled = ParityStack(
          axis: .vertical, spacing: nil, members: condition.members(shown: initiallyShown))

        let rendered = try TapReplay.render(
          toggled, togglingVariable: "shown1", initiallyShown: initiallyShown, taps: taps,
          size: CGSize(width: reference.width, height: reference.height))

        let expected = ParityGeometry(
          try ParityRendering.swiftUI(reference), pointWidth: reference.width)
        let mismatch = ParityGeometry(rendered, pointWidth: reference.width).mismatch(
          from: expected, tolerance: Self.edgeTolerance, coverageTolerance: Self.coverageTolerance)
        #expect(mismatch == nil, "after \(taps) taps: \(mismatch ?? "")")
      }
    #endif

    // MARK: Text

    /// Only the gap between neighbours is compared: the renderers' text heights differ.
    @available(iOS 16, macOS 13, *)
    @Test(arguments: TextGapMatrix.stacks)
    func aTextSitsAtSwiftUIsGapFromItsNeighbour(_ stack: ParityStack) async throws {
      let fixture = ParityFixture(stack: stack)
      let colors = stack.members.flatMap(\.colors)

      let expected = Self.gaps(
        in: ParityGeometry(try ParityRendering.swiftUI(fixture), pointWidth: fixture.width),
        between: colors, along: stack.axis)
      let rendered = Self.gaps(
        in: ParityGeometry(
          try await ParityRendering.native(fixture.remote().encodedData(), fixture: fixture),
          pointWidth: fixture.width),
        between: colors, along: stack.axis)

      #expect(!expected.contains(nil))
      let differs = zip(expected, rendered).contains { expected, rendered in
        guard let expected, let rendered else { return true }
        return abs(expected - rendered) > Self.edgeTolerance
      }
      #expect(!differs, "\(stack): SwiftUI gaps \(expected), native \(rendered)")
    }

    // MARK: Named cells

    /// The redesign's decision cell: SwiftUI gives the flexible member the 100-pt column less the
    /// square, less the negative spacing.
    @available(iOS 16, macOS 13, *)
    @Test func aNegativeSpacingWidensTheFlexibleMemberAsSwiftUIDoes() async throws {
      let columnLength: CGFloat = 100
      let negativeSpacing = -4.0
      let stack = ParityStack(
        axis: .vertical, spacing: negativeSpacing,
        members: [.square(.red), .flexible(.green, weight: 1)])

      try await expectNativeMatchesSwiftUI(stack, length: columnLength)
    }

    /// SwiftUI reads each view's body once per update, however deep it is nested.
    @Test func everyBodyInStacksNestedAHundredDeepIsReadOnce() throws {
      let depth = 100
      let documentSide: CGFloat = 100
      let counter = BodyReadCounter()
      var view = AnyRemoteView(CountingLeaf(counter: counter))
      for level in 1...depth {
        view = AnyRemoteView(CountingStackLevel(level: level, content: view, counter: counter))
      }
      let document = RemoteDocument(width: documentSide, height: documentSide) { view }

      _ = try document.encodedData()

      let reads = counter.readsPerLevel
      let readsOnce = Dictionary(uniqueKeysWithValues: (0...depth).map { ($0, 1) })
      let mostReads = reads.values.max() ?? 0
      #expect(reads == readsOnce, "a body was read up to \(mostReads) times")
    }

    // MARK: The reference layouts

    /// `WeightedReferenceStack` with equal weights shares the room as SwiftUI's `HStack` does.
    @available(iOS 16, macOS 13, *)
    @Test(arguments: ParityAxis.allCases)
    func theWeightedReferenceMatchesSwiftUIsStackForEqualWeights(axis: ParityAxis) throws {
      let stack = ParityStack(
        axis: axis, spacing: nil,
        members: [.flexible(.red, weight: 1), .square(.green), .flexible(.blue, weight: 1)])
      let members = SwiftUIStackMembers(members: stack.members, axis: axis)
      let weighted = WeightedReferenceStack(axis: axis.swiftUI, spacing: nil) { members }

      let swiftUIStack = try Self.swiftUIGeometry(SwiftUIStack(stack: stack), along: axis)
      let reference = try Self.swiftUIGeometry(weighted, along: axis)

      #expect(reference == swiftUIStack)
    }

    /// `SpaceBetweenReferenceStack` at spacing 0 is SwiftUI's stack with a `Spacer(minLength: 0)`
    /// between its two members.
    @available(iOS 16, macOS 13, *)
    @Test(arguments: ParityAxis.allCases)
    func theSpaceBetweenReferenceMatchesASpacerBetweenTwoMembers(axis: ParityAxis) throws {
      let spaced = ParityStack(
        axis: axis, spacing: 0, distribution: .spaceBetween,
        members: [.square(.red), .square(.green)])
      let withSpacer = ParityStack(
        axis: axis, spacing: 0, members: [.square(.red), .spacerWithoutMinimum, .square(.green)])

      let reference = try Self.swiftUIGeometry(SwiftUIStack(stack: spaced), along: axis)
      let swiftUIStack = try Self.swiftUIGeometry(SwiftUIStack(stack: withSpacer), along: axis)

      #expect(reference == swiftUIStack)
    }

    /// The generated SwiftUI members lay out as the same stack written by hand.
    @available(iOS 16, macOS 13, *)
    @Test func generatedSwiftUIMembersLayOutAsHandWrittenOnes() throws {
      let side = StackSpacingMetrics.side
      let stack = ParityStack(
        axis: .horizontal, spacing: nil,
        members: [
          .square(.red), .customBody(.green, .blue),
          .conditional(
            ParityCondition(variableName: "", value: false, isPlayTime: false),
            then: .square(.blue), otherwise: nil),
          .spacer, .square(.yellow),
        ])
      let handWritten = HStack {
        ParityColor.red.swiftUI.frame(width: side, height: side)
        ParityColor.green.swiftUI.frame(width: side, height: side)
        ParityColor.blue.swiftUI.frame(width: side, height: side)
        Spacer()
        ParityColor.yellow.swiftUI.frame(width: side, height: side)
      }

      let generated = try Self.swiftUIGeometry(SwiftUIStack(stack: stack), along: .horizontal)
      let reference = try Self.swiftUIGeometry(handWritten, along: .horizontal)

      #expect(generated == reference)
    }

    // MARK: Helpers

    /// Expects the native player to paint every colour of `stack` where SwiftUI paints it, and
    /// SwiftUI to paint exactly the colours the stack shows.
    @available(iOS 16, macOS 13, *)
    private func expectNativeMatchesSwiftUI(
      _ stack: ParityStack, length: CGFloat = StackSpacingMetrics.stackLength
    ) async throws {
      let fixture = ParityFixture(stack: stack, length: length)
      let expected = ParityGeometry(
        try ParityRendering.swiftUI(fixture), pointWidth: fixture.width)
      let rendered = ParityGeometry(
        try await ParityRendering.native(fixture.remote().encodedData(), fixture: fixture),
        pointWidth: fixture.width)

      try #require(Set(expected.regions.keys) == Set(stack.members.flatMap(\.colors)))
      let mismatch = rendered.mismatch(
        from: expected, tolerance: Self.edgeTolerance, coverageTolerance: Self.coverageTolerance)
      #expect(mismatch == nil, "\(stack): \(mismatch ?? "")")
    }

    /// Where SwiftUI paints `view`, laid out in a parity stack's length along `axis`.
    @available(iOS 16, macOS 13, *)
    private static func swiftUIGeometry(_ view: some View, along axis: ParityAxis) throws
      -> ParityGeometry
    {
      let isHorizontal = axis == .horizontal
      let length = StackSpacingMetrics.stackLength
      let along = StackSpacingMetrics.fixtureLength
      let across = StackSpacingMetrics.fixtureDepth
      let renderer = ImageRenderer(
        content: ZStack {
          view.frame(width: isHorizontal ? length : nil, height: isHorizontal ? nil : length)
        }
        .frame(width: isHorizontal ? along : across, height: isHorizontal ? across : along))
      renderer.scale = ParityFixture.displayScale
      renderer.isOpaque = false
      return ParityGeometry(
        try #require(renderer.cgImage), pointWidth: isHorizontal ? along : across)
    }

    /// The distance along `axis` from each colour's far edge to the next colour's near edge, in
    /// `colors`' order; `nil` where either colour is not painted.
    private static func gaps(
      in geometry: ParityGeometry, between colors: [ParityColor], along axis: ParityAxis
    ) -> [CGFloat?] {
      zip(colors, colors.dropFirst()).map { previous, next in
        guard let previous = geometry.regions[previous]?.bounds,
          let next = geometry.regions[next]?.bounds
        else { return nil }
        return axis == .horizontal ? next.minX - previous.maxX : next.minY - previous.maxY
      }
    }
  }

  // MARK: - Body reads

  /// How many times each nesting level's body was read.
  final class BodyReadCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var reads: [Int: Int] = [:]

    func recordRead(level: Int) {
      lock.withLock { reads[level, default: 0] += 1 }
    }

    var readsPerLevel: [Int: Int] { lock.withLock { reads } }
  }

  /// The innermost view, at level 0: a square.
  private struct CountingLeaf: RemoteView {
    let counter: BodyReadCounter

    var body: some RemoteView {
      counter.recordRead(level: 0)
      return ParityColor.red.remote.frame(
        width: RemoteFloat(StackSpacingMetrics.side), height: RemoteFloat(StackSpacingMetrics.side))
    }
  }

  /// A column of the level below and a square.
  private struct CountingStackLevel: RemoteView {
    let level: Int
    let content: AnyRemoteView
    let counter: BodyReadCounter

    var body: some RemoteView {
      counter.recordRead(level: level)
      return RemoteVStack {
        content
        ParityColor.green.remote.frame(
          width: RemoteFloat(StackSpacingMetrics.side),
          height: RemoteFloat(StackSpacingMetrics.side))
      }
    }
  }

  // MARK: - Tap replay

  #if os(macOS)
    /// Renders a stack on the AppKit player after a number of taps, each toggling a Bool variable.
    enum TapReplay {
      /// How far apart the clicks are, in seconds, so the player sees each one on its own.
      static let tapInterval: TimeInterval = 0.2

      @MainActor static func render(
        _ stack: ParityStack, togglingVariable name: String, initiallyShown: Bool, taps: Int,
        size: CGSize
      ) throws -> CGImage {
        let toggled = RemoteVariable(name, default: initiallyShown)
        let document = RemoteDocument(
          width: size.width, height: size.height, displayScale: ParityFixture.displayScale
        ) {
          RemoteZStack {
            RemoteStackInLength(stack: stack, length: StackSpacingMetrics.stackLength)
          }
          .frame(width: RemoteFloat(size.width), height: RemoteFloat(size.height))
          .onTapGesture(.toggle(toggled))
        }
        // Anywhere in the document toggles: the centre is inside it at any scale.
        let tapPoint = CGPoint(x: size.width / 2, y: size.height / 2)
        let steps: [[String: Any]] = (0..<taps).map { tap in
          ["kind": "click", "x": tapPoint.x, "y": tapPoint.y, "at": Double(tap + 1) * tapInterval]
        }
        let frame = try NativeAppKitWindowController.renderFrame(
          data: document.encodedData(), timeSeconds: Double(taps + 1) * tapInterval,
          viewport: nil, executionLimits: .init(), values: NativeMacValueRequest(),
          steps: try JSONDecoder().decode(
            [NativeMacInputStep].self, from: JSONSerialization.data(withJSONObject: steps)))
        let source = try #require(CGImageSourceCreateWithData(frame.png as CFData, nil))
        return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
      }
    }
  #endif
#endif
