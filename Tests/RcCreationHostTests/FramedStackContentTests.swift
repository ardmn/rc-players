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

    /// The weight of a spacer that is gone takes none of the frame's room.
    @available(macOS 13, *)
    @Test(arguments: StackDirection.allCases)
    func aSpacerThatIsGoneLeavesTheOthersCentred(direction: StackDirection) throws {
      let stack = StackPair(direction: direction)

      let ours = try remotePicture {
        direction.framed(
          stack.remote {
            Paint.red.remoteChild
            RemoteSpacer().visibility(.gone)
            Paint.green.remoteChild
          })
      }

      let expected = try swiftUIPicture {
        direction.framed(stack.swiftUI { swiftUIChildren })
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
