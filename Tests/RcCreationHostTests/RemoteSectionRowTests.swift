#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import CoreGraphics
  import RcCreation
  import RcCreationAppleUI
  import Testing

  /// Rows of a `RemoteSection` stand as in SwiftUI's inset-grouped `List`: 16 points from its
  /// edges, whatever frames the row has of its own.
  @MainActor @Suite struct RemoteSectionRowTests {
    private static let rowInset: CGFloat = 16
    private static let childWidth: CGFloat = 40
    private static let sectionWidth = CGFloat(FrameCanvas.width)

    private var child: some RemoteView {
      Paint.red.remote.frame(width: RemoteFloat(Self.childWidth), height: 20)
    }

    private func picture<Row: RemoteView>(of row: Row) throws -> ScenePicture {
      try remotePicture { RemoteSection { row } }
    }

    @Test func anAlignedRowNarrowerThanTheSectionStartsAtTheRowsInset() throws {
      let row = child.frame(width: 100, alignment: .leading)

      let box = try #require(try picture(of: row).bounds(of: .red))

      #expect(box.minX == Self.rowInset)
      #expect(box.width == Self.childWidth)
    }

    @Test func anAlignedRowOfAGivenHeightStartsAtTheRowsInset() throws {
      let row = child.frame(height: 44, alignment: .leading)

      let box = try #require(try picture(of: row).bounds(of: .red))

      #expect(box.minX == Self.rowInset)
    }

    @Test(arguments: [RemoteAlignment.leading, nil])
    func aRowOnARoundedBackgroundStartsAtTheRowsInset(alignment: RemoteAlignment?) throws {
      let shape = RemoteShape.roundedRectangle(cornerRadius: 4)
      let row =
        if let alignment {
          AnyRemoteView(
            child.frame(width: 100, alignment: alignment).background(Paint.blue.remote, in: shape))
        } else {
          AnyRemoteView(child.background(Paint.blue.remote, in: shape))
        }

      let box = try #require(try picture(of: row).bounds(of: .red))

      #expect(box.minX == Self.rowInset)
    }

    @Test func aRowWithASpacerReachesBothInsets() throws {
      let row = RemoteHStack {
        child
        RemoteSpacer()
        Paint.green.remote.frame(width: RemoteFloat(Self.childWidth), height: 20)
      }

      let picture = try picture(of: row)
      let leading = try #require(picture.bounds(of: .red))
      let trailing = try #require(picture.bounds(of: .green))

      #expect(leading.minX == Self.rowInset)
      #expect(trailing.maxX == Self.sectionWidth - Self.rowInset)
    }

    @Test func aRowsOwnTrailingFrameStillReachesTheTrailingInset() throws {
      let row = child.frame(maxWidth: .infinity, alignment: .trailing)

      let box = try #require(try picture(of: row).bounds(of: .red))

      #expect(box.maxX == Self.sectionWidth - Self.rowInset)
    }

    @Test func aRowThatSpreadsItsMembersReachesBothInsets() throws {
      let row = RemoteHStack(distribution: .spaceBetween) {
        child
        Paint.green.remote.frame(width: RemoteFloat(Self.childWidth), height: 20)
      }

      let picture = try picture(of: row)
      let leading = try #require(picture.bounds(of: .red))
      let trailing = try #require(picture.bounds(of: .green))

      #expect(leading.minX == Self.rowInset)
      #expect(trailing.maxX == Self.sectionWidth - Self.rowInset)
    }

    /// iOS's list row is tapped anywhere between its insets.
    @Test(arguments: [20, 100, 180])
    func aButtonRowIsTappedOverItsWholeWidth(x: CGFloat) throws {
      let receivers = try tapReceivers(at: CGPoint(x: x, y: 20)) {
        RemoteSection { RemoteButton("Go", action: .host(id: 1)) }
      }

      #expect(receivers > 0)
    }
  }
#endif
