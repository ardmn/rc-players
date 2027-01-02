#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import ObjectiveC
  import Testing

  /// Counts how often AppKit breaks a text into lines, by the public methods every such layout
  /// goes through. They are exchanged once and for good, as another thread may be inside one.
  @MainActor enum TextLayoutCounter {
    /// A width no window has: what measures a text there only asks how wide its words are.
    private nonisolated static let unboundedWidth: CGFloat = 10_000

    /// The words that are counted now and how often they were laid out. Main thread only.
    private nonisolated(unsafe) static var counted: (words: String, layouts: Int)?

    /// How often a text of exactly `words` was laid out while `action` ran.
    static func layouts(of words: String, while action: () throws -> Void) throws -> Int {
      try methodsAreExchanged.get()
      try #require(counted == nil)
      counted = (words, 0)
      defer { counted = nil }

      try action()
      return try #require(counted).layouts
    }

    private nonisolated static func addLayout(
      within width: CGFloat, of words: @autoclosure () -> String?
    ) {
      guard Thread.isMainThread, let current = counted, width > 0, width < unboundedWidth,
        words() == current.words
      else { return }
      counted = (current.words, current.layouts + 1)
    }

    private static let methodsAreExchanged = Result {
      // A long text is laid out in parts; only the first part begins at its first letter.
      try exchange(
        NSTypesetter.self,
        #selector(NSTypesetter.layoutCharacters(in:for:maximumNumberOfLineFragments:))
      ) { selector, original in
        typealias Method =
          @convention(c) (AnyObject, Selector, NSRange, NSLayoutManager, Int) -> NSRange
        let callOriginal = unsafeBitCast(original, to: Method.self)
        let counting: @convention(block) (AnyObject, NSRange, NSLayoutManager, Int) -> NSRange = {
          typesetter, range, manager, lineCount in
          if range.location == 0 {
            addLayout(
              within: manager.textContainers.first?.size.width ?? 0,
              of: manager.textStorage?.string)
          }
          return callOriginal(typesetter, selector, range, manager, lineCount)
        }
        return counting
      }
      try exchange(
        NSTextFieldCell.self, #selector(NSTextFieldCell.cellSize(forBounds:))
      ) { selector, original in
        typealias Method = @convention(c) (AnyObject, Selector, NSRect) -> NSSize
        let callOriginal = unsafeBitCast(original, to: Method.self)
        let counting: @convention(block) (AnyObject, NSRect) -> NSSize = { cell, bounds in
          addLayout(within: bounds.width, of: (cell as? NSCell)?.stringValue)
          return callOriginal(cell, selector, bounds)
        }
        return counting
      }
      try exchange(
        NSAttributedString.self, #selector(NSAttributedString.boundingRect(with:options:context:))
      ) { selector, original in
        typealias Method =
          @convention(c) (AnyObject, Selector, NSSize, Int, NSStringDrawingContext?) -> NSRect
        let callOriginal = unsafeBitCast(original, to: Method.self)
        let counting:
          @convention(block) (AnyObject, NSSize, Int, NSStringDrawingContext?) -> NSRect = {
            string, size, options, context in
            addLayout(within: size.width, of: (string as? NSAttributedString)?.string)
            return callOriginal(string, selector, size, options, context)
          }
        return counting
      }
    }

    private static func exchange(
      _ owner: AnyClass, _ selector: Selector, _ counting: (Selector, IMP) -> Any
    ) throws {
      let method = try #require(class_getInstanceMethod(owner, selector))
      let original = method_getImplementation(method)
      method_setImplementation(method, imp_implementationWithBlock(counting(selector, original)))
    }
  }
#endif
