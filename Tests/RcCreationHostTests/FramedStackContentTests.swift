#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcCreation
  import SwiftUI
  import Testing

  /// Content that does not simply leave room in the frame: none, too much, uneven gaps.
  @MainActor @Suite struct FramedStackContentTests {
    @available(macOS 13, *)
    @Test(arguments: StackDirection.allCases)
    func anEmptyFramedStackTakesItsFramesRoom(direction: StackDirection) throws {
      let empty = StackPair(direction: direction)

      let ours = try remotePicture {
        empty.remote {
          direction.framed(empty.remote {})
          Paint.green.remoteChild
        }
      }

      let expected = try swiftUIPicture {
        empty.swiftUI {
          direction.framed(empty.swiftUI {})
          Paint.green.swiftUIChild
        }
      }
      #expect(placeDifferences(ours, expected) == [])
    }

    /// The player shrinks children that are longer than the frame; in SwiftUI they spill out on
    /// both sides.
    @available(macOS 13, *)
    @Test(arguments: StackDirection.allCases)
    func childrenLongerThanTheFrameSpillOutOnBothSides(direction: StackDirection) throws {
      let stack = StackPair(direction: direction)

      let ours = try remotePicture {
        direction.remoteFrame(
          stack.remote { remoteChildren }, width: RemoteFloat(FramedStackSize.tightWidth),
          height: RemoteFloat(FramedStackSize.tightHeight)
        )
        .padding(RemoteFloat(FramedStackSize.margin))
      }

      let expected = try swiftUIPicture {
        direction.swiftUIFrame(
          stack.swiftUI { swiftUIChildren }, width: FramedStackSize.tightWidth,
          height: FramedStackSize.tightHeight
        )
        .padding(FramedStackSize.margin)
      }
      withKnownIssue {
        #expect(placeDifferences(ours, expected) == [])
      }
    }

    /// Each way a first child takes all the room of its stack.
    enum Filling: CaseIterable { case frame, colour, scrollView, spacerInside, button }

    @available(macOS 13, *)
    @Test(arguments: StackDirection.allCases, Filling.allCases)
    func aFirstChildThatFillsTheStackStartsAtTheFramesEdge(
      direction: StackDirection, filling: Filling
    ) throws {
      let stack = StackPair(direction: direction)
      let isRow = direction == .horizontal
      let inner = StackPair(direction: direction)

      let ours = try remotePicture {
        direction.framed(
          stack.remote {
            let filled = Paint.red.remote.frame(
              maxWidth: isRow ? .infinity : nil, maxHeight: isRow ? nil : .infinity)
            switch filling {
            case .frame: filled
            case .colour: Paint.red.remote
            case .scrollView:
              RemoteScrollView(isRow ? .horizontal : .vertical) { Paint.red.remoteChild }
            case .spacerInside:
              inner.remote {
                Paint.red.remoteChild
                RemoteSpacer(minLength: 0)
              }
            case .button: RemoteButton(action: .host(id: 1)) { filled }
            }
            Paint.green.remoteChild
          }
        )
        .padding(RemoteFloat(FramedStackSize.margin))
      }

      let expected = try swiftUIPicture {
        direction.framed(
          stack.swiftUI {
            Paint.red.swiftUI
            Paint.green.swiftUIChild
          }
        )
        .padding(FramedStackSize.margin)
      }
      let edge = isRow ? \CGRect.minX : \CGRect.minY
      let start = try #require(ours.bounds(of: .red))[keyPath: edge]
      let expectedStart = try #require(expected.bounds(of: .red))[keyPath: edge]
      #expect(abs(start - expectedStart) <= FrameCanvas.boxTolerance)
    }

    /// The half of its room that the child leaves is on both sides of it.
    @available(macOS 13, *)
    @Test(arguments: StackDirection.allCases, [0, FramedStackSize.spacing])
    func aChildThatTakesHalfOfTheStackIsCentred(direction: StackDirection, spacing: Double) throws {
      let half = RemoteMaxLength.fraction(0.5)
      let isRow = direction == .horizontal

      let ours = try remotePicture {
        direction.framed(
          StackPair(direction: direction, spacing: spacing).remote {
            Paint.red.remote.frame(
              maxWidth: isRow ? half : nil, maxHeight: isRow ? nil : half)
          })
      }

      let bounds = try #require(ours.bounds(of: .red))
      let (centre, childLength, length) =
        isRow
        ? (bounds.midX, bounds.width, FramedStackSize.frameWidth)
        : (bounds.midY, bounds.height, FramedStackSize.frameHeight)
      #expect(abs(centre - length / 2) <= FrameCanvas.boxTolerance)
      #expect(abs(childLength - length / 2) <= FrameCanvas.boxTolerance)
    }

    /// Each way a stack can hold one view.
    enum OneChild: CaseIterable {
      case view, ownView, branch, falseBranch, loop, optional, withEmptySwitch, environmentReader
      case tapped, ownErasedView, erasedEnvironmentReader

      /// How many framed stacks around one another a document can hold. A type that does not tell
      /// how many children it writes costs each stack two of the players' 256 levels more.
      var depth: Int {
        switch self {
        case .ownView, .environmentReader: 50
        case .ownErasedView, .erasedEnvironmentReader: 60
        default: 80
        }
      }
    }

    struct OwnView: RemoteView {
      let content: AnyRemoteView
      var body: some RemoteView { RemoteZStack { content } }
    }

    struct OwnErasedView: RemoteView {
      let content: AnyRemoteView
      var body: some RemoteView { content }
    }

    @RemoteViewBuilder private func only(
      _ child: AnyRemoteView, as kind: OneChild
    ) -> some RemoteView {
      switch kind {
      case .view: child
      case .ownView: OwnView(content: child)
      case .ownErasedView: OwnErasedView(content: child)
      case .branch: if kind == .branch { child } else { RemoteText("other") }
      case .falseBranch:
        child
        if kind == .branch { RemoteText("other") }
      case .loop: RemoteForEach([kind]) { _ in child }
      case .optional: if kind == .optional { child }
      case .withEmptySwitch:
        child
        RemoteSwitch(0, in: 0..<0) { _ in child }
      case .environmentReader: RemoteEnvironmentReader { _ in RemoteZStack { child } }
      case .erasedEnvironmentReader: RemoteEnvironmentReader { _ in child }
      case .tapped: child.onTapGesture(.host(id: 1))
      }
    }

    @available(macOS 13, *)
    @Test(arguments: StackDirection.allCases, OneChild.allCases)
    func aSquareInManyFramedStacksIsCentred(direction: StackDirection, kind: OneChild) throws {
      for alignment in CrossAlignment.allCases {
        try expectCentredInManyFrames(
          StackPair(direction: direction, alignment: alignment), kind: kind)
      }
    }

    /// One child needs no box in a frame of both lengths either, at whichever edge the stack aligns.
    @available(macOS 13, *)
    @Test(arguments: StackDirection.allCases, CrossAlignment.allCases)
    func aSquareInManyStacksFramedOnBothAxesIsCentred(
      direction: StackDirection, alignment: CrossAlignment
    ) throws {
      for spacing in [0, FramedStackSize.spacing] {
        let stack = StackPair(direction: direction, alignment: alignment, spacing: spacing)
        let frame = StackFrame.widthAndHeight
        let nested = (1...OneChild.view.depth).reduce(AnyRemoteView(Paint.red.remoteChild)) {
          inner, _ in AnyRemoteView(frame.remote(stack.remote { inner }))
        }

        let ours = try remotePicture { nested }

        let expected = try swiftUIPicture {
          frame.swiftUI(stack.swiftUI { Paint.red.swiftUIChild }, horizontal: .center)
        }
        #expect(placeDifferences(ours, expected) == [], "spacing \(spacing)")
      }
    }

    /// The outer frame is a box already, so the length it sets asks for no other one.
    @available(macOS 13, *)
    @Test func aSquareInManyRowsWithTwoFramesIsReadable() throws {
      let depth = 50
      let nested = (1...depth).reduce(AnyRemoteView(Paint.red.remoteChild)) { inner, _ in
        AnyRemoteView(
          RemoteHStack(alignment: .top, spacing: FramedStackSize.spacing) { inner }
            .frame(width: RemoteFloat(FramedStackSize.frameWidth))
            .frame(height: RemoteFloat(FramedStackSize.frameHeight), alignment: .bottom))
      }

      let picture = try remotePicture { nested }

      #expect(picture.bounds(of: .red) != nil)
    }

    /// The weight takes the frame's length, so the child has no other place than its start.
    @available(macOS 13, *)
    @Test(arguments: StackDirection.allCases)
    func aSquareInManyFramedStacksWithAWeightIsReadable(direction: StackDirection) throws {
      let depth = OneChild.ownErasedView.depth
      let nested = (1...depth).reduce(AnyRemoteView(Paint.red.remoteChild)) { inner, _ in
        let weighted = inner.flexWeight(1)
        return switch direction {
        case .horizontal: AnyRemoteView(direction.framed(RemoteHStack { weighted }))
        case .vertical:
          AnyRemoteView(
            direction.framed(RemoteVStack(spacing: FramedStackSize.spacing) { weighted }))
        }
      }

      let picture = try remotePicture { nested }

      #expect(picture.bounds(of: .red) != nil)
    }

    /// The rounded background draws a box of its own around nothing, with a gap before it.
    @available(macOS 13, *)
    @Test(arguments: StackDirection.allCases)
    func aFillingChildBesideAnEmptyBackgroundStartsAtTheEdge(direction: StackDirection) throws {
      let ours = try remotePicture {
        direction.framed(
          StackPair(direction: direction).remote {
            Paint.red.remote.frame(maxWidth: .infinity, maxHeight: .infinity)
            EmptyRemoteView().background(
              Paint.blue.remote, in: .roundedRectangle(cornerRadius: FramedStackSize.spacing))
          }
        )
        .padding(RemoteFloat(FramedStackSize.margin))
      }

      let bounds = try #require(ours.bounds(of: .red))
      let start = direction == .horizontal ? bounds.minX : bounds.minY
      let shift = start - CGFloat(FramedStackSize.margin)
      #expect(abs(shift) <= FrameCanvas.boxTolerance)
    }

    @available(macOS 13, *)
    private func expectCentredInManyFrames(_ stack: StackPair, kind: OneChild) throws {
      let nested = (1...kind.depth).reduce(AnyRemoteView(Paint.red.remoteChild)) { inner, _ in
        AnyRemoteView(stack.direction.framed(stack.remote { only(inner, as: kind) }))
      }

      let ours = try remotePicture { nested }

      let expected = try swiftUIPicture {
        stack.direction.framed(stack.swiftUI { Paint.red.swiftUIChild })
      }
      #expect(placeDifferences(ours, expected) == [], "across \(stack.alignment)")
    }

    /// A child that is gone leaves no gap and takes no room.
    @available(macOS 13, *)
    @Test(arguments: StackDirection.allCases)
    func aFillingChildThatIsGoneLeavesTheOthersCentred(direction: StackDirection) throws {
      let stack = StackPair(direction: direction)

      let ours = try remotePicture {
        direction.framed(
          stack.remote {
            Paint.red.remote.visibility(.gone)
            Paint.green.remoteChild
          })
      }

      let expected = try swiftUIPicture {
        direction.framed(stack.swiftUI { Paint.green.swiftUIChild })
      }
      #expect(placeDifferences(ours, expected) == [])
    }

    @available(macOS 13, *)
    @Test func aRowWithSwiftUIsOwnSpacingIsCentred() throws {
      let ours = try remotePicture {
        StackDirection.horizontal.framed(RemoteHStack { remoteChildren })
      }

      let expected = try swiftUIPicture {
        StackDirection.horizontal.framed(HStack { swiftUIChildren })
      }
      #expect(placeDifferences(ours, expected) == [])
    }

    /// An empty row has no gap on either side, so the gaps of this row are 0, 0 and SwiftUI's own.
    @available(macOS 13, *)
    @Test func aRowWithDifferentGapsIsCentred() throws {
      let ours = try remotePicture {
        StackDirection.horizontal.framed(
          RemoteHStack {
            Paint.red.remoteChild
            RemoteHStack {}
            Paint.green.remoteChild
            Paint.blue.remoteChild
          })
      }

      let expected = try swiftUIPicture {
        StackDirection.horizontal.framed(
          HStack {
            Paint.red.swiftUIChild
            HStack {}
            Paint.green.swiftUIChild
            Paint.blue.swiftUIChild
          })
      }
      #expect(placeDifferences(ours, expected) == [])
    }

    @available(macOS 13, *)
    @Test func theChildrenStayInTheMiddleOfAFrameThatChangesWhilePlaying() throws {
      let width = RemoteVariable("width", default: FramedStackSize.frameWidth)
      let row = RemoteHStack(spacing: FramedStackSize.spacing) { remoteChildren }
      let player = try LivePlayer {
        RemoteVStack(alignment: .leading) {
          row.frame(width: RemoteFloat(width)).background(Paint.blue.remote)
          RemoteButton("widen", action: .set(width, to: FramedStackSize.outerWidth))
        }
      }
      defer { player.close() }

      try player.press("widen")

      let expected = try swiftUIPicture {
        HStack(spacing: FramedStackSize.spacing) { swiftUIChildren }
          .frame(width: FramedStackSize.outerWidth).background(Paint.blue.swiftUI)
      }
      #expect(placeDifferences(try player.picture(), expected) == [])
    }
  }
#endif
