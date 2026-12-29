#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcCreation
  import SwiftUI
  import Testing

  /// The exact frame among other modifiers: the children stand where SwiftUI puts them.
  @MainActor @Suite struct FramedStackModifierTests {
    /// Modifiers in the order they are written, `frame` being the stack's exact frame.
    enum Order: CaseIterable {
      case paddingThenFrame, frameThenPadding
      case clipThenFrame, frameThenClip
      case frameThenWiderFrame, widerFrameThenFrame, frameThenFrameAcross
    }

    @available(macOS 13, *)
    @Test(arguments: StackDirection.allCases, Order.allCases)
    func aFramedStackIsCentredAmongOtherModifiers(
      direction: StackDirection, order: Order
    ) throws {
      let stack = StackPair(direction: direction)

      let ours = try remotePicture {
        remote(order, direction, stack.remote { remoteChildren })
      }

      let expected = try swiftUIPicture {
        swiftUI(order, direction, stack.swiftUI { swiftUIChildren })
      }
      #expect(placeDifferences(ours, expected) == [])
    }

    /// A stack and its frame are one component, so a background inside the frame covers the frame;
    /// SwiftUI's covers the children only.
    @available(macOS 13, *)
    @Test(arguments: StackDirection.allCases, [0, FramedStackSize.spacing])
    func aFramedStackIsCentredWithABackgroundInsideTheFrame(
      direction: StackDirection, spacing: Double
    ) throws {
      let stack = StackPair(direction: direction, spacing: spacing)

      let ours = try remotePicture {
        direction.framed(stack.remote { remoteChildren }.background(Paint.blue.remote))
      }

      let expected = try swiftUIPicture {
        direction.framed(stack.swiftUI { swiftUIChildren }.background(Paint.blue.swiftUI))
      }
      #expect(placeDifferences(ours, expected, of: [.red, .green]) == [])
      withKnownIssue { #expect(placeDifferences(ours, expected, of: [.blue]) == []) }
      let framedBackground = try swiftUIPicture {
        direction.framed(stack.swiftUI { swiftUIChildren }).background(Paint.blue.swiftUI)
      }
      #expect(placeDifferences(ours, framedBackground, of: [.blue]) == [])
    }

    /// What a stack inside its frame has besides a background, and paints nothing.
    enum Unpainted: CaseIterable {
      case label, zIndex, visibility, emptyFrame, frameAcross
    }

    @available(macOS 13, *)
    @Test(arguments: StackDirection.allCases, Unpainted.allCases)
    func whatPaintsNothingLeavesTheBackgroundInItsPlace(
      direction: StackDirection, unpainted: Unpainted
    ) throws {
      let stack = StackPair(direction: direction).remote { remoteChildren }
      let background = Paint.blue.remote

      let without = try remotePicture { direction.framed(stack.background(background)) }

      let around = try remotePicture {
        direction.framed(remote(unpainted, direction, stack.background(background)))
      }
      let inside = try remotePicture {
        direction.framed(remote(unpainted, direction, stack).background(background))
      }
      #expect(placeDifferences(around, without, along: direction) == [])
      #expect(placeDifferences(inside, without, along: direction) == [])
    }

    /// A frame around two views is a frame of each, as in SwiftUI: what the stack does with it does
    /// not reach the text after it.
    @Test func aFrameOfAStackAndATextIsAFrameOfEach() throws {
      @RemoteViewBuilder func both(_ stack: some RemoteView, _ text: some RemoteView)
        -> some RemoteView
      {
        stack
        text
      }
      let stack = StackPair(direction: .horizontal).remote { remoteChildren }
      let text = RemoteText("Go")
      let width = RemoteFloat(FramedStackSize.frameWidth)
      func document(_ content: some RemoteView) throws -> [UInt8] {
        try RemoteDocument(width: FrameCanvas.width, height: FrameCanvas.height) { content }
          .encode()
      }

      let together = try document(both(stack, text).frame(width: width))

      let apart = try document(both(stack.frame(width: width), text.frame(width: width)))
      #expect(together == apart)
    }

    enum FilledAndExactFrame: CaseIterable {
      case exactOutside, exactOutsideGaps, exactInside, exactInsideGaps

      var isExactOutside: Bool { self == .exactOutside || self == .exactOutsideGaps }
      var spacing: Double {
        switch self {
        case .exactOutside, .exactInside: 0
        case .exactOutsideGaps, .exactInsideGaps: FramedStackSize.spacing
        }
      }
    }

    /// Frames that set the same axis: one fills what the other gives.
    @available(macOS 13, *)
    @Test(arguments: StackDirection.allCases, FilledAndExactFrame.allCases)
    func aStackIsCentredInAFilledAndAnExactFrame(
      direction: StackDirection, frames: FilledAndExactFrame
    ) throws {
      let isRow = direction == .horizontal
      let stack = StackPair(direction: direction, spacing: frames.spacing)

      let ours = try remotePicture {
        let children = stack.remote { remoteChildren }
        let (fillsWidth, fillsHeight): (RemoteMaxLength?, RemoteMaxLength?) =
          isRow ? (.infinity, nil) : (nil, .infinity)
        if frames.isExactOutside {
          direction.framed(children.frame(maxWidth: fillsWidth, maxHeight: fillsHeight))
        } else {
          direction.framed(children).frame(maxWidth: fillsWidth, maxHeight: fillsHeight)
        }
      }

      let expected = try swiftUIPicture {
        let children = stack.swiftUI { swiftUIChildren }
        let (fillsWidth, fillsHeight): (CGFloat?, CGFloat?) =
          isRow ? (.infinity, nil) : (nil, .infinity)
        if frames.isExactOutside {
          direction.framed(children.frame(maxWidth: fillsWidth, maxHeight: fillsHeight))
        } else {
          direction.framed(children).frame(maxWidth: fillsWidth, maxHeight: fillsHeight)
        }
      }
      #expect(placeDifferences(ours, expected) == [])
    }

    @available(macOS 13, *)
    @Test(arguments: [false, true], [FrameAlignmentCase.topLeading, .bottomTrailing])
    func anExplicitAlignmentPlacesTheStackInItsFrame(
      isInAPlainFrame: Bool, alignment: FrameAlignmentCase
    ) throws {
      let ours = try remotePicture {
        let row = remoteRow.frame(
          width: RemoteFloat(FramedStackSize.frameWidth),
          height: RemoteFloat(FramedStackSize.frameHeight), alignment: alignment.remote)
        if isInAPlainFrame {
          row.frame(
            width: RemoteFloat(FramedStackSize.outerWidth),
            height: RemoteFloat(FramedStackSize.outerHeight))
        } else {
          row
        }
      }

      let expected = try swiftUIPicture {
        let row = swiftUIRow.frame(
          width: FramedStackSize.frameWidth, height: FramedStackSize.frameHeight,
          alignment: alignment.swiftUI)
        if isInAPlainFrame {
          row.frame(width: FramedStackSize.outerWidth, height: FramedStackSize.outerHeight)
        } else {
          row
        }
      }
      #expect(placeDifferences(ours, expected) == [])
    }

    /// The gap alone is longer than what the frame leaves the second child.
    @available(macOS 13, *)
    @Test(arguments: StackDirection.allCases)
    func aStackLongerThanItsAlignedFrameStartsAtTheAlignment(direction: StackDirection) throws {
      let gap = FramedStackSize.redWidth / 2
      let ours = try remotePicture {
        switch direction {
        case .horizontal:
          RemoteHStack(spacing: gap) { remoteChildren }
            .frame(width: RemoteFloat(FramedStackSize.redWidth), alignment: .leading)
        case .vertical:
          RemoteVStack(spacing: gap) { remoteChildren }
            .frame(height: RemoteFloat(FramedStackSize.redHeight), alignment: .top)
        }
      }

      let expected = try swiftUIPicture {
        switch direction {
        case .horizontal:
          HStack(spacing: gap) { swiftUIChildren }
            .frame(width: FramedStackSize.redWidth, alignment: .leading)
        case .vertical:
          VStack(spacing: gap) { swiftUIChildren }
            .frame(height: FramedStackSize.redHeight, alignment: .top)
        }
      }
      #expect(placeDifferences(ours, expected, of: [.red]) == [])
    }

    @available(macOS 13, *)
    @Test(arguments: [FrameAlignmentCase.topLeading, .bottomTrailing])
    func aPlainFrameInAnAlignedFrameCentresItsStack(alignment: FrameAlignmentCase) throws {
      let ours = try remotePicture {
        remoteRow
          .frame(
            width: RemoteFloat(FramedStackSize.frameWidth),
            height: RemoteFloat(FramedStackSize.frameHeight)
          )
          .frame(
            width: RemoteFloat(FramedStackSize.outerWidth),
            height: RemoteFloat(FramedStackSize.outerHeight), alignment: alignment.remote)
      }

      let expected = try swiftUIPicture {
        swiftUIRow
          .frame(width: FramedStackSize.frameWidth, height: FramedStackSize.frameHeight)
          .frame(
            width: FramedStackSize.outerWidth, height: FramedStackSize.outerHeight,
            alignment: alignment.swiftUI)
      }
      #expect(placeDifferences(ours, expected) == [])
    }

    private var remoteRow: some RemoteView {
      StackPair(direction: .horizontal).remote { remoteChildren }
    }

    private var swiftUIRow: some View {
      StackPair(direction: .horizontal).swiftUI { swiftUIChildren }
    }

    @RemoteViewBuilder private func remote(
      _ order: Order, _ direction: StackDirection, _ stack: some RemoteView
    ) -> some RemoteView {
      let shape = RemoteShape.roundedRectangle(cornerRadius: FramedStackSize.cornerRadius)
      let padding = RemoteFloat(FramedStackSize.padding)
      let background = Paint.blue.remote
      switch order {
      case .paddingThenFrame: direction.framed(stack.padding(padding)).background(background)
      case .frameThenPadding: direction.framed(stack).padding(padding)
      case .clipThenFrame: direction.framed(stack.clipShape(shape)).background(background)
      case .frameThenClip: direction.framed(stack).background(background).clipShape(shape)
      case .frameThenWiderFrame: outerFramed(direction.framed(stack), direction)
      case .widerFrameThenFrame: direction.framed(outerFramed(stack, direction))
      case .frameThenFrameAcross:
        switch direction {
        case .horizontal:
          direction.framed(stack).frame(height: RemoteFloat(FramedStackSize.frameHeight))
        case .vertical:
          direction.framed(stack).frame(width: RemoteFloat(FramedStackSize.frameWidth))
        }
      }
    }

    @RemoteViewBuilder private func remote(
      _ unpainted: Unpainted, _ direction: StackDirection, _ stack: some RemoteView
    ) -> some RemoteView {
      switch unpainted {
      case .label: stack.accessibilityLabel("Inbox")
      case .zIndex: stack.zIndex(1)
      case .visibility: stack.visibility(.visible)
      case .emptyFrame: stack.frame(width: nil)
      case .frameAcross:
        switch direction {
        case .horizontal: stack.frame(height: RemoteFloat(FramedStackSize.frameHeight))
        case .vertical: stack.frame(width: RemoteFloat(FramedStackSize.frameWidth))
        }
      }
    }

    @ViewBuilder private func swiftUI(
      _ order: Order, _ direction: StackDirection, _ stack: some View
    ) -> some View {
      let shape = RoundedRectangle(cornerRadius: FramedStackSize.cornerRadius)
      let background = Paint.blue.swiftUI
      switch order {
      case .paddingThenFrame:
        direction.framed(stack.padding(FramedStackSize.padding)).background(background)
      case .frameThenPadding: direction.framed(stack).padding(FramedStackSize.padding)
      case .clipThenFrame: direction.framed(stack.clipShape(shape)).background(background)
      case .frameThenClip: direction.framed(stack).background(background).clipShape(shape)
      case .frameThenWiderFrame: outerFramed(direction.framed(stack), direction)
      case .widerFrameThenFrame: direction.framed(outerFramed(stack, direction))
      case .frameThenFrameAcross:
        switch direction {
        case .horizontal: direction.framed(stack).frame(height: FramedStackSize.frameHeight)
        case .vertical: direction.framed(stack).frame(width: FramedStackSize.frameWidth)
        }
      }
    }

    private func outerFramed(
      _ view: some RemoteView, _ direction: StackDirection
    ) -> some RemoteView {
      direction.remoteFrame(
        view, width: RemoteFloat(FramedStackSize.outerWidth),
        height: RemoteFloat(FramedStackSize.outerHeight))
    }

    private func outerFramed(_ view: some View, _ direction: StackDirection) -> some View {
      direction.swiftUIFrame(
        view, width: FramedStackSize.outerWidth, height: FramedStackSize.outerHeight)
    }
  }
#endif
