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
    /// A gap beside text has two edges, and the renderers round a text line's height to pixels
    /// differently (SwiftUI paints body text 20.5 points tall at 2x, the native players 20), so
    /// each edge may be a pixel apart.
    private static let textGapTolerance = 2 * edgeTolerance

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

    /// SwiftUI has no space-between stack, so the expectation is AndroidX's rule
    /// (`RowLayout.java:484,555-557`): the room left after the members is shared equally between
    /// each pair, with each pair's SwiftUI gap a fixed length in front of its later member.
    @available(iOS 16, macOS 13, *)
    @Test(arguments: StackSpacingMatrix.pairsSpacedBetween)
    func aSpaceBetweenStackSharesTheRoomOverSwiftUIsGaps(_ stack: ParityStack) async throws {
      try await expectNativeMatchesSwiftUI(stack)
    }

    /// A random tree may hold a known difference where it does not show (no room to share, or a
    /// padded member that does not set the stack's size), so its known issues may not occur.
    @available(iOS 16, macOS 13, *)
    @Test(arguments: await RandomStackTrees.stacks)
    func aRandomNestedStackLaysOutAsSwiftUI(_ stack: ParityStack) async throws {
      try await expectNativeMatchesSwiftUI(stack, knownDifferenceMayNotShow: true)
    }

    // MARK: Conditionals

    @available(iOS 16, macOS 13, *)
    @Test(arguments: ConditionalMatrix.stacks)
    func aConditionalMemberSpacesAsSwiftUIsIf(_ stack: ParityStack) async throws {
      try await expectNativeMatchesSwiftUI(stack)
    }

    /// A gap written as padding shows the native one-edge padding difference only when it is not
    /// zero in the state rendered.
    @available(iOS 16, macOS 13, *)
    @Test(arguments: NestedConditionalMatrix.stacks)
    func aNestedStacksPlayTimeEdgeSpacesAsSwiftUIsIf(_ stack: ParityStack) async throws {
      try await expectNativeMatchesSwiftUI(stack, knownDifferenceMayNotShow: true)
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

      @available(macOS 13, *)
      @Test(arguments: ParityAxis.allCases, [0, 1, 2])
      func aGoneWeightLeavesOnlyTheAuthoredMembersToShareSpace(axis: ParityAxis, taps: Int) throws {
        let size = StackSpacingMetrics.stackLength
        let side = RemoteFloat(StackSpacingMetrics.side)
        let variable = RemoteVariable("weightShown", default: true)
        let distributed: [(RemoteHorizontalDistribution, RemoteVerticalDistribution)] = [
          (.spaceBetween, .spaceBetween), (.spaceAround, .spaceAround),
          (.spaceEvenly, .spaceEvenly),
        ]
        for (horizontal, vertical) in distributed {
          func document(live: Bool, shown: Bool) -> RemoteDocument {
            @RemoteViewBuilder
            func members() -> some RemoteStackContent {
              ParityColor.red.remote.frame(width: side, height: side)
              let middle = ParityColor.green.remote.frame(
                width: axis == .vertical ? side : nil, height: axis == .horizontal ? side : nil)
              if live {
                middle.visible(if: RemoteBool(variable)).flexWeight(1)
              } else if shown {
                middle.flexWeight(1)
              }
              ParityColor.blue.remote.frame(width: side, height: side)
            }

            return RemoteDocument(width: size, height: size) {
              let stack =
                axis == .horizontal
                ? AnyRemoteView(RemoteHStack(distribution: horizontal, content: members))
                : AnyRemoteView(RemoteVStack(distribution: vertical, content: members))
              stack.frame(width: RemoteFloat(size), height: RemoteFloat(size))
                .onTapGesture(.toggle(variable))
            }
          }

          let shown = taps.isMultiple(of: 2)
          let reference = try TapReplay.render(document(live: false, shown: shown), taps: 0)
          let capture = try TapReplay.render(document(live: true, shown: true), taps: taps)
          let expected = ParityGeometry(reference, pointWidth: size)
          let actual = ParityGeometry(capture, pointWidth: size)
          try #require(
            Set(expected.regions.keys) == (shown ? [.red, .green, .blue] : [.red, .blue]))
          #expect(
            actual == expected, "\(horizontal) after \(taps) taps: \(actual) versus \(expected)")
        }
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
        return abs(expected - rendered) > Self.textGapTolerance
      }
      #if os(macOS)
        // Text gaps across a line follow iOS's fonts; side by side they are the standard spacing.
        if stack.axis == .vertical {
          withKnownIssue("text gaps follow iOS SwiftUI's fonts", isIntermittent: true) {
            #expect(!differs, "\(stack): SwiftUI gaps \(expected), native \(rendered)")
          }
          return
        }
      #endif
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

    /// SwiftUI's stack holding a spacer grows in its parent stack; RcCreation writes it fixed.
    @available(iOS 16, macOS 13, *)
    @Test func aStackHoldingASpacerGrowsInItsParentStack() async throws {
      let inner = ParityStack(axis: .horizontal, spacing: nil, members: [.spacer, .square(.red)])
      let stack = ParityStack(
        axis: .horizontal, spacing: nil, members: [.stack(inner), .square(.green)])

      try await expectNativeMatchesSwiftUI(stack)
    }

    /// A spacer asks for no spacing along its own stack's axis and the standard spacing across
    /// it, so a column of only a spacer is spaced beside a square and a row starting with a spacer
    /// is not.
    @available(iOS 16, macOS 13, *)
    @Test(arguments: [
      ParityStack(
        axis: .horizontal, spacing: nil,
        members: [
          .square(.blue),
          .stack(ParityStack(axis: .vertical, spacing: nil, members: [.fixedSpacer])),
        ]),
      ParityStack(
        axis: .horizontal, spacing: nil,
        members: [
          .square(.blue),
          .stack(
            ParityStack(
              axis: .vertical, spacing: nil,
              members: [
                .stack(
                  ParityStack(
                    axis: .horizontal, spacing: nil, members: [.fixedSpacer, .square(.red)]))
              ])),
        ]),
    ])
    func aSpacerIsSpacedAcrossItsStacksAxis(_ stack: ParityStack) async throws {
      try await expectNativeMatchesSwiftUI(stack)
    }

    /// A negative spacing beside a member with no length leaves the stack shorter than the next
    /// member, which keeps its own length.
    @available(iOS 16, macOS 13, *)
    @Test func aMemberLongerThanItsNegativelySpacedStackKeepsItsLength() async throws {
      let noWidth = ParityStack(axis: .vertical, spacing: nil, members: [.fixedSpacer])
      let stack = ParityStack(
        axis: .horizontal, spacing: StackSpacingMatrix.negativeSpacing,
        members: [.stack(noWidth), .square(.yellow)])

      try await expectNativeMatchesSwiftUI(stack)
    }

    /// A play-time switch whose selected state is empty leaves one gap, as SwiftUI's `switch`.
    @available(iOS 16, macOS 13, *)
    @Test(arguments: [SwitchedState.empty, .square])
    func aSwitchInAStackSpacesAsSwiftUIsSwitch(selected: SwitchedState) async throws {
      let side = StackSpacingMetrics.side
      let fixture = ParityFixture(
        "switch.\(selected)", width: StackSpacingMetrics.fixtureDepth,
        height: StackSpacingMetrics.fixtureLength,
        swiftUI: {
          VStack {
            ParityColor.red.swiftUI.frame(width: side, height: side)
            switch selected {
            case .empty: EmptyView()
            case .square: ParityColor.green.swiftUI.frame(width: side, height: side)
            }
            ParityColor.blue.swiftUI.frame(width: side, height: side)
          }
        },
        remote: {
          RemoteVStack {
            ParityColor.red.remote.frame(width: RemoteFloat(side), height: RemoteFloat(side))
            RemoteSwitch(RemoteVariable("switched", default: selected)) { state in
              switch state {
              case .empty: AnyRemoteView(EmptyRemoteView())
              case .square:
                AnyRemoteView(
                  ParityColor.green.remote.frame(
                    width: RemoteFloat(side), height: RemoteFloat(side)))
              }
            }
            ParityColor.blue.remote.frame(width: RemoteFloat(side), height: RemoteFloat(side))
          }
        })

      try await expectNativeMatchesSwiftUI(fixture)
    }

    /// A hidden `if` of two views under a rounded background leaves one gap and no background.
    @available(iOS 16, macOS 13, *)
    @Test func aHiddenConditionUnderARoundedBackgroundLeavesOneGap() async throws {
      let side = StackSpacingMetrics.side
      let isShown = false
      let fixture = ParityFixture(
        "hiddenIfInRoundedBackground", width: StackSpacingMetrics.fixtureDepth,
        height: StackSpacingMetrics.fixtureLength,
        swiftUI: {
          VStack {
            ParityColor.red.swiftUI.frame(width: side, height: side)
            Group {
              if isShown {
                ParityColor.green.swiftUI.frame(width: side, height: side)
                ParityColor.green.swiftUI.frame(width: side, height: side)
              }
            }
            .background(ParityColor.yellow.swiftUI, in: RoundedRectangle(cornerRadius: 2))
            ParityColor.blue.swiftUI.frame(width: side, height: side)
          }
        },
        remote: {
          RemoteVStack {
            ParityColor.red.remote.frame(width: RemoteFloat(side), height: RemoteFloat(side))
            RemoteIf(RemoteBool(RemoteVariable("shown", default: isShown))) {
              ParityColor.green.remote.frame(width: RemoteFloat(side), height: RemoteFloat(side))
              ParityColor.green.remote.frame(width: RemoteFloat(side), height: RemoteFloat(side))
            }
            .background(ParityColor.yellow.remote, in: .roundedRectangle(cornerRadius: 2))
            ParityColor.blue.remote.frame(width: RemoteFloat(side), height: RemoteFloat(side))
          }
        })

      try await expectNativeMatchesSwiftUI(fixture)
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
            ParityCondition(variableName: "", isTrue: false, isPlayTime: false),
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
      _ stack: ParityStack, length: CGFloat = StackSpacingMetrics.stackLength,
      knownDifferenceMayNotShow: Bool = false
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
      guard let knownDifference = stack.knownDifference else {
        #expect(mismatch == nil, "\(stack): \(mismatch ?? "")")
        return
      }
      withKnownIssue(knownDifference, isIntermittent: knownDifferenceMayNotShow) {
        #expect(mismatch == nil, "\(stack): \(mismatch ?? "")")
      }
    }

    /// Expects the native player to paint every colour of `fixture` where SwiftUI paints it.
    @available(iOS 16, macOS 13, *)
    private func expectNativeMatchesSwiftUI(_ fixture: ParityFixture) async throws {
      let expected = ParityGeometry(
        try ParityRendering.swiftUI(fixture), pointWidth: fixture.width)
      let rendered = ParityGeometry(
        try await ParityRendering.native(fixture.remote().encodedData(), fixture: fixture),
        pointWidth: fixture.width)

      let mismatch = rendered.mismatch(
        from: expected, tolerance: Self.edgeTolerance, coverageTolerance: Self.coverageTolerance)
      #expect(mismatch == nil, "\(fixture.name): \(mismatch ?? "")")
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

  // MARK: - Known differences

  extension ParityStack {
    /// Why the native player is known to lay this stack out unlike SwiftUI, or `nil` when it must
    /// match.
    var knownDifference: Comment? {
      let stacks = stacksInTree
      if stacks.contains(where: \.hasNegativeSpacingBesideSharedRoom) {
        return """
          AndroidX RowLayout and ColumnLayout add negative spacedBy after sharing the \
          available space. SwiftUI includes the negative gaps in the spacer's share
          """
      }
      if stacks.contains(where: \.hasSpacerBesideFlexWeights) {
        return "a spacer beside flexWeight members takes an equal share; tracked separately"
      }
      if stacks.contains(where: \.holdsAStackHoldingASpacer) {
        return "a stack holding a spacer is not flexible in its parent stack; tracked separately"
      }
      if stacks.contains(where: \.spacesASpacerAcrossItsAxisAsNone) {
        return """
          a spacer asks for no spacing only along its own stack's axis, but RcCreation gives it \
          none across that axis too (RemoteSpacer.stackMembers); tracked separately
          """
      }
      if stacks.contains(where: \.isShorterThanAMember) {
        return """
          a negative spacing makes the stack shorter than a member, and the native players \
          measure each member within the stack's length (NativeLayoutEngine.arrangeRow) where \
          AndroidX keeps the length it measured against its parent (RowLayout.computeWrapSize); \
          tracked separately
          """
      }
      if stacks.contains(where: \.dependsOnOneEdgePadding) {
        return "the native players drop a one-edge padding; fixed by the native modifier-chain PR"
      }
      return nil
    }

    /// This stack and every stack nested in it.
    var stacksInTree: [ParityStack] { [self] + members.flatMap(\.nestedStacks) }

    private var sharesRoom: Bool {
      distribution == .spaceBetween || members.contains(where: \.isFlexibleSpacerOrWeight)
    }

    private var hasNegativeSpacingBesideSharedRoom: Bool { (spacing ?? 0) < 0 && sharesRoom }

    private var hasSpacerBesideFlexWeights: Bool {
      members.contains { $0.flexWeight != nil }
        && members.contains { $0.isFlexibleSpacerOrWeight && $0.flexWeight == nil }
    }

    private var holdsAStackHoldingASpacer: Bool {
      members.contains { member in
        guard case .stack(let inner) = member, inner.axis == axis else { return false }
        return inner.members.contains { $0.grows(along: inner.axis) }
      }
    }

    /// Whether a pair of shown members has a gap under automatic spacing in SwiftUI and not in
    /// RcCreation, or the reverse, because a spacer's edge decides it across the spacer's axis.
    private var spacesASpacerAcrossItsAxisAsNone: Bool {
      guard spacing == nil else { return false }

      let shown = members.compactMap(\.shown)
      return zip(shown, shown.dropFirst()).contains { earlier, later in
        let swiftUIGap =
          !earlier.swiftUIEdgeIsEmpty(along: axis, inStackAlong: axis, last: true)
          && !later.swiftUIEdgeIsEmpty(along: axis, inStackAlong: axis, last: false)
        let rcCreationGap =
          !earlier.rcCreationEdgeIsEmpty(plannedAlong: axis, last: true)
          && !later.rcCreationEdgeIsEmpty(plannedAlong: axis, last: false)
        return swiftUIGap != rcCreationGap
      }
    }

    /// Whether a negative spacing makes the stack shorter than one of its shown members; `false`
    /// when a length depends on text or shared room.
    private var isShorterThanAMember: Bool {
      guard (spacing ?? 0) < 0, let lengths = memberLengths(along: axis) else { return false }

      return lengths.contains {
        $0 > lengths.reduce(0, +) + (spacing ?? 0) * Double(lengths.count - 1)
      }
    }

    /// The lengths along `axis` of the members this stack lays out, bodies opened; `nil` when one
    /// depends on text or shared room.
    func memberLengths(along axis: ParityAxis) -> [Double]? {
      var lengths: [Double] = []
      for member in members.compactMap(\.shown) {
        guard let memberLengths = member.lengths(along: axis, inStackAlong: self.axis) else {
          return nil
        }
        lengths += memberLengths
      }
      return lengths
    }

    /// Whether a padded square sits in a packed stack, or the stack writes its gaps as its members'
    /// padding (gaps that differ, or shared room) beside a nested layout.
    private var dependsOnOneEdgePadding: Bool {
      let holdsALayout = members.contains { member in
        switch member {
        case .stack, .zStack: true
        default: false
        }
      }
      let pairsBesideSpacers = zip(members, members.dropFirst()).map { earlier, later in
        earlier.isSpacer || later.isSpacer
      }
      let gapsDiffer =
        spacing == nil
        && (Set(pairsBesideSpacers).count > 1 || members.contains(where: \.hasPlayTimeEdgeMember))
      let writesPadding =
        !members.contains(where: \.isFlexibleSpacerOrWeight)
        && (gapsDiffer || (distribution == .spaceBetween && spacing != 0))
      let holdsAPaddedSquare =
        distribution == .packed && members.contains(where: \.isShownPaddedSquare)
      return holdsAPaddedSquare || (holdsALayout && writesPadding)
    }
  }

  extension StackMember {
    var nestedStacks: [ParityStack] {
      switch self {
      case .stack(let stack): stack.stacksInTree
      case .conditional(_, let then, let otherwise):
        then.nestedStacks + (otherwise?.nestedStacks ?? [])
      default: []
      }
    }

    var isFlexibleSpacerOrWeight: Bool {
      switch self {
      case .spacer, .spacerWithoutMinimum, .flexible: true
      default: false
      }
    }

    /// Whether the member is a stack whose first or last member is shown at play time, so the
    /// gaps beside it change with that member.
    var hasPlayTimeEdgeMember: Bool {
      guard case .stack(let stack) = self else { return false }

      return [stack.members.first, stack.members.last].contains { member in
        guard case .conditional(let condition, _, _)? = member else { return false }
        return condition.isPlayTime
      }
    }

    var isSpacer: Bool {
      switch self {
      case .spacer, .spacerWithoutMinimum, .fixedSpacer: true
      default: false
      }
    }

    /// The member as laid out: a condition's shown branch, `nil` when nothing is shown.
    var shown: StackMember? {
      guard case .conditional(let condition, let then, let otherwise) = self else { return self }

      return condition.isTrue ? then.shown : otherwise?.shown
    }

    /// Whether SwiftUI's spacing on the member's first or `last` edge along `axis` is empty, in a
    /// stack along `stackAxis`: a spacer's only along its own stack's axis.
    func swiftUIEdgeIsEmpty(along axis: ParityAxis, inStackAlong stackAxis: ParityAxis, last: Bool)
      -> Bool
    {
      switch self {
      case .spacer, .spacerWithoutMinimum, .fixedSpacer: return stackAxis == axis
      case .stack(let inner):
        let shown = inner.members.compactMap(\.shown)
        let facing =
          inner.axis == axis ? (last ? shown.last : shown.first).map { [$0] } ?? [] : shown
        return facing.allSatisfy { member in
          member.swiftUIEdgeIsEmpty(along: axis, inStackAlong: inner.axis, last: last)
        }
      case .conditional:
        return shown?.swiftUIEdgeIsEmpty(along: axis, inStackAlong: stackAxis, last: last) ?? true
      default: return false
      }
    }

    /// Whether RcCreation's spacing on the member's first or `last` edge is empty when planned
    /// along `axis`: a spacer's on every axis, and a nested stack's planned along its own axis.
    func rcCreationEdgeIsEmpty(plannedAlong axis: ParityAxis, last: Bool) -> Bool {
      switch self {
      case .spacer, .spacerWithoutMinimum, .fixedSpacer: return true
      case .stack(let inner):
        let shown = inner.members.compactMap(\.shown)
        let facing =
          inner.axis == axis ? (last ? shown.last : shown.first).map { [$0] } ?? [] : shown
        return facing.allSatisfy { member in
          member.rcCreationEdgeIsEmpty(plannedAlong: inner.axis, last: last)
        }
      case .conditional: return shown?.rcCreationEdgeIsEmpty(plannedAlong: axis, last: last) ?? true
      default: return false
      }
    }

    /// The lengths along `axis` of what the member lays out in a stack along `stackAxis`, a body's
    /// two squares apart along the stack; `nil` when one depends on text or shared room.
    func lengths(along axis: ParityAxis, inStackAlong stackAxis: ParityAxis) -> [Double]? {
      let side = Double(StackSpacingMetrics.side)
      switch shown {
      case nil: return []
      case .square: return [side]
      case .paddedSquare: return [side + 2 * Double(StackSpacingMetrics.padding)]
      case .fixedSpacer:
        return [stackAxis == axis ? Double(StackSpacingMetrics.fixedSpacerLength) : 0]
      case .spacer, .spacerWithoutMinimum: return stackAxis == axis ? nil : [0]
      case .zStack: return [Double(StackSpacingMetrics.zStackUnderSide)]
      case .customBody, .forEach, .environmentReader:
        return stackAxis == axis ? [side, side] : [side]
      case .stack(let inner):
        guard let lengths = inner.memberLengths(along: axis) else { return nil }
        guard inner.axis == axis else { return [lengths.max() ?? 0] }
        guard let spacing = inner.spacing, !inner.growsAlongItsAxis else { return nil }
        return [lengths.reduce(0, +) + spacing * Double(max(lengths.count - 1, 0))]
      case .flexible, .text, .conditional: return nil
      }
    }

    var isShownPaddedSquare: Bool {
      switch self {
      case .paddedSquare: true
      case .conditional(let condition, let then, let otherwise):
        condition.isTrue ? then.isShownPaddedSquare : (otherwise?.isShownPaddedSquare ?? false)
      default: false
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
        return try render(document, taps: taps)
      }

      @MainActor static func render(_ document: RemoteDocument, taps: Int) throws -> CGImage {
        // Anywhere in the document toggles: the centre is inside it at any scale.
        let tapPoint = CGPoint(x: document.width / 2, y: document.height / 2)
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
