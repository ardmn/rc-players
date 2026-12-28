#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments

  @testable import RcNativePlayerCore

  struct HiddenItemDocument {
    typealias Op = NativeSwiftWireOpcode
    let wire = NativeTestWire()
    let testCase: HiddenItemCase

    func writeHeader(side: Int) {
      let headerEntries = 3
      wire.u8(Op.header).int(nativeSwiftHeaderMagic | 1).int(0).int(0).int(headerEntries)
      for (key, value) in [
        (NativeSwiftHeaderKey.documentWidth, side),
        (NativeSwiftHeaderKey.documentHeight, side),
        (NativeSwiftHeaderKey.featureMeasureVersion, testCase.measureVersion),
      ] {
        wire.u16(key).u16(MemoryLayout<Int32>.size).int(value)
      }
      for (label, dataID) in HiddenLabelTexts.dataIDs.sorted(by: { $0.value < $1.value }) {
        wire.u8(Op.dataText).int(dataID).utf8(label)
      }
    }

    func item(
      _ id: Int, _ label: String, side: Float, role: WireRole, clickable: Bool = false,
      isDisabledAndStateful: Bool = false
    ) {
      beginBox(id)
      size(width: side, height: side)
      semantics(
        label: label, role: role, mode: NativeSwiftAccessibilityMode.set, clickable: clickable,
        hasState: isDisabledAndStateful, isEnabled: !isDisabledAndStateful)
      if clickable {
        wire.u8(Op.modifierClick).u8(Op.hostAction).int(id)
        wire.end()
      }
      beginContent(id)
      wire.end(2)
    }

    func beginBox(_ id: Int, animationID: Int = NativeTestWire.noAnimationID) {
      wire.u8(Op.layoutBox).int(id).int(animationID)
        .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top)
    }

    func beginContent(_ id: Int) {
      wire.u8(Op.layoutContent).int(id + NativeTestWire.contentIDOffset)
    }

    func size(width: Float, height: Float) {
      wire.u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact).float(width)
      wire.u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(height)
    }

    /// A button that takes its label and action from inside.
    func mergeSemantics(role: WireRole? = nil) {
      semantics(
        label: nil, role: role ?? testCase.roles.mergingButton,
        mode: NativeSwiftAccessibilityMode.merge, clickable: false)
    }

    func semantics(
      label: String?, role: WireRole, mode: Int, clickable: Bool,
      hasState: Bool = false, isEnabled: Bool = true
    ) {
      let none = 0
      let labelID = label.flatMap { HiddenLabelTexts.dataIDs[$0] } ?? none
      // Content description, role, text, state description, mode, enabled, clickable.
      wire.u8(Op.accessibilitySemantics).int(labelID).u8(role.byte)
        .int(none).int(hasState ? HiddenLabelTexts.dataIDs[HiddenLabelTexts.state] ?? none : none)
        .u8(mode).u8(isEnabled ? 1 : 0).u8(clickable ? 1 : 0)
    }
  }
#endif
