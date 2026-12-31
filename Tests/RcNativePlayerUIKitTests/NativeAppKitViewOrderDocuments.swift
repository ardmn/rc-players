#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import Foundation

  @testable import RcNativePlayerCore

  /// A button, a box that starts to draw at its press, and a text. The player makes the views of
  /// the box anew once it draws, and keeps those around it.
  enum StartedDrawingDocument {
    static let column = 5
    static let button = 10
    static let drawingBox = 20
    static let lastText = 30
    private static let drawingStart = 600
    private static let side: Float = 20

    static func document(boxAround item: WrapperItem) -> WrapperDocument {
      let started: Float = 0
      let buttonModifiers: [WrapperModifier] = [
        .size(width: side, height: side),
        .click(action: button, write: .float(variable: drawingStart, newValue: started)),
      ]
      return WrapperDocument(
        items: items(
          button: buttonModifiers, box: [.drawFrom(variable: drawingStart, side: side)],
          around: item),
        floats: [drawingStart: HiddenLabelTimes.longerThanAnyTest])
    }

    static func itemsOnceDrawn(boxAround item: WrapperItem) -> [WrapperItem] {
      items(button: [.keepsTheView], box: [.draw(side: side)], around: item)
    }

    private static func items(
      button buttonModifiers: [WrapperModifier], box boxModifiers: [WrapperModifier],
      around item: WrapperItem
    ) -> [WrapperItem] {
      [
        .node(
          .column, componentID: column, [],
          [
            .node(.box, componentID: button, buttonModifiers),
            .node(.box, componentID: drawingBox, boxModifiers, [item]),
            .node(.text, componentID: lastText),
          ])
      ]
    }
  }
#endif
