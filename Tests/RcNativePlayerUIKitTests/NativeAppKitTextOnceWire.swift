#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import Foundation
  import RcNativePlayerTestDocuments

  @testable import RcNativePlayerCore

  private typealias Op = NativeSwiftWireOpcode

  private enum Variable {
    static let size = 40
    static let weight = 41
    static let family = 42
    static let fixedWidth = 43
    static let opacity = 44
    static let color = 45
    static let counter = 46
    static let counterWords = 47
    static let words = 48
    private static let firstOwnWords = 100
    private static let firstLabel = 300
    private static let firstSource = 400
    static func ownWords(_ line: Int) -> Int { firstOwnWords + line }
    static func label(_ change: Int) -> Int { firstLabel + change }
    /// The string a press copies.
    static func source(_ change: Int) -> Int { firstSource + change }
  }

  extension TextOnceDocument {
    private static let headerSide = 400

    static func buttonLabel(_ change: Int) -> String { "change \(change)" }

    var wireData: Data {
      let wire = NativeTestWire()
      let header = [
        (NativeSwiftHeaderKey.documentWidth, Self.headerSide),
        (NativeSwiftHeaderKey.documentHeight, Self.headerSide),
        (NativeSwiftHeaderKey.featureMeasureVersion, measureVersion),
      ]
      wire.u8(Op.header).int(nativeSwiftHeaderMagic | 1).int(0).int(0).int(header.count)
      for (key, headerValue) in header {
        wire.u16(key).u16(MemoryLayout<Int32>.size).int(headerValue)
      }
      writeValues(wire)
      wire.beginRoot()
      wire.beginStack(Op.layoutColumn, id: TextOnceIDs.column)
      for (index, line) in lines.enumerated() { wire.write(line, index) }
      wire.end(2)
      for (index, change) in changes.enumerated() { wire.writeButton(index, change) }
      wire.end()
      return wire.data
    }

    private func writeValues(_ wire: NativeTestWire) {
      for (index, line) in lines.enumerated() {
        guard let ownWords = line.ownWords else { continue }

        wire.u8(Op.dataText).int(Variable.ownWords(index)).utf8(ownWords)
      }
      wire.u8(Op.dataText).int(Variable.words).utf8(values.words)
      wire.u8(Op.dataText).int(Variable.family).utf8(values.family)
      for (variable, number) in [
        (Variable.size, values.size), (Variable.weight, values.weight),
        (Variable.fixedWidth, values.fixedWidth), (Variable.opacity, values.opacity),
        (Variable.counter, values.counter),
      ] {
        wire.u8(Op.dataFloat).int(variable).float(number)
      }
      for (index, change) in changes.enumerated() {
        wire.u8(Op.dataText).int(Variable.label(index)).utf8(Self.buttonLabel(index))
        switch change {
        case .words(let text), .family(let text):
          wire.u8(Op.dataText).int(Variable.source(index)).utf8(text)
        default: break
        }
      }
      wire.u8(Op.colorExpressions).int(Variable.color)
        .int(
          Variable.opacity << NativeTestWire.highHalfShift | NativeSwiftColorExpressionMode.idARGB
        )
        .float(0).float(0).float(0)
      let (oneDigitBeforePoint, noDigitAfterPoint, noFlags) = (1, 0, 0)
      wire.u8(Op.textFromFloat).int(Variable.counterWords)
        .int(NativeTestWire.reference(Variable.counter))
        .int(oneDigitBeforePoint << NativeTestWire.highHalfShift | noDigitAfterPoint).int(noFlags)
    }
  }

  extension NativeTestWire {
    private static let slowMarquee: Float = 20
    /// A point in a millisecond.
    private static let fastMarquee: Float = 1000
    /// A day, in milliseconds.
    private static let longerThanAnyTest: Float = 86_400_000

    /// A row or a column with its content, closed by `end(2)`.
    fileprivate func beginStack(_ opcode: Int, id: Int, width: Int? = nil) {
      let noSpacing: Float = 0
      u8(opcode).int(id).int(Self.noAnimationID).int(NativeSwiftPositioning.start)
        .int(NativeSwiftPositioning.top).float(noSpacing)
      if let width { u8(Op.modifierWidth).int(width).float(0) }
      u8(Op.layoutContent).int(id + 10_000)  // lint-ok: R13 above every id of `TextOnceIDs`
    }

    fileprivate func write(_ line: TextOnceLine, _ index: Int) {
      let (opcode, width): (Int, Int?) =
        switch line.container {
        case .row, .aligningBox: (Op.layoutRow, nil)
        case .column: (Op.layoutColumn, nil)
        case .leastWidth: (Op.layoutColumn, NativeSwiftDimensionType.intrinsicMin)
        case .greatestWidth: (Op.layoutColumn, NativeSwiftDimensionType.intrinsicMax)
        }
      beginStack(opcode, id: TextOnceIDs.container(index), width: width)
      if line.container == .aligningBox {
        let boxID = TextOnceIDs.box(index)
        u8(Op.layoutBox).int(boxID).int(Self.noAnimationID).int(NativeSwiftPositioning.start)
          .int(NativeSwiftPositioning.top)
        u8(Op.layoutContent).int(boxID + 10_000)  // lint-ok: R13 above every id of `TextOnceIDs`
      }
      if line.isInThird { beginShare(TextOnceIDs.box(index)) }
      let words = line.ownWords == nil ? Variable.words : Variable.ownWords(index)
      switch line.writer {
      case .plain:
        plainText(
          TextOnceIDs.text(index), words, overflow: line.overflow,
          limit: line.limit)
      case .autosize:
        autosizedText(TextOnceIDs.text(index), words)
        exact(Op.modifierHeight, TextOnceDocument.autosizeHeight)
      }
      if line.room == .fixed {
        u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact)
          .int(Self.reference(Variable.fixedWidth))
      }
      if line.marquee != .none {
        let (forever, immediately) = (Int(Int32.max), 0)
        let (repeatDelay, spacing): (Float, Float) = (0, 0)
        let (initialDelay, velocity) =
          line.marquee == .waiting
          ? (Self.longerThanAnyTest, Self.slowMarquee) : (0, Self.fastMarquee)
        u8(Op.modifierMarquee).int(forever).int(immediately).float(repeatDelay).float(initialDelay)
          .float(spacing).float(velocity)
      }
      end()
      if line.container == .aligningBox || line.isInThird { end(2) }
      switch line.neighbour {
      case .box where line.isInThird:
        for shareID in [TextOnceIDs.neighbour(index), TextOnceIDs.spare(index)] {
          beginShare(shareID, isPainted: true)
          end(2)
        }
        end(2)
        return
      case .box:
        beginBox(TextOnceIDs.neighbour(index), side: TextOnceDocument.neighbourSide)
        // A box that paints nothing has no view to be found.
        paintGray()
      case .counter:
        plainText(
          TextOnceIDs.neighbour(index), Variable.counterWords,
          overflow: NativeSwiftTextOverflow.clip, limit: 1)
      }
      end()
      end(2)
    }

    private func plainText(_ id: Int, _ words: Int, overflow: Int, limit: Int) {
      let flags = Int(NativeSwiftTextLayoutFlag.dynamicColor) << NativeSwiftTextAlignment.flagsShift
      u8(Op.layoutText).int(id).int(Self.noAnimationID).int(words).int(Variable.color)
        .int(Self.reference(Variable.size)).int(NativeSwiftFontStyle.normal)
        .int(Self.reference(Variable.weight)).int(Variable.family)
        .int(flags | NativeSwiftTextAlignment.left.rawValue).int(overflow).int(limit)
    }

    private func autosizedText(_ id: Int, _ words: Int) {
      let least: Float = 8
      let greatest: Float = 40
      let properties: [(NativeTestWire) -> Void] = [
        { $0.u8(NativeSwiftTextProperty.componentID).int(id) },
        { $0.u8(NativeSwiftTextProperty.fontSize).float(greatest) },
        { $0.u8(NativeSwiftTextProperty.autosize).u8(1) },
        { $0.u8(NativeSwiftTextProperty.minFontSize).float(least) },
        { $0.u8(NativeSwiftTextProperty.maxFontSize).float(greatest) },
      ]
      u8(Op.coreText).int(words).u16(properties.count)
      for write in properties { write(self) }
    }

    private func exact(_ opcode: Int, _ points: Float) {
      u8(opcode).int(NativeSwiftDimensionType.exact).float(points)
    }

    /// A box with one of the equal shares of its row, closed by `end(2)`.
    private func beginShare(_ id: Int, isPainted: Bool = false) {
      u8(Op.layoutBox).int(id).int(Self.noAnimationID).int(NativeSwiftPositioning.start)
        .int(NativeSwiftPositioning.top)
      u8(Op.modifierWidth).int(NativeSwiftDimensionType.weight).float(1)
      if isPainted {
        exact(Op.modifierHeight, TextOnceDocument.neighbourSide)
        paintGray()
      }
      u8(Op.layoutContent).int(id + 10_000)  // lint-ok: R13 above every id of `TextOnceIDs`
    }

    private func paintGray() {
      let literalColorHeader = [0, 0, 0, 0]
      u8(Op.modifierBackground)
      for headerWord in literalColorHeader { int(headerWord) }
      let (gray, opaque): (Float, Float) = (0.5, 1)
      for channel in [gray, gray, gray, opaque] { float(channel) }
      int(NativeSwiftBackgroundShape.rectangle)
    }

    private func beginBox(_ id: Int, side: Float) {
      u8(Op.layoutBox).int(id).int(Self.noAnimationID).int(NativeSwiftPositioning.start)
        .int(NativeSwiftPositioning.top)
      exact(Op.modifierWidth, side)
      exact(Op.modifierHeight, side)
    }

    fileprivate func writeButton(_ index: Int, _ change: TextOnceChange) {
      beginBox(TextOnceIDs.button(index), side: 1)
      let none = 0
      // Content description, role, text, state description, mode, enabled, clickable.
      u8(Op.accessibilitySemantics).int(Variable.label(index)).u8(
        NativeSwiftAccessibilityRole.button
      )
      .int(none).int(none).u8(NativeSwiftAccessibilityMode.set).u8(1).u8(1)
      u8(Op.modifierClick)
      func float(_ variable: Int, _ number: Float) {
        u8(Op.valueFloatChangeAction).int(variable).float(number)
      }
      switch change {
      case .words: copyString(Variable.source(index), to: Variable.words)
      case .family: copyString(Variable.source(index), to: Variable.family)
      case .size(let size): float(Variable.size, size)
      case .weight(let weight): float(Variable.weight, weight)
      case .fixedWidth(let width): float(Variable.fixedWidth, width)
      case .opacity(let opacity): float(Variable.opacity, opacity)
      case .counter(let counter): float(Variable.counter, counter)
      }
      end(2)
    }

    private func copyString(_ source: Int, to target: Int) {
      u8(Op.valueStringChangeAction).int(target).int(source)
    }
  }
#endif
