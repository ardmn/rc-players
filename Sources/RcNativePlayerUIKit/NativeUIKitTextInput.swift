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
    /// The editor that owns the field now; it changes when a remount carries the field over.
    weak var editor: NativeDocumentTextEditor?
    weak var target: NativeComponentView?
    weak var label: NativeTextLabel?
    /// The newest text the document accepted from this field or showed in its label.
    var acceptedText: String
    /// The draft whose reply is outstanding, if any.
    var offeredDraft: String?

    init(
      field: UITextField, editor: NativeDocumentTextEditor,
      target: NativeComponentView, label: NativeTextLabel,
      state: NativePlayerEngine.TextInputEditorState
    ) {
      self.field = field
      self.editor = editor
      componentID = target.textInputComponentID
      labelComponentID = state.labelComponentID
      fixedPlacementPaths = state.fixedPlacementPaths
      self.target = target
      self.label = label
      acceptedText = state.currentText
    }

    /// The field's text once composition has committed; nil while IME text is still marked.
    var committedFieldText: String? {
      field.markedTextRange == nil ? field.text : nil
    }

    /// Whether the document has answered everything the user typed.
    var hasNoPendingDraft: Bool {
      guard offeredDraft == nil, let text = committedFieldText else { return false }
      return NativeRedrawEquality.same(text, acceptedText)
    }

    /// Records the document's reply to `draft`.
    ///
    /// - Returns: Whether `draft` was still the outstanding offer, so the caller may follow up; a
    ///   later offer made ahead of a document action supersedes it.
    func recordReply(_ admission: RemoteComposeNativeInputAdmission, to draft: String) -> Bool {
      if admission == .accepted { acceptedText = draft }
      guard let offeredDraft, NativeRedrawEquality.same(offeredDraft, draft) else { return false }
      self.offeredDraft = nil
      return true
    }
  }

  /// Presents a `UITextField` over a document's single-line TextInputLayout and offers its
  /// committed text to the document, one draft at a time. Main-actor only, like UIKit.
  @MainActor
  final class NativeDocumentTextEditor: NSObject, UITextFieldDelegate {
    /// Reads a TextInputLayout's current text and label after the previous editor's last draft.
    typealias LoadEditorState =
      @MainActor (_ componentID: Int) async -> NativePlayerEngine.TextInputEditorState?
    /// Queues a draft for the document; `reply` is called exactly once with the admission.
    typealias SubmitDraft =
      @MainActor (
        _ draft: String, _ componentID: Int,
        _ reply: @escaping @MainActor (RemoteComposeNativeInputAdmission) -> Void
      ) -> Void

    weak var documentView: NativeDocumentView?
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

    /// Reads the editor state of `componentID`, then presents the field on whichever view shows
    /// that input by then, since a frame may rebuild the tree while the state loads. Callers end
    /// the editor first, which cancels an earlier request.
    private func open(componentID: Int) {
      guard let loadEditorState else { return }
      let task = Task { [weak self] in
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
      let edit = NativeTextInputEdit(
        field: field, editor: self, target: target, label: label, state: state)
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

    /// Moves the open field, or the open request still waiting, to `next`'s matching input, so
    /// UIKit keeps its live input session (marked text, selection) and a tap is not lost when a
    /// same-session frame remounts the tree. Call it before the old tree leaves the window.
    func transfer(to next: NativeDocumentTextEditor) {
      if case .opening(let componentID, _) = state {
        if next.isEnabled { next.open(componentID: componentID) }
        return
      }
      guard let edit, let window = documentView?.window,
        let nextDocument = next.documentView, nextDocument.window === window, next.isEnabled,
        let target = nextDocument.componentView.textInputTarget(withID: edit.componentID),
        let label = target.textInputLabel(withID: edit.labelComponentID),
        target.hasEnabledTextInput, next.isVisibleInDocument(label.superview)
      else { return }

      state = .idle
      edit.label?.isHidden = false
      edit.editor = next
      edit.target = target
      edit.label = label
      next.state = .editing(edit)
      let field = edit.field
      field.removeTarget(self, action: #selector(fieldTextDidChange), for: .editingChanged)
      field.addTarget(next, action: #selector(fieldTextDidChange), for: .editingChanged)
      field.delegate = next
      field.accessibilityLabel = target.textInputAccessibilityLabel
      target.addSubview(field)
      field.joinFocusGroup(of: target)
      label.isHidden = true
      next.layoutField()
      next.documentDidUpdate()
      nextDocument.publishAccessibilityElements()
    }

    /// The fixed text leaves an accepted edit of `componentID` may update in place.
    func fixedPlacementPaths(forComponentID componentID: Int) -> [[Int]]? {
      guard let edit, edit.componentID == componentID else { return nil }
      return edit.fixedPlacementPaths
    }

    /// Shows text the document now holds (a host write, for example) in the field, unless the
    /// user has a draft the document has not answered yet.
    func documentDidUpdate() {
      guard let edit, edit.hasNoPendingDraft, let admittedText = edit.label?.text,
        !NativeRedrawEquality.same(edit.field.text, admittedText)
      else { return }
      replaceFieldText(of: edit, with: admittedText)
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
        offer(edit, ahead: true)
      }
      state = .idle
      edit.editor = nil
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

    /// Queues the newest draft ahead of a document action that may read it.
    func offerDraftAhead() {
      if let edit { offer(edit, ahead: true) }
    }

    /// Offers the field's committed text. One offer is outstanding at a time, so a slow engine
    /// neither fills the shared queue nor installs a frame that restores an older draft.
    /// - Parameter ahead: offer now, even behind an outstanding offer, because the editor closes
    ///   or a document action follows.
    private func offer(_ edit: NativeTextInputEdit, ahead: Bool = false) {
      guard let submitDraft, let draft = edit.committedFieldText,
        !NativeRedrawEquality.same(draft, edit.offeredDraft ?? edit.acceptedText),
        edit.offeredDraft == nil || ahead
      else { return }
      edit.offeredDraft = draft
      submitDraft(draft, edit.componentID) { admission in
        guard edit.recordReply(admission, to: draft) else { return }
        edit.editor?.followUp(on: edit, afterReplyTo: draft, admission: admission)
      }
    }

    /// After the reply to the outstanding draft: offer what the user typed since, or restore the
    /// document's text when the draft was refused. A deferred draft stays in the field.
    private func followUp(
      on edit: NativeTextInputEdit, afterReplyTo draft: String,
      admission: RemoteComposeNativeInputAdmission
    ) {
      guard self.edit === edit, let current = edit.committedFieldText else { return }
      if !NativeRedrawEquality.same(current, draft) {
        offer(edit)
      } else if admission == .refused {
        replaceFieldText(of: edit, with: edit.label?.text ?? edit.acceptedText)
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

  /// One editor draft on its way to the document: the retry of a draft a full queue deferred, and
  /// the fence the next editor waits on before it reads the document's text.
  @MainActor
  final class NativeTextDraftDelivery {
    /// Offers the deferred draft again as the queue drains; cancelled with the delivery.
    var retry: Task<Void, Never>?
    private var isAnswered = false
    /// Closed once the draft is answered. Its cancellable wait serves as a one-shot latch.
    private var answeredSignal: RemoteComposeNativeInputAvailability?

    /// Waits until the document answers the draft, the delivery is cancelled, or the calling task
    /// is cancelled.
    func waitUntilAnswered() async {
      guard !isAnswered else { return }
      let signal = answeredSignal ?? RemoteComposeNativeInputAvailability()
      answeredSignal = signal
      await signal.wait(after: signal.mark)
    }

    func markAnswered() {
      isAnswered = true
      answeredSignal?.close()
    }

    func cancel() {
      retry?.cancel()
      markAnswered()
    }
  }

  // MARK: - Player

  extension RemoteComposeNativePlayerView {
    func configureTextEditor(of view: NativeDocumentView) {
      let editor = view.textEditor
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
        self.submitTextInput(draft, componentID: componentID, reply: reply)
      }
    }

    /// The editor state of `componentID`, read once the previous editor's last draft is answered.
    private func textInputEditorState(
      componentID: Int
    ) async -> NativePlayerEngine.TextInputEditorState? {
      guard let engine = openEngine else { return nil }
      let generation = self.generation
      // The previous editor's final draft may be queued or in flight. Sample the document
      // after that transaction replies, even when it entered the queue immediately.
      await pendingTextInput?.waitUntilAnswered()
      guard !Task.isCancelled, generation == self.generation, allowsDocumentTextEditing else {
        return nil
      }
      let state = await engine.textInput(componentID: componentID)
      return generation == self.generation ? state : nil
    }

    /// Queues an editor draft. A draft the full queue defers is offered again as the queue
    /// drains, until a newer draft or another document replaces it.
    private func submitTextInput(
      _ draft: String, componentID: Int,
      reply: @escaping @MainActor (RemoteComposeNativeInputAdmission) -> Void
    ) {
      let input = NativePlayerEngine.Input.textInput(draft, componentID: componentID)
      let generation = self.generation
      // Read before queueing, so room that opens while the reply is on its way is not missed.
      let queueMark = inputAvailability.mark
      let delivery = NativeTextDraftDelivery()
      pendingTextInput = delivery
      let answer: @MainActor (RemoteComposeNativeInputAdmission) -> Void = {
        [weak self] admission in
        if self?.pendingTextInput === delivery { self?.pendingTextInput = nil }
        delivery.markAnswered()
        reply(admission)
      }
      enqueue(input) { [weak self] admission in
        guard admission == .deferred, let self,
          self.isCurrent(delivery, generation: generation)
        else {
          answer(admission)
          return
        }
        delivery.retry = self.retryWhenQueueHasRoom(
          input, delivery: delivery, generation: generation, after: queueMark, answer: answer)
      }
    }

    /// Offers a deferred draft again each time the input queue gains room, and answers
    /// `.deferred` once a newer draft or another document replaced it.
    private func retryWhenQueueHasRoom(
      _ input: NativePlayerEngine.Input, delivery: NativeTextDraftDelivery, generation: UInt64,
      after queueMark: UInt64,
      answer: @escaping @MainActor (RemoteComposeNativeInputAdmission) -> Void
    ) -> Task<Void, Never> {
      let availability = inputAvailability
      return Task { [weak self] in
        var mark = queueMark
        while !Task.isCancelled {
          await availability.wait(after: mark)
          // Weak across the wait: the view's deinit closes `availability`, which ends the loop.
          guard !Task.isCancelled, let self, self.isCurrent(delivery, generation: generation)
          else { break }
          mark = availability.mark
          let admission = await self.admit(input)
          if admission != .deferred {
            answer(admission)
            return
          }
        }
        answer(.deferred)
      }
    }

    /// Whether `delivery` is still the newest draft of the open document.
    private func isCurrent(_ delivery: NativeTextDraftDelivery, generation: UInt64) -> Bool {
      generation == self.generation && pendingTextInput === delivery
    }

    func cancelPendingTextInput() {
      let delivery = pendingTextInput
      pendingTextInput = nil
      delivery?.cancel()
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
