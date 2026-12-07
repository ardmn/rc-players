#if canImport(UIKit)
  #if canImport(RcNativePlayerCore)
    @_spi(RemoteComposeController) import RcNativePlayerCore
  #endif
  import UIKit

  /// One open editor: the text field over a TextInputLayout's label, and what the document took.
  @MainActor
  final class NativeTextInputEdit {
    let field: UITextField
    /// The TextInputLayout being edited.
    let componentID: Int
    /// The label the field covers while it is open.
    let labelComponentID: Int
    /// Paths of the fixed text leaves an accepted edit may update in place; nil when the edit
    /// needs a full view update.
    let fixedPlacementPaths: [[Int]]?
    weak var target: NativeComponentView?
    weak var label: NativeTextLabel?
    /// The newest text the document accepted from this field or showed in its label.
    var acceptedText: String
    /// The newest text queued for the document or accepted by it, so an unchanged field is not
    /// queued twice.
    var newestDraft: String

    init(
      field: UITextField, target: NativeComponentView, label: NativeTextLabel,
      state: NativePlayerEngine.TextInputEditorState
    ) {
      self.field = field
      componentID = target.textInputComponentID
      labelComponentID = state.labelComponentID
      fixedPlacementPaths = state.fixedPlacementPaths
      self.target = target
      self.label = label
      acceptedText = state.currentText
      newestDraft = state.currentText
    }

    /// The field's text once composition has committed; nil while IME text is still marked.
    var committedFieldText: String? {
      field.markedTextRange == nil ? field.text : nil
    }
  }

  /// Presents a `UITextField` over a document's single-line TextInputLayout and queues each
  /// committed change for the document. The player owns one, which follows its mounted document
  /// view. Main-actor only, like UIKit.
  @MainActor
  final class NativeDocumentTextEditor: NSObject, UITextFieldDelegate {
    /// Reads a TextInputLayout's current text and label.
    typealias LoadEditorState =
      @MainActor (_ componentID: Int) async -> NativePlayerEngine.TextInputEditorState?
    /// Queues a draft for the document; `reply` is called exactly once with the admission.
    typealias SubmitDraft =
      @MainActor (
        _ draft: String, _ componentID: Int,
        _ reply: @escaping @MainActor (RemoteComposeNativeInputAdmission) -> Void
      ) -> Void

    /// The mounted document view the editor serves; the view's `textEditor` points back here.
    weak var documentView: NativeDocumentView? {
      didSet {
        guard documentView !== oldValue else { return }
        if oldValue?.textEditor === self { oldValue?.textEditor = nil }
        documentView?.textEditor = self
      }
    }
    /// Whether the host allows document text editing. Turning it off discards an open draft.
    var isEnabled = false {
      didSet { if !isEnabled { end(discardingDraft: true) } }
    }
    var loadEditorState: LoadEditorState?
    var submitDraft: SubmitDraft?
    /// Reports why an input cannot be edited, such as text the field cannot hold.
    var reportRefusal: (@MainActor (_ reason: String) -> Void)?
    /// What the editor is doing. One value, so a waiting open request and an open field never
    /// coexist.
    private enum State {
      case idle
      /// An open request on `componentID` waiting for its editor state; cancelled on close.
      case opening(componentID: Int, task: Task<Void, Never>)
      case editing(NativeTextInputEdit)
    }
    private var state = State.idle
    /// The open edit, if the editor is editing.
    private var edit: NativeTextInputEdit? {
      if case .editing(let edit) = state { edit } else { nil }
    }
    /// Drafts queued for the document and not answered yet. An editor opens only at zero, so it
    /// reads the text its predecessor's last draft left.
    private var unansweredDrafts = 0
    /// Signalled whenever a draft is answered, for an open request waiting on `unansweredDrafts`.
    private let draftAnswered = RemoteComposeNativeInputAvailability()

    /// Whether the editor is open or an open request is waiting for the editor state.
    var isEditingOrOpening: Bool {
      if case .idle = state { false } else { true }
    }
    var activeField: UITextField? { edit?.field }

    // MARK: Taps

    /// Whether a tap at `point` (in the root component's coordinates) lands on the open input,
    /// which keeps the editor and its caret.
    func keepsEditing(forTapAt point: CGPoint) -> Bool {
      guard let target = edit?.target, let root = documentView?.componentView else { return false }
      return target.bounds.contains(root.convert(point, to: target))
    }

    /// Opens an editor on the text input under `point`, unless a control or a tap handler
    /// takes the tap first.
    func beginEditing(at point: CGPoint) {
      guard isEnabled, let root = documentView?.componentView else { return }
      var hit = root.hitTest(point, with: nil)
      while let view = hit {
        if view is UIControl { return }
        if let target = view as? NativeComponentView {
          if target.handlesTap { return }
          if target.isTextInput {
            beginEditing(on: target)
            return
          }
        }
        hit = view.superview
      }
    }

    /// Opens an editor on `target`, from a tap or an accessibility activation. An editor open on
    /// another input closes first and queues its draft, as a tap elsewhere does.
    func beginEditing(on target: NativeComponentView) {
      guard isEnabled, target.hasEnabledTextInput,
        edit?.componentID != target.textInputComponentID
      else { return }
      end()
      open(componentID: target.textInputComponentID)
    }

    /// Cancels the open request waiting for `componentID`'s editor state, if there is one.
    func cancelOpen(ofComponentID componentID: Int) {
      guard case .opening(componentID, let task) = state else { return }
      task.cancel()
      state = .idle
    }

    /// Waits until every draft is answered, then reads the editor state of `componentID` and
    /// presents the field on whichever view shows that input by then, since a frame may rebuild
    /// the tree meanwhile. Callers end the editor first, which cancels an earlier request.
    private func open(componentID: Int) {
      guard let loadEditorState else { return }
      let task = Task { [weak self] in
        await self?.waitUntilDraftsAreAnswered()
        let editorState = await loadEditorState(componentID)
        guard !Task.isCancelled, let self else { return }
        self.state = .idle
        guard let editorState,
          let target = self.documentView?.componentView.textInputTarget(withID: componentID),
          let label = self.editableLabel(in: target, for: editorState)
        else { return }
        self.present(on: target, over: label, state: editorState)
      }
      state = .opening(componentID: componentID, task: task)
    }

    /// `target`'s label for `state`, while the target is still mounted, enabled and visible and
    /// the field can hold its text. Text it cannot hold is reported.
    private func editableLabel(
      in target: NativeComponentView, for state: NativePlayerEngine.TextInputEditorState
    ) -> NativeTextLabel? {
      guard let documentView, documentView.window != nil, target.isDescendant(of: documentView),
        target.hasEnabledTextInput,
        let label = target.textInputLabel(withID: state.labelComponentID),
        isVisibleInDocument(label.superview)
      else { return nil }
      if let refusal = NativeSwiftDocumentSession.textInputRefusal(state.currentText) {
        reportRefusal?(refusal)
        return nil
      }
      return label
    }

    private func present(
      on target: NativeComponentView, over label: NativeTextLabel,
      state: NativePlayerEngine.TextInputEditorState
    ) {
      let field = UITextField()
      field.text = state.currentText
      field.delegate = self
      field.autocorrectionType = .no
      field.autocapitalizationType = .none
      field.accessibilityIdentifier = "rc-native-text-input-\(target.textInputComponentID)"
      field.accessibilityLabel = target.textInputAccessibilityLabel
      field.addTarget(self, action: #selector(fieldTextDidChange), for: .editingChanged)
      let edit = NativeTextInputEdit(field: field, target: target, label: label, state: state)
      self.state = .editing(edit)
      target.addSubview(field)
      field.joinFocusGroup(of: target)
      layoutField()
      guard field.becomeFirstResponder() else {
        end()
        return
      }
      label.isHidden = true
      documentView?.publishAccessibilityElements()
    }

    // MARK: Document updates

    /// Serves `next`, the tree that replaces the current one. An open field, which belongs to the
    /// same session, moves to its matching input, so UIKit keeps its live input session (marked
    /// text, selection). Call it while both trees are in the window. A waiting open request
    /// presents on whichever view is mounted.
    func reanchor(in next: NativeDocumentView) {
      let window = documentView?.window
      documentView = next
      guard let edit else { return }
      // Otherwise the old tree's removal resigns the field, which ends the edit and queues its
      // draft.
      guard next.window != nil, next.window === window,
        let target = next.componentView.textInputTarget(withID: edit.componentID),
        let label = target.textInputLabel(withID: edit.labelComponentID),
        target.hasEnabledTextInput, isVisibleInDocument(label.superview)
      else { return }

      edit.label?.isHidden = false
      edit.target = target
      edit.label = label
      let field = edit.field
      field.accessibilityLabel = target.textInputAccessibilityLabel
      target.addSubview(field)
      field.joinFocusGroup(of: target)
      label.isHidden = true
      layoutField()
      documentDidUpdate()
      next.publishAccessibilityElements()
    }

    /// The fixed text leaves an accepted edit of `componentID` may update in place.
    func fixedPlacementPaths(forComponentID componentID: Int) -> [[Int]]? {
      guard let edit, edit.componentID == componentID else { return nil }
      return edit.fixedPlacementPaths
    }

    /// Shows text the document now holds (a host write, for example) in the field, unless the
    /// user has a draft the document has not answered yet.
    func documentDidUpdate() {
      guard let edit, !holdsUnacceptedText(edit), let admittedText = edit.label?.text,
        !NativeRedrawEquality.same(edit.field.text, admittedText)
      else { return }
      replaceFieldText(of: edit, with: admittedText)
    }

    /// Whether `edit`'s field shows text the document has not accepted: a draft still queued, a
    /// composition, or a draft it did not take.
    private func holdsUnacceptedText(_ edit: NativeTextInputEdit) -> Bool {
      guard unansweredDrafts == 0, let fieldText = edit.committedFieldText else { return true }
      return !NativeRedrawEquality.same(fieldText, edit.acceptedText)
    }

    /// Replaces the field's text and keeps the caret or selection at the same offsets.
    private func replaceFieldText(of edit: NativeTextInputEdit, with text: String) {
      guard NativeSwiftDocumentSession.textInputRefusal(text) == nil else {
        end(discardingDraft: true)
        return
      }
      let field = edit.field
      let selection = field.selectedTextRange.map { field.offsets(of: $0) }
      edit.acceptedText = text
      edit.newestDraft = text
      field.text = text
      if let selection { field.select(offsets: selection) }
    }

    // MARK: Layout

    /// Lays out the root first, so the field follows its label within the same pass.
    func layoutIfEditing() {
      guard edit != nil else { return }
      documentView?.componentView.layoutIfNeeded()
      layoutField()
    }

    /// Places the field over its label with the label's font, alignment and colour; closes the
    /// editor once its input is gone, disabled or hidden.
    func layoutField() {
      guard let edit else { return }
      guard let documentView, let target = edit.target, target.isDescendant(of: documentView),
        let label = edit.label, label.isDescendant(of: target),
        target.hasEnabledTextInput, isVisibleInDocument(label.superview)
      else {
        end()
        return
      }
      let field = edit.field
      let anchor = label.convert(label.bounds, to: target)
      field.frame = anchor.isEmpty ? target.bounds : anchor
      field.font = label.font
      field.textAlignment = label.textAlignment
      field.textColor = label.textColor
    }

    /// Whether `view` and each ancestor up to the document view is shown.
    private func isVisibleInDocument(_ view: UIView?) -> Bool {
      var ancestor = view
      while let current = ancestor {
        if current.isHidden || current.alpha <= 0.01 { return false }
        if current === documentView { return true }
        ancestor = current.superview
      }
      return false
    }

    // MARK: Drafts

    /// Closes the editor now and removes its field on the next main-queue turn, hidden meanwhile.
    ///
    /// Callers run inside UIKit callbacks (delegate, gesture, focus, layout) or host calls made from
    /// them, and the focus system raises when its focused item leaves the window mid-update.
    ///
    /// - Parameter discardingDraft: Drop the field's text. Otherwise the marked text is committed
    ///   first and the newest draft is queued, since UIKit would commit it on resign after the
    ///   editor let go.
    func end(discardingDraft: Bool = false) {
      if case .opening(_, let task) = state { task.cancel() }
      guard let edit else {
        state = .idle
        return
      }
      if !discardingDraft {
        if edit.field.markedTextRange != nil { edit.field.unmarkText() }
        offer(edit)
      }
      state = .idle
      edit.field.delegate = nil
      edit.field.resignFirstResponder()
      // Not drawn over the label meanwhile. A focus update runs within one main-queue turn.
      edit.field.alpha = 0
      DispatchQueue.main.async { [field = edit.field] in field.removeFromSuperview() }
      edit.label?.isHidden = false
      documentView?.publishAccessibilityElements()
    }

    @objc func fieldTextDidChange() {
      if let edit { offer(edit) }
    }

    /// Queues the field's committed text, unless it is the newest draft already.
    private func offer(_ edit: NativeTextInputEdit) {
      guard let submitDraft, let draft = edit.committedFieldText,
        !NativeRedrawEquality.same(draft, edit.newestDraft)
      else { return }
      edit.newestDraft = draft
      unansweredDrafts += 1
      submitDraft(draft, edit.componentID) { [weak self] admission in
        self?.recordReply(admission, to: draft, of: edit)
      }
    }

    /// Counts the reply to `draft`. A refused last draft that the field still shows gives way to
    /// the document's text; a deferred one was replaced by a newer draft or dropped with its
    /// session.
    private func recordReply(
      _ admission: RemoteComposeNativeInputAdmission, to draft: String,
      of edit: NativeTextInputEdit
    ) {
      unansweredDrafts -= 1
      draftAnswered.signal()
      if admission == .accepted { edit.acceptedText = draft }
      guard admission == .refused, unansweredDrafts == 0 else { return }
      // Nothing newer is queued, so the field's text is offered again even when it is this draft.
      edit.newestDraft = edit.acceptedText
      guard self.edit === edit, let fieldText = edit.committedFieldText,
        NativeRedrawEquality.same(fieldText, draft)
      else { return }
      replaceFieldText(of: edit, with: edit.label?.text ?? edit.acceptedText)
    }

    /// Returns once every queued draft is answered, or the calling task is cancelled.
    private func waitUntilDraftsAreAnswered() async {
      var mark = draftAnswered.mark
      while unansweredDrafts > 0, !Task.isCancelled {
        await draftAnswered.wait(after: mark)
        mark = draftAnswered.mark
      }
    }

    // MARK: UITextFieldDelegate

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
      end()
      return true
    }

    /// UIKit ends editing when the field resigns, from inside a focus update when Tab or Shift-Tab
    /// moves focus off it.
    func textFieldDidEndEditing(_ textField: UITextField) {
      if edit?.field === textField { end() }
    }
  }

  // MARK: - Player

  extension RemoteComposeNativePlayerView {
    /// The player's one text editor, wired to this player.
    func makeTextEditor() -> NativeDocumentTextEditor {
      let editor = NativeDocumentTextEditor()
      editor.isEnabled = allowsDocumentTextEditing
      editor.loadEditorState = { [weak self] componentID in
        await self?.textInputEditorState(componentID: componentID)
      }
      editor.reportRefusal = { [weak self] reason in self?.onError(.decode(reason)) }
      editor.submitDraft = { [weak self] draft, componentID, reply in
        guard let self else {
          reply(.refused)
          return
        }
        self.enqueue(.textInput(draft, componentID: componentID), reply: reply)
      }
      return editor
    }

    private func textInputEditorState(
      componentID: Int
    ) async -> NativePlayerEngine.TextInputEditorState? {
      guard let engine = openEngine, allowsDocumentTextEditing else { return nil }
      let generation = self.generation
      let state = await engine.textInput(componentID: componentID)
      return generation == self.generation ? state : nil
    }
  }

  extension NativePlayerEngine.Input {
    /// Whether this is a newer draft of the input `earlier` drafts, so it replaces `earlier` in the
    /// queue.
    func replacesDraft(_ earlier: Self) -> Bool {
      guard case .textInput(_, let componentID) = self,
        case .textInput(_, let earlierComponentID) = earlier
      else { return false }
      return componentID == earlierComponentID
    }
  }

  extension UITextField {
    /// Puts the field in `input`'s focus group instead of a group of its own, so Tab from the
    /// field moves past the input rather than back onto the field.
    fileprivate func joinFocusGroup(of input: UIView) {
      #if !os(tvOS)
        if #available(iOS 14.0, *) { focusGroupIdentifier = input.focusGroupIdentifier }
      #endif
    }

    /// The UTF-16 offsets of `range` from the start of the text.
    fileprivate func offsets(of range: UITextRange) -> (start: Int, end: Int) {
      (
        start: offset(from: beginningOfDocument, to: range.start),
        end: offset(from: beginningOfDocument, to: range.end)
      )
    }

    /// Selects `offsets`, each clamped to the current text.
    fileprivate func select(offsets: (start: Int, end: Int)) {
      let length = offset(from: beginningOfDocument, to: endOfDocument)
      guard let start = position(from: beginningOfDocument, offset: min(offsets.start, length)),
        let end = position(from: beginningOfDocument, offset: min(offsets.end, length))
      else { return }
      selectedTextRange = textRange(from: start, to: end)
    }
  }

  // MARK: - Text input components

  extension NativeComponentView {
    var isTextInput: Bool { node.componentKind == NativeSwiftNodeSnapshot.textInputComponentKind }
    var hasEnabledTextInput: Bool {
      isTextInput && !isHidden && alpha > 0.01 && node.semanticDescriptor?.isEnabled != false
    }
    var textInputComponentID: Int { node.componentID }
    var textInputAccessibilityLabel: String? { node.semanticDescriptor?.contentDescription }
    var handlesTap: Bool { node.gestureTypes.contains(.tap) }

    /// The open text field, when this is the input being edited. A closed field waiting to be
    /// removed on the next main-queue turn is not.
    var activeTextField: UITextField? {
      guard isTextInput, let field = documentTextEditor?.activeField, field.superview === self
      else { return nil }
      return field
    }

    /// The open text field's hit for `point`, so a tap inside it reaches UIKit's caret handling.
    func activeTextFieldHit(at point: CGPoint, with event: UIEvent?) -> UIView? {
      guard let field = activeTextField else { return nil }
      return field.hitTest(convert(point, to: field), with: event)
    }

    /// Whether a tap on this view should reach the document's editor.
    var opensTextEditorOnTap: Bool { hasEnabledTextInput && documentTextEditor?.isEnabled == true }

    private var documentTextEditor: NativeDocumentTextEditor? {
      var ancestor = superview
      while let view = ancestor {
        if let document = view as? NativeDocumentView { return document.textEditor }
        ancestor = view.superview
      }
      return nil
    }

    /// Whether an accessibility activation or keyboard focus opens the editor: a tap on the input
    /// would, and the input has no tap action of its own to run instead.
    private var opensTextEditorWithoutTap: Bool { opensTextEditorOnTap && !handlesTap }

    /// Opens the editor for an accessibility activation or keyboard focus, as a tap does.
    ///
    /// - Returns: `false` when a tap would not open it either, so UIKit's default handling runs.
    func openTextEditorWithoutTap() -> Bool {
      guard opensTextEditorWithoutTap, let documentTextEditor else { return false }
      documentTextEditor.beginEditing(on: self)
      return true
    }

    /// An idle input joins keyboard navigation as a `UITextField` does, so Tab reaches it. While
    /// it is being edited, its field holds the focus instead.
    override var canBecomeFocused: Bool { opensTextEditorWithoutTap && activeTextField == nil }

    #if !os(tvOS)
      /// Each input is a focus group of its own, as each `UITextField` is: Tab moves between
      /// groups, so inputs left in their document's group would share one stop.
      @available(iOS 14.0, *)
      override var focusGroupIdentifier: String? {
        get { isTextInput ? textInputFocusGroupIdentifier : super.focusGroupIdentifier }
        set { super.focusGroupIdentifier = newValue }
      }

      /// Unique to this view for its lifetime.
      private var textInputFocusGroupIdentifier: String {
        "rc-native-text-input-focus-group-\(UInt(bitPattern: ObjectIdentifier(self)))"
      }
    #endif

    override func didUpdateFocus(
      in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator
    ) {
      super.didUpdateFocus(in: context, with: coordinator)
      if context.nextFocusedItem === self {
        focusDidArrive(heading: context.focusHeading)
      } else if context.previouslyFocusedItem === self {
        focusDidLeave()
      }
    }

    /// Tab or Shift-Tab onto an idle input starts editing, as onto a `UITextField`. Focus that
    /// lands here with no heading, such as UIKit's own after the editor closes, does not.
    func focusDidArrive(heading: UIFocusHeading) {
      if heading.contains(.next) || heading.contains(.previous) {
        _ = openTextEditorWithoutTap()
      }
    }

    /// Focus that moves on before the editor shows takes the open with it, as a quick second Tab
    /// passes a `UITextField` without leaving the caret there.
    func focusDidLeave() {
      documentTextEditor?.cancelOpen(ofComponentID: textInputComponentID)
    }

    func textInputTarget(withID id: Int) -> NativeComponentView? {
      if isTextInput, node.componentID == id { return self }
      return componentChildren.lazy.compactMap { $0.textInputTarget(withID: id) }.first
    }

    func textInputLabel(withID id: Int) -> NativeTextLabel? {
      if node.componentID == id { return textLabels.first }
      return componentChildren.lazy.compactMap { $0.textInputLabel(withID: id) }.first
    }

    /// The mounted view at `path` and its node in `next`, when both are the same exact-size,
    /// single-line text leaf, so an edit may update it without a relayout.
    func fixedTextPlacement(in next: NativeNode, at path: [Int])
      -> (view: NativeComponentView, node: NativeNode)?
    {
      var view = self
      var node = next
      for index in path {
        guard view.componentChildren.indices.contains(index),
          node.children.indices.contains(index)
        else { return nil }
        view = view.componentChildren[index]
        node = node.children[index]
      }
      guard view.componentChildren.isEmpty, view.textLabels.count == 1,
        view.node.layout == node.layout, Self.hasExactSize(node),
        Self.isSingleLineTextLeaf(view.node), Self.isSingleLineTextLeaf(node)
      else { return nil }
      return (view, node)
    }

    /// Exact bounds keep the parent's measurements valid when the text changes.
    private static func hasExactSize(_ node: NativeNode) -> Bool {
      let exactTypes = [NativeSwiftDimensionType.exact, NativeSwiftDimensionType.exactDp]
      return exactTypes.contains(node.widthType) && exactTypes.contains(node.heightType)
    }

    /// A text leaf with no semantics and one single-line command.
    private static func isSingleLineTextLeaf(_ node: NativeNode) -> Bool {
      node.kind == .text && node.semanticDescriptor == nil && node.children.isEmpty
        && node.commands.count == 1 && node.commands[0].textStyle.maxLines == 1
    }
  }
#endif
