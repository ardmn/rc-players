#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcCreation
  import SwiftUI
  import Testing

  /// Every frame, content and alignment of a stack: its children stand where SwiftUI puts them.
  @MainActor @Suite struct FramedStackSpaceTests {
    struct Scene: Sendable, CustomTestStringConvertible {
      let direction: StackDirection
      let frame: StackFrame
      let children: StackChildren
      let alignment: CrossAlignment

      var testDescription: String { "\(direction) \(children) in \(frame), across \(alignment)" }

      /// The frame has room in the direction of the children, and nothing in the stack takes it.
      var hasFreeRoomInAnExactFrame: Bool {
        frame.isExact(along: direction) && !children.haveASpacer
      }

      /// Whether a box places the whole stack: it has gaps in an exact frame. The players share a
      /// row's room between its spacers only without gaps.
      private var isPlacedByABox: Bool {
        frame.isExact(along: direction) && !(direction == .horizontal && children.haveASpacer)
      }

      /// Both directions, except for an `alignment` to an edge of a frame that is the stack's own
      /// size: see the known issue below.
      var comparedDirection: StackDirection? {
        alignment != .center && frame.isSet(across: direction) && !isPlacedByABox ? direction : nil
      }

      private var stack: StackPair { StackPair(direction: direction, alignment: alignment) }

      // Each stack holds its children directly: a spacer inside a `switch` is not a plain spacer.
      @MainActor @RemoteViewBuilder var remote: some RemoteView {
        switch children {
        case .one: framed(stack.remote { Paint.red.remoteChild })
        case .several: framed(stack.remote { remoteChildren })
        case .spacerBetween:
          framed(
            stack.remote {
              Paint.red.remoteChild
              RemoteSpacer()
              Paint.green.remoteChild
            })
        case .spacerFirst:
          framed(
            stack.remote {
              RemoteSpacer()
              Paint.red.remoteChild
            })
        }
      }

      private func framed(_ stack: some RemoteView) -> some RemoteView {
        frame.remote(stack).background(Paint.blue.remote)
      }

      @MainActor var swiftUI: some View { swiftUI(horizontal: .center) }

      /// `horizontal` is where the frame puts a stack narrower than itself.
      @MainActor @ViewBuilder func swiftUI(horizontal: HorizontalAlignment) -> some View {
        switch children {
        case .one: framed(horizontal, stack.swiftUI { Paint.red.swiftUIChild })
        case .several: framed(horizontal, stack.swiftUI { swiftUIChildren })
        case .spacerBetween:
          framed(
            horizontal,
            stack.swiftUI {
              Paint.red.swiftUIChild
              Spacer()
              Paint.green.swiftUIChild
            })
        case .spacerFirst:
          framed(
            horizontal,
            stack.swiftUI {
              Spacer()
              Paint.red.swiftUIChild
            })
        }
      }

      private func framed(_ horizontal: HorizontalAlignment, _ stack: some View) -> some View {
        frame.swiftUI(stack, horizontal: horizontal).background(Paint.blue.swiftUI)
      }
    }

    nonisolated static let scenes = StackDirection.allCases.flatMap { direction in
      StackFrame.allCases.flatMap { frame in
        StackChildren.allCases.flatMap { children in
          CrossAlignment.allCases.map {
            Scene(direction: direction, frame: frame, children: children, alignment: $0)
          }
        }
      }
    }

    @available(macOS 13, *)
    @Test(arguments: scenes.filter(\.hasFreeRoomInAnExactFrame))
    func aStackStandsInTheMiddleOfItsExactFrame(scene: Scene) throws {
      let ours = try remotePicture { scene.remote }

      let expected = try swiftUIPicture { scene.swiftUI }
      #expect(placeDifferences(ours, expected, along: scene.comparedDirection) == [])
    }

    /// A row that only fills its width keeps its children at the leading edge, as SwiftUI's
    /// `frame(maxWidth: .infinity, alignment: .leading)`; SwiftUI's plain one centres them.
    @available(macOS 13, *)
    @Test(arguments: scenes.filter { !$0.hasFreeRoomInAnExactFrame })
    func aStackWithNoFreeRoomInAnExactFrameKeepsItsPlace(scene: Scene) throws {
      let ours = try remotePicture { scene.remote }

      let expected = try swiftUIPicture {
        scene.swiftUI(horizontal: scene.direction == .horizontal ? .leading : .center)
      }
      #expect(placeDifferences(ours, expected, along: scene.comparedDirection) == [])
    }

    /// A frame across the stack's direction is the stack's own size here, so `alignment` counts
    /// from the frame's edge; SwiftUI centres the stack as a block.
    @available(macOS 13, *)
    @Test(arguments: StackDirection.allCases, [CrossAlignment.start, .end])
    func aStackAlignedToAnEdgeStandsAcrossItsFrameAsInSwiftUI(
      direction: StackDirection, alignment: CrossAlignment
    ) throws {
      let scene = Scene(
        direction: direction, frame: direction == .horizontal ? .height : .width,
        children: .several, alignment: alignment)
      let ours = try remotePicture { scene.remote }

      let expected = try swiftUIPicture { scene.swiftUI }
      withKnownIssue {
        #expect(placeDifferences(ours, expected) == [])
      }
    }
  }
#endif
