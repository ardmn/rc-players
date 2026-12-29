#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcCreation
  import RcCreationAppleUI
  import RcNativePlayerUIKit
  import Testing

  /// A stack that a box centres in its frame is read and pressed as the one element it is without
  /// the box: all its words and all its actions stay together.
  @MainActor @Suite struct FramedStackElementTests {
    private static let innerAction = 1
    private static let outerAction = 2
    private static let innerValue = "3 unread"
    private static let outerLabel = "Inbox"

    enum Reading: CaseIterable {
      case asOneElement, childrenIgnored, childrenCombined
    }

    @Test(arguments: StackDirection.allCases, Reading.allCases)
    func wordsAndActionsStayTogether(direction: StackDirection, reading: Reading) throws {
      let centred = try elements(direction, isAtStart: false, reading: reading)
      let withoutBox = try elements(direction, isAtStart: true, reading: reading)

      #expect(centred == withoutBox)
      let element = try #require(centred.first { $0.label.contains(Self.outerLabel) })
      #expect(element.stateValue == Self.innerValue)
      #expect(element.events.sorted() == [Self.innerAction, Self.outerAction])
    }

    /// The frames around a view in a button's label, the innermost first.
    enum DetailFrames: CaseIterable {
      case aligned, twoAligned, plainAroundAligned
    }

    /// `.contain` leaves the views of a button's label elements of their own beside the row's.
    /// So does one that a variable may hide, while it is shown.
    @Test(arguments: DetailFrames.allCases, [false, true])
    func aFramedViewInARowButtonsLabelKeepsItsWordsAndItsAction(
      frames: DetailFrames, mayHide: Bool
    ) throws {
      let (rowAction, rowLabel, rowValue) = (3, "Row", "3")
      let player = try LivePlayer {
        RemoteSection {
          RemoteButton(action: .host(id: rowAction)) { framedDetail(frames, mayHide: mayHide) }
            .accessibilityLabel(RemoteString(rowLabel)).accessibilityValue(RemoteString(rowValue))
            .accessibilityElement(children: .contain)
        }
      }
      defer { player.close() }

      let found = player.pressedElements()

      let detail = try #require(found.first { $0.events == [Self.innerAction] }, "\(found)")
      #expect(detail.label == Self.outerLabel)
      #expect(detail.stateValue == Self.innerValue)
      #expect(detail.role == NSAccessibility.Role.checkBox.rawValue)
      let row = try #require(found.first { $0.events == [rowAction] }, "\(found)")
      #expect(row.label == rowLabel)
      #expect(row.stateValue == rowValue)
    }

    @RemoteViewBuilder private func framedDetail(
      _ frames: DetailFrames, mayHide: Bool
    ) -> some RemoteView {
      let square = square(mayHide: mayHide)
      let alignedSquare = square.frame(width: 60, height: 40, alignment: .leading)
      switch frames {
      case .aligned: detail(square).frame(width: 100, height: 60, alignment: .leading)
      case .twoAligned: detail(alignedSquare).frame(width: 100, height: 60, alignment: .trailing)
      case .plainAroundAligned: detail(alignedSquare).frame(width: 100, height: 60)
      }
    }

    @RemoteViewBuilder private func square(mayHide: Bool) -> some RemoteView {
      let square = RemoteColor.red.frame(width: 20, height: 20)
      if mayHide {
        square.visibility(RemoteVariable("shown", default: RemoteVisibility.visible))
      } else {
        square
      }
    }

    private func detail(_ view: some RemoteView) -> some RemoteView {
      view.accessibilityRole(.toggle)
        .accessibilityValue(RemoteString(Self.innerValue))
        .accessibilityLabel(RemoteString(Self.outerLabel))
        .onTapGesture(.host(id: Self.innerAction))
    }

    /// Pressed as far as the stack is without the box, also in the padding outside its gesture.
    @Test(arguments: StackDirection.allCases)
    func aTapInsidePaddingIsTakenWhereItIsWithoutTheBox(direction: StackDirection) throws {
      let xs = stride(from: 1.0, to: FramedStackSize.frameWidth, by: 10)
      let points = xs.map { CGPoint(x: $0, y: FramedStackSize.padding + 1) }

      let centred = try points.map {
        try tapReceivers(at: $0) { paddedTap(direction, isAtStart: false) }
      }
      let withoutBox = try points.map {
        try tapReceivers(at: $0) { paddedTap(direction, isAtStart: true) }
      }

      #expect(centred == withoutBox)
      #expect(centred.contains { $0 > 0 })
    }

    @RemoteViewBuilder private func paddedTap(
      _ direction: StackDirection, isAtStart: Bool
    ) -> some RemoteView {
      switch direction {
      case .horizontal:
        paddedTap(
          RemoteHStack(spacing: FramedStackSize.spacing, distribution: isAtStart ? .leading : nil) {
            twoTexts
          }, direction)
      case .vertical:
        paddedTap(
          RemoteVStack(spacing: FramedStackSize.spacing, distribution: isAtStart ? .top : nil) {
            twoTexts
          }, direction)
      }
    }

    private func paddedTap(_ stack: some RemoteView, _ direction: StackDirection) -> some RemoteView
    {
      direction.framed(
        stack.onTapGesture(.host(id: Self.innerAction))
          .padding(.horizontal, RemoteFloat(FramedStackSize.padding)))
    }

    /// The elements of a stack that a frame centres, or that its distribution keeps at the start.
    private func elements(
      _ direction: StackDirection, isAtStart: Bool, reading: Reading
    ) throws -> [LivePlayer.Element] {
      let player = try LivePlayer {
        switch direction {
        case .horizontal:
          described(
            RemoteHStack(
              spacing: FramedStackSize.spacing, distribution: isAtStart ? .leading : nil
            ) { twoTexts }, direction, reading)
        case .vertical:
          described(
            RemoteVStack(
              spacing: FramedStackSize.spacing, distribution: isAtStart ? .top : nil
            ) { twoTexts }, direction, reading)
        }
      }
      defer { player.close() }
      return player.pressedElements()
    }

    @RemoteViewBuilder private var twoTexts: some RemoteView {
      RemoteText("A")
      RemoteText("B")
    }

    @RemoteViewBuilder private func described(
      _ stack: some RemoteView, _ direction: StackDirection, _ reading: Reading
    ) -> some RemoteView {
      let labelled = direction.framed(
        stack.accessibilityValue(RemoteString(Self.innerValue))
          .onTapGesture(.host(id: Self.innerAction))
      )
      .background(Paint.blue.remote)
      .onTapGesture(.host(id: Self.outerAction))
      .accessibilityLabel(RemoteString(Self.outerLabel))
      switch reading {
      case .asOneElement: labelled
      case .childrenIgnored: labelled.accessibilityElement(children: .ignore)
      case .childrenCombined: labelled.accessibilityElement(children: .combine)
      }
    }
  }
#endif
