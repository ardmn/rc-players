#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import ObjectiveC
  import Testing

  /// Counts how often AppKit breaks a text into lines, by the public methods every such layout
  /// goes through. They are exchanged only while an action runs on the main actor.
  @MainActor enum TextLayoutCounter {
    /// A width no window has: what measures a text there only asks how wide its words are.
    private nonisolated static let unboundedWidth: CGFloat = 10_000

    private final class Count: @unchecked Sendable {
      private let lock = NSLock()
      private var layouts = 0

      var current: Int { lock.withLock { layouts } }
      func add() { lock.withLock { layouts += 1 } }
    }

    /// How often a text of exactly `words` was laid out while `action` ran.
    static func layouts(of words: String, while action: () throws -> Void) throws -> Int {
      let count = Count()
      // A long text is laid out in parts; only the first part begins at its first letter.
      let typesetter = try exchange(
        NSTypesetter.self,
        #selector(NSTypesetter.layoutCharacters(in:for:maximumNumberOfLineFragments:))
      ) { selector, original in
        typealias Method =
          @convention(c) (AnyObject, Selector, NSRange, NSLayoutManager, Int) -> NSRange
        let callOriginal = unsafeBitCast(original, to: Method.self)
        let counting: @convention(block) (AnyObject, NSRange, NSLayoutManager, Int) -> NSRange = {
          typesetter, range, manager, lineCount in
          let isFirstPart = range.location == 0
          let width = manager.textContainers.first?.size.width ?? 0
          if isFirstPart, isBounded(width), manager.textStorage?.string == words { count.add() }
          return callOriginal(typesetter, selector, range, manager, lineCount)
        }
        return counting
      }
      defer { typesetter.restore() }
      let cell = try exchange(
        NSTextFieldCell.self, #selector(NSTextFieldCell.cellSize(forBounds:))
      ) { selector, original in
        typealias Method = @convention(c) (AnyObject, Selector, NSRect) -> NSSize
        let callOriginal = unsafeBitCast(original, to: Method.self)
        let counting: @convention(block) (AnyObject, NSRect) -> NSSize = { cell, bounds in
          if isBounded(bounds.width), (cell as? NSCell)?.stringValue == words { count.add() }
          return callOriginal(cell, selector, bounds)
        }
        return counting
      }
      defer { cell.restore() }
      let string = try exchange(
        NSAttributedString.self, #selector(NSAttributedString.boundingRect(with:options:context:))
      ) { selector, original in
        typealias Method =
          @convention(c) (AnyObject, Selector, NSSize, Int, NSStringDrawingContext?) -> NSRect
        let callOriginal = unsafeBitCast(original, to: Method.self)
        let counting:
          @convention(block) (AnyObject, NSSize, Int, NSStringDrawingContext?) -> NSRect = {
            string, size, options, context in
            if isBounded(size.width), (string as? NSAttributedString)?.string == words {
              count.add()
            }
            return callOriginal(string, selector, size, options, context)
          }
        return counting
      }
      defer { string.restore() }

      try action()
      return count.current
    }

    private nonisolated static func isBounded(_ width: CGFloat) -> Bool {
      width > 0 && width < unboundedWidth
    }

    private struct Exchange {
      let method: Method
      let original: IMP
      let counting: IMP

      func restore() {
        method_setImplementation(method, original)
        imp_removeBlock(counting)
      }
    }

    private static func exchange(
      _ owner: AnyClass, _ selector: Selector, _ counting: (Selector, IMP) -> Any
    ) throws -> Exchange {
      let method = try #require(class_getInstanceMethod(owner, selector))
      let original = method_getImplementation(method)
      let implementation = imp_implementationWithBlock(counting(selector, original))
      method_setImplementation(method, implementation)
      return Exchange(method: method, original: original, counting: implementation)
    }
  }
#endif
