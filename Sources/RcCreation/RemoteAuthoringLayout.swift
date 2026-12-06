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

/// The finite axes an explicit frame offers across layout-transparent authoring wrappers.
struct RemoteAuthoringProposal {
  let width: Float?
  let height: Float?

  init(width: Float? = nil, height: Float? = nil) {
    self.width = width
    self.height = height
  }

  func inside(_ modifier: RemoteModifierElement) -> Self {
    func axis(_ length: RemoteModifierElement.Length?, inherited: Float?) -> Float? {
      guard let length else { return inherited }
      guard case .exact(let points) = length, let size = points.constant, size.isFinite
      else { return nil }
      return max(size, 0)
    }
    func inset(_ size: Float?, by start: RemoteFloat, _ end: RemoteFloat) -> Float? {
      guard let size, let leading = start.constant, let trailing = end.constant,
        leading.isFinite, leading >= 0, trailing.isFinite, trailing >= 0
      else { return nil }
      return max(0, size - leading - trailing)
    }

    switch modifier {
    case .frame(let width, let height):
      return Self(
        width: axis(width, inherited: self.width), height: axis(height, inherited: self.height))
    case .padding(let insets):
      return Self(
        width: inset(width, by: insets.leading, insets.trailing),
        height: inset(height, by: insets.top, insets.bottom))
    default:
      return self
    }
  }
}

private struct AuthoringLayoutBox<Content: RemoteView>: RemoteView, RemotePrimitive,
  RemoteFlexWeightReporting, RemoteAuthoringFlexReporting, RemoteAuthoringGroup
{
  typealias Body = Never

  let content: Content
  let modifier: RemoteModifierElement
  var alignment: RemoteAlignment = .center

  var authoringFlexAxes: RemoteAuthoringFlexAxes { flexibleAxes(of: content) }

  private func flexibleAxes(of member: some RemoteView) -> RemoteAuthoringFlexAxes {
    var axes = RcCreation.authoringFlexAxes(of: member)
    if case .frame(let width, let height) = modifier {
      if width != nil { axes.remove(.horizontal) }
      if height != nil { axes.remove(.vertical) }
    }
    return axes
  }

  package var containsFlexWeight: Bool { !authoringFlexAxes.isEmpty }

  package func visitGroupMembers(
    _ visit: RemoteAuthoringGroupVisitor, inGroupBuilder: Bool
  ) throws(RemoteEncodingError) {
    try visitAuthoringViews(content) { member throws(RemoteEncodingError) in
      try visit(
        AuthoringLayoutBox<AnyRemoteView>(
          content: AnyRemoteView(member), modifier: modifier, alignment: alignment))
    }
  }

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    try visitAuthoringViews(content) { member throws(RemoteEncodingError) in
      try writeSingle(member, to: writer)
    }
  }

  private func writeSingle(_ member: some RemoteView, to writer: RemoteWriter)
    throws(RemoteEncodingError)
  {
    let proposal = writer.unshadowedAuthoringProposal?.inside(modifier) ?? .init()
    let axes = flexibleAxes(of: member)
    try writer.withModifier(modifier) { () throws(RemoteEncodingError) in
      try writer.writeAuthoringBox(
        member, alignment: alignment, flexibleAxes: axes, proposal: proposal)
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
