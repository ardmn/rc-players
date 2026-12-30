#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcCreation
  import RcCreationAppleUI
  import SwiftUI
  import Testing

  /// A framed stack where authors put one: in a view of their own, a condition, a button, a scroll
  /// view, a row of a section.
  @MainActor @Suite struct FramedStackPlaceTests {
    enum Place: CaseIterable {
      case customView, erased, authorsModifier, swiftCondition, playTimeCondition,
        shownWhilePlaying,
        buttonLabel, besideAView
    }

    private struct RemoteStack: RemoteView {
      let direction: StackDirection
      var body: some RemoteView { StackPair(direction: direction).remote { remoteChildren } }
    }

    private struct ExactFrame: RemoteViewModifier {
      let direction: StackDirection
      func body(content: Content) -> some RemoteView { direction.framed(content) }
    }

    private struct LabelOnly: RemoteButtonStyle {
      func makeBody(configuration: Configuration) -> some RemoteView { configuration.label }
    }

    @available(macOS 13, *)
    @Test(arguments: StackDirection.allCases, Place.allCases)
    func aFramedStackIsCentredWhereverItStands(direction: StackDirection, place: Place) throws {
      let ours = try remotePicture { remote(place, direction) }

      let expected = try swiftUIPicture {
        let stack = StackPair(direction: direction)
        let framedStack = direction.swiftUIFrame(
          stack.swiftUI { swiftUIChildren }, width: FramedStackSize.frameWidth,
          height: FramedStackSize.frameHeight)
        if place == .besideAView {
          stack.swiftUI {
            framedStack
            Paint.blue.swiftUIChild
          }
        } else {
          framedStack
        }
      }
      #expect(placeDifferences(ours, expected) == [])
    }

    /// The usual spacing of a column, at each edge across the stack.
    @available(macOS 13, *)
    @Test(arguments: StackDirection.allCases, CrossAlignment.allCases)
    func aStackWithoutAGapStandsInTheMiddleOfBothLengths(
      direction: StackDirection, alignment: CrossAlignment
    ) throws {
      let stack = StackPair(direction: direction, alignment: alignment, spacing: 0)
      let ours = try remotePicture {
        StackFrame.widthAndHeight.remote(stack.remote { remoteChildren })
      }

      let expected = try swiftUIPicture {
        StackFrame.widthAndHeight.swiftUI(stack.swiftUI { swiftUIChildren }, horizontal: .center)
      }
      #expect(placeDifferences(ours, expected) == [])
    }

    @RemoteViewBuilder private func remote(
      _ place: Place, _ direction: StackDirection
    ) -> some RemoteView {
      let isShown = RemoteBool(RemoteVariable("isShown", default: true))
      let isFramed = true
      let stack = StackPair(direction: direction).remote { remoteChildren }
      switch place {
      case .customView: direction.framed(RemoteStack(direction: direction))
      case .erased: direction.framed(AnyRemoteView(stack))
      case .authorsModifier: stack.modifier(ExactFrame(direction: direction))
      case .swiftCondition: if isFramed { direction.framed(stack) } else { stack }
      case .playTimeCondition: RemoteIf(isShown) { direction.framed(stack) }
      case .shownWhilePlaying: direction.framed(stack).visible(if: isShown)
      case .buttonLabel:
        RemoteButton(action: .host(id: 1)) { direction.framed(stack) }.buttonStyle(LabelOnly())
      case .besideAView:
        StackPair(direction: direction).remote {
          direction.framed(stack)
          Paint.blue.remoteChild
        }
      }
    }

    @Test(arguments: StackDirection.allCases)
    func aFramedStackIsCentredInAScrollView(direction: StackDirection) throws {
      let stack = StackPair(direction: direction)
      let (width, height) = (FramedStackSize.outerWidth, FramedStackSize.outerHeight)

      let ours = try remotePicture {
        let framedStack = direction.remoteFrame(
          stack.remote { remoteChildren }, width: RemoteFloat(width), height: RemoteFloat(height))
        RemoteScrollView(direction == .horizontal ? .horizontal : .vertical) { framedStack }
          .frame(
            width: RemoteFloat(FramedStackSize.frameWidth),
            height: RemoteFloat(FramedStackSize.frameHeight))
      }

      let expected = try hostedSwiftUIPicture {
        ScrollView(direction == .horizontal ? .horizontal : .vertical, showsIndicators: false) {
          direction.swiftUIFrame(stack.swiftUI { swiftUIChildren }, width: width, height: height)
        }
        .frame(width: FramedStackSize.frameWidth, height: FramedStackSize.frameHeight)
      }
      #expect(placeDifferences(ours, expected, along: direction) == [])
    }

    /// The exact frame is the scroll view's, not a stack's: SwiftUI starts short content at the edge.
    @Test(arguments: StackDirection.allCases)
    func shortContentStartsAtTheEdgeOfAFramedScrollView(direction: StackDirection) throws {
      let stack = StackPair(direction: direction)

      let ours = try remotePicture {
        RemoteScrollView(direction == .horizontal ? .horizontal : .vertical) {
          stack.remote { remoteChildren }
        }
        .frame(
          width: RemoteFloat(FramedStackSize.frameWidth),
          height: RemoteFloat(FramedStackSize.frameHeight))
      }

      let expected = try hostedSwiftUIPicture {
        ScrollView(direction == .horizontal ? .horizontal : .vertical, showsIndicators: false) {
          stack.swiftUI { swiftUIChildren }
        }
        .frame(width: FramedStackSize.frameWidth, height: FramedStackSize.frameHeight)
      }
      #expect(placeDifferences(ours, expected, along: direction) == [])
    }

    /// As the rows in `RemoteSectionRowTests`: 16 points from the section's edge.
    private static let rowInset: CGFloat = 16

    @Test func aRowOfAGivenHeightStillStartsAtTheSectionsInset() throws {
      let row = RemoteHStack { remoteChildren }.frame(
        height: RemoteFloat(FramedStackSize.frameHeight))

      let picture = try remotePicture { RemoteSection { row } }

      let red = try #require(picture.bounds(of: .red))
      #expect(red.minX == Self.rowInset)
    }

    /// SwiftUI's background fills the inner frame. Two frames of one view make one component, so ours
    /// fills the outer one, with and without the box.
    @available(macOS 13, *)
    @Test(arguments: StackDirection.allCases)
    func aStackIsCentredInTwoFramesWithABackgroundBetweenThem(direction: StackDirection) throws {
      let stack = StackPair(direction: direction)
      let (width, height) = (FramedStackSize.outerWidth, FramedStackSize.outerHeight)

      let ours = try remotePicture {
        direction.remoteFrame(
          direction.framed(stack.remote { remoteChildren }).background(Paint.blue.remote),
          width: RemoteFloat(width), height: RemoteFloat(height))
      }

      let expected = try swiftUIPicture {
        direction.swiftUIFrame(
          direction.framed(stack.swiftUI { swiftUIChildren }).background(Paint.blue.swiftUI),
          width: width, height: height)
      }
      #expect(placeDifferences(ours, expected, of: [.red, .green]) == [])
      withKnownIssue { #expect(placeDifferences(ours, expected, of: [.blue]) == []) }
    }

    /// Centred along its height only: across it the row still starts where the list puts it.
    @Test func aColumnOfAGivenHeightStillStartsAtTheSectionsInset() throws {
      let row = RemoteVStack(alignment: .leading, spacing: FramedStackSize.spacing) {
        remoteChildren
      }
      .frame(height: RemoteFloat(FramedStackSize.frameHeight))

      let picture = try remotePicture { RemoteSection { row } }

      let red = try #require(picture.bounds(of: .red))
      #expect(red.minX == Self.rowInset)
    }

    private nonisolated static let childrenWidth =
      FramedStackSize.redWidth + FramedStackSize.spacing + FramedStackSize.greenWidth

    /// The frame starts at the inset, and the children stand in its middle.
    @Test(arguments: [childrenWidth, FramedStackSize.frameWidth])
    func aRowOfItsOwnWidthCentresItsChildrenInThatWidth(width: Double) throws {
      let row = RemoteHStack(spacing: FramedStackSize.spacing) { remoteChildren }
        .frame(width: RemoteFloat(width))

      let picture = try remotePicture { RemoteSection { row } }

      let red = try #require(picture.bounds(of: .red))
      let margin = CGFloat(width - Self.childrenWidth) / 2
      #expect(red.minX == Self.rowInset + margin)
    }

    @Test func aRowOfTheListsWidthStartsAtTheSectionsInset() throws {
      let row = RemoteHStack { remoteChildren }.listRowWidth()

      let picture = try remotePicture { RemoteSection { row } }

      let red = try #require(picture.bounds(of: .red))
      #expect(red.minX == Self.rowInset)
    }
  }

  /// SwiftUI's picture of `view` in a window that stays off screen: `ImageRenderer` draws no
  /// scroll view.
  @MainActor private func hostedSwiftUIPicture(
    @ViewBuilder _ view: () -> some View
  ) throws -> ScenePicture {
    let host = NSHostingView(
      rootView: view().frame(
        width: FrameCanvas.width, height: FrameCanvas.height, alignment: .topLeading))
    host.frame = NSRect(x: 0, y: 0, width: FrameCanvas.width, height: FrameCanvas.height)
    let window = NSWindow(
      contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    defer {
      window.contentView = nil
      window.close()
    }
    host.layoutSubtreeIfNeeded()
    let bitmap = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: FrameCanvas.pixelWidth,
        pixelsHigh: FrameCanvas.pixelHeight, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
        bitsPerPixel: 0))
    bitmap.size = host.bounds.size
    host.cacheDisplay(in: host.bounds, to: bitmap)
    return try ScenePicture(try #require(bitmap.cgImage))
  }
#endif
