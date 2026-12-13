#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  #if canImport(RcNativePlayerCore)
    @_spi(RemoteComposeController) import RcNativePlayerCore
  #endif

  /// What a text input controller needs from the view that shows the document.
  protocol NativeMacTextInputHost: NSView {
    /// The controller of the document's text inputs, which component views find through this host.
    var textInputs: NativeMacTextInputController { get }
    /// The installed component tree.
    var textInputRoot: NativeMacComponentView? { get }
    /// The installed frame's policy report, which an editor without a bound label is checked
    /// against before it opens.
    func textInputPolicyReport() throws -> NativeMacPolicyReport
    /// Resolves and installs the frame an edit produced; throws when the host refuses it.
    func installEditedText() throws
    /// Reports an editor that could not open or an edit the document refused.
    func reportTextInputError(_ message: String)
  }

  /// The work and measurements of a single speculative text edit frame.
  struct NativeMacTextEditRefinement {
    private struct Geometry: Hashable {
      let sizes: [Int: NativeSwiftMeasuredSize]

      func hash(into hasher: inout Hasher) {
        // Dictionary iteration order can differ for equal measurements.
        var combined = 0
        for (componentID, size) in sizes {
          var entry = Hasher()
          entry.combine(componentID)
          entry.combine(size.width)
          entry.combine(size.height)
          entry.combine(size.scroll?.hostDimension)
          entry.combine(size.scroll?.contentDimension)
          entry.combine(size.scroll?.maxScrollPosition)
          combined ^= entry.finalize()
        }
        hasher.combine(sizes.count)
        hasher.combine(combined)
      }
    }

    let maximumWork: Int
    private var seen: Set<Geometry> = []
    private var work = 0

    init(maximumWork: Int) { self.maximumWork = maximumWork }

    mutating func prepare(_ sizes: [Int: NativeSwiftMeasuredSize], work: Int) throws {
      guard seen.insert(Geometry(sizes: sizes)).inserted else {
        throw NativeSwiftCoreError.malformed(
          offset: 0, reason: "Text edit geometry does not settle")
      }
      let (total, overflow) = self.work.addingReportingOverflow(work)
      guard !overflow, total <= maximumWork else {
        throw RemoteComposeNativeLimitError.frameWorkExceeded(
          actual: overflow ? Int.max : total, maximum: maximumWork)
      }
      self.work = total
    }
  }

  /// Text input editing in a document view: the field AppKit overlays on a `TextInputLayout`, its
  /// focus, IME, undo, key-view links and accessibility order, as AndroidX `AndroidTextInputSupport`
  /// does for the Android host.
  @MainActor final class NativeMacTextInputController: NSObject, NSTextFieldDelegate {
    /// The native field overlaid on a `TextInputLayout` while the user edits it.
    private struct Editor {
      let field: NSTextField
      let componentID: Int
      /// The CoreText the field replaces on screen, when the input has one.
      let labelComponentID: Int?
      /// The input's view, which hosts the field.
      weak var target: NativeMacComponentView?
      /// The label hidden under the field while editing.
      weak var label: NSTextField?
    }

    enum CloseReason {
      case leavingField
      case editorUnavailable
    }

    /// The view showing the document; set once it exists.
    weak var host: (any NativeMacTextInputHost)?
    /// Whether the host lets this document's text inputs edit.
    let acceptsTextInput: Bool
    private let session: NativeSwiftDocumentSession
    private let executionLimits: RemoteComposeNativeExecutionLimits
    /// The active edit, if any.
    private var editor: Editor?
    /// Each text input's bound CoreText, by input, once looked up; `.some(nil)` when it has none.
    private var boundLabelComponentIDs: [Int: Int?] = [:]
    /// Ends the edit on a click outside the field; installed only while editing.
    private var pointerMonitor: Any?
    /// The text input views of the installed tree, by component, whose key-view links a rebuilt
    /// input takes over.
    private var keyViewInputs: [Int: NativeMacComponentView] = [:]

    init(
      session: NativeSwiftDocumentSession, editable: Bool,
      executionLimits: RemoteComposeNativeExecutionLimits
    ) {
      self.session = session
      self.executionLimits = executionLimits
      acceptsTextInput = editable && session.hasTextInputs
    }

    /// Whether an editor is open on one of the document's text inputs.
    var isEditing: Bool { editor != nil }

    /// Opens the editor on the input a click at `point` (host coordinates) lands on, after the
    /// document's click areas ran: AndroidX `CoreDocument.onClick` offers the click to the
    /// components last.
    func beginTakingClick(at point: NSPoint) {
      if acceptsTextInput, let target = inputTakingClick(at: point) { begin(target) }
    }

    /// `children` with the open editor's field added: an ancestor whose semantics hide descendants
    /// must not hide the field being typed into.
    func addingOpenField(to children: [Any]) -> [Any] {
      guard let field = editor?.field, !children.contains(where: { $0 as AnyObject === field })
      else { return children }
      return children + [field]
    }

    /// The innermost input under `point` (host coordinates), unless a tap or a control other than
    /// the open editor is nearer: AndroidX `Component.onClick`, top-most first.
    func inputTakingClick(at point: NSPoint) -> NativeMacComponentView? {
      guard let hit = host?.deepestView(at: point) else { return nil }
      for view in hit.selfAndSuperviews {
        if view is NSControl, view !== editor?.field { return nil }
        guard let component = view as? NativeMacComponentView else { continue }
        if component.opensTextEditor { return component }
        if component.node.supportedGestures.contains(.tap) { return nil }
      }
      return nil
    }

    /// Opens the editor on `target`, from a click, the key-view loop or an accessibility action.
    @discardableResult func begin(_ target: NativeMacComponentView) -> Bool {
      let componentID = target.node.componentID
      guard let host, editor?.componentID != componentID else { return false }
      close(.leavingField)
      // Committing the previous editor can rebuild the component tree and change this input's text.
      guard editor == nil, let window = host.window,
        let target = host.textInputRoot?.component(withID: componentID), target.opensTextEditor,
        let input = session.textInput(componentID: componentID)
      else { return false }
      if let refusal = NativeSwiftDocumentSession.textInputRefusal(input.value) {
        host.reportTextInputError("Native text input failed: \(refusal)")
        return false
      }
      let anchor = input.labelComponentID.flatMap { target.component(withID: $0) } ?? target
      let label = anchor.textInputLabel
      if label == nil {
        do {
          try validate(
            events: [], against: host.textInputPolicyReport(), editing: (componentID, label))
        } catch {
          host.reportTextInputError("Native text input failed: \(error.localizedDescription)")
          return false
        }
      }
      let field = makeField(text: input.value)
      editor = Editor(
        field: field, componentID: componentID, labelComponentID: input.labelComponentID,
        target: target, label: label)
      target.addSubview(field, positioned: .above, relativeTo: nil)
      updateLayout()
      if editor != nil, window.makeFirstResponder(field) {
        label?.isHidden = true
        observeUndo(of: field.currentEditor())
        // AppKit's window field editor can keep a click away from the document's recognizer.
        // Observe pointer downs before dispatch only while editing. The click still reaches its target.
        pointerMonitor = NSEvent.addLocalMonitorForEvents(
          matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
          MainActor.assumeIsolated { self?.didPressPointer(event) }
          return event
        }
        return true
      }
      close(.editorUnavailable)
      return false
    }

    /// A borderless single-line field that draws only its text over the hidden label.
    private func makeField(text: String) -> NSTextField {
      let field = NativeMacTextInputField(string: text)
      field.isBordered = false
      field.isBezeled = false
      field.drawsBackground = false
      field.focusRingType = .none
      field.usesSingleLineMode = true
      field.cell?.isScrollable = true
      field.delegate = self
      return field
    }

    /// Ends the edit on a press that does not land on the edited input. A press in the input's
    /// padding keeps the editor and its caret, as a press in an NSTextField's bezel does.
    private func didPressPointer(_ event: NSEvent) {
      guard let editor, let window = host?.window, event.window === window else { return }
      // The frame view's coordinates are the window's, so it hit-tests the event location as is.
      let pressed = window.contentView?.superview?.hitTest(event.locationInWindow)
      let landsOnInput = editor.target.map { pressed?.isDescendant(of: $0) == true } ?? false
      if !landsOnInput {
        close(.leavingField)
      } else if !editor.field.bounds.contains(
        editor.field.convert(event.locationInWindow, from: nil))
      {
        // A control in the input's padding can rebuild the tree. Admit marked text before
        // dispatching that click, even when plain padding keeps the editor open.
        commitComposition(in: editor.field)
      }
    }

    /// What the field editor's undo manager posts after an undo or a redo.
    private static let undoNotifications: [Notification.Name] = [
      .NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange,
    ]

    /// Field-editor undo and redo change the text without `didChangeText()`, so AppKit sends no
    /// `controlTextDidChange` for them; admit their result after they finish instead.
    private func observeUndo(of fieldEditor: NSText?) {
      guard let undoManager = fieldEditor?.undoManager else { return }
      for name in Self.undoNotifications {
        NotificationCenter.default.addObserver(
          self, selector: #selector(fieldEditorDidUndoOrRedo), name: name, object: undoManager)
      }
    }

    private func stopObservingUndo() {
      for name in Self.undoNotifications {
        NotificationCenter.default.removeObserver(self, name: name, object: nil)
      }
    }

    @objc private func fieldEditorDidUndoOrRedo(_ notification: Notification) { admitFieldText() }

    func removePointerMonitor() {
      guard let monitor = pointerMonitor else { return }
      pointerMonitor = nil
      NSEvent.removeMonitor(monitor)
    }

    /// Moves the open editor into `root`, a rebuilt tree, or ends it when its input is gone.
    func reanchor(in root: NativeMacComponentView) {
      guard var editor else { return }
      guard let target = root.component(withID: editor.componentID), target.opensTextEditor,
        !target.isHiddenOrHasHiddenAncestor
      else {
        close(.leavingField)
        return
      }
      let anchor = editor.labelComponentID.flatMap { target.component(withID: $0) } ?? target
      // Reparent while both targets are mounted in the same window. AppKit preserves the actual
      // field editor and its selection when its control never leaves that window.
      target.addSubview(editor.field, positioned: .above, relativeTo: nil)
      editor.target = target
      editor.label = anchor.textInputLabel
      editor.label?.isHidden = true
      self.editor = editor
    }

    /// Places the field over its label (or input) and shows the document's text in it.
    func updateLayout() {
      guard let editor else { return }
      guard let target = editor.target, let root = host?.textInputRoot,
        target.isDescendant(of: root), target.isShown
      else {
        close(.leavingField)
        return
      }
      let field = editor.field
      var frame = target.bounds
      if let label = editor.label, let parent = label.superview {
        field.font = label.font
        field.textColor = label.textColor
        field.alignment = label.alignment
        // Editing hides the label itself; the placement's ancestors indicate document visibility.
        if !parent.isHiddenOrHasHiddenAncestor,
          parent.selfAndSuperviews.allSatisfy({ $0.alphaValue > nativeMinimumVisibleAlpha })
        {
          let textFrame = target.convert(label.frame, from: parent)
          if !textFrame.isEmpty { frame = textFrame }
        }
      }
      if field.frame != frame { field.frame = frame }
      if let active = field.currentEditor() as? NSTextView, !active.hasMarkedText(),
        let documentText = session.textInputValue(componentID: editor.componentID),
        !NativeRedrawEquality.same(active.string, documentText)
      {
        resetFieldEditor(active, to: documentText)
      }
    }

    /// The field editing `target`, if it is the input being edited.
    func field(of target: NativeMacComponentView) -> NSTextField? {
      editor.flatMap { $0.target === target ? $0.field : nil }
    }

    /// The elements VoiceOver reaches in a text input: the field (the editor's while editing), then
    /// the input's other content, unless its semantics hide descendants. The bound label's text is
    /// the field's value, so it is not repeated; its semantic element, if any, stays.
    func accessibilityOrder(of target: NativeMacComponentView) -> [Any] {
      let field: Any = field(of: target) ?? target.textInputElement
      guard target.semanticBehavior?.descriptor.hidesDescendants != true else { return [field] }
      let boundLabel = boundLabelComponentID(ofInput: target.node.componentID)
        .flatMap { target.component(withID: $0)?.textInputLabel }
      let content = target.componentChildren.flatMap(\.accessibilityOrder)
        .filter { $0 as AnyObject !== boundLabel }
      return [field] + content
    }

    /// The CoreText bound to the text input `componentID`. The session's document never changes, so
    /// each input's subtree is searched once, not on every accessibility query.
    func boundLabelComponentID(ofInput componentID: Int) -> Int? {
      if let cached = boundLabelComponentIDs[componentID] { return cached }
      let labelComponentID = session.textInput(componentID: componentID)?.labelComponentID
      boundLabelComponentIDs[componentID] = .some(labelComponentID)
      return labelComponentID
    }

    /// The input's text, read by its accessibility element.
    func value(ofInput componentID: Int) -> String? {
      session.textInputValue(componentID: componentID)
    }

    /// The open field's view under `point` (`target`'s coordinates), when `target` is being edited.
    func hit(in target: NativeMacComponentView, at point: NSPoint) -> NSView? {
      guard let editor, editor.target === target else { return nil }
      return editor.field.hitTest(point)
    }

    /// Shows the label again. AndroidX `AndroidTextInputSupport.dismiss(true)` commits the
    /// composition when the user leaves an editor; unmarking admits it through the delegate.
    func close(_ reason: CloseReason) {
      guard let closing = editor else { return }
      if reason == .leavingField { commitComposition(in: closing.field) }
      // Admission can move the field into a new tree, or close it if its input has gone away.
      guard let editor, editor.field === closing.field else { return }
      self.editor = nil
      removePointerMonitor()
      stopObservingUndo()
      editor.field.delegate = nil
      if editor.field.currentEditor() != nil { host?.window?.makeFirstResponder(nil) }
      editor.field.removeFromSuperview()
      editor.label?.isHidden = false
    }

    /// Accessibility actions bypass the pointer monitor.
    func commitComposition() {
      if let field = editor?.field { commitComposition(in: field) }
    }

    private func commitComposition(in field: NSTextField) {
      guard let fieldEditor = field.currentEditor() as? NSTextView, fieldEditor.hasMarkedText()
      else { return }
      fieldEditor.unmarkText()
    }

    func controlTextDidEndEditing(_ notification: Notification) {
      guard let field = editor?.field, notification.object as? NSTextField === field else { return }
      close(.leavingField)
    }

    /// Tab and Shift-Tab move along the key-view loop from the input the field covers: the overlay
    /// is not in the loop, so AppKit's own move from it would leave the window first responder.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool
    {
      guard let editor, control === editor.field, let target = editor.target,
        let window = host?.window
      else { return false }
      let movesForward: Bool
      switch selector {
      case #selector(NSResponder.insertTab(_:)): movesForward = true
      case #selector(NSResponder.insertBacktab(_:)): movesForward = false
      default: return false
      }
      // With no neighbour, leave the field, its selection and undo history intact.
      guard let neighbour = movesForward ? target.nextValidKeyView : target.previousValidKeyView
      else { return true }
      close(.leavingField)
      if let current = host?.textInputRoot?.component(withID: editor.componentID) {
        if movesForward {
          window.selectKeyView(following: current)
        } else {
          window.selectKeyView(preceding: current)
        }
      } else if let input = neighbour as? NativeMacComponentView, input.isTextInput {
        begin(input)
      } else if neighbour.window === window {
        window.makeFirstResponder(neighbour)
      }
      return true
    }

    func controlTextDidChange(_ notification: Notification) {
      guard let field = editor?.field, notification.object as? NSTextField === field else { return }
      admitFieldText()
    }

    /// Applies the field's text to the document, or shows the document's text again when the
    /// document refuses it. Every change to the field's text comes here.
    private func admitFieldText() {
      guard let editor, let host,
        let fieldEditor = editor.field.currentEditor() as? NSTextView, !fieldEditor.hasMarkedText()
      else { return }
      let editedText = fieldEditor.string
      guard let previous = session.textInputValue(componentID: editor.componentID),
        !NativeRedrawEquality.same(previous, editedText)
      else { return }
      // A refused frame leaves the document as the edit found it, its action writes included.
      var checkpoint: NativeSwiftTextInputCheckpoint?
      do {
        checkpoint = try session.editTextInput(editedText, componentID: editor.componentID)
        try host.installEditedText()
      } catch {
        if let checkpoint { session.restoreTextInput(checkpoint) }
        resetFieldEditor(fieldEditor, to: previous)
        host.reportTextInputError("Native text edit failed: \(error.localizedDescription)")
      }
    }

    /// Replaces the field editor's text with the document's. Its undo history described the replaced
    /// text, and AppKit cannot drop single entries, so the history starts over.
    private func resetFieldEditor(_ fieldEditor: NSTextView, to documentText: String) {
      fieldEditor.string = documentText
      fieldEditor.undoManager?.removeAllActions()
    }

    /// AppKit links a window's key-view loop once, so an input view a frame rebuilt is outside it.
    /// Each rebuilt input takes over the links of the view it replaces, and inputs the frame no
    /// longer has are let go. O(components), with inputs.
    func linkRebuiltInputsIntoKeyViewLoop() {
      guard acceptsTextInput else { return }
      var inputs: [Int: NativeMacComponentView] = [:]
      host?.textInputRoot?.collectTextInputs(into: &inputs)
      for (componentID, input) in inputs {
        guard let replaced = keyViewInputs[componentID], replaced !== input else { continue }
        let next = replaced.nextKeyView
        replaced.previousKeyView?.nextKeyView = input
        input.nextKeyView = next
      }
      keyViewInputs = inputs
    }

    /// Checks a frame's events and strings against the host's limits, with the open editor's text.
    func validate(events: [NativeSwiftEvent], against report: NativeMacPolicyReport) throws {
      try validate(
        events: events, against: report, editing: editor.map { ($0.componentID, $0.label) })
    }

    /// Checks a frame's events and strings against the host's limits. A bound CoreText is already in
    /// the frame; an editor without one draws the input's text itself, so that text counts too.
    private func validate(
      events: [NativeSwiftEvent], against report: NativeMacPolicyReport,
      editing input: (componentID: Int, label: NSTextField?)?
    ) throws {
      let editorText = input.flatMap { input in
        input.label == nil ? session.textInputValue(componentID: input.componentID) : nil
      }
      try NativeMacPolicy.validate(
        events: events, against: report, executionLimits: executionLimits, editorText: editorText)
    }
  }

  extension NativeMacComponentView {
    /// The text input controller of the document this view is in.
    var textInputs: NativeMacTextInputController? {
      superview?.selfAndSuperviews.lazy.compactMap {
        ($0 as? any NativeMacTextInputHost)?.textInputs
      }
      .first
    }

    /// Adds this view and its descendant views that are text inputs to `inputs`, by component.
    func collectTextInputs(into inputs: inout [Int: NativeMacComponentView]) {
      if isTextInput { inputs[node.componentID] = self }
      for child in componentChildren { child.collectTextInputs(into: &inputs) }
    }

    var isTextInput: Bool { node.componentKind == NativeSwiftNodeSnapshot.textInputComponentKind }

    /// The elements VoiceOver reaches in this input when it opens an editor, else `nil`.
    var textInputOrder: [Any]? {
      guard opensTextEditor, let textInputs else { return nil }
      return textInputs.accessibilityOrder(of: self)
    }

    var receivesTextInput: Bool {
      isTextInput && textInputs?.acceptsTextInput == true
    }

    /// Whether focusing, pressing or clicking this view opens a text editor. An input with a tap of
    /// its own runs the tap instead; like AndroidX `TextInputLayout.onClick`, semantics' enabled flag
    /// plays no part.
    var opensTextEditor: Bool {
      receivesTextInput && !node.supportedGestures.contains(.tap)
    }

    /// The editor reached by activating a semantic ancestor at AndroidX's sentinel coordinates.
    var mergedEditorTarget: NativeMacComponentView? {
      guard textInputs?.acceptsTextInput == true, let target = firstUnconditionalClickTarget,
        target.opensTextEditor
      else { return nil }
      return target
    }

    /// A merged press was refused or handled when its target is an input, else it can fall back to
    /// the semantic element's tap.
    func activateMergedEditor() -> Bool? {
      guard let target = mergedEditorTarget else { return nil }
      return target.textInputs?.field(of: target) != nil || target.openTextEditor()
    }

    /// AndroidX offers the click to visible children last to first before the component itself.
    private var firstUnconditionalClickTarget: NativeMacComponentView? {
      guard isShown else { return nil }
      for child in componentChildren.reversed() {
        if let target = child.firstUnconditionalClickTarget { return target }
      }
      return opensTextEditor || node.supportedGestures.contains(.tap) ? self : nil
    }

    /// Whether this input can open an editor and has none open: AppKit's key-view loop and VoiceOver
    /// reach it as a text field, and focusing it opens the editor, as an NSTextField does.
    private var isIdleTextInput: Bool {
      guard opensTextEditor, let textInputs else { return false }
      return textInputs.field(of: self) == nil
    }

    /// The semantics this input's field announces, from the same resolution as its semantic element.
    var textInputSemantics: NativeMacTextInputSemantics {
      guard let descriptor = semanticBehavior?.descriptor else {
        return NativeMacTextInputSemantics()
      }
      let documentSetsRole = descriptor.role != nil && descriptor.role != .unknown
      let boundLabelComponentID = textInputs?.boundLabelComponentID(ofInput: node.componentID)
      var semantics = NativeMacTextInputSemantics(
        label: resolvedSemanticLabel(omittingTextOf: boundLabelComponentID),
        identifier: NativeAppKitAccessibility.identifier(
          for: descriptor, componentID: node.componentID),
        isEnabled: descriptor.isEnabled)
      if documentSetsRole {
        semantics.roleDescription = NativeAppKitAccessibility.role(for: descriptor).description(
          with: NativeAppKitAccessibility.subrole(for: descriptor.elementKind))
      }
      return semantics
    }

    override var acceptsFirstResponder: Bool { isIdleTextInput }

    /// Tab and Shift-Tab in a shown window open the editor, as NSTextField hands focus to its field
    /// editor. Other focus is refused: like AndroidX, only a click (the recognizer) opens it.
    override func becomeFirstResponder() -> Bool {
      guard let window, window.isVisible, window.keyViewSelectionDirection != .directSelection
      else { return false }
      return openTextEditor()
    }

    /// Opens the editor for an accessibility press or focus; returns whether one is open.
    func openTextEditor() -> Bool {
      guard isIdleTextInput, let textInputs else { return false }
      return textInputs.begin(self)
    }
  }

  /// What VoiceOver hears for a text input's field besides its value, read on every query by both
  /// the idle element and the open editor's field, so the two never drift.
  struct NativeMacTextInputSemantics {
    /// The semantic element's label without the text the field shows as its value.
    var label: String?
    var identifier: String?
    /// The semantics' enabled state. Only the idle element reports it: like AndroidX's plain editor,
    /// the open field reports enabled because it accepts typing.
    var isEnabled = true
    /// AppKit's description of the role the semantic element would have, or of a text field when
    /// the document sets none; the role itself stays a text field so VoiceOver still offers editing.
    var roleDescription = NSAccessibility.Role.textField.description(with: nil)
  }

  /// The open editor's field. It announces its input's semantics as the idle element does, read from
  /// the input view it is installed in.
  private final class NativeMacTextInputField: NSTextField {
    override func accessibilityLabel() -> String? { semantics?.label }

    override func accessibilityIdentifier() -> String { semantics?.identifier ?? "" }

    override func accessibilityRoleDescription() -> String? {
      (semantics ?? NativeMacTextInputSemantics()).roleDescription
    }

    private var semantics: NativeMacTextInputSemantics? {
      (superview as? NativeMacComponentView)?.textInputSemantics
    }
  }

  /// An idle `TextInputLayout`'s VoiceOver identity: a text field whose value is the document's text.
  /// Pressing or focusing it opens the editor, which then stands in its place.
  final class NativeMacTextInputElement: NSAccessibilityElement {
    private weak var owner: NativeMacComponentView?

    init(owner: NativeMacComponentView) {
      self.owner = owner
      super.init()
      setAccessibilityRole(.textField)
    }

    override func accessibilityFrame() -> NSRect {
      let owner = self.owner
      return MainActor.assumeIsolated { owner?.semanticScreenFrame ?? .zero }
    }

    override func accessibilityLabel() -> String? { semantics.label }

    override func accessibilityValue() -> Any? {
      let owner = self.owner
      let text: String? = MainActor.assumeIsolated {
        owner.flatMap { $0.textInputs?.value(ofInput: $0.node.componentID) }
      }
      return text
    }

    /// An `NSAccessibilityElement` reports disabled by default; this one reports its semantics'.
    override func isAccessibilityEnabled() -> Bool { semantics.isEnabled }

    override func accessibilityIdentifier() -> String? { semantics.identifier ?? "" }

    override func accessibilityRoleDescription() -> String? { semantics.roleDescription }

    private var semantics: NativeMacTextInputSemantics {
      let owner = self.owner
      return MainActor.assumeIsolated { owner?.textInputSemantics ?? NativeMacTextInputSemantics() }
    }

    override func accessibilityPerformPress() -> Bool {
      let owner = self.owner
      return MainActor.assumeIsolated { owner?.openTextEditor() ?? false }
    }

    override func setAccessibilityFocused(_ focused: Bool) {
      guard focused else { return }
      let owner = self.owner
      MainActor.assumeIsolated { _ = owner?.openTextEditor() }
    }
  }

  extension NSView {
    /// The deepest view under a point in this view's coordinates.
    func deepestView(at point: NSPoint) -> NSView? {
      // `hitTest` wants the superview's coordinates; converting keeps a flipped y from missing.
      hitTest(superview.map { convert(point, to: $0) } ?? point)
    }

    /// This view, then each of its superviews out to the window's.
    var selfAndSuperviews: UnfoldFirstSequence<NSView> {
      sequence(first: self, next: \.superview)
    }

    /// Whether the view shows: neither it nor an ancestor is hidden, and it is not faded out.
    var isShown: Bool { !isHiddenOrHasHiddenAncestor && alphaValue > nativeMinimumVisibleAlpha }
  }
#endif
