import RcWireOperations
import Testing

@testable import RcCreation

/// Every value, every pair of values and seeded random scenes of the places a canvas can read its
/// size from, checked on the written operations.
@Suite struct RemoteCanvasSizeSpaceTests {
  enum Container: CaseIterable {
    case root, row, column, underView, overView, scrollView, ifBranch, switchBranch
  }

  enum Frame: CaseIterable { case both, widthOnly, heightOnly, none }

  enum Padding: CaseIterable { case none, beforeFrame, afterFrame }

  enum Reads: CaseIterable {
    case nothing, width, height, centre, bounds

    /// The `ComponentValue` types a drawing reading this needs.
    var sizes: Set<Int32> {
      switch self {
      case .nothing: []
      case .width: [ComponentValue.width]
      case .height: [ComponentValue.height]
      case .centre, .bounds: [ComponentValue.width, ComponentValue.height]
      }
    }
  }

  /// The second canvas beside the one under test.
  enum Neighbour: CaseIterable { case absent, readingTheSame, readingNothing, readingBounds }

  struct Scene: CustomTestStringConvertible {
    let container: Container
    let frame: Frame
    let padding: Padding
    let reads: Reads
    let neighbour: Neighbour

    var testDescription: String {
      "\(container)-\(frame)-\(padding)-\(reads)-\(neighbour)"
    }

    /// What each canvas reads, in the order the document writes them.
    var canvasReads: [Reads] {
      switch neighbour {
      case .absent: [reads]
      case .readingTheSame: [reads, reads]
      case .readingNothing: [reads, .nothing]
      case .readingBounds: [reads, .bounds]
      }
    }
  }

  private static let documentSide = 100.0
  private static let frameWidth: RemoteFloat = 24
  private static let frameHeight: RemoteFloat = 40
  private static let paddingLength: RemoteFloat = 3
  private static let markSide: RemoteFloat = 4
  private static let randomSceneCount = 60
  private static let seed: UInt64 = 20_261_225

  @Test(arguments: scenes)
  func everyCanvasSizeValueStandsInItsOwnContent(scene: Scene) throws {
    let document = Self.document(scene)

    let wire = try CanvasSizeWire(document)

    try #require(wire.contents.count == scene.canvasReads.count)
    let problems =
      wire.misplacedValues
      + zip(wire.contents, scene.canvasReads).flatMap { content, reads in
        wire.problems(content: content, reading: reads.sizes)
      }
    #expect(problems.isEmpty, "\(problems.joined(separator: "; "))")
  }

  /// Scenes covering every pair of axis values, then `randomSceneCount` seeded ones.
  static let scenes: [Scene] = {
    var all: [Scene] = []
    for container in Container.allCases {
      for frame in Frame.allCases {
        for padding in Padding.allCases {
          for reads in Reads.allCases {
            for neighbour in Neighbour.allCases {
              all.append(
                Scene(
                  container: container, frame: frame, padding: padding, reads: reads,
                  neighbour: neighbour))
            }
          }
        }
      }
    }
    func pairs(_ scene: Scene) -> Set<String> {
      let axes = [
        "\(scene.container)", "\(scene.frame)", "\(scene.padding)", "\(scene.reads)",
        "\(scene.neighbour)",
      ]
      var found: Set<String> = []
      for first in axes.indices {
        for second in axes.indices where second > first {
          found.insert("\(first):\(axes[first])+\(second):\(axes[second])")
        }
      }
      return found
    }
    let candidates = all.map { (scene: $0, pairs: pairs($0)) }
    var missing = candidates.reduce(into: Set<String>()) { $0.formUnion($1.pairs) }
    var chosen: [Scene] = []
    while !missing.isEmpty,
      let best = candidates.max(by: {
        $0.pairs.intersection(missing).count < $1.pairs.intersection(missing).count
      })
    {
      chosen.append(best.scene)
      missing.subtract(best.pairs)
    }
    var generator = SeededGenerator(state: seed)
    chosen += (0..<randomSceneCount).compactMap { _ in all.randomElement(using: &generator) }
    return chosen
  }()

  private static func document(_ scene: Scene) -> RemoteDocument {
    let shown = RemoteVariable("shown", default: 0)
    let hidden = RemoteVariable("hidden", default: false)
    return RemoteDocument(width: documentSide, height: documentSide) {
      switch scene.container {
      case .root: canvases(scene)
      case .row: RemoteHStack { canvases(scene) }
      case .column: RemoteVStack { canvases(scene) }
      case .underView:
        RemoteZStack {
          canvases(scene)
          RemoteColor.green.frame(width: markSide, height: markSide)
        }
      case .overView:
        RemoteZStack {
          RemoteColor.green.frame(width: markSide, height: markSide)
          canvases(scene)
        }
      case .scrollView: RemoteScrollView { canvases(scene) }
      case .ifBranch: RemoteIf(shown == 0) { canvases(scene) }
      case .switchBranch:
        RemoteSwitch(hidden) { isHidden in
          if isHidden { RemoteText("Hidden") } else { canvases(scene) }
        }
      }
    }
  }

  @RemoteViewBuilder private static func canvases(_ scene: Scene) -> some RemoteView {
    RemoteForEach(scene.canvasReads) { reads in
      framed(canvas(reading: reads), scene)
    }
  }

  private static func canvas(reading reads: Reads) -> RemoteCanvas {
    RemoteCanvas { context, size in
      let shape: RemoteDrawShape =
        switch reads {
        case .nothing: .rect(RemoteRect(x: 0, y: 0, width: markSide, height: markSide))
        case .width: .rect(RemoteRect(x: 0, y: 0, width: size.width, height: markSide))
        case .height: .rect(RemoteRect(x: 0, y: 0, width: markSide, height: size.height))
        case .centre: .circle(center: size.center, radius: markSide)
        case .bounds: .rect(size.bounds)
        }
      context.fill(shape, with: .red)
    }
  }

  @RemoteViewBuilder private static func framed(
    _ canvas: RemoteCanvas, _ scene: Scene
  ) -> some RemoteView {
    let width: RemoteFloat? = scene.frame == .both || scene.frame == .widthOnly ? frameWidth : nil
    let height: RemoteFloat? =
      scene.frame == .both || scene.frame == .heightOnly ? frameHeight : nil
    switch scene.padding {
    case .none: canvas.frame(width: width, height: height)
    case .beforeFrame: canvas.padding(paddingLength).frame(width: width, height: height)
    case .afterFrame: canvas.frame(width: width, height: height).padding(paddingLength)
    }
  }
}

/// SplitMix64, so the random scenes are the same on every run.
private struct SeededGenerator: RandomNumberGenerator {
  var state: UInt64

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15  // lint-ok: SplitMix64
    var mixed = state
    mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9  // lint-ok: SplitMix64
    mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB  // lint-ok: SplitMix64
    return mixed ^ (mixed >> 31)  // lint-ok: SplitMix64
  }
}
