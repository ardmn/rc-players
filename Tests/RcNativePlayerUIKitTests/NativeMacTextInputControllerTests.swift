#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable @_spi(RemoteComposeController) import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// The text input controller's contract with the view that hosts it: what it asks of the host
  /// and what it leaves in the host's component tree.
  @MainActor @Suite(.serialized) struct NativeMacTextInputControllerTests {
    typealias Document = EditableTextDocument

    @Test func beginningOnAnInputOpensItsFieldAndFocusesIt() throws {
      let host = try ControllerHost(Document.data())
      let input = try host.input(Document.fieldID)

      host.textInputs.begin(input)

      let field = try #require(host.textInputs.field(of: input))
      #expect(host.textInputs.isEditing)
      #expect(host.hostWindow.firstResponder === field.currentEditor())
    }

    @Test func anEditIsWrittenToTheDocumentAndInstalledThroughTheHost() throws {
      let host = try ControllerHost(Document.data())
      let fieldEditor = try host.beginEditing(Document.fieldID)

      fieldEditor.replaceAllText(with: "edited")

      #expect(host.installedEdits == 1)
      #expect(host.session.textInputValue(componentID: Document.fieldID) == "edited")
    }

    @Test func anEditTheHostRefusesPutsTheTextBackAndIsReported() throws {
      let host = try ControllerHost(Document.data())
      let fieldEditor = try host.beginEditing(Document.fieldID)
      host.refusesEdits = true

      fieldEditor.replaceAllText(with: "edited")

      #expect(host.session.textInputValue(componentID: Document.fieldID) == Document.initialText)
      #expect(fieldEditor.string == Document.initialText)
      #expect(host.errors.count == 1)
    }

    @Test func anEditorThePolicyRefusesDoesNotOpenAndIsReported() throws {
      let textBytesForOneCopy = Document.initialText.utf8.count
      let host = try ControllerHost(
        Document.data(.init(fieldHasLabel: false)),
        executionLimits: RemoteComposeNativeExecutionLimits().copy(
          maximumTextBytes: textBytesForOneCopy))
      let input = try host.input(Document.fieldID)

      host.textInputs.begin(input)

      #expect(!host.textInputs.isEditing)
      #expect(host.errors.count == 1)
    }

    @Test func endingClosesTheFieldAndShowsTheLabelAgain() throws {
      let host = try ControllerHost(Document.data())
      let input = try host.input(Document.fieldID)
      host.textInputs.begin(input)
      let label = try #require(input.component(withID: Document.fieldLabelID)?.textInputLabel)

      host.textInputs.close(.editorUnavailable)

      #expect(!host.textInputs.isEditing)
      #expect(host.textInputs.field(of: input) == nil)
      #expect(!label.isHidden)
    }

    @Test func theOpenFieldTakesTheIdleElementsPlaceForVoiceOver() throws {
      let host = try ControllerHost(Document.data())
      let input = try host.input(Document.fieldID)
      host.textInputs.begin(input)
      let field = try #require(host.textInputs.field(of: input))

      let order = host.textInputs.accessibilityOrder(of: input).map { $0 as AnyObject }

      #expect(order.first === field)
      #expect(!order.contains { $0 === input.textInputElement })
    }

    /// The controller lets go of an input a frame no longer has, so when it comes back it does not
    /// take the key-view links of the view it had before.
    @Test func anInputThatComesBackDoesNotTakeTheLinksOfItsEarlierView() throws {
      let withSecondField = Document.data(.init(hasSecondField: true))
      let host = try ControllerHost(withSecondField)
      let neighbourOfTheEarlierView = NSView()
      try host.input(Document.secondFieldID).nextKeyView = neighbourOfTheEarlierView
      host.textInputs.linkRebuiltInputsIntoKeyViewLoop()

      try host.installTree(of: Document.data())
      host.textInputs.linkRebuiltInputsIntoKeyViewLoop()
      try host.installTree(of: withSecondField)
      host.textInputs.linkRebuiltInputsIntoKeyViewLoop()

      #expect(try host.input(Document.secondFieldID).nextKeyView !== neighbourOfTheEarlierView)
    }
  }

  /// A host with nothing but a document's component tree and its text input controller, which a test
  /// drives directly.
  @MainActor private final class ControllerHost: NSView, NativeMacTextInputHost {
    let textInputs: NativeMacTextInputController
    private(set) var textInputRoot: NativeMacComponentView?
    private var installedText: [Int: String] = [:]
    let session: NativeSwiftDocumentSession
    /// The borderless, off-screen window the host is the content of.
    let hostWindow: NSWindow
    /// Whether `installEditedText()` refuses the edited frame, as a host over its limits does.
    var refusesEdits = false
    /// How many edited frames the controller asked to install.
    private(set) var installedEdits = 0
    /// The errors the controller reported, in order.
    private(set) var errors: [String] = []
    private let executionLimits: RemoteComposeNativeExecutionLimits

    private struct RefusedFrame: Error {}

    init(_ data: Data, executionLimits: RemoteComposeNativeExecutionLimits = .init()) throws {
      session = try NativeSwiftDocumentSession.open(data: data)
      self.executionLimits = executionLimits
      textInputs = NativeMacTextInputController(
        session: session, editable: true, executionLimits: executionLimits)
      let snapshot = try session.snapshot()
      let frame = NSRect(
        x: 0, y: 0, width: CGFloat(snapshot.width), height: CGFloat(snapshot.height))
      hostWindow = NSWindow(
        contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
      super.init(frame: frame)
      textInputs.host = self
      hostWindow.isReleasedWhenClosed = false
      hostWindow.contentView = self
      try installTree(of: data)
      hostWindow.orderFrontRegardless()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    /// Replaces the component tree with one built from `data`'s first frame, laid out.
    func installTree(of data: Data) throws {
      let snapshot = try NativeSwiftDocumentSession.open(data: data).snapshot()
      installedText = snapshot.textInputTexts
      let root = NativeMacComponentView(
        node: snapshot.root, images: [:], fontNames: [:], conformanceFontName: nil,
        offscreenTargets: NativeOffscreenTargets(), onGesture: { _, _, _ in })
      textInputRoot?.removeFromSuperview()
      root.frame = bounds
      addSubview(root)
      textInputRoot = root
      layoutSubtreeIfNeeded()
    }

    /// The view of the text input `componentID`.
    func input(_ componentID: Int, sourceLocation: SourceLocation = #_sourceLocation) throws
      -> NativeMacComponentView
    {
      try #require(textInputRoot?.component(withID: componentID), sourceLocation: sourceLocation)
    }

    /// Opens the editor on the input `componentID` and returns the field editor that took focus.
    func beginEditing(_ componentID: Int, sourceLocation: SourceLocation = #_sourceLocation) throws
      -> NSTextView
    {
      let input = try input(componentID, sourceLocation: sourceLocation)
      textInputs.begin(input)
      let field = try #require(textInputs.field(of: input), sourceLocation: sourceLocation)
      return try #require(field.currentEditor() as? NSTextView, sourceLocation: sourceLocation)
    }

    func displayedText(ofInput componentID: Int) -> String? { installedText[componentID] }

    func textInputPolicyReport() throws -> NativeMacPolicyReport {
      try NativeMacPolicy.evaluate(
        session.snapshot(), compatibility: .compatible, executionLimits: executionLimits)
    }

    func installEditedText() throws {
      installedEdits += 1
      if refusesEdits { throw RefusedFrame() }
      installedText = try session.snapshot().textInputTexts
    }

    func reportTextInputError(_ message: String) { errors.append(message) }
  }
#endif
