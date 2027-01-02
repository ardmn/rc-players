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
      let sizes = NativeMacTextSizes<Int, Int>()
      var measurements = 0
      func measurementsToAnswer(_ widths: [CGFloat]) -> Int {
        let before = measurements
        for width in widths {
          _ = sizes.size(of: label, text: text, within: width) { offered in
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
      let sizes = NativeMacTextSizes<Int, Int>()
      var measurements = 0
      let measure: (CGFloat) -> NativeMacTextSizes<Int, Int>.Measurement = { _ in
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
      let sizes = NativeMacTextSizes<Int, Int>()
      var measurements = 0
      let measure: (CGFloat) -> NativeMacTextSizes<Int, Int>.Measurement = { _ in
        measurements += 1
        return .init(size: CGSize(width: 50, height: 14), fitsOnOneLine: fitsOnOneLine)
      }
      _ = sizes.size(of: label, text: text, within: offered, measure: measure)

      _ = sizes.size(of: label, text: text, within: wider, measure: measure)

      #expect(measurements == (fitsOnOneLine ? 1 : 2))
    }

    @Test(arguments: [80, 300] as [CGFloat])  // lint-ok: R13 a narrower and a wider room
    func aTextWithATabServesOnlyTheWidthItWasOffered(another: CGFloat) {
      let offered: CGFloat = 100
      let label = NSTextField(labelWithString: "a\tb")
      let text = NativeSwiftTextSnapshot(
        value: "a\tb", colorARGB: 0, size: 12, style: 0, weight: 400, familyID: 0,
        alignment: .left, overflow: NativeSwiftTextOverflow.clip, maximumLines: 1)
      let sizes = NativeMacTextSizes<Int, Int>()
      var measurements = 0
      let measure: (CGFloat) -> NativeMacTextSizes<Int, Int>.Measurement = { _ in
        measurements += 1
        return .init(size: CGSize(width: 50, height: 14), fitsOnOneLine: true)
      }
      _ = sizes.size(of: label, text: text, within: offered, measure: measure)

      _ = sizes.size(of: label, text: text, within: offered, measure: measure)
      let measurementsForTheOfferedWidth = measurements
      _ = sizes.size(of: label, text: text, within: another, measure: measure)

      #expect(measurementsForTheOfferedWidth == 1)
      #expect(measurements == 2)
    }
  }
#endif
