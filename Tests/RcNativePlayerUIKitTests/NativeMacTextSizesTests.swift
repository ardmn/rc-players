#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  @MainActor struct NativeMacTextSizesTests {
    @Test func aFullStoreStartsOver() {
      let capacity = 16
      let spacing: CGFloat = 100
      // Each wider than the block measured at the one before, so none serves another.
      let widths = (1...capacity + 1).map { CGFloat($0) * spacing }
      let label = NSTextField(labelWithString: "words")
      let text = NativeSwiftTextSnapshot(
        value: "words", colorARGB: 0, size: 12, style: 0, weight: 400, familyID: 0,
        alignment: .left, overflow: NativeSwiftTextOverflow.clip, maximumLines: 1)
      let sizes = NativeMacTextSizes()
      var measurements = 0
      func measurementsToAnswer(_ widths: [CGFloat]) -> Int {
        let before = measurements
        for width in widths {
          _ = sizes.size(of: label, text: text, within: width) { offered, _ in
            measurements += 1
            return .init(size: CGSize(width: offered, height: 1), fitsOnOneLine: false)
          }
        }
        return measurements - before
      }

      #expect(measurementsToAnswer(Array(widths.prefix(capacity))) == capacity)
      #expect(measurementsToAnswer(Array(widths.prefix(capacity))) == 0)
      #expect(measurementsToAnswer([widths[capacity]]) == 1)
      #expect(measurementsToAnswer([widths[0]]) == 1)
    }

    @Test func aHeightWithDotsIsAnsweredInTheRangeAndASizeIsMeasuredAnew() {
      let offered: CGFloat = 200
      let block = CGSize(width: 50, height: 14)
      let between: CGFloat = 100
      let label = NSTextField(labelWithString: "words")
      let text = NativeSwiftTextSnapshot(
        value: "words", colorARGB: 0, size: 12, style: 0, weight: 400, familyID: 0,
        alignment: .left, overflow: NativeSwiftTextOverflow.ellipsis, maximumLines: 1)
      let sizes = NativeMacTextSizes()
      var measurements = 0
      let measure: (CGFloat, () -> Bool) -> NativeMacTextSizes.Measurement = { _, _ in
        measurements += 1
        return .init(size: block, fitsOnOneLine: false)
      }
      _ = sizes.size(of: label, text: text, within: offered, measure: measure)

      _ = sizes.height(of: label, text: text, within: between, measure: measure)
      let measurementsForTheHeight = measurements
      _ = sizes.size(of: label, text: text, within: between, measure: measure)

      #expect(measurementsForTheHeight == 1)
      #expect(measurements == 2)
    }

    @Test(
      arguments: [NativeSwiftTextOverflow.clip, NativeSwiftTextOverflow.ellipsis], [true, false])
    func onlyATextThatFitsOnOneLineServesAWiderRoom(overflow: Int, fitsOnOneLine: Bool) {
      let offered: CGFloat = 100
      let wider: CGFloat = 300
      let label = NSTextField(labelWithString: "words")
      let text = NativeSwiftTextSnapshot(
        value: "words", colorARGB: 0, size: 12, style: 0, weight: 400, familyID: 0,
        alignment: .left, overflow: overflow, maximumLines: 1)
      let sizes = NativeMacTextSizes()
      var measurements = 0
      let measure: (CGFloat, () -> Bool) -> NativeMacTextSizes.Measurement = { _, _ in
        measurements += 1
        return .init(size: CGSize(width: 50, height: 14), fitsOnOneLine: fitsOnOneLine)
      }
      _ = sizes.size(of: label, text: text, within: offered, measure: measure)

      _ = sizes.size(of: label, text: text, within: wider, measure: measure)

      #expect(measurements == (fitsOnOneLine ? 1 : 2))
    }

    /// Whether rooms wider and narrower than the offered one are laid out, for a text that stood
    /// whole on one line, and whether the offered one is.
    private func layoutsInOtherRooms(_ words: String) -> (offered: Int, narrower: Int, wider: Int) {
      let offered: CGFloat = 100
      let narrower: CGFloat = 80
      let wider: CGFloat = 300
      let label = NSTextField(labelWithString: words)
      let text = NativeSwiftTextSnapshot(
        value: words, colorARGB: 0, size: 12, style: 0, weight: 400, familyID: 0,
        alignment: .left, overflow: NativeSwiftTextOverflow.clip, maximumLines: 1)
      let sizes = NativeMacTextSizes()
      var measurements = 0
      let measure: (CGFloat, () -> Bool) -> NativeMacTextSizes.Measurement = { _, _ in
        measurements += 1
        return .init(size: CGSize(width: 50, height: 14), fitsOnOneLine: true)
      }
      func layouts(within width: CGFloat) -> Int {
        let before = measurements
        _ = sizes.size(of: label, text: text, within: width, measure: measure)
        return measurements - before
      }
      _ = layouts(within: offered)

      return (layouts(within: offered), layouts(within: narrower), layouts(within: wider))
    }

    @Test(arguments: [
      "a\u{5D0}", "a\u{627}", "a\u{FB1D}", "a\u{FE8D}", "a\u{10800}", "a\u{1E900}",
      "a\u{200E}", "a\u{200F}", "a\u{61C}", "a\u{202B}", "a\u{2067}", "a\tb", "a\u{AD}b",
      "a\u{FFFC}", "a\u{C}b", "a\u{85}b", "a\r\nb", "a\u{E01}", "a\u{1000}",
    ])
    func aTextThatIsNotPlainServesOnlyTheWidthItWasOffered(words: String) {
      let layouts = layoutsInOtherRooms(words)

      #expect(layouts.offered == 0)
      #expect(layouts.narrower == 1)
      #expect(layouts.wider == 1)
    }

    @Test(arguments: ["ab", "a\nb", "👩\u{200D}👩 漢 é"])
    func aPlainTextServesOtherWidths(words: String) {
      let layouts = layoutsInOtherRooms(words)

      #expect(layouts.offered == 0)
      #expect(layouts.narrower == 0)
      #expect(layouts.wider == 0)
    }
  }
#endif
