#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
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

    @Test func aRowKeepsTheWidthOfItsView() throws {
      let box = try #require(try picture(of: child).bounds(of: .red))

      #expect(box.minX == Self.rowInset)
      #expect(box.width == Self.childWidth)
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

    /// SwiftUI centres the 40-point child in the plain 100-point frame, which ends the 140-point one.
    @Test func aPlainFrameInsideAnAlignedRowStillCentresARoundedBackground() throws {
      let row = child.background(Paint.blue.remote, in: .roundedRectangle(cornerRadius: 4))
        .frame(width: 100)
        .frame(width: 140, alignment: .trailing)

      let box = try #require(try picture(of: row).bounds(of: .red))

      #expect(box.minX == Self.rowInset + (140 - 100) + (100 - Self.childWidth) / 2)
    }

    /// SwiftUI's frame centres the background, and the row is as wide as the section.
    @Test func aRowWithAWidthOfItsOwnStillCentresARoundedBackground() throws {
      let row = child.background(Paint.blue.remote, in: .roundedRectangle(cornerRadius: 4))
        .frame(maxWidth: .infinity)

      let box = try #require(try picture(of: row).bounds(of: .red))

      #expect(box.midX == Self.sectionWidth / 2)
    }

    /// A frame of a height alone leaves the row's place across to the section.
    @Test func aRowWithAHeightOfItsOwnStartsAtTheRowsInset() throws {
      let row = child.background(Paint.blue.remote, in: .roundedRectangle(cornerRadius: 4))
        .frame(height: 44)

      let box = try #require(try picture(of: row).bounds(of: .red))

      #expect(box.minX == Self.rowInset)
    }

    /// A column's own alignment is for its children and not for the column in the row.
    @Test func aTrailingColumnOfOneStartsAtTheRowsInset() throws {
      let row = RemoteVStack(alignment: .trailing, spacing: 4) { child }.frame(height: 50)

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

    @Test(arguments: [RemoteAlignment.leading, nil], [20, 100, 180])
    func aButtonRowWithALabelOfItsOwnWidthIsTappedOverItsWholeWidth(
      alignment: RemoteAlignment?, x: CGFloat
    ) throws {
      let receivers = try tapReceivers(at: CGPoint(x: x, y: 20)) {
        RemoteSection {
          RemoteButton(action: .host(id: 1)) {
            if let alignment {
              child.frame(width: 60, alignment: alignment)
            } else {
              RemoteHStack { child }.frame(width: 60)
            }
          }
        }
      }

      #expect(receivers == 1)
    }

    /// Each way a row's button may be hidden and still keep its place.
    enum Hiding: CaseIterable { case hidden, variable }

    @Test(arguments: Hiding.allCases)
    func aHiddenButtonRowIsNotTapped(hiding: Hiding) throws {
      let button = RemoteButton(action: .host(id: 1)) {
        RemoteHStack { child }.frame(width: 60)
      }

      let receivers = try tapReceivers(at: CGPoint(x: 100, y: 20)) {
        RemoteSection {
          switch hiding {
          case .hidden: button.visibility(.invisible)
          case .variable:
            button.visibility(RemoteVariable<RemoteVisibility>("shown", default: .invisible))
          }
        }
      }

      #expect(receivers == 0)
    }

    @Test func aButtonRowKeepsItsDescriptionOverAGestureInItsLabel() throws {
      let player = try LivePlayer {
        RemoteSection {
          RemoteButton(action: .host(id: 1)) {
            RemoteText("Inbox").frame(width: 60, alignment: .leading).onTapGesture(.host(id: 2))
          }
          .accessibilityValue("3 unread")
        }
      }
      defer { player.close() }

      let row = try #require(player.pressedElements().first)

      #expect(row.role == NSAccessibility.Role.button.rawValue)
      #expect(row.stateValue == "3 unread")
      #expect(row.events == [1])
    }

    enum ButtonFrame: CaseIterable { case none, centred, leading, ofItsLabel }

    struct LabelWithAGesture: RemoteView {
      let isDescribedOutside: Bool

      var body: some RemoteView {
        if isDescribedOutside {
          RemoteText("Inbox").onTapGesture(.host(id: 2)).accessibilityLabel("Mail")
        } else {
          RemoteText("Inbox").accessibilityLabel("Mail").onTapGesture(.host(id: 2))
        }
      }
    }

    enum LabelVisibility: CaseIterable { case notSet, visible, fromAVariable }

    private nonisolated static let labelForms = [false, true].flatMap { isDescribedOutside in
      LabelVisibility.allCases.map { (isDescribedOutside: isDescribedOutside, visibility: $0) }
    }

    /// Whatever frames the button, the words of a label with its own gesture are read once.
    @Test(arguments: ButtonFrame.allCases, labelForms)
    func aButtonRowReadsALabelWithItsOwnGestureOnce(
      frame: ButtonFrame, form: (isDescribedOutside: Bool, visibility: LabelVisibility)
    ) throws {
      let label = LabelWithAGesture(isDescribedOutside: form.isDescribedOutside)

      let labels =
        switch form.visibility {
        case .notSet: try labelsRead(ofRowWith: label, frame)
        case .visible: try labelsRead(ofRowWith: label.visibility(.visible), frame)
        case .fromAVariable:
          try labelsRead(
            ofRowWith: label.visibility(
              RemoteVariable("shown", default: RemoteVisibility.visible)), frame)
        }

      #expect(labels == ["Mail, Inbox"])
    }

    private func labelsRead(ofRowWith label: some RemoteView, _ frame: ButtonFrame) throws
      -> [String?]
    {
      let player = try LivePlayer {
        RemoteSection {
          switch frame {
          case .none: RemoteButton(action: .host(id: 1)) { label }
          case .centred: RemoteButton(action: .host(id: 1)) { label }.frame(width: 100)
          case .leading:
            RemoteButton(action: .host(id: 1)) { label }.frame(width: 100, alignment: .leading)
          case .ofItsLabel: RemoteButton(action: .host(id: 1)) { label.frame(width: 100) }
          }
        }
      }
      defer { player.close() }

      return player.pressedElements().map(\.label)
    }

    /// Whatever the width of its label, a press runs the gesture around the button too, once.
    @Test(arguments: [nil, 60])
    func aButtonRowRunsTheGestureAroundItsButton(labelWidth: RemoteFloat?) throws {
      let player = try LivePlayer {
        RemoteSection {
          RemoteButton(action: .host(id: 1)) {
            if let labelWidth {
              RemoteHStack { child }.frame(width: labelWidth)
            } else {
              RemoteHStack { child }
            }
          }
          .onTapGesture(.host(id: 2))
        }
      }
      defer { player.close() }

      let row = try #require(player.pressedElements().first)

      #expect(row.events.sorted() == [1, 2])
    }

    /// The label's frame is seen, so its value is read, whatever stands around the frame.
    @Test(arguments: [nil, RemoteFloat(0), 4])
    func aButtonRowReadsTheValueOfItsLabelsFrameAroundAHiddenView(padding: RemoteFloat?) throws {
      let label = RemoteText("Detail").visibility(.invisible)
        .frame(width: 100, height: 60, alignment: .trailing).accessibilityValue("on")
      let player = try LivePlayer {
        RemoteSection {
          RemoteButton(action: .host(id: 1)) {
            if let padding { label.padding(padding) } else { label }
          }
          .accessibilityLabel("Row")
        }
      }
      defer { player.close() }

      let rows = player.pressedElements()

      #expect(rows.map(\.label) == ["Row"])
      #expect(rows.map(\.stateValue) == ["on"])
      #expect(rows.map(\.events) == [[1]])
    }

    /// The frame of a label is seen, also when only the player knows it, and its text is not. The
    /// button's own frames change nothing in that.
    @Test(arguments: [false, true], [0, 1, 2])
    func aButtonRowReadsTheValueOfAShownFrameAroundAHiddenView(
      isVariable: Bool, buttonFrames: Int
    ) throws {
      let shown = RemoteVariable("shown", default: RemoteVisibility.visible)
      let label = RemoteText("Detail").visibility(.invisible)
        .frame(width: 100, height: 60, alignment: .trailing).accessibilityValue("on")
      let button = RemoteButton(action: .host(id: 1)) {
        if isVariable { label.visibility(shown) } else { label.visibility(.visible) }
      }
      .accessibilityLabel("Row")
      let player = try LivePlayer {
        RemoteSection {
          switch buttonFrames {
          case 0: button
          case 1: button.frame(width: 140)
          default: button.frame(width: 140).frame(width: 160)
          }
        }
      }
      defer { player.close() }

      let rows = player.pressedElements()

      #expect(rows.map(\.label) == ["Row"])
      #expect(rows.map(\.stateValue) == ["on"])
      #expect(rows.map(\.events) == [[1]])
    }

    /// A frame's description stands for that of the view in it, whether the view is shown or not.
    @Test(arguments: [RemoteVisibility.visible, .invisible])
    func aButtonRowReadsTheOuterLabelOfAFrameAndItsView(shown: RemoteVisibility) throws {
      let player = try LivePlayer {
        RemoteSection {
          RemoteButton(action: .host(id: 1)) {
            child.accessibilityLabel("Inner")
              .visibility(RemoteVariable("shown", default: shown))
              .frame(width: 100, height: 60, alignment: .trailing)
              .accessibilityLabel("Outer").visibility(.visible)
          }
        }
      }
      defer { player.close() }

      let rows = player.pressedElements()

      #expect(rows.map(\.label) == ["Outer"])
      #expect(rows.map(\.events) == [[1]])
    }

    /// The label hides with what describes it; the button and its row stay.
    @Test func aButtonRowDoesNotReadTheValueOfAHiddenLabel() throws {
      let player = try LivePlayer {
        RemoteSection {
          RemoteButton(action: .host(id: 1)) {
            RemoteText("Detail").frame(width: 100, height: 60, alignment: .trailing)
              .accessibilityValue("on").visibility(.invisible)
          }
          .accessibilityLabel("Row")
        }
      }
      defer { player.close() }

      let rows = player.pressedElements()

      #expect(rows.map(\.label) == ["Row"])
      #expect(rows.map(\.stateValue) == [nil])
      #expect(rows.map(\.events) == [[1]])
    }

    @Test func aButtonInAFrameOfItsOwnIsTappedOverTheWholeRow() throws {
      let button = RemoteButton(action: .host(id: 1)) { child }.frame(width: 100)

      let receivers = try tapReceivers(at: CGPoint(x: 180, y: 20)) { RemoteSection { button } }

      #expect(receivers == 1)
    }
  }
#endif
