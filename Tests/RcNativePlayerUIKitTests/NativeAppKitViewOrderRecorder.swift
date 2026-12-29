#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import ObjectiveC
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// One call of `addSubview`.
  @MainActor struct ViewAddition {
    let view: NSView
    let parent: NSView
    /// How many subviews `view` already had.
    let subviewCount: Int

    /// Whether the player added a view that it had already filled. A control and the text input
    /// come with parts of their own.
    var isOfAFilledView: Bool {
      let bringsItsOwnParts = view is NSControl || view is NativeMacInputView
      return ViewOutline.isComponent(parent) && !bringsItsOwnParts && subviewCount > 0
    }
  }

  /// The calls of `addSubview` during one piece of work, in order.
  @MainActor final class ViewAdditions {
    private typealias Add = @convention(c) (NSView, Selector, NSView) -> Void
    private typealias AddBeside = @convention(c) (NSView, Selector, NSView, Int, NSView?) -> Void

    private(set) var all: [ViewAddition] = []

    private init() {}

    /// Exchanges AppKit's methods, since a finished tree no longer shows in what order it was made.
    static func recorded<Result>(during work: () throws -> Result) throws -> (
      result: Result, additions: ViewAdditions
    ) {
      let additions = ViewAdditions()
      let addSelector = #selector(NSView.addSubview(_:))
      let addBesideSelector = #selector(NSView.addSubview(_:positioned:relativeTo:))
      let add = try #require(class_getInstanceMethod(NSView.self, addSelector))
      let addBeside = try #require(class_getInstanceMethod(NSView.self, addBesideSelector))
      let (addOfAppKit, addBesideOfAppKit) = (
        method_getImplementation(add), method_getImplementation(addBeside)
      )
      let callAdd = unsafeBitCast(addOfAppKit, to: Add.self)
      let callAddBeside = unsafeBitCast(addBesideOfAppKit, to: AddBeside.self)
      let notedAdd: @convention(block) @MainActor (NSView, NSView) -> Void = { parent, view in
        additions.note(view, addedTo: parent)
        callAdd(parent, addSelector, view)
      }
      let notedAddBeside: @convention(block) @MainActor (NSView, NSView, Int, NSView?) -> Void = {
        parent, view, place, sibling in
        additions.note(view, addedTo: parent)
        callAddBeside(parent, addBesideSelector, view, place, sibling)
      }
      let replacements = [
        imp_implementationWithBlock(notedAdd), imp_implementationWithBlock(notedAddBeside),
      ]
      method_setImplementation(add, replacements[0])
      method_setImplementation(addBeside, replacements[1])
      defer {
        method_setImplementation(add, addOfAppKit)
        method_setImplementation(addBeside, addBesideOfAppKit)
        for replacement in replacements { imp_removeBlock(replacement) }
      }

      return (try work(), additions)
    }

    private func note(_ view: NSView, addedTo parent: NSView) {
      all.append(ViewAddition(view: view, parent: parent, subviewCount: view.subviews.count))
    }
  }
#endif
