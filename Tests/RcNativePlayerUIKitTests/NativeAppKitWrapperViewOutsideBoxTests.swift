#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// Presses on a child that lies outside the box around its bare wrapper.
  extension NativeAppKitWrapperViewBehaviourTests {
    /// A press on a child that lies outside the box around its bare wrapper. That box takes it, on
    /// main and in AndroidX 81a15b38f0c7, which enters a component where its box is, not where it is
    /// drawn (`Component.java:1561-1571`).
    enum PressOutsideTheBoxAroundAWrapper: CaseIterable {
      case childOfThreeMovedBoxes, childMovedBackByItsRows, childMovedOutOfAStateLayout
      case childOfAMovedColumn

      var measureVersion: Int {
        switch self {
        case .childOfThreeMovedBoxes, .childOfAMovedColumn:
          NativeSwiftMeasureVersion.enforceConstraints
        case .childMovedBackByItsRows, .childMovedOutOfAStateLayout:
          NativeSwiftMeasureVersion.compositional
        }
      }

      var place: CGPoint {
        switch self {
        case .childOfThreeMovedBoxes: CGPoint(x: 24.5, y: 34.5)
        case .childMovedBackByItsRows: CGPoint(x: 24.5, y: 4.5)
        case .childMovedOutOfAStateLayout: CGPoint(x: 44.5, y: 4.5)
        case .childOfAMovedColumn: CGPoint(x: 94.5, y: 114.5)
        }
      }

      /// The component around the wrapper, which takes the press.
      static let receiver = WrapperScene.parent
      /// The component drawn at the press.
      static let child = WrapperScene.first

      private func click(_ componentID: Int) -> WrapperModifier {
        .click(
          action: componentID,
          write: .integer(variable: WrapperVariables.pressed(componentID), newValue: 1))
      }

      private func node(
        _ kind: WrapperKind, _ componentID: Int, _ modifiers: [WrapperModifier],
        _ items: [WrapperItem] = []
      ) -> WrapperItem {
        let wrapped =
          items.isEmpty
          ? [] : [WrapperScene.wrapped(items, wrapperID: WrapperScene.wrapper + componentID)]
        return .node(kind, componentID: componentID, modifiers, wrapped)
      }

      private var item: WrapperItem {
        let (receiver, child) = (Self.receiver, Self.child)
        let (middle, inner) = (WrapperScene.second, WrapperScene.third)
        return switch self {
        case .childOfThreeMovedBoxes:
          node(
            .box, receiver,
            [.size(width: 40, height: 60), click(receiver), .offset(x: -19, y: 9)],
            [
              node(
                .box, middle, [.size(width: 40, height: 60), .offset(x: 27, y: -2)],
                [
                  node(
                    .box, child,
                    [
                      .size(width: 30, height: 30), click(child), .padding(9),
                      .offset(x: -2, y: 36),
                    ])
                ])
            ])
        case .childMovedBackByItsRows:
          node(
            .row, receiver,
            [click(receiver), .clipRect, .size(width: 40, height: 60), .offset(x: -23, y: -23)],
            [
              node(
                .row, middle, [.offset(x: 34, y: 9)],
                [
                  node(
                    .row, inner, [.size(width: 40, height: 60), .clipRect],
                    [
                      node(
                        .box, child,
                        [
                          .size(width: 40, height: 60), click(child), .offset(x: -21, y: -25),
                          .clipRect,
                        ])
                    ])
                ])
            ])
        case .childMovedOutOfAStateLayout:
          node(
            .fitBox, receiver,
            [.size(width: 140, height: 90), click(receiver), .offset(x: 11, y: 12)],
            [
              node(
                .state, middle,
                [.size(width: 55, height: 60), .padding(9), .offset(x: 33, y: -27)],
                [
                  node(
                    .box, child,
                    [.size(width: 55, height: 30), click(child), .offset(x: -33, y: -33)])
                ])
            ])
        case .childOfAMovedColumn:
          node(
            .column, receiver, [click(receiver), .padding(3), .offset(x: 2, y: -8)],
            [
              node(.box, inner, [.size(width: 90, height: 30), .padding(9)]),
              node(
                .box, child,
                [.size(width: 90, height: 90), click(child), .offset(x: 6, y: -12)]),
              node(.box, middle, [.size(width: 15, height: 140)]),
            ])
        }
      }

      var document: WrapperDocument {
        var document = WrapperDocument(items: [item], measureVersion: measureVersion)
        for componentID in [Self.receiver, Self.child] {
          document.integers[WrapperVariables.pressed(componentID)] = 0
        }
        return document
      }
    }

    @Test(arguments: PressOutsideTheBoxAroundAWrapper.allCases)
    func aPressOutsideTheBoxAroundAWrapperStaysWithThatBox(
      scene: PressOutsideTheBoxAroundAWrapper
    ) throws {
      let player = try WrapperPlayer(scene.document)

      let pressed = try player.press(at: scene.place)

      #expect(pressed == [action(PressOutsideTheBoxAroundAWrapper.receiver)])
    }

    @Test(arguments: PressOutsideTheBoxAroundAWrapper.allCases)
    func aReplayedPressOutsideTheBoxAroundAWrapperStaysWithThatBox(
      scene: PressOutsideTheBoxAroundAWrapper
    ) throws {
      let replay = try WrapperReplay.pressing(.tap, at: scene.place, in: scene.document)

      let (child, receiver) = (
        PressOutsideTheBoxAroundAWrapper.child, PressOutsideTheBoxAroundAWrapper.receiver
      )
      let pressed = [child, receiver].filter(replay.hasPressed)

      #expect(pressed == [receiver])
    }
  }
#endif
