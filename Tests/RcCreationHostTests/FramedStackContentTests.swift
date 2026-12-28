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
