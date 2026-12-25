#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcCreation
  import SwiftUI
  import Testing

  /// Generated shape scenes: the model matches SwiftUI, and the player matches SwiftUI.
  @MainActor @Suite struct RemoteShapesSpaceTests {
    private static let seed: UInt64 = 0x5AFE_2026
    private static let unpaddedSceneCount = 300
    /// Padding on a filling canvas is a known issue, so these scenes are counted apart.
    private static let paddedSceneCount = 60
    private static let fewestStrictScenes = 200
    nonisolated private static let smallestAreaTolerance = 10.0
    private static let printedMismatches = 5

    @available(macOS 14, *)
    @Test func theModelMatchesSwiftUI() throws {
      var mismatches: [String] = []
      for scene in Self.scenes() where scene.isModelled {
        let drawn = try swiftUIShapePicture(scene.stage) { scene.swiftUI }[.red]?.bounds
        let modelled = scene.modelledBox

        let isSame =
          scene.isPositionLeftOut
          ? isSameBox(
            drawn.map { CGRect(origin: .zero, size: $0.size) },
            modelled.map { CGRect(origin: .zero, size: $0.size) },
            within: scene.stage.edgeTolerance)
          : isSameBox(drawn, modelled, within: scene.stage.edgeTolerance)
        if !isSame {
          mismatches.append(
            "\(scene): SwiftUI \(String(describing: drawn)), "
              + "model \(String(describing: modelled))")
        }
      }

      let examples = mismatches.prefix(Self.printedMismatches).joined(separator: "\n")
      #expect(mismatches.isEmpty, "\(mismatches.count) differ:\n\(examples)")
    }

    @available(macOS 14, *)
    @Test func aGeneratedShapeCoversWhatSwiftUIsCovers() throws {
      var mismatches: [String] = []
      for scene in Self.scenes() {
        let expected = try swiftUIShapePicture(scene.stage) { scene.swiftUI }
        let ours = try remoteShapePicture(scene.stage) { scene.remote }

        let differences = Self.differences(ours, expected, scene)
        if let knownIssue = scene.knownIssue {
          // A thin elliptical end moves a pixel at some sizes only.
          withKnownIssue(
            "\(knownIssue): \(scene)", isIntermittent: knownIssue == Scene.thinEndIssue
          ) {
            #expect(differences.isEmpty, "\(differences)")
          }
        } else if !differences.isEmpty {
          mismatches.append("\(scene): \(differences)")
        }
      }

      let examples = mismatches.prefix(Self.printedMismatches).joined(separator: "\n")
      #expect(mismatches.isEmpty, "\(mismatches.count) scenes differ:\n\(examples)")
    }

    @Test func theSeedCoversEveryValueOfEveryAxis() {
      let scenes = Self.scenes()

      #expect(scenes.count == Self.unpaddedSceneCount + Self.paddedSceneCount)
      #expect(Set(scenes.map(\.shape)) == Set(Shape.allCases))
      #expect(Set(scenes.map(\.radius)) == Set(Radius.allCases))
      #expect(Set(scenes.map(\.frame)) == Set(Frame.allCases))
      #expect(Set(scenes.map(\.frameWidth)) == Set(Self.sides))
      #expect(Set(scenes.map(\.frameHeight)) == Set(Self.sides))
      #expect(Set(scenes.map(\.padding)) == Set([0] + Self.paddings))
      #expect(Set(scenes.map(\.isPaddingInside)) == [true, false])
      #expect(Set(scenes.map(\.source)) == Set(Source.allCases))
      #expect(Set(scenes.map(\.scale)) == Set(Self.scales))
      #expect(Set(scenes.map(\.parent)) == Set(Parent.allCases))
    }

    @Test func enoughScenesAreComparedStrictly() {
      let strict = Self.scenes().filter { $0.knownIssue == nil }

      let pairs = Set(strict.map { "\($0.shape) in \($0.parent)" })

      #expect(strict.count >= Self.fewestStrictScenes, "\(strict.count) strict scenes")
      #expect(pairs.count == Shape.allCases.count * Parent.allCases.count, "\(pairs.sorted())")
    }

    private static func differences(
      _ ours: ShapePicture, _ expected: ShapePicture, _ scene: Scene
    ) -> [String] {
      var found: [String] = []
      for paint in ShapePaint.allCases {
        var box = ours[paint]?.bounds
        var expectedBox = expected[paint]?.bounds
        if scene.isPositionLeftOut {
          box = box.map { CGRect(origin: .zero, size: $0.size) }
          expectedBox = expectedBox.map { CGRect(origin: .zero, size: $0.size) }
        }
        let areaTolerance = areaTolerance(
          expectedBox?.size ?? .zero, isEdgeInsideAPixel: scene.isEdgeInsideAPixel,
          scale: scene.scale)
        let area = ours[paint]?.area ?? 0
        let expectedArea = expected[paint]?.area ?? 0
        if !isSameBox(box, expectedBox, within: scene.stage.edgeTolerance)
          || abs(area - expectedArea) > areaTolerance
        {
          found.append(
            "\(paint) ours \(String(describing: ours[paint])), "
              + "SwiftUI \(String(describing: expected[paint]))")
        }
      }
      return found
    }

    /// Adds one row of pixels along the longer side when an edge falls inside a pixel.
    nonisolated private static func areaTolerance(
      _ size: CGSize, isEdgeInsideAPixel: Bool, scale: Double
    ) -> Double {
      smallestAreaTolerance
        + (isEdgeInsideAPixel ? max(size.width, size.height) / scale : 0)
    }

    enum Shape: CaseIterable { case rectangle, roundedRectangle, circle, capsule }
    enum Radius: CaseIterable { case zero, half, eight, halfShortSide, hundred }
    enum Frame: CaseIterable { case none, width, height, both }
    enum Source: CaseIterable { case literal, adaptive, variable, secondary }
    enum Parent: CaseIterable { case root, stack, paddedStack, row }

    private static let sides: [Double] = [1, 7.5, 40, 60]
    private static let paddings: [Double] = [3, 10]
    private static let scales: [Double] = [1, 2, 3]

    private static func scenes() -> [Scene] {
      var random = SeededGenerator(state: seed)
      func pick<Value>(_ values: [Value]) -> Value {
        values[Int(random.next() % UInt64(values.count))]
      }
      func scene(padding choices: [Double]) -> Scene {
        Scene(
          shape: pick(Shape.allCases), radius: pick(Radius.allCases),
          frame: pick(Frame.allCases), frameWidth: pick(sides), frameHeight: pick(sides),
          padding: pick(choices), isPaddingInside: pick([true, false]),
          source: pick(Source.allCases), scale: pick(scales), parent: pick(Parent.allCases))
      }
      return (0..<unpaddedSceneCount).map { _ in scene(padding: [0]) }
        + (0..<paddedSceneCount).map { _ in scene(padding: paddings) }
    }

    /// SplitMix64, so that the seed names the same scenes on every run.
    private struct SeededGenerator {
      var state: UInt64

      mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15  // lint-ok: SplitMix64's constant
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9  // lint-ok: SplitMix64's constant
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB  // lint-ok: SplitMix64's constant
        return mixed ^ (mixed >> 31)  // lint-ok: SplitMix64's constant
      }
    }

    private struct Scene: CustomStringConvertible {
      private static let width = 100.0
      private static let height = 90.0
      private static let parentPadding = 5.0
      private static let rowSpacing = 8.0
      private static let markerSide = 10.0
      private static let thinSide = 1.0
      static let thinEndIssue = "N2, an elliptical end fades out on a one point side"
      private static let foreground = ShapePaint.red
      private static let lightValue = RemoteColorValue.hex(0xFF0000)  // lint-ok: a primary
      /// Drawn only if a light scene took the dark colour.
      private static let darkValue = RemoteColorValue.hex(0x0000FF)  // lint-ok: a primary

      let shape: Shape
      let radius: Radius
      let frame: Frame
      let frameWidth: Double
      let frameHeight: Double
      let padding: Double
      let isPaddingInside: Bool
      let source: Source
      let scale: Double
      let parent: Parent

      var description: String {
        "\(shape) radius \(radius) frame \(frame) \(frameWidth)x\(frameHeight) "
          + "padding \(padding) \(isPaddingInside ? "inside" : "outside") \(source) "
          + "scale \(scale) in \(parent)"
      }

      var stage: ShapeStage { ShapeStage(width: Self.width, height: Self.height, scale: scale) }

      private var width: Double? { frame == .width || frame == .both ? frameWidth : nil }
      private var height: Double? { frame == .height || frame == .both ? frameHeight : nil }
      private var parentInset: Double { parent == .paddedStack ? Self.parentPadding : 0 }

      /// The space the shape fills, inside the padding.
      var area: CGSize {
        let marker = parent == .row ? Self.markerSide + Self.rowSpacing : 0
        let offeredWidth = Self.width - 2 * parentInset - marker
        let offeredHeight = Self.height - 2 * parentInset
        let insideFrame = isPaddingInside ? 2 * padding : 0
        return CGSize(
          width: max(0, width.map { $0 - insideFrame } ?? offeredWidth - 2 * padding),
          height: max(0, height.map { $0 - insideFrame } ?? offeredHeight - 2 * padding))
      }

      private var points: Double {
        switch radius {
        case .zero: 0
        case .half: 0.5
        case .eight: 8
        case .halfShortSide: min(area.width, area.height) / 2
        case .hundred: 100
        }
      }

      /// A row places its children by each other's heights, which the model leaves to SwiftUI.
      var isModelled: Bool { parent != .row }

      /// Where a frame of one axis stands at the root is not compared.
      var isPositionLeftOut: Bool { parent == .root && (frame == .width || frame == .height) }

      var modelledBox: CGRect? {
        guard area.width > 0, area.height > 0 else { return nil }

        let origin = parentInset + padding
        guard shape == .circle else {
          return CGRect(origin: CGPoint(x: origin, y: origin), size: area)
        }

        // SwiftUI's circle is square on an axis no frame fixes, so it starts where the stack does.
        let diameter = min(area.width, area.height)
        let freeWidth = width == nil ? 0 : area.width - diameter
        let freeHeight = height == nil ? 0 : area.height - diameter
        return CGRect(
          x: origin + freeWidth / 2, y: origin + freeHeight / 2, width: diameter,
          height: diameter)
      }

      /// Whether ours, which takes the whole offer, centres the circle away from SwiftUI's.
      private var isCircleCentredInTheOffer: Bool {
        guard shape == .circle, !isPositionLeftOut else { return false }
        let diameter = min(area.width, area.height)
        let shiftX = width == nil ? (area.width - diameter) / 2 : 0
        let shiftY = height == nil ? (area.height - diameter) / 2 : 0
        return max(shiftX, shiftY) > stage.edgeTolerance
      }

      /// Whether a side or a row's centring puts an edge inside a pixel.
      var isEdgeInsideAPixel: Bool {
        let rowOffset = parent == .row ? max(0, Self.markerSide - area.height) / 2 : 0
        return [area.width, area.height, rowOffset].contains {
          let pixels = $0 * scale
          return pixels != pixels.rounded()
        }
      }

      /// An elliptical end on a side this short fades out, shrinking the box but little area.
      private var isEllipticalEndThin: Bool {
        let shortSide = min(area.width, area.height)
        return area.width != area.height && shortSide <= Self.thinSide && points > shortSide / 2
      }

      /// The square points a player loses by rounding each corner axis alone.
      private var ellipticalCornerExcess: Double {
        let half = min(area.width, area.height) / 2
        let horizontal = min(points, area.width / 2)
        let vertical = min(points, area.height / 2)
        return (4 - Double.pi) * (horizontal * vertical - min(points, half) * min(points, half))
      }

      var knownIssue: String? {
        if padding > 0 { return "N1, padding on a filling canvas" }
        if parent == .row && width == nil { return "a stack does not share its length" }
        let tolerance = RemoteShapesSpaceTests.areaTolerance(
          area, isEdgeInsideAPixel: isEdgeInsideAPixel, scale: scale)
        if isCircleCentredInTheOffer { return "a circle takes the whole offer, not a square" }
        if shape == .roundedRectangle && ellipticalCornerExcess > tolerance {
          return "N2, a large radius draws an ellipse"
        }
        if shape == .roundedRectangle && isEllipticalEndThin { return Self.thinEndIssue }
        return nil
      }

      // MARK: Ours

      @RemoteViewBuilder var remote: some RemoteView {
        switch parent {
        case .root: remoteShape
        case .stack: RemoteZStack { remoteShape }
        case .paddedStack:
          RemoteZStack { remoteShape }.padding(RemoteFloat(Float(Self.parentPadding)))
        case .row:
          RemoteHStack(spacing: Self.rowSpacing) {
            remoteShape
            ShapePaint.blue.remote.frame(
              width: RemoteFloat(Float(Self.markerSide)),
              height: RemoteFloat(Float(Self.markerSide)))
          }
        }
      }

      @RemoteViewBuilder private var remoteShape: some RemoteView {
        let inset = RemoteFloat(Float(padding))
        let framedWidth = width.map { RemoteFloat(Float($0)) }
        let framedHeight = height.map { RemoteFloat(Float($0)) }
        if isPaddingInside {
          remoteFill.padding(inset).frame(width: framedWidth, height: framedHeight)
        } else {
          remoteFill.frame(width: framedWidth, height: framedHeight).padding(inset)
        }
      }

      @RemoteViewBuilder private var remoteFill: some RemoteView {
        switch shape {
        case .rectangle: coloured(RemoteRectangle())
        case .roundedRectangle: coloured(RemoteRoundedRectangle(cornerRadius: points))
        case .circle: coloured(RemoteCircle())
        case .capsule: coloured(RemoteCapsule())
        }
      }

      @RemoteViewBuilder private func coloured(_ shape: some RemoteShape) -> some RemoteView {
        let red = Self.lightValue
        switch source {
        case .literal: shape.fill(Self.foreground.remote)
        case .adaptive: shape.fill(.adaptive(light: red, dark: Self.darkValue))
        case .variable: shape.fill(.variable(RemoteVariable("tint", default: red)))
        case .secondary: shape.fill(.secondary).foregroundStyle(Self.foreground.remote)
        }
      }

      // MARK: SwiftUI

      @available(macOS 14, *)
      @ViewBuilder var swiftUI: some View {
        switch parent {
        case .root: swiftUIShape
        case .stack: ZStack { swiftUIShape }
        case .paddedStack: ZStack { swiftUIShape }.padding(Self.parentPadding)
        case .row:
          HStack(spacing: Self.rowSpacing) {
            swiftUIShape
            ShapePaint.blue.swiftUI.frame(width: Self.markerSide, height: Self.markerSide)
          }
        }
      }

      @available(macOS 14, *)
      @ViewBuilder private var swiftUIShape: some View {
        let framedWidth = width.map { CGFloat($0) }
        let framedHeight = height.map { CGFloat($0) }
        if isPaddingInside {
          swiftUIFill.padding(padding).frame(width: framedWidth, height: framedHeight)
        } else {
          swiftUIFill.frame(width: framedWidth, height: framedHeight).padding(padding)
        }
      }

      @available(macOS 14, *)
      @ViewBuilder private var swiftUIFill: some View {
        switch shape {
        case .rectangle: coloured(Rectangle())
        case .roundedRectangle:
          coloured(RoundedRectangle(cornerRadius: points, style: .circular))
        case .circle: coloured(Circle())
        case .capsule: coloured(Capsule(style: .circular))
        }
      }

      @available(macOS 14, *)
      @ViewBuilder private func coloured(_ shape: some SwiftUI.Shape) -> some View {
        if source == .secondary {
          shape.fill(AnyShapeStyle(HierarchicalShapeStyle.secondary))
            .foregroundStyle(Self.foreground.swiftUI)
        } else {
          shape.fill(Self.foreground.swiftUI)
        }
      }
    }
  }
#endif
