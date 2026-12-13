#if canImport(UIKit)
  #if canImport(RcNativePlayerCore)
    @_spi(RemoteComposeController) import RcNativePlayerCore
  #endif
  import UIKit

  /// One open editor: the text field over a TextInputLayout's label, or over the input itself
  /// when no CoreText is bound to its text.
  @MainActor
  final class NativeTextInputEdit {
    let field: NativeTextInputField
    /// The TextInputLayout being edited.
    let componentID: Int
    weak var target: NativeComponentView?
    /// The bound label the field covers while it is open; nil for an input without one.
    weak var label: NativeTextLabel?
    /// The admitted estimate underlying the last text shown by the field.
    var lastEstimate: String?

    init(field: NativeTextInputField, target: NativeComponentView, label: NativeTextLabel?) {
      self.field = field
      componentID = target.textInputComponentID
      self.target = target
      self.label = label
    }

    /// The field's text once composition has committed; nil while IME text is still marked.
    var committedFieldText: String? {
      field.markedTextRange == nil ? field.text : nil
    }
  }

  /// The open editor's field. It announces its input's semantics as the idle element does, read
  /// from the input it is installed in, and stays enabled because it accepts typing.
  final class NativeTextInputField: UITextField {
    /// Its identifier before the input's component id; the keyboard journey script reads it too.
    static let identifierPrefix = "rc-native-text-input-"

    override var accessibilityLabel: String? {
      get { (superview as? NativeComponentView)?.textInputSemantics.label }
      set {}
    }
  }

  /// An idle TextInputLayout's VoiceOver identity: its value is the input's text in the shown
  /// frame, and activating it opens the editor, which then stands in its place.
  final class NativeTextInputElement: UIAccessibilityElement {
    /// Its identifier before the input's component id; the keyboard journey script reads it too.
    static let identifierPrefix = "rc-native-idle-text-input-"
    private weak var owner: NativeComponentView?

    init(owner: NativeComponentView) {
      self.owner = owner
      super.init(accessibilityContainer: owner)
      accessibilityIdentifier = Self.identifierPrefix + String(owner.textInputComponentID)
    }

    override var accessibilityFrame: CGRect {
      get {
        guard let owner, owner.window != nil else { return .zero }
        return UIAccessibility.convertToScreenCoordinates(owner.bounds, in: owner)
      }
      set {}
    }

    override var accessibilityLabel: String? {
      get { owner?.textInputSemantics.label }
      set {}
    }

    override var accessibilityValue: String? {
      get { owner?.textInputText }
      set {}
    }

    override var accessibilityTraits: UIAccessibilityTraits {
      get { owner?.textInputSemantics.traits ?? [] }
      set {}
    }

    /// Opens the editor whatever the semantics' enabled state, as AndroidX
    /// `TextInputLayout.onClick` does.
    override func accessibilityActivate() -> Bool {
      owner?.openTextEditorWithoutTap() ?? false
    }
  }

  /// Where VoiceOver's cursor is, and how to tell it the screen changed.
  struct NativeVoiceOverAccess {
    /// The element VoiceOver's cursor is on, if any.
    var focusedElement: @MainActor () -> Any? = {
      UIAccessibility.focusedElement(using: .notificationVoiceOver)
    }
    /// Posts `notification` with its argument, such as the element to move the cursor to.
    var post: @MainActor (UIAccessibility.Notification, Any?) -> Void = {
      UIAccessibility.post(notification: $0, argument: $1)
    }
  }

  /// What VoiceOver hears for a text input besides its value, resolved on every read by both the
  /// idle element and the open field, so the two never drift.
  struct NativeTextInputSemantics {
    /// The input's semantic label without the text its bound label draws, which is the value.
    var label: String?
    /// The semantics' role and enabled state as traits; only the idle element reports them.
    var traits: UIAccessibilityTraits = []
  }

  /// Presents a `UITextField` over a document's single-line TextInputLayout and queues each
  /// committed change for the document. The player owns one, which follows its mounted document
  /// view. Main-actor only, like UIKit.
  @MainActor
  final class NativeDocumentTextEditor: NSObject, UITextFieldDelegate {
    /// Reads a TextInputLayout's current text.
    typealias LoadEditorText =
      @MainActor (_ componentID: Int) async -> NativePlayerEngine.TextInputText?
    /// Queues a draft for the document; `reply` is called exactly once.
    typealias SubmitDraft =
      @MainActor (_ draft: String, _ componentID: Int, _ reply: @escaping NativeInputReply) -> Void

    /// The mounted document view the editor serves; the view's `textEditor` points back here.
    weak var documentView: NativeDocumentView? {
      didSet {
        guard documentView !== oldValue else { return }
        if oldValue?.textEditor === self { oldValue?.textEditor = nil }
        documentView?.textEditor = self
        // Its inputs now open an editor, so VoiceOver reaches them as editor elements.
        if isEnabled { documentView?.publishAccessibilityElements() }
      }
    }
    /// Whether the host allows document text editing. Turning it off discards an open draft.
    var isEnabled = false {
      didSet {
        guard isEnabled != oldValue else { return }
        if !isEnabled { end(discardingDraft: true) }
        documentView?.publishAccessibilityElements()
      }
    }
    var loadEditorText: LoadEditorText?
    /// VoiceOver's focus and notifications; tests replace them.
    var voiceOver = NativeVoiceOverAccess()
    var submitDraft: SubmitDraft?
    /// Reports why an input cannot be edited, such as text the field cannot hold.
    var reportRefusal: (@MainActor (_ reason: String) -> Void)?
    /// What the editor is doing. One value, so a waiting open request and an open field never
    /// coexist.
    private enum State {
      case idle
      /// An open request on `componentID` waiting for its text; cancelled on close.
      case opening(componentID: Int, task: Task<Void, Never>)
      case editing(NativeTextInputEdit)
    }
    private var state = State.idle
    /// The open edit, if the editor is editing.
    private var edit: NativeTextInputEdit? {
      if case .editing(let edit) = state { edit } else { nil }
    }
    /// The drafts queued for the document and its answers.
    let drafts = NativeTextDraftLedger()

    /// Whether the editor is open or an open request is waiting for the input's text.
    var isEditingOrOpening: Bool {
      if case .idle = state { false } else { true }
    }
    var activeField: UITextField? { edit?.field }
    var editingComponentID: Int? { edit?.componentID }

    // MARK: Taps

    /// Whether a tap at `point` (in the root component's coordinates) lands on the open input,
    /// which keeps the editor and its caret.
    func keepsEditing(forTapAt point: CGPoint) -> Bool {
      guard let target = edit?.target, let root = documentView?.componentView,
        target.bounds.contains(root.convert(point, to: target))
      else { return false }
      return textInputTakingTap(at: point).map { $0 === target } ?? true
    }

    /// Opens an editor on the text input a tap at `point` (root coordinates) reaches.
    func beginEditing(at point: CGPoint) {
      if let target = textInputTakingTap(at: point) { beginEditing(on: target) }
    }

    /// The innermost text input under `point` (root coordinates), unless a control other than the
    /// open field or a tap handler is nearer: AndroidX `Component.onClick`, top-most first.
    func textInputTakingTap(at point: CGPoint) -> NativeComponentView? {
      guard isEnabled, let root = documentView?.componentView else { return nil }
      var hit = root.hitTest(point, with: nil)
      while let view = hit {
        if view is UIControl, view !== activeField { return nil }
        if let target = view as? NativeComponentView {
          if target.handlesTap { return nil }
          if target.isTextInput { return target }
        }
        hit = view.superview
      }
      return nil
    }

    /// Opens an editor on `target`, from a tap or an accessibility activation. An editor open on
    /// another input closes first and queues its draft, as a tap elsewhere does.
    func beginEditing(on target: NativeComponentView) {
      guard isEnabled, target.isShownTextInput,
        edit?.componentID != target.textInputComponentID
      else { return }
      end()
      open(componentID: target.textInputComponentID)
    }

    /// Cancels the open request waiting for `componentID`'s text, if there is one.
    func cancelOpen(ofComponentID componentID: Int) {
      guard case .opening(componentID, let task) = state else { return }
      task.cancel()
      state = .idle
    }

    /// Commits marked IME text and queues the field's text, so a document action dispatched next
    /// reads it, as AndroidX's EditText writes composing text on every change.
    ///
    /// - Parameters:
    ///   - point: A touch here that the field receives commits nothing: it edits the composition.
    ///   - componentID: The component whose coordinates `point` is in.
    func commitComposition(
      unlessTouchedAt point: NativeSwiftPointerSample? = nil, in componentID: Int? = nil
    ) {
      guard let edit, !isOnField(point, in: componentID) else { return }
      if edit.field.markedTextRange != nil { edit.field.unmarkText() }
      offer(edit)
    }

    /// Whether `point`, in the coordinates of component `componentID`, lies on the open field.
    /// Hit-tested, so a component drawn over the field takes the touch.
    private func isOnField(_ point: NativeSwiftPointerSample?, in componentID: Int?) -> Bool {
      guard let field = edit?.field, let point, let componentID,
        let root = documentView?.componentView, let component = root.descendant(withID: componentID)
      else { return false }
      let location = component.convert(CGPoint(x: CGFloat(point.x), y: CGFloat(point.y)), to: root)
      return root.hitTest(location, with: nil)?.isDescendant(of: field) == true
    }

    /// Waits for earlier drafts and the current session, then opens on the text the mounted frame
    /// shows. The view may have refined its geometry or accepted another frame during the wait.
    private func open(componentID: Int) {
      guard let loadEditorText else { return }
      let task = Task { [weak self] in
        await self?.drafts.waitUntilAnswered()
        let loaded = await loadEditorText(componentID)
        guard !Task.isCancelled, let self else { return }
        self.state = .idle
        guard let loaded, let documentView = self.documentView,
          let target = documentView.componentView.textInputTarget(withID: componentID),
          let shown = documentView.textInputState(componentID: componentID),
          self.canPresent(on: target, text: shown.text)
        else { return }
        self.present(on: target, showing: shown, actionKeyIsDone: loaded.actionKeyIsDone)
      }
      state = .opening(componentID: componentID, task: task)
    }

    /// Whether the field can open on `target` showing `text`: the target is still mounted and
    /// shown and the field can hold the text. Text it cannot hold is reported.
    private func canPresent(on target: NativeComponentView, text: String) -> Bool {
      guard let documentView, documentView.window != nil, target.isDescendant(of: documentView),
        isVisibleInDocument(target)
      else { return false }
      if let refusal = NativeSwiftDocumentSession.textInputRefusal(text) {
        reportRefusal?(refusal)
        return false
      }
      do {
        try documentView.validateTextEditor(text, componentID: target.textInputComponentID)
      } catch {
        reportRefusal?(error.localizedDescription)
        return false
      }
      return true
    }

    private func present(
      on target: NativeComponentView, showing shown: NativePlayerEngine.TextInputState,
      actionKeyIsDone: Bool
    ) {
      let field = NativeTextInputField()
      field.text = shown.text
      field.delegate = self
      field.autocorrectionType = .no
      field.autocapitalizationType = .none
      field.returnKeyType = actionKeyIsDone ? .done : .default
      field.accessibilityIdentifier =
        NativeTextInputField.identifierPrefix + String(target.textInputComponentID)
      field.addTarget(self, action: #selector(fieldTextDidChange), for: .editingChanged)
      let label = target.boundLabel
      let edit = NativeTextInputEdit(field: field, target: target, label: label)
      edit.lastEstimate = documentView?.estimatedText(ofInput: edit.componentID)
      drafts.fieldShows(shown)
      self.state = .editing(edit)
      target.addSubview(field)
      field.joinFocusGroup(of: target)
      layoutField()
      guard field.becomeFirstResponder() else {
        end()
        return
      }
      label?.isHidden = true
      documentView?.publishAccessibilityElements()
      voiceOver.post(.layoutChanged, field)
    }

    // MARK: Document updates

    /// Serves `next`, the tree replacing the current one; an open field (same session) moves to its
    /// matching input so UIKit keeps its input session. Call it while both trees are in the window.
    func reanchor(in next: NativeDocumentView) {
      let window = documentView?.window
      documentView = next
      guard let edit else { return }
      // Otherwise the old tree's removal resigns the field, which ends the edit and queues its
      // draft.
      guard next.window != nil, next.window === window,
        let target = next.componentView.textInputTarget(withID: edit.componentID),
        target.isShownTextInput, isVisibleInDocument(target)
      else { return }

      edit.label?.isHidden = false
      edit.target = target
      edit.label = target.boundLabel
      let field = edit.field
      target.addSubview(field)
      field.joinFocusGroup(of: target)
      edit.label?.isHidden = true
      layoutField()
      next.updateEditorFromFinalEstimate()
      next.publishAccessibilityElements()
    }

    /// Shows text the document now holds (a host write, for example) in the field, unless the
    /// user has a draft the document has not answered yet or the shown frame predates its answer.
    func documentDidUpdate(refinementRefused: Bool = false) {
      guard let edit, !drafts.holdsUnacceptedText(edit.committedFieldText),
        let shownText = currentShownText(of: edit)
      else { return }
      let estimate = documentView?.estimatedText(ofInput: edit.componentID)
      if refinementRefused && NativeRedrawEquality.same(estimate, edit.lastEstimate) { return }
      edit.lastEstimate = estimate
      show(shownText, in: edit)
    }

    /// The input's text in the shown frame, if it includes at least the state the field knows.
    private func currentShownText(
      of edit: NativeTextInputEdit
    ) -> NativePlayerEngine.TextInputState? {
      guard let state = documentView?.textInputState(componentID: edit.componentID),
        drafts.isCurrent(revision: state.revision)
      else { return nil }
      return state
    }

    /// Shows the document's text and keeps the caret or selection at the same offsets.
    private func show(_ state: NativePlayerEngine.TextInputState, in edit: NativeTextInputEdit) {
      drafts.fieldShows(state)
      let field = edit.field
      guard !NativeRedrawEquality.same(field.text, state.text) else { return }
      guard NativeSwiftDocumentSession.textInputRefusal(state.text) == nil else {
        end(discardingDraft: true)
        return
      }
      let selection = field.selectedTextRange.map { field.offsets(of: $0) }
      field.text = state.text
      if let selection { field.select(offsets: selection) }
    }

    // MARK: Layout

    /// Lays out the root first, so the field follows its label within the same pass.
    func layoutIfEditing() {
      guard edit != nil else { return }
      documentView?.componentView.layoutIfNeeded()
      layoutField()
    }

    /// Places the field over its label with the label's font, alignment and colour, or over the
    /// whole input when it has none or the label has no size; closes the editor once its input is
    /// gone or hidden.
    func layoutField() {
      guard let edit else { return }
      guard let documentView, let target = edit.target, target.isDescendant(of: documentView),
        target.isShownTextInput, isVisibleInDocument(target)
      else {
        end()
        return
      }
      let field = edit.field
      guard let label = edit.label else {
        field.frame = target.bounds
        return
      }
      guard label.isDescendant(of: target) else {
        end()
        return
      }
      let anchor = label.convert(label.bounds, to: target)
      // The open editor hides the label itself. Check whether the placement is still visible.
      field.frame = anchor.isEmpty || !isVisibleInDocument(label.superview) ? target.bounds : anchor
      field.font = label.font
      field.textAlignment = label.textAlignment
      field.textColor = label.textColor
    }

    /// Whether `view` and each ancestor up to the document view is shown.
    private func isVisibleInDocument(_ view: UIView?) -> Bool {
      var ancestor = view
      while let current = ancestor {
        if current.isHidden || current.alpha <= nativeMinimumVisibleAlpha { return false }
        if current === documentView { return true }
        ancestor = current.superview
      }
      return false
    }

    // MARK: Drafts

    /// Closes the editor now; the hidden field leaves, taking VoiceOver to the input, next turn.
    ///
    /// Callers run inside UIKit callbacks, where removing the focused item mid-update raises.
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
      DispatchQueue.main.async { [weak self, field = edit.field, weak target = edit.target] in
        // Read after the focus update, so VoiceOver that followed a Tab stays where it went.
        let voiceOverStayedOnField =
          (self?.voiceOver.focusedElement() as? UIView)?.isDescendant(of: field) == true
        field.removeFromSuperview()
        if voiceOverStayedOnField, let target { self?.moveVoiceOver(toIdle: target) }
      }
      edit.label?.isHidden = false
      documentView?.retryRefinementAfterEditorCloses()
      documentView?.publishAccessibilityElements()
    }

    /// Moves VoiceOver to the published representative of a shown input, while no field is
    /// opening or open to take VoiceOver itself.
    private func moveVoiceOver(toIdle target: NativeComponentView) {
      guard isEnabled, case .idle = state, target.isTextInput, isVisibleInDocument(target),
        let elements = documentView?.accessibilityElements,
        let representative = target.publishedTextInputElement(in: elements)
      else { return }
      voiceOver.post(.layoutChanged, representative)
    }

    @objc func fieldTextDidChange() {
      if let edit { offer(edit) }
    }

    /// Queues the field's committed text, unless it is the newest draft already.
    private func offer(_ edit: NativeTextInputEdit) {
      guard let submitDraft, let draft = edit.committedFieldText, drafts.queue(draft) else {
        return
      }
      submitDraft(draft, edit.componentID) { [weak self] admission, textInput in
        self?.recordReply(admission, textInput: textInput, to: draft, of: edit)
      }
    }

    /// Reconciles the field with the reply to its last draft. A frame shown since that reply
    /// may already contain newer text.
    private func recordReply(
      _ admission: RemoteComposeNativeInputAdmission, textInput: NativePlayerEngine.TextInputState?,
      to draft: String, of edit: NativeTextInputEdit
    ) {
      guard drafts.record(admission, textInput: textInput), self.edit === edit,
        let fieldText = edit.committedFieldText, NativeRedrawEquality.same(fieldText, draft)
      else { return }
      show(currentShownText(of: edit) ?? drafts.confirmed, in: edit)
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

    /// Selects `offsets`, clamped to the current text and widened to whole characters, since a
    /// UTF-16 offset kept across a text change may split one.
    fileprivate func select(offsets: (start: Int, end: Int)) {
      let text = (self.text ?? "") as NSString
      let clampedStart = min(offsets.start, text.length)
      let clampedEnd = max(clampedStart, min(offsets.end, text.length))
      let characters =
        clampedStart == clampedEnd
        ? NSRange(location: characterStart(in: text, at: clampedStart), length: 0)
        : text.rangeOfComposedCharacterSequences(
          for: NSRange(location: clampedStart, length: clampedEnd - clampedStart))
      guard let start = position(from: beginningOfDocument, offset: characters.location),
        let end = position(from: beginningOfDocument, offset: NSMaxRange(characters))
      else { return }
      selectedTextRange = textRange(from: start, to: end)
    }

    /// The start of the character holding UTF-16 offset `offset` of `text`, or `offset` at its end.
    private func characterStart(in text: NSString, at offset: Int) -> Int {
      offset < text.length ? text.rangeOfComposedCharacterSequence(at: offset).location : offset
    }
  }

  // MARK: - Document view

  extension NativeDocument {
    /// Account for effects and an open editor using the frame's existing budget.
    @discardableResult
    func validateExecution(
      events: [RemoteComposeNativePlayerEvent], editorComponentID: Int? = nil
    ) throws -> Int {
      var budget = executionBudget
      if let editorComponentID, let text = textInputTexts[editorComponentID] {
        try recordTextEditor(text, componentID: editorComponentID, in: &budget)
      }
      try budget.recordPlayerEvents(events, limits: limits)
      return budget.work
    }

    /// The bound CoreText already accounts for its text. An editor without that placement draws
    /// the text itself and is charged as an additional string placement.
    func recordTextEditor(_ text: String, componentID: Int, in budget: inout NativeFrameBudget)
      throws
    {
      if let labelID = textInputLabelComponentIDs[componentID] ?? nil,
        root.hasTextPlacement(componentID: labelID)
      {
        return
      }
      try budget.recordStrings([text], limits: limits)
    }
  }

  extension NativeNode {
    fileprivate func hasTextPlacement(componentID: Int) -> Bool {
      if self.componentID == componentID { return kind == .text && !commands.isEmpty }
      return children.contains { $0.hasTextPlacement(componentID: componentID) }
    }
  }

  extension NativeDocumentView {
    /// Measures the candidate offscreen using the same layout as the displayed document.
    private func measureTextEdit(_ candidate: NativeDocument) -> [Int: NativeSwiftMeasuredSize] {
      let measuring = makeTextEditMeasurementTree(candidate)
      measuring.fontCompatibility = fontCompatibility
      Self.placeComponent(
        measuring, showing: candidate, inside: bounds, contentSizing: contentSizing,
        layoutDirection: effectiveUserInterfaceLayoutDirection)
      measuring.layoutIfNeeded()
      var sizes: [Int: NativeSwiftMeasuredSize] = [:]
      measuring.collectMeasuredSizes(of: candidate.boundComponents, into: &sizes)
      return sizes
    }

    /// Admits the frame only after UIKit has laid out a candidate with its own measurements.
    func refineTextEdit(
      _ update: inout NativePlayerEngine.Update, startingWith initial: NativeDocument,
      on engine: NativePlayerEngine,
      editorComponentID: Int?,
      isCurrent: () -> Bool
    ) async throws -> NativeDocument {
      var model = initial
      var refinement = NativeTextEditRefinement(maximumWork: initial.limits.maximumFrameWork)
      while true {
        let work = try model.validateExecution(
          events: update.events, editorComponentID: editorComponentID)
        try refinement.prepare(model.textEditMeasurements, work: work)
        let measured = measureTextEdit(model)
        guard isCurrent() else { throw CancellationError() }
        guard measured != model.textEditMeasurements else { return model }
        let frame = try await engine.refineTextInput(
          at: update.timeSeconds, measuredComponents: measured)
        guard isCurrent() else { throw CancellationError() }
        update.frame = frame
        update.events += frame.effects
        model = try NativeDocument(
          frame: frame, timeSeconds: update.timeSeconds, limits: initial.limits,
          androidCompatibility: initial.androidCompatibility)
      }
    }

    static func placeComponent(
      _ componentView: NativeComponentView, showing document: NativeDocument,
      inside bounds: CGRect, contentSizing: RemoteComposeNativePlayerContentSizing,
      layoutDirection: UIUserInterfaceLayoutDirection
    ) {
      guard document.size.width > 0, document.size.height > 0 else {
        componentView.transform = .identity
        componentView.frame = bounds
        return
      }
      if contentSizing == .wrapContent {
        componentView.transform = .identity
        componentView.layoutDensityScale = NativeDensityPolicy.layoutDensityScale(
          androidCompatibility: document.androidCompatibility,
          playbackDensityScale: 1)
        componentView.documentScale = 1
        componentView.frame = bounds
      } else {
        let root = NativeRootTransform.resolve(
          document: document.size,
          viewport: bounds.size,
          sizing: document.rootSizing,
          mode: document.rootMode,
          alignment: document.rootAlignment)
        componentView.transform = .identity
        componentView.layoutDensityScale = NativeDensityPolicy.layoutDensityScale(
          androidCompatibility: document.androidCompatibility,
          playbackDensityScale: root.scaleX > 0 ? 1 / root.scaleX : 1)
        componentView.bounds = CGRect(origin: .zero, size: document.size)
        componentView.center = CGPoint(
          x: root.translateX + document.size.width * root.scaleX / 2,
          y: root.translateY + document.size.height * root.scaleY / 2)
        componentView.transform = CGAffineTransform(scaleX: root.scaleX, y: root.scaleY)
        componentView.documentScale = 1
      }
      componentView.layoutDirection = layoutDirection == .rightToLeft ? .rightToLeft : .leftToRight
    }

    /// Drops the open editor and its draft before a document from a new session is applied, even
    /// when this tree cannot take it and the player replaces the tree: a draft belongs to its
    /// session and is not replayed into another one.
    func dropTextEditorOfTheOldSession() {
      textEditor?.end(discardingDraft: true)
    }
  }

  // MARK: - Text input components

  extension NativeComponentView {
    var isTextInput: Bool { node.componentKind == NativeSwiftNodeSnapshot.textInputComponentKind }
    /// Whether this is a text input that is shown. Like AndroidX `TextInputLayout.onClick`, its
    /// semantics' enabled flag plays no part in opening it.
    var isShownTextInput: Bool { isTextInput && isShown }
    /// Whether this component draws: not hidden and not fully transparent.
    var isShown: Bool { !isHidden && alpha > nativeMinimumVisibleAlpha }
    var textInputComponentID: Int { node.componentID }
    var handlesTap: Bool { node.gestureTypes.contains(.tap) }

    /// The CoreText bound to this input's text, if any.
    var boundLabelComponentID: Int? {
      enclosingDocumentView?.boundLabelComponentID(ofTextInput: textInputComponentID)
    }

    /// The label bound to this input's text, if it is mounted.
    var boundLabel: NativeTextLabel? {
      boundLabelComponentID.flatMap { textInputLabel(withID: $0) }
    }

    /// The input's text in the frame the document view shows.
    var textInputText: String? {
      enclosingDocumentView?.textInputState(componentID: textInputComponentID)?.text
    }

    /// The semantics this input's idle element and open field announce, from the same resolution
    /// as its semantic element.
    var textInputSemantics: NativeTextInputSemantics {
      guard let descriptor = semanticBehavior?.descriptor else { return NativeTextInputSemantics() }
      return NativeTextInputSemantics(
        label: resolvedSemanticLabel(omittingTextOf: boundLabelComponentID),
        traits: Self.accessibilityTraits(for: descriptor))
    }

    /// The elements VoiceOver reaches in an input that opens an editor: the open field or the idle
    /// element, then the input's other content unless its semantics hide it. The bound label's
    /// text is the field's value, so the label is not repeated.
    var textInputAccessibilityOrder: [Any] {
      let field: Any = activeTextField ?? textInputElement
      guard semanticBehavior?.descriptor.hidesDescendants != true else { return [field] }
      let label = boundLabel
      return [field]
        + componentChildren.flatMap(\.accessibilityOrder).filter { $0 as AnyObject !== label }
    }

    /// The open text field, when this is the input being edited. A closed field waiting to be
    /// removed on the next main-queue turn is not.
    var activeTextField: UITextField? {
      guard isTextInput, let field = documentTextEditor?.activeField, field.superview === self
      else { return nil }
      return field
    }

    /// Whether a tap on this view should reach the document's editor.
    var opensTextEditorOnTap: Bool { isShownTextInput && documentTextEditor?.isEnabled == true }

    var documentTextEditor: NativeDocumentTextEditor? { enclosingDocumentView?.textEditor }

    /// The document view this component is mounted in.
    var enclosingDocumentView: NativeDocumentView? {
      var ancestor = superview
      while let view = ancestor {
        if let document = view as? NativeDocumentView { return document }
        ancestor = view.superview
      }
      return nil
    }

    /// Whether an accessibility activation or keyboard focus opens the editor: a tap on the input
    /// would, and the input has no tap action of its own to run instead.
    var opensTextEditorWithoutTap: Bool { opensTextEditorOnTap && !handlesTap }

    /// Opens the editor for an accessibility activation or keyboard focus, as a tap does.
    ///
    /// - Returns: `false` when a tap would not open it either, so UIKit's default handling runs.
    func openTextEditorWithoutTap() -> Bool {
      guard opensTextEditorWithoutTap, let documentTextEditor else { return false }
      documentTextEditor.beginEditing(on: self)
      return true
    }

    /// What a merged element's activation reached in ``offerUnconditionalClick()``.
    enum UnconditionalClick {
      case notTaken
      /// A component with a tap of its own is nearer the top than any input.
      case takenByTap
      case openedTextEditor
    }

    /// Offers a merged element's activation to this subtree top-most first, as AndroidX
    /// `Component.onClick(-1, -1)` walks children last to first before the component's own click.
    /// An input it reaches opens its editor.
    func offerUnconditionalClick() -> UnconditionalClick {
      for child in componentChildren.reversed() where child.isShown {
        let click = child.offerUnconditionalClick()
        if click != .notTaken { return click }
      }
      if openTextEditorWithoutTap() { return .openedTextEditor }
      return handlesTap ? .takenByTap : .notTaken
    }

    /// Whether a shown input in this subtree could open its editor on a merged activation.
    var opensNestedTextEditor: Bool {
      documentTextEditor?.isEnabled == true && holdsInputOpeningWithoutTap
    }

    /// Whether a shown input without a tap of its own is in this subtree, behind shown ancestors.
    private var holdsInputOpeningWithoutTap: Bool {
      isShownTextInput && !handlesTap
        || componentChildren.contains { $0.isShown && $0.holdsInputOpeningWithoutTap }
    }

    /// What VoiceOver reaches of this subtree when its semantics hide descendants: the open text
    /// field, if it is inside, so the user can still reach what they type into.
    var openFieldInSubtree: [Any] {
      guard let field = documentTextEditor?.activeField, field.isDescendant(of: self) else {
        return []
      }
      return [field]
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
  }

  extension NativeNode {
    /// Whether this node or one below it is a text input.
    var holdsTextInput: Bool {
      componentKind == NativeSwiftNodeSnapshot.textInputComponentKind
        || children.contains(where: \.holdsTextInput)
    }
  }
#endif
