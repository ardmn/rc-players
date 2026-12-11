#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  #if canImport(RcNativePlayerCore)
    @_spi(RemoteComposeController) import RcNativePlayerCore
  #endif

  /// Text input editing: the field AppKit overlays on a `TextInputLayout`, its focus and IME.
  extension NativeMacDocumentView: NSTextFieldDelegate {
    /// Whether the host lets this document's text inputs edit.
    var acceptsTextInput: Bool { inputConfiguration.editable && session.hasTextInputs }

    /// Whether an editor is open on one of the document's text inputs.
    var isEditingText: Bool { textInput.editor != nil }

    /// Opens the editor on the input a click lands on, after the document's click areas ran: AndroidX
    /// `CoreDocument.onClick` offers the click to the components last.
    func beginTextInputTakingClick(at point: NSPoint) {
      if acceptsTextInput, let target = textInputTakingClick(at: point) {
        beginTextInput(target)
      }
    }

    /// `children` with the open editor's field added: an ancestor whose semantics hide descendants
    /// must not hide the field being typed into.
    func addingOpenTextInputField(to children: [Any]) -> [Any] {
      guard let field = textInput.editor?.field,
        !children.contains(where: { $0 as AnyObject === field })
      else { return children }
      return children + [field]
    }

    /// The innermost input under `point` (this view's coordinates), unless a tap or a control other
    /// than the open editor is nearer: AndroidX `Component.onClick`, top-most first.
    func textInputTakingClick(at point: NSPoint) -> NativeMacComponentView? {
      guard let hit = deepestView(at: point) else { return nil }
      for view in hit.selfAndSuperviews {
        if view is NSControl, view !== textInput.editor?.field { return nil }
        guard let component = view as? NativeMacComponentView else { continue }
        if component.opensTextEditor { return component }
        if component.node.supportedGestures.contains(.tap) { return nil }
      }
      return nil
    }

    /// Opens the editor on `target`, from a click, the key-view loop or an accessibility action.
    func beginTextInput(_ target: NativeMacComponentView) {
      let componentID = target.node.componentID
      guard let window, textInput.editor?.componentID != componentID,
        let input = session.textInput(componentID: componentID)
      else { return }
      if let refusal = NativeSwiftDocumentSession.textInputRefusal(input.value) {
        onError("Native text input failed: \(refusal)")
        return
      }
      let anchor = input.labelComponentID.flatMap { target.component(withID: $0) } ?? target
      let label = anchor.textInputLabel
      if label == nil {
        do {
          let report = try NativeMacPolicy.evaluate(
            snapshot, compatibility: compatibility, executionLimits: executionLimits)
          try validate(events: [], against: report, editing: (componentID, label))
        } catch {
          onError("Native text input failed: \(error.localizedDescription)")
          return
        }
      }
      endTextInput()
      let field = makeTextInputField(text: input.value)
      textInput.editor = NativeMacTextInputState.Editor(
        field: field, componentID: componentID, labelComponentID: input.labelComponentID,
        target: target, label: label)
      target.addSubview(field, positioned: .above, relativeTo: nil)
      updateTextInputLayout()
      if textInput.editor != nil, window.makeFirstResponder(field) {
        label?.isHidden = true
        observeUndo(of: field.currentEditor())
        // AppKit's window field editor can keep a click away from the document's recognizer.
        // Observe pointer downs before dispatch only while editing. The click still reaches its target.
        textInput.pointerMonitor = NSEvent.addLocalMonitorForEvents(
          matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
          MainActor.assumeIsolated { self?.didPressPointer(event) }
          return event
        }
      } else {
        endTextInput()
      }
    }

    /// A borderless single-line field that draws only its text over the hidden label.
    private func makeTextInputField(text: String) -> NSTextField {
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
      guard let editor = textInput.editor, let window, event.window === window else { return }
      // The frame view's coordinates are the window's, so it hit-tests the event location as is.
      let pressed = window.contentView?.superview?.hitTest(event.locationInWindow)
      let landsOnInput = editor.target.map { pressed?.isDescendant(of: $0) == true } ?? false
      if !landsOnInput { finishTextInput() }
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

    func removeTextInputPointerMonitor() {
      guard let monitor = textInput.pointerMonitor else { return }
      textInput.pointerMonitor = nil
      NSEvent.removeMonitor(monitor)
    }

    func reanchorTextInput(in root: NativeMacComponentView) {
      guard var editor = textInput.editor else { return }
      guard let target = root.component(withID: editor.componentID), target.opensTextEditor,
        !target.isHiddenOrHasHiddenAncestor
      else {
        endTextInput()
        return
      }
      let anchor = editor.labelComponentID.flatMap { target.component(withID: $0) } ?? target
      // Reparent while both targets are mounted in the same window. AppKit preserves the actual
      // field editor and its selection when its control never leaves that window.
      target.addSubview(editor.field, positioned: .above, relativeTo: nil)
      editor.target = target
      editor.label = anchor.textInputLabel
      editor.label?.isHidden = true
      textInput.editor = editor
    }

    func updateTextInputLayout() {
      guard let editor = textInput.editor else { return }
      guard let target = editor.target, target.isDescendant(of: component), target.isShown else {
        endTextInput()
        return
      }
      let field = editor.field
      var frame = target.bounds
      if let label = editor.label, let parent = label.superview {
        field.font = label.font
        field.textColor = label.textColor
        field.alignment = label.alignment
        let textFrame = target.convert(label.frame, from: parent)
        if !textFrame.isEmpty { frame = textFrame }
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
    func textInputField(of target: NativeMacComponentView) -> NSTextField? {
      textInput.editor.flatMap { $0.target === target ? $0.field : nil }
    }

    /// The elements VoiceOver reaches in a text input: the field (the editor's while editing), then
    /// the input's other content, unless its semantics hide descendants. The bound label's text is
    /// the field's value, so it is not repeated; its semantic element, if any, stays.
    func textInputAccessibilityOrder(of target: NativeMacComponentView) -> [Any] {
      let field: Any = textInputField(of: target) ?? target.textInputElement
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
      if let cached = textInput.boundLabelComponentIDs[componentID] { return cached }
      let labelComponentID = session.textInput(componentID: componentID)?.labelComponentID
      textInput.boundLabelComponentIDs[componentID] = .some(labelComponentID)
      return labelComponentID
    }

    /// The document's current value of the text input `componentID`.
    func textInputValue(componentID: Int) -> String? {
      session.textInputValue(componentID: componentID)
    }

    func textInputHit(in target: NativeMacComponentView, at point: NSPoint) -> NSView? {
      guard let editor = textInput.editor, editor.target === target else { return nil }
      return editor.field.hitTest(point)
    }

    func endTextInput() {
      guard let editor = textInput.editor else { return }
      textInput.editor = nil
      removeTextInputPointerMonitor()
      stopObservingUndo()
      editor.field.delegate = nil
      if editor.field.currentEditor() != nil { window?.makeFirstResponder(nil) }
      editor.field.removeFromSuperview()
      editor.label?.isHidden = false
    }

    func controlTextDidEndEditing(_ notification: Notification) {
      guard let field = textInput.editor?.field, notification.object as? NSTextField === field
      else {
        return
      }
      finishTextInput()
    }

    /// Ends the edit the user leaves, committing an input method's composition first, which admits
    /// it through `controlTextDidChange`: AndroidX `AndroidTextInputSupport.dismiss(true)` commits.
    private func finishTextInput() {
      if let fieldEditor = textInput.editor?.field.currentEditor() as? NSTextView,
        fieldEditor.hasMarkedText()
      {
        fieldEditor.unmarkText()
      }
      endTextInput()
    }

    /// Tab and Shift-Tab move along the key-view loop from the input the field covers: the overlay
    /// is not in the loop, so AppKit's own move from it would leave the window first responder.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool
    {
      guard let editor = textInput.editor, control === editor.field, let target = editor.target,
        let window
      else { return false }
      let movesForward: Bool
      switch selector {
      case #selector(NSResponder.insertTab(_:)): movesForward = true
      case #selector(NSResponder.insertBacktab(_:)): movesForward = false
      default: return false
      }
      // Read while editing, when the input itself is not a valid key view.
      let neighbour = movesForward ? target.nextValidKeyView : target.previousValidKeyView
      endTextInput()
      guard neighbour != nil else {
        // An input added after the window built its loop has no neighbours; it keeps the focus.
        beginTextInput(target)
        return true
      }
      if movesForward {
        window.selectKeyView(following: target)
      } else {
        window.selectKeyView(preceding: target)
      }
      return true
    }

    func controlTextDidChange(_ notification: Notification) {
      guard let field = textInput.editor?.field, notification.object as? NSTextField === field
      else {
        return
      }
      admitFieldText()
    }

    /// Applies the field's text to the document, or shows the document's text again when the
    /// document refuses it. Every change to the field's text comes here.
    private func admitFieldText() {
      guard let editor = textInput.editor,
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
        try resolveAndInstall(timeSeconds: sampleTime(), wallClock: nativeSystemWallClock())
      } catch {
        if let checkpoint { session.restoreTextInput(checkpoint) }
        resetFieldEditor(fieldEditor, to: previous)
        onError("Native text edit failed: \(error.localizedDescription)")
      }
    }

    /// Replaces the field editor's text with the document's. Its undo history described the replaced
    /// text, and AppKit cannot drop single entries, so the history starts over.
    private func resetFieldEditor(_ fieldEditor: NSTextView, to documentText: String) {
      fieldEditor.string = documentText
      fieldEditor.undoManager?.removeAllActions()
    }

    /// AppKit links a window's key-view loop once, so an input view a frame rebuilt is outside it.
    /// Each rebuilt input takes over the links of the view it replaces. O(components), with inputs.
    func linkRebuiltInputsIntoKeyViewLoop() {
      guard acceptsTextInput else { return }
      var inputs: [Int: NativeMacComponentView] = [:]
      component.collectTextInputs(into: &inputs)
      for (componentID, input) in inputs {
        guard let replaced = textInput.keyViewInputs[componentID], replaced !== input else {
          continue
        }
        let next = replaced.nextKeyView
        replaced.previousKeyView?.nextKeyView = input
        input.nextKeyView = next
      }
      textInput.keyViewInputs = inputs
    }

    /// Checks a frame's events and strings against the host's limits, with the open editor's text.
    func validate(events: [NativeSwiftEvent], against report: NativeMacPolicyReport) throws {
      try validate(
        events: events, against: report,
        editing: textInput.editor.map { ($0.componentID, $0.label) })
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
    /// Adds this view and its descendant views that are text inputs to `inputs`, by component.
    func collectTextInputs(into inputs: inout [Int: NativeMacComponentView]) {
      if isTextInput { inputs[node.componentID] = self }
      for child in componentChildren { child.collectTextInputs(into: &inputs) }
    }

    /// AndroidX offers a click to the top-most component first (`Component.onClick`), and a text
    /// input takes it, so an ancestor's tap does not begin on a press that lands on one.
    func gestureRecognizerShouldBegin(_ gestureRecognizer: NSGestureRecognizer) -> Bool {
      guard gestureRecognizer === tapRecognizer, let documentView else { return true }
      return documentView.textInputTakingClick(at: gestureRecognizer.location(in: documentView))
        == nil
    }

    var isTextInput: Bool { node.componentKind == NativeSwiftNodeSnapshot.textInputComponentKind }

    /// The elements VoiceOver reaches in this input when it opens an editor, else `nil`.
    var textInputOrder: [Any]? {
      guard opensTextEditor, let documentView else { return nil }
      return documentView.textInputAccessibilityOrder(of: self)
    }

    var receivesTextInput: Bool {
      isTextInput && documentView?.acceptsTextInput == true
    }

    /// Whether focusing, pressing or clicking this view opens a text editor. An input with a tap of
    /// its own runs the tap instead; like AndroidX `TextInputLayout.onClick`, semantics' enabled flag
    /// plays no part.
    var opensTextEditor: Bool {
      receivesTextInput && !node.supportedGestures.contains(.tap)
    }

    /// Whether this input can open an editor and has none open: AppKit's key-view loop and VoiceOver
    /// reach it as a text field, and focusing it opens the editor, as an NSTextField does.
    private var isIdleTextInput: Bool {
      guard opensTextEditor, let documentView else { return false }
      return documentView.textInputField(of: self) == nil
    }

    /// The semantics this input's field announces, from the same resolution as its semantic element.
    var textInputSemantics: NativeMacTextInputSemantics {
      guard let descriptor = semanticBehavior?.descriptor else {
        return NativeMacTextInputSemantics()
      }
      let documentSetsRole = descriptor.role != nil && descriptor.role != .unknown
      let boundLabelComponentID = documentView?.boundLabelComponentID(ofInput: node.componentID)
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
      guard isIdleTextInput, let documentView else { return false }
      documentView.beginTextInput(self)
      return documentView.textInputField(of: self) != nil
    }

    /// The input's text, read by its accessibility element.
    var textInputValue: String? { documentView?.textInputValue(componentID: node.componentID) }

    var textInputLabel: NSTextField? { labels.first }
  }

  /// A document view's text input state: the open editor and what it looks up.
  struct NativeMacTextInputState {
    /// The native field overlaid on a `TextInputLayout` while the user edits it.
    struct Editor {
      let field: NSTextField
      let componentID: Int
      /// The CoreText the field replaces on screen, when the input has one.
      let labelComponentID: Int?
      /// The input's view, which hosts the field.
      weak var target: NativeMacComponentView?
      /// The label hidden under the field while editing.
      weak var label: NSTextField?
    }

    /// The active edit, if any.
    var editor: Editor?
    /// Each text input's bound CoreText, by input, once looked up; `.some(nil)` when it has none.
    var boundLabelComponentIDs: [Int: Int?] = [:]
    /// Ends the edit on a click outside the field; installed only while editing.
    var pointerMonitor: Any?
    /// The text input views of the installed tree, by component, whose key-view links a rebuilt
    /// input takes over.
    var keyViewInputs: [Int: NativeMacComponentView] = [:]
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
      return MainActor.assumeIsolated { owner?.textInputValue }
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
