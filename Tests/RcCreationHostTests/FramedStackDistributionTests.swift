#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcCreation
  import SwiftUI
  import Testing

  /// A `distribution` the author wrote wins over the centring of the frame.
  @MainActor @Suite struct FramedStackDistributionTests {
    enum Distribution: CaseIterable {
      case start, center, end, spaceBetween

      var horizontal: RemoteHorizontalDistribution {
        switch self {
        case .start: .leading
        case .center: .center
        case .end: .trailing
        case .spaceBetween: .spaceBetween
        }
      }

      var vertical: RemoteVerticalDistribution {
        switch self {
        case .start: .top
        case .center: .center
        case .end: .bottom
        case .spaceBetween: .spaceBetween
        }
      }

      /// The alignment of SwiftUI's frame that leaves the free room on the same side.
      func frameAlignment(along direction: StackDirection) -> Alignment {
        switch (self, direction) {
        case (.start, .horizontal), (.spaceBetween, .horizontal): .leading
        case (.end, .horizontal): .trailing
        case (.start, .vertical), (.spaceBetween, .vertical): .top
        case (.end, .vertical): .bottom
        case (.center, _): .center
        }
      }
    }

    @available(macOS 13, *)
    @Test(arguments: StackDirection.allCases, Distribution.allCases)
    func severalChildrenFollowTheDistribution(
      direction: StackDirection, distribution: Distribution
    ) throws {
      let ours = try remotePicture {
        framedStack(direction, distribution) { remoteChildren }
      }

      let expected = try swiftUIPicture {
        direction.swiftUIFrame(
          StackPair(direction: direction).swiftUI {
            Paint.red.swiftUIChild
            if distribution == .spaceBetween { Spacer(minLength: 0) }
            Paint.green.swiftUIChild
          },
          width: FramedStackSize.frameWidth, height: FramedStackSize.frameHeight,
          alignment: distribution.frameAlignment(along: direction))
      }
      #expect(placeDifferences(ours, expected) == [])
    }

    @available(macOS 13, *)
    @Test(arguments: StackDirection.allCases, Distribution.allCases)
    func oneChildFollowsTheDistribution(
      direction: StackDirection, distribution: Distribution
    ) throws {
      let ours = try remotePicture {
        framedStack(direction, distribution) { Paint.red.remoteChild }
      }

      let expected = try swiftUIPicture {
        direction.swiftUIFrame(
          Paint.red.swiftUIChild, width: FramedStackSize.frameWidth,
          height: FramedStackSize.frameHeight,
          alignment: distribution.frameAlignment(along: direction))
      }
      #expect(placeDifferences(ours, expected) == [])
    }

    @available(macOS 13, *)
    @Test(arguments: [Distribution.start, .center, .end])
    func aRowThatFillsTheWidthFollowsTheDistribution(distribution: Distribution) throws {
      let ours = try remotePicture {
        RemoteHStack(spacing: FramedStackSize.spacing, distribution: distribution.horizontal) {
          remoteChildren
        }
        .frame(maxWidth: .infinity)
      }

      let expected = try swiftUIPicture {
        HStack(spacing: FramedStackSize.spacing) { swiftUIChildren }
          .frame(maxWidth: .infinity, alignment: distribution.frameAlignment(along: .horizontal))
      }
      #expect(placeDifferences(ours, expected) == [])
    }

    @RemoteViewBuilder private func framedStack(
      _ direction: StackDirection, _ distribution: Distribution,
      @RemoteViewBuilder children: () -> some RemoteView
    ) -> some RemoteView {
      let spacing = FramedStackSize.spacing
      switch direction {
      case .horizontal:
        RemoteHStack(spacing: spacing, distribution: distribution.horizontal) { children() }
          .frame(width: RemoteFloat(FramedStackSize.frameWidth))
      case .vertical:
        RemoteVStack(spacing: spacing, distribution: distribution.vertical) { children() }
          .frame(height: RemoteFloat(FramedStackSize.frameHeight))
      }
    }
  }
#endif
