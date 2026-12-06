import RcCreation
import RcCreationFoundation

/// The authoring contract for a serializable view. Its body describes what a player receives.
public protocol RemoteView: RcCreation.RemoteView where Body: RemoteView {}

public typealias RemoteViewBuilder = RcCreation.RemoteViewBuilder
public typealias RemoteStackContent = RcCreation.RemoteStackContent
public typealias RemoteDocument = RcCreation.RemoteDocument
public typealias RemoteEncodingError = RcCreation.RemoteEncodingError
public typealias RemoteEmptyView = RcCreation.EmptyRemoteView
public typealias AnyRemoteView = RcCreation.AnyRemoteView

public typealias RemoteText = RcCreation.RemoteText
public typealias RemoteFont = RcCreation.RemoteFont
public typealias RemoteFontWeight = RcCreation.RemoteFontWeight
public typealias RemoteTextAlignment = RcCreation.RemoteTextAlignment
public typealias RemoteTruncationMode = RcCreation.RemoteTruncationMode
public typealias RemoteZStack<Content: RcCreation.RemoteView> = RcCreation.RemoteZStack<Content>
public typealias RemoteForEach<Content: RemoteStackContent> = RcCreation.RemoteForEach<Content>
public typealias RemoteSpacer = RcCreation.RemoteSpacer
public typealias RemoteStateValue = RcCreation.RemoteStateValue
public typealias RemoteSwitch<Content: RcCreation.RemoteView> = RcCreation.RemoteSwitch<Content>
public typealias RemoteScrollView<Content: RemoteStackContent> = RcCreation.RemoteScrollView<
  Content
>
public typealias RemoteAxis = RcCreation.RemoteAxis
public typealias RemoteScrollPosition = RcCreation.RemoteScrollPosition

public typealias RemoteAlignment = RcCreation.RemoteAlignment
public typealias RemoteHorizontalAlignment = RcCreation.RemoteHorizontalAlignment
public typealias RemoteVerticalAlignment = RcCreation.RemoteVerticalAlignment
public typealias RemoteEdgeSet = RcCreation.RemoteEdgeSet
public typealias RemoteEdgeInsets = RcCreation.RemoteEdgeInsets

public typealias RemoteFloat = RcCreation.RemoteFloat
public typealias RemoteInt = RcCreation.RemoteInt
public typealias RemoteString = RcCreation.RemoteString
public typealias RemoteBool = RcCreation.RemoteBool
public typealias RemoteVariable<Value: RcCreation.RemoteVariableValue> = RcCreation.RemoteVariable<
  Value
>
public typealias RemoteAction = RcCreation.RemoteAction
public typealias RemoteButtonRole = RcCreation.RemoteButtonRole
public typealias RemoteButtonStyle = RcCreation.RemoteButtonStyle
public typealias RemotePlainButtonStyle = RcCreation.RemotePlainButtonStyle
public typealias RemoteControlSize = RcCreation.RemoteControlSize

public typealias RemoteCanvasSize = RcCreation.RemoteCanvasSize
public typealias RemoteDrawShape = RcCreation.RemoteDrawShape
public typealias RemoteLineCap = RcCreation.RemoteLineCap
public typealias RemoteLineJoin = RcCreation.RemoteLineJoin
public typealias RemotePoint = RcCreation.RemotePoint
public typealias RemoteSize = RcCreation.RemoteSize
public typealias RemoteRect = RcCreation.RemoteRect
public typealias RemotePath = RcCreation.RemotePath
public typealias RemoteContentMode = RcCreation.RemoteContentMode

public typealias RemoteSymbol = RcCreationFoundation.RemoteSymbol

/// Records drawing commands against the size the player gives this canvas.
/// Copies of the drawing context share the canvas and carry their own drawing state.
public struct RemoteCanvas: RemoteView {
  private let canvas: RcCreation.RemoteCanvas

  public init(_ draw: (inout RemoteGraphicsContext, RemoteCanvasSize) -> Void) {
    canvas = RcCreation.RemoteCanvas(sharesDraws: true) { context, size in
      var drawingContext = RemoteGraphicsContext(context)
      draw(&drawingContext, size)
    }
  }

  public var body: some RemoteView { canvas }
}

/// Selects one of two authored branches using a condition resolved by the player.
public struct RemoteIf<Then: RemoteView, Else: RemoteView>: RemoteView {
  private let content: RcCreation.RemoteIf<Then, Else>

  public init(
    _ condition: RemoteBool, @RemoteViewBuilder then: () -> Then,
    @RemoteViewBuilder else otherwise: () -> Else
  ) {
    content = RcCreation.RemoteIf(condition, then: then, else: otherwise)
  }

  public var body: some RemoteView { AuthoredView(body: content) }
}

extension RemoteIf where Else == RemoteEmptyView {
  public init(_ condition: RemoteBool, @RemoteViewBuilder then: () -> Then) {
    self.init(condition, then: then, else: { RemoteEmptyView() })
  }
}

extension Never: RemoteView {}
extension RcCreation.RemoteText: RemoteView {}
extension RcCreation.RemoteZStack: RemoteView {}
extension RcCreation.RemoteSpacer: RemoteView {}
extension RcCreation.RemoteSwitch: RemoteView {}
extension RcCreation.RemoteScrollView: RemoteView {}
extension RcCreation.RemoteForEach: RemoteView where Content: RcCreation.RemoteView {}
extension RcCreation.RemoteTupleView: RemoteView
where First: RcCreation.RemoteView, Second: RcCreation.RemoteView {}
extension RcCreation.RemoteConditionalContent: RemoteView
where First: RcCreation.RemoteView, Second: RcCreation.RemoteView {}
extension Optional: RemoteView where Wrapped: RcCreation.RemoteView {}
extension RcCreation.EmptyRemoteView: RemoteView {}
extension RcCreation.AnyRemoteView: RemoteView {}
extension RcCreation.RemoteEnvironmentContent: RemoteView {}
extension RcCreation.RemoteModifiedByViewModifier: RemoteView where Modifier.Body: RemoteView {}
extension RcCreation.RemoteModifiedContent: RemoteView {}
extension RcCreation.RemoteCanvas: RemoteView {}

struct AuthoredView<Content: RcCreation.RemoteView>: RemoteView, RcCreation.RemotePrimitive,
  RcCreation.RemoteContentWrapping, RcCreation.RemoteAuthoringGroup
{
  typealias Body = Never

  private let content: Content

  init(body: Content) { content = body }

  package var wrappedContent: any RcCreation.RemoteStackContent { content }

  package func visitGroupMembers(
    _ visit: RemoteAuthoringGroupVisitor, inGroupBuilder: Bool
  ) throws(RemoteEncodingError) {
    try visitAuthoringViews(content, inGroupBuilder: inGroupBuilder, visit)
  }

  package func write(to writer: RcCreation.RemoteWriter) throws(RemoteEncodingError) {
    try writer.write(content)
  }
}

struct FlexibleAuthoringView<Content: RcCreation.RemoteView>: RemoteView,
  RcCreation.RemotePrimitive, RcCreation.RemoteFlexWeightReporting, RcCreation
    .RemoteAuthoringFlexReporting
{
  typealias Body = Never

  let content: Content
  package var containsFlexWeight: Bool { true }
  package var authoringFlexAxes: RemoteAuthoringFlexAxes { .both }

  package func write(to writer: RcCreation.RemoteWriter) throws(RemoteEncodingError) {
    try writer.writeFlexibleAuthoringView(content)
  }
}
