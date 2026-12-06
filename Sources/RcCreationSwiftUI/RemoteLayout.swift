import Foundation
import RcCreation

/// A horizontal stack with a uniform, explicit spacing in points.
public struct RemoteHStack<Content: RemoteStackContent>: RemoteView {
  private let content: RcCreation.RemoteHStack<Content>

  public init(
    alignment: RemoteVerticalAlignment = .center, spacing: CGFloat,
    @RemoteViewBuilder content: () -> Content
  ) {
    self.content = RcCreation.RemoteHStack(
      alignment: alignment, spacing: Double(spacing), authoringContent: content)
  }

  public var body: some RemoteView { AuthoredView(body: content) }
}

/// A vertical stack with a uniform, explicit spacing in points.
public struct RemoteVStack<Content: RemoteStackContent>: RemoteView {
  private let content: RcCreation.RemoteVStack<Content>

  public init(
    alignment: RemoteHorizontalAlignment = .center, spacing: CGFloat,
    @RemoteViewBuilder content: () -> Content
  ) {
    self.content = RcCreation.RemoteVStack(
      alignment: alignment, spacing: Double(spacing), authoringContent: content)
  }

  public var body: some RemoteView { AuthoredView(body: content) }
}

extension RemoteView {
  /// Gives the view a frame and places its content within that frame.
  public func frame(
    width: CGFloat? = nil, height: CGFloat? = nil, alignment: RemoteAlignment = .center
  ) -> some RemoteView {
    AuthoredView(
      body: RemoteAuthoringLayout.frame(
        self, width: width.map { RemoteFloat(Double($0)) },
        height: height.map { RemoteFloat(Double($0)) }, alignment: alignment))
  }

  /// Adds the same number of points on every edge. The default is 16 document points.
  public func padding(_ length: RemoteFloat = 16) -> some RemoteView {
    padding(.all, length)
  }

  /// Adds points on the selected edges.
  public func padding(_ edges: RemoteEdgeSet, _ length: RemoteFloat = 16) -> some RemoteView {
    func inset(_ edge: RemoteEdgeSet) -> RemoteFloat { edges.contains(edge) ? length : 0 }
    return padding(
      RemoteEdgeInsets(
        top: inset(.top), leading: inset(.leading), bottom: inset(.bottom),
        trailing: inset(.trailing)))
  }

  /// Adds points on the selected edges, using 16 document points when length is nil.
  public func padding(_ edges: RemoteEdgeSet = .all, _ length: CGFloat?) -> some RemoteView {
    padding(edges, RemoteFloat(Double(length ?? 16)))
  }

  public func padding(_ length: CGFloat?) -> some RemoteView {
    padding(.all, length)
  }

  public func padding(_ insets: RemoteEdgeInsets) -> some RemoteView {
    AuthoredView(body: RemoteAuthoringLayout.padding(self, insets))
  }

  public func offset(_ offset: CGSize) -> some RemoteView {
    AuthoredView(
      body: RemoteAuthoringLayout.offset(
        self, x: RemoteFloat(Double(offset.width)), y: RemoteFloat(Double(offset.height))))
  }

  @_disfavoredOverload
  public func offset(x: CGFloat = 0, y: CGFloat = 0) -> some RemoteView {
    offset(CGSize(width: x, height: y))
  }

  public func offset(x: RemoteFloat = 0, y: RemoteFloat = 0) -> some RemoteView {
    AuthoredView(body: RemoteAuthoringLayout.offset(self, x: x, y: y))
  }

  public func background(_ color: RemoteColor) -> some RemoteView {
    AuthoredView(body: RemoteAuthoringLayout.background(self, color.value))
  }

  public func clipped() -> some RemoteView {
    AuthoredView(body: RemoteAuthoringLayout.clipped(self))
  }

  /// Clips drawing outside the rectangular bounds of the view.
  public func clipShape(_: RemoteRectangle) -> some RemoteView {
    clipped()
  }

  public func opacity(_ opacity: Double) -> some RemoteView {
    AuthoredView(body: RemoteAuthoringLayout.opacity(self, opacity))
  }

  public func border(_ color: RemoteColor, width: Double = 1) -> some RemoteView {
    AuthoredView(body: RemoteAuthoringLayout.border(self, color.value, width: width))
  }

  public func tint(_ color: RemoteColor) -> some RemoteView {
    tint(color.value)
  }

  public func foregroundStyle(_ style: RemoteColor) -> some RemoteView {
    foregroundStyle(style.value)
  }

  public func font(_ font: RemoteFont?) -> some RemoteView {
    font.map { self.font($0) } ?? self.font(.body)
  }
}
