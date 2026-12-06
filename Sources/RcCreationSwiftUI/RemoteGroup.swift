import RcCreation

/// Collects views while keeping them separate for layout and modifiers.
public struct RemoteGroup<Content: RemoteView>: RemoteView, RemotePrimitive, RemoteAuthoringGroup,
  RemoteFlexWeightReporting, RemoteAuthoringFlexReporting
{
  public typealias Body = Never

  private let content: Content

  public init(@RemoteViewBuilder content: () -> Content) {
    self.content = content()
  }

  package func visitGroupMembers(
    _ visit: RemoteAuthoringGroupVisitor, inGroupBuilder: Bool
  ) throws(RemoteEncodingError) {
    try visitAuthoringViews(content, inGroupBuilder: true, visit)
  }

  package var authoringFlexAxes: RemoteAuthoringFlexAxes { authoringGroupFlexAxes(of: content) }

  package var containsFlexWeight: Bool { !authoringFlexAxes.isEmpty }

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    try writer.write(content)
  }
}
