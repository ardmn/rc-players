#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcCreation
  import SwiftUI
  import Testing

  /// Framed stacks inside framed stacks.
  extension FramedStackContentTests {
    /// Each way a stack can hold one view.
    enum OneChild: CaseIterable {
      case view, ownView, branch, falseBranch, loop, optional, withEmptySwitch, environmentReader
      case tapped, ownErasedView, erasedEnvironmentReader

      /// How many framed stacks around one another a document can hold of the players' 256 levels.
      /// The two that hold fewer write a stack of their own around the view.
      var depth: Int {
        switch self {
        case .ownView, .environmentReader: 50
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
      let depth = OneChild.view.depth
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
  }
#endif
