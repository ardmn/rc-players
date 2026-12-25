#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcCreation
  import SwiftUI
  import Testing

  /// Generated aligned frames: the player places the child where SwiftUI does.
  @MainActor @Suite struct RemoteFrameAlignmentSpaceTests {
    private static let seed: UInt64 = 20_261_225
    private static let sceneCount = 300
    private static let childLengths = [10.0, 24, 40]
    private static let exactLengths: [Double?] = [nil, 40, 64, 100]
    private static let innerPaddings = [0.0, 6]
    private static let outerPaddings = [0.0, 8]
    private static let printedMismatches = 3

    @available(macOS 13, *)
    @Test func anAlignedFramePlacesTheChildAsSwiftUIDoes() throws {
      try compareWithSwiftUI { scene in
        try remotePicture { scene.aligned }
      }
    }

    // Proves the measuring: SwiftUI against itself.
    @available(macOS 13, *)
    @Test func theMeasuringAgreesBetweenTwoSwiftUIRenderings() throws {
      try compareWithSwiftUI { scene in
        try swiftUIPicture { scene.swiftUI }
      }
    }

    // Proves the measuring: the player with the box that exists today.
    @available(macOS 13, *)
    @Test func theZStackFormPlacesTheChildAsSwiftUIDoes() throws {
      try compareWithSwiftUI { scene in
        try remotePicture { scene.zStack }
      }
    }

    @available(macOS 13, *)
    private func compareWithSwiftUI(_ picture: (Scene) throws -> ScenePicture) throws {
      var mismatches: [String] = []
      var compared = 0
      for scene in Self.scenes() where !scene.childOverflows {  // Overflow is K1.
        let expected = try swiftUIPicture { scene.swiftUI }
        let ours = try picture(scene)
        compared += 1

        let ruleBox = scene.childBox
        let swiftUIBox = expected.bounds(of: .red)
        #expect(
          isSame(swiftUIBox, ruleBox, within: FrameCanvas.boxTolerance),
          "SwiftUI's rule, \(scene): \(describe(swiftUIBox)) is not \(describe(ruleBox))")
        let box = ours.bounds(of: .red)
        // With outer padding only the child is compared: the AppKit player draws that background
        // in the wrong place (known player bug).
        let backgroundDiffers =
          scene.outerPadding == 0
          && !isSame(
            ours.bounds(of: .blue), expected.bounds(of: .blue), within: FrameCanvas.boxTolerance)
        if !isSame(box, swiftUIBox, within: FrameCanvas.boxTolerance) || backgroundDiffers {
          mismatches.append(
            "\(scene): child \(describe(box)) vs \(describe(swiftUIBox)), background "
              + "\(describe(ours.bounds(of: .blue))) vs \(describe(expected.bounds(of: .blue)))")
        }
      }
      let examples = mismatches.prefix(Self.printedMismatches).joined(separator: "\n")
      #expect(mismatches.isEmpty, "\(mismatches.count) of \(compared) scenes differ:\n\(examples)")
    }

    private static func scenes() -> [Scene] {
      var random = SeededGenerator(state: seed)
      func pick<Value>(_ values: [Value]) -> Value {
        values[Int(random.next() % UInt64(values.count))]
      }
      return (0..<sceneCount).map { _ in
        let childWidth = pick(childLengths)
        let childHeight = pick(childLengths)
        let alignment = pick(FrameAlignmentCase.all)
        let size: Scene.Size =
          pick([false, true])
          ? .infinity(width: pick([false, true]), height: pick([false, true]))
          : .exact(width: pick(exactLengths), height: pick(exactLengths))
        return Scene(
          childWidth: childWidth, childHeight: childHeight, alignment: alignment, size: size,
          innerPadding: pick(innerPaddings), outerPadding: pick(outerPaddings))
      }
    }

    /// SplitMix64, so that the seed names the same scenes on every run.
    private struct SeededGenerator: RandomNumberGenerator {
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
      enum Size {
        case exact(width: Double?, height: Double?)
        case infinity(width: Bool, height: Bool)
      }

      let childWidth: Double
      let childHeight: Double
      let alignment: FrameAlignmentCase
      let size: Size
      let innerPadding: Double
      let outerPadding: Double

      var description: String {
        "child \(childWidth)x\(childHeight) \(alignment.testDescription) \(size) "
          + "padding in \(innerPadding) out \(outerPadding)"
      }

      private var paddedChild: CGSize {
        CGSize(width: childWidth + 2 * innerPadding, height: childHeight + 2 * innerPadding)
      }

      /// The frame's size: a missing axis has the padded child's size.
      private var frameSize: CGSize {
        switch size {
        case .exact(let width, let height):
          CGSize(width: width ?? paddedChild.width, height: height ?? paddedChild.height)
        case .infinity(let width, let height):
          CGSize(
            width: width ? FrameCanvas.width - 2 * outerPadding : paddedChild.width,
            height: height ? FrameCanvas.height - 2 * outerPadding : paddedChild.height)
        }
      }

      var childOverflows: Bool {
        paddedChild.width > frameSize.width || paddedChild.height > frameSize.height
      }

      /// Where SwiftUI's rule puts the child.
      var childBox: CGRect {
        let freeWidth = frameSize.width - paddedChild.width
        let freeHeight = frameSize.height - paddedChild.height
        return CGRect(
          x: outerPadding + freeWidth * alignment.horizontalShare + innerPadding,
          y: outerPadding + freeHeight * alignment.verticalShare + innerPadding,
          width: childWidth, height: childHeight)
      }

      private var framedRemoteChild: some RemoteView {
        Paint.red.remote
          .frame(width: RemoteFloat(childWidth), height: RemoteFloat(childHeight))
      }

      // A colour paints its own padding, so a padded child is a box around it.
      @RemoteViewBuilder private var paddedRemoteChild: some RemoteView {
        if innerPadding == 0 {
          framedRemoteChild
        } else {
          RemoteZStack { framedRemoteChild }.padding(RemoteFloat(innerPadding))
        }
      }

      @RemoteViewBuilder var aligned: some RemoteView {
        switch size {
        case .exact(let width, let height):
          paddedRemoteChild
            .frame(
              width: width.map { RemoteFloat($0) }, height: height.map { RemoteFloat($0) },
              alignment: alignment.remote
            )
            .background(Paint.blue.remote)
            .padding(RemoteFloat(outerPadding))
        case .infinity(let width, let height):
          paddedRemoteChild
            .frame(
              maxWidth: width ? .infinity : nil, maxHeight: height ? .infinity : nil,
              alignment: alignment.remote
            )
            .background(Paint.blue.remote)
            .padding(RemoteFloat(outerPadding))
        }
      }

      @RemoteViewBuilder var zStack: some RemoteView {
        let box = RemoteZStack(alignment: alignment.remote) { paddedRemoteChild }
        switch size {
        case .exact(let width, let height):
          box
            .frame(width: width.map { RemoteFloat($0) }, height: height.map { RemoteFloat($0) })
            .background(Paint.blue.remote)
            .padding(RemoteFloat(outerPadding))
        case .infinity(let width, let height):
          box
            .frame(maxWidth: width ? .infinity : nil, maxHeight: height ? .infinity : nil)
            .background(Paint.blue.remote)
            .padding(RemoteFloat(outerPadding))
        }
      }

      private var paddedSwiftUIChild: some View {
        Paint.red.swiftUI
          .frame(width: childWidth, height: childHeight)
          .padding(innerPadding)
      }

      @ViewBuilder var swiftUI: some View {
        switch size {
        case .exact(let width, let height):
          paddedSwiftUIChild
            .frame(
              width: width.map { CGFloat($0) }, height: height.map { CGFloat($0) },
              alignment: alignment.swiftUI
            )
            .background(Paint.blue.swiftUI)
            .padding(outerPadding)
        case .infinity(let width, let height):
          paddedSwiftUIChild
            .frame(
              maxWidth: width ? .infinity : nil, maxHeight: height ? .infinity : nil,
              alignment: alignment.swiftUI
            )
            .background(Paint.blue.swiftUI)
            .padding(outerPadding)
        }
      }
    }
  }
#endif
