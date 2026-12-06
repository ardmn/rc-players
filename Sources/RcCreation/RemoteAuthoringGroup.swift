package typealias RemoteAuthoringGroupVisitor =
  (any RemoteView) throws(RemoteEncodingError) -> Void

/// Describes which views receive an authoring layout modifier individually.
package protocol RemoteAuthoringGroup {
  func visitGroupMembers(
    _ visit: RemoteAuthoringGroupVisitor, inGroupBuilder: Bool
  ) throws(RemoteEncodingError)
}

private protocol RemoteAuthoringGroupBuilderContent {
  func visitBuiltViews(_ visit: RemoteAuthoringGroupVisitor) throws(RemoteEncodingError)
}

package func visitAuthoringViews(
  _ view: some RemoteView, inGroupBuilder: Bool = false, _ visit: RemoteAuthoringGroupVisitor
) throws(RemoteEncodingError) {
  if let group = view as? any RemoteAuthoringGroup {
    try group.visitGroupMembers(visit, inGroupBuilder: inGroupBuilder)
  } else if inGroupBuilder, let builderContent = view as? any RemoteAuthoringGroupBuilderContent {
    try builderContent.visitBuiltViews(visit)
  } else if view is any RemotePrimitive {
    try visit(view)
  } else {
    try visitAuthoringViews(view.body, inGroupBuilder: inGroupBuilder, visit)
  }
}

extension EmptyRemoteView: RemoteAuthoringGroupBuilderContent {
  fileprivate func visitBuiltViews(_ visit: RemoteAuthoringGroupVisitor) {}
}

extension RemoteTupleView: RemoteAuthoringGroupBuilderContent
where First: RemoteView, Second: RemoteView {
  fileprivate func visitBuiltViews(_ visit: RemoteAuthoringGroupVisitor) throws(RemoteEncodingError)
  {
    try visitAuthoringViews(first, inGroupBuilder: true, visit)
    try visitAuthoringViews(second, inGroupBuilder: true, visit)
  }
}

extension RemoteConditionalContent: RemoteAuthoringGroup
where First: RemoteView, Second: RemoteView {
  package func visitGroupMembers(
    _ visit: RemoteAuthoringGroupVisitor, inGroupBuilder: Bool
  ) throws(RemoteEncodingError) {
    switch storage {
    case .first(let content):
      try visitAuthoringViews(content, inGroupBuilder: inGroupBuilder, visit)
    case .second(let content):
      try visitAuthoringViews(content, inGroupBuilder: inGroupBuilder, visit)
    }
  }
}

extension Optional: RemoteAuthoringGroup where Wrapped: RemoteView {
  package func visitGroupMembers(
    _ visit: RemoteAuthoringGroupVisitor, inGroupBuilder: Bool
  ) throws(RemoteEncodingError) {
    if let content = self {
      try visitAuthoringViews(content, inGroupBuilder: inGroupBuilder, visit)
    } else if !inGroupBuilder {
      try visit(self)
    }
  }
}

extension RemoteForEach: RemoteAuthoringGroupBuilderContent where Content: RemoteView {
  fileprivate func visitBuiltViews(_ visit: RemoteAuthoringGroupVisitor) throws(RemoteEncodingError)
  {
    for content in contents { try visitAuthoringViews(content, inGroupBuilder: true, visit) }
  }
}

extension AnyRemoteView: RemoteAuthoringGroup {
  package func visitGroupMembers(
    _ visit: RemoteAuthoringGroupVisitor, inGroupBuilder: Bool
  ) throws(RemoteEncodingError) {
    try visitAuthoringViews(view, inGroupBuilder: inGroupBuilder, visit)
  }
}

extension RemoteEnvironmentContent: RemoteAuthoringGroup {
  package func visitGroupMembers(
    _ visit: RemoteAuthoringGroupVisitor, inGroupBuilder: Bool
  ) throws(RemoteEncodingError) {
    try visitAuthoringViews(content, inGroupBuilder: inGroupBuilder) {
      member throws(RemoteEncodingError) in
      try visit(
        RemoteEnvironmentContent<AnyRemoteView>(
          content: AnyRemoteView(member), transform: transform))
    }
  }
}

package func authoringGroupFlexAxes(of content: some RemoteView) -> RemoteAuthoringFlexAxes {
  var axes: RemoteAuthoringFlexAxes = []
  // This visitor only observes the built views. It never emits wire operations or throws.
  try? visitAuthoringViews(content, inGroupBuilder: true) { member in
    axes.formUnion(authoringFlexAxes(of: member))
  }
  return axes
}
