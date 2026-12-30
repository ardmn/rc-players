#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  /// A view is drawn into files and shown by its window in any order, and changes in between: each
  /// drawing has the state of its moment.
  @MainActor @Suite(.serialized) struct ImageDrawingSequenceTests {
    /// The window shows the change last, so a file drawn for it first has its chance to spoil it.
    @Test(arguments: Change.allCases, [nil] + ImageDrawingOutput.allCases)
    func everyDrawingAfterAChangeShowsIt(change: Change, before: ImageDrawingOutput?) throws {
      for after in ImageDrawingOutput.allCases {
        let page = try ImageViewPage(Self.start)

        let differences = try PlacementWindow.showing(page.view) {
          let first = try Self.differences(
            of: before.map { [$0] } ?? [], in: page, from: Self.start)
          try page.show(change.content)
          return try first + Self.differences(of: [after, .layer], in: page, from: change.content)
        }

        #expect(differences == [], "\(after.testDescription) first")
      }
    }

    /// The change and the way back, with one output drawn after each step.
    @Test(arguments: Change.allCases, ImageDrawingOutput.allCases)
    func aChangeThatIsTakenBackIsShownToo(change: Change, output: ImageDrawingOutput) throws {
      let page = try ImageViewPage(Self.start)

      let differences = try PlacementWindow.showing(page.view) {
        try [Self.start, change.content, Self.start].flatMap { content in
          try page.show(content)
          return try Self.differences(of: [output, .layer], in: page, from: content)
        }
      }

      #expect(differences == [])
    }

    enum Change: CaseIterable {
      case picture, scaleToCrop, scaleToNone, alpha, smallerBox, movedBox

      var content: ImageViewPage.Content {
        var content = ImageDrawingSequenceTests.start
        switch self {
        case .picture: content.bitmap = .portrait
        case .scaleToCrop: content.scale = .crop
        case .scaleToNone: content.scale = .none
        case .alpha: content.alpha = ImagePlacementDocument.fadedAlpha
        case .smallerBox: content.box.size = CGSize(width: 37, height: 61)
        case .movedBox: content.box.origin = CGPoint(x: 45, y: 31)
        }
        return content
      }
    }

    /// 53 pixels high after the cut: a drawing that keeps the fraction is seen.
    private nonisolated static let start = ImageViewPage.Content(
      box: CGRect(x: 20, y: 20, width: 80, height: 80), bitmap: .landscape, scale: .fit)

    private static func differences(
      of outputs: [ImageDrawingOutput], in page: ImageViewPage, from content: ImageViewPage.Content
    ) throws -> [String] {
      try outputs.compactMap { output in
        let pixels = try output.pixels(of: page.view)
        func difference(alpha: Float) -> String? {
          pixels.difference(
            from: [content.place(pixelsPerPoint: output.pixelsPerPoint)], alpha: alpha
          ).map { "\(output.testDescription): \($0)" }
        }
        guard output == .pdf, content.alpha < 1 else { return difference(alpha: content.alpha) }
        withKnownIssue("AppKit draws a view into a PDF without its alpha.") {
          #expect(difference(alpha: content.alpha) == nil)
        }
        return difference(alpha: 1)
      }
    }
  }
#endif
