package struct RemoteAuthoringFlexAxes: OptionSet, Sendable {
  package let rawValue: UInt8
  package init(rawValue: UInt8) { self.rawValue = rawValue }

  package static let horizontal = Self(rawValue: 1 << 0)
  package static let vertical = Self(rawValue: 1 << 1)
  package static let both: Self = [.horizontal, .vertical]
}

package protocol RemoteAuthoringFlexReporting {
  var authoringFlexAxes: RemoteAuthoringFlexAxes { get }
}

package func authoringFlexAxes(of view: some RemoteView) -> RemoteAuthoringFlexAxes {
  if let reported = view as? any RemoteAuthoringFlexReporting {
    return reported.authoringFlexAxes
  }
  if let wrapper = view as? any RemoteContentWrapping,
    let inner = wrapper.wrappedContent as? any RemoteView
  {
    return authoringFlexAxes(of: inner)
  }
  if let spacer = view as? RemoteSpacer { return spacer.containsFlexWeight ? .both : [] }
  return view is any RemotePrimitive ? [] : authoringFlexAxes(of: view.body)
}

private struct AuthoringLayoutBox<Content: RemoteView>: RemoteView, RemotePrimitive,
  RemoteFlexWeightReporting, RemoteAuthoringFlexReporting
{
  typealias Body = Never

  let content: Content
  let modifier: RemoteModifierElement
  var alignment: RemoteAlignment = .center

  var authoringFlexAxes: RemoteAuthoringFlexAxes {
    var axes = RcCreation.authoringFlexAxes(of: content)
    if case .frame(let width, let height) = modifier {
      if width != nil { axes.remove(.horizontal) }
      if height != nil { axes.remove(.vertical) }
    }
    return axes
  }

  package var containsFlexWeight: Bool { !authoringFlexAxes.isEmpty }

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    try writer.withModifier(modifier) { () throws(RemoteEncodingError) in
      try writer.writeAuthoringBox(content, alignment: alignment, flexibleAxes: authoringFlexAxes)
    }
  }
}

// The SwiftUI-shaped product gives each sizing and decoration modifier its own component.
package enum RemoteAuthoringLayout {
  package static func frame(
    _ content: some RemoteView, width: RemoteFloat?, height: RemoteFloat?,
    alignment: RemoteAlignment
  ) -> some RemoteView {
    AuthoringLayoutBox(
      content: content,
      modifier: .frame(width: width.map { .exact($0) }, height: height.map { .exact($0) }),
      alignment: alignment)
  }

  package static func padding(
    _ content: some RemoteView, _ insets: RemoteEdgeInsets
  ) -> some RemoteView {
    AuthoringLayoutBox(content: content, modifier: .padding(insets))
  }

  package static func background(
    _ content: some RemoteView, _ color: RemoteColor
  ) -> some RemoteView {
    AuthoringLayoutBox(content: content, modifier: .background(color, .rectangle))
  }

  package static func border(
    _ content: some RemoteView, _ color: RemoteColor, width: Double
  ) -> some RemoteView {
    AuthoringLayoutBox(content: content, modifier: .border(color, width: width, cornerRadius: 0))
  }

  package static func offset(
    _ content: some RemoteView, x: RemoteFloat, y: RemoteFloat
  ) -> some RemoteView {
    AuthoringLayoutBox(content: content, modifier: .offset(x: x, y: y))
  }

  package static func clipped(_ content: some RemoteView) -> some RemoteView {
    AuthoringLayoutBox(content: content, modifier: .clip(.rectangle))
  }

  package static func opacity(_ content: some RemoteView, _ opacity: Double) -> some RemoteView {
    AuthoringLayoutBox(content: content, modifier: .opacity(opacity))
  }
}
