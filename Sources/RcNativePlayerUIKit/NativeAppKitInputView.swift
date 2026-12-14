#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
#if canImport(RcNativePlayerCore)
  @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore
#endif

/// The document view a custom input control submits its values through.
@MainActor protocol NativeMacInputOwner: NSView {
  var inputConfiguration: NativeSwiftInputConfiguration { get }
  func returnInput(_ value: String, componentID: Int) -> Bool
}

/// `NativeLayoutItem` is nonisolated so the shared engine runs in tests without views. This view
/// only hands itself to the engine from its own main-actor methods, which the `@preconcurrency`
/// conformance checks at run time — as the UIKit renderer's component view does.
@MainActor
final class NativeMacInputView: NSStackView, NSTextFieldDelegate, NSTextViewDelegate {
  private let componentID: Int
  private var snapshot: NativeSwiftCustomSnapshot
  private let caption = NSTextField(labelWithString: "")
  private let fallback = NSTextField(wrappingLabelWithString: "")
  private let field = NSTextField()
  private let multiline = NSTextView()
  private let scroll = NSScrollView()
  private var inputWidths: [NSLayoutConstraint] = []
  private let choice = NSPopUpButton()
  private let toggle = NSButton(checkboxWithTitle: "", target: nil, action: nil)
  private let range = NSSlider(value: 0, minValue: 0, maxValue: 1, target: nil, action: nil)
  private let validation = NSTextField(labelWithString: "Enter a valid value")
  private let send = NSButton(title: "Send", target: nil, action: nil)
  private var owner: (any NativeMacInputOwner)? {
    var ancestor = superview
    while let current = ancestor {
      if let document = current as? any NativeMacInputOwner { return document }
      ancestor = current.superview
    }
    return nil
  }
  private func text(_ id: Int) -> String { snapshot.properties.first { $0.id == id && $0.dataType == NativeSwiftCustomPropertyType.stringProperty }?.textValue ?? "" }
  private var key: String { text(NativeSwiftInput.key) }
  private var writable: Bool {
    owner?.inputConfiguration.editable == true && (snapshot.properties.first { $0.id == NativeSwiftInput.enabled }?.integerValue ?? 1) == 1 && !key.isEmpty && snapshot.properties.contains {
      $0.id == NativeSwiftInput.valueReturn && $0.dataType == NativeSwiftCustomPropertyType.textReturn
    }
  }
  private func constraint(_ id: Int) -> Double? { Double(text(id)) }
  private var valid: Bool {
    let value = owner?.inputConfiguration.drafts.value(for: key, documentValue: text(NativeSwiftInput.value)) ?? text(NativeSwiftInput.value)
    return [NativeSwiftInput.minimum, NativeSwiftInput.maximum, NativeSwiftInput.step].allSatisfy { text($0).isEmpty || constraint($0)?.isFinite == true } &&
      NativeSwiftInput.isValid(config: snapshot.config, value: value, options: text(NativeSwiftInput.options).split(separator: "\n").map(String.init), minimum: constraint(NativeSwiftInput.minimum), maximum: constraint(NativeSwiftInput.maximum), step: constraint(NativeSwiftInput.step))
  }

  init(componentID: Int, snapshot: NativeSwiftCustomSnapshot) {
    self.componentID = componentID; self.snapshot = snapshot
    super.init(frame: .zero)
    orientation = .vertical; alignment = .leading; spacing = 4
    edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)
    scroll.documentView = multiline; scroll.hasVerticalScroller = true
    multiline.isVerticallyResizable = true
    multiline.autoresizingMask = [.width]
    multiline.textContainer?.widthTracksTextView = true
    [caption, fallback, field, scroll, choice, toggle, range, validation, send].forEach(addArrangedSubview)
    for control in [field, scroll, choice, range] as [NSView] {
      let width = control.widthAnchor.constraint(equalTo: widthAnchor, constant: -16)
      width.isActive = true; inputWidths.append(width)
    }
    scroll.heightAnchor.constraint(equalToConstant: 64).isActive = true
    field.delegate = self; field.target = self; field.action = #selector(submit)
    multiline.delegate = self; multiline.isRichText = false
    choice.target = self; choice.action = #selector(choiceChanged)
    toggle.target = self; toggle.action = #selector(toggleChanged)
    range.target = self; range.action = #selector(rangeChanged); range.isContinuous = true
    validation.textColor = .systemRed
    send.target = self; send.action = #selector(submit)
  }
  required init?(coder: NSCoder) { return nil }
  func update(_ snapshot: NativeSwiftCustomSnapshot?) { if let snapshot { self.snapshot = snapshot }; refresh() }
  func refresh() {
    let value = owner?.inputConfiguration.drafts.value(for: key, documentValue: text(NativeSwiftInput.value)) ?? text(NativeSwiftInput.value)
    let plain = snapshot.properties.first { $0.id == NativeSwiftInput.chrome }?.integerValue == NativeSwiftInput.ChromeMode.none.rawValue
    edgeInsets = plain ? NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0) : NSEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)
    inputWidths.forEach { $0.constant = plain ? 0 : -16 }
    caption.isHidden = plain
    field.isBordered = !plain; field.isBezeled = !plain; field.drawsBackground = !plain
    choice.isBordered = !plain; send.isBordered = !plain
    scroll.drawsBackground = !plain; multiline.drawsBackground = !plain
    multiline.textContainer?.lineFragmentPadding = plain ? 0 : 5
    caption.stringValue = text(NativeSwiftInput.label)
    field.setAccessibilityLabel(caption.stringValue); choice.setAccessibilityLabel(caption.stringValue)
    multiline.setAccessibilityLabel(caption.stringValue)
    let isChoice = snapshot.config == NativeSwiftInput.choice
    let isToggle = snapshot.config == NativeSwiftInput.toggle
    let isRange = snapshot.config == NativeSwiftInput.range
    if isRange { caption.stringValue += ": \(value)" }
    toggle.setAccessibilityLabel(caption.stringValue); range.setAccessibilityLabel(caption.stringValue)
    toggle.isHidden = !writable || !isToggle; toggle.state = value == "true" ? .on : .off
    range.isHidden = !writable || !isRange
    validation.isHidden = !writable || valid
    if isRange, let minimum = constraint(NativeSwiftInput.minimum), let maximum = constraint(NativeSwiftInput.maximum), let step = constraint(NativeSwiftInput.step), step > 0, minimum < maximum, ((maximum-minimum)/step).isFinite {
      range.minValue = 0; range.maxValue = min(10000, (maximum-minimum)/step)
      range.doubleValue = ((Double(value) ?? minimum)-minimum)/step
    }
    let isMultiline = snapshot.config == NativeSwiftInput.text && snapshot.properties.first { $0.id == NativeSwiftInput.multiline }?.integerValue == NativeSwiftInput.LineMode.multiline.rawValue
    fallback.isHidden = writable; fallback.stringValue = "\(value) · \((snapshot.properties.first { $0.id == NativeSwiftInput.enabled }?.integerValue ?? 1) != 1 ? "Unavailable" : "Open in app to edit")"
    field.isHidden = !writable || isChoice || isToggle || isRange || isMultiline
    scroll.isHidden = !writable || isChoice || isToggle || isRange || !isMultiline
    choice.isHidden = !writable || !isChoice
    let submitLabel = text(NativeSwiftInput.submitLabel)
    send.title = submitLabel.isEmpty ? "Send" : submitLabel
    send.isHidden = !writable || text(NativeSwiftInput.submit).isEmpty
    if !NativeRedrawEquality.same(field.stringValue, value) && field.currentEditor() == nil {
      field.stringValue = value
    }
    if !NativeRedrawEquality.same(multiline.string, value) && !multiline.hasMarkedText() {
      multiline.string = value
    }
    let options = text(NativeSwiftInput.options).split(separator: "\n").map(String.init)
    if choice.itemTitles != options { choice.removeAllItems(); choice.addItems(withTitles: options) }
    choice.selectItem(withTitle: value)
    if writable && !NativeRedrawEquality.same(text(NativeSwiftInput.value), value) {
      DispatchQueue.main.async { [weak self] in
        guard let self, self.writable,
          !NativeRedrawEquality.same(self.text(NativeSwiftInput.value), value)
        else { return }
        _ = self.owner?.returnInput(value, componentID: self.componentID)
      }
    }
  }
  private func change(_ value: String) {
    guard writable, let owner else { return }
    // Store before refreshing: the replacement snapshot must see the new host-owned draft.
    let previous = owner.inputConfiguration.drafts.value(for: key, documentValue: text(NativeSwiftInput.value))
    owner.inputConfiguration.drafts.update(value, for: key)
    if owner.returnInput(value, componentID: componentID) { owner.inputConfiguration.onChange(key, value) }
    else {
      owner.inputConfiguration.drafts.update(previous, for: key)
      field.currentEditor()?.string = previous
      multiline.string = previous
      refresh()
    }
  }
  func controlTextDidChange(_ notification: Notification) { change(field.stringValue) }
  func textDidChange(_ notification: Notification) { change(multiline.string) }
  @objc private func toggleChanged() { change(toggle.state == .on ? "true" : "false") }
  @objc private func rangeChanged() {
    guard let minimum = constraint(NativeSwiftInput.minimum), let step = constraint(NativeSwiftInput.step) else { return }
    range.doubleValue = range.doubleValue.rounded(); change(String(minimum + range.doubleValue*step))
  }
  @objc private func choiceChanged() { change(choice.titleOfSelectedItem ?? "") }
  @objc private func submit() {
    guard writable, let configuration = owner?.inputConfiguration else { return }
    let action = text(NativeSwiftInput.submit)
    guard !action.isEmpty else { window?.makeFirstResponder(nil); return }
    func keys(_ view: NSView) -> [String] {
      guard !view.isHidden else { return [] }
      if let input = view as? NativeMacInputView { return (input.snapshot.properties.first { $0.id == NativeSwiftInput.enabled }?.integerValue ?? 1) == 1 ? [input.key] : [] }
      return view.subviews.flatMap(keys)
    }
    func validInputs(_ view: NSView) -> Bool {
      if view.isHidden { return true }
      if let input = view as? NativeMacInputView { return (input.snapshot.properties.first { $0.id == NativeSwiftInput.enabled }?.integerValue ?? 1) != 1 || input.valid }
      return view.subviews.allSatisfy(validInputs)
    }
    guard owner.map({ validInputs($0) }) == true else { NSSound.beep(); return }
    var values = configuration.drafts.values(for: Set(owner.map { keys($0) } ?? [key]))
    values[key] = configuration.drafts.value(for: key, documentValue: text(NativeSwiftInput.value))
    configuration.onSubmit(action, values); window?.makeFirstResponder(nil)
  }
}
#endif
