import RcWireOperations
import Testing

@testable import RcCreation

/// Every pair of values and seeded random scenes of the places a rounded background can stand,
/// checked on the written operations.
@Suite struct RemoteRoundedBackgroundSizeSpaceTests {
  enum Container: CaseIterable { case root, row, column, zStack, ifBranch, scrollView }

  enum Content: CaseIterable { case color, text, row, canvas, image }

  enum Frame: CaseIterable { case none, exact, infinity }

  enum Padding: CaseIterable { case none, beforeBackground, afterBackground }

  enum Neighbour: CaseIterable { case absent, sibling, secondBackground }

  enum Border: CaseIterable { case none, afterBackground, afterAPadding }

  struct Scene: CustomTestStringConvertible {
    let container: Container
    let content: Content
    let frame: Frame
    let padding: Padding
    let neighbour: Neighbour
    let border: Border

    var testDescription: String {
      "\(container)-\(content)-\(frame)-\(padding)-\(neighbour)-\(border)"
    }

    var backgroundCount: Int { neighbour == .absent ? 1 : 2 }

    /// The subject's own background, written after the second one around it.
    var subjectBackground: Int { neighbour == .secondBackground ? 1 : 0 }
  }

  private static let documentSide = 100.0
  private static let frameWidth: RemoteFloat = 24
  private static let frameHeight: RemoteFloat = 40
  private static let paddingLength: RemoteFloat = 3
  private static let markSide: RemoteFloat = 4
  private static let cornerRadius = 5.0
  private static let borderWidth = 2.0
  private static let imagePixelSide = 2
  // The PNG signature: the writer stores the bytes and no player reads them here.
  private static let png: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
  private static let randomSceneCount = 60
  private static let seed: UInt64 = 20_261_225

  @Test(arguments: scenes)
  func everyBackgroundReadsItsSizeInItsOwnComponent(scene: Scene) throws {
    let document = Self.document(scene)

    let wire = try RoundedBackgroundWire(document)

    try #require(wire.backgrounds.count == scene.backgroundCount)
    let problems = wire.backgrounds.flatMap(wire.problems(of:))
    #expect(problems.isEmpty, "\(problems.joined(separator: "; "))")
    let isInside = wire.borders.map { $0.isInside(wire.backgrounds[scene.subjectBackground]) }
    switch scene.border {
    case .none: #expect(isInside == [])
    case .afterBackground: #expect(isInside == [true])
    case .afterAPadding: #expect(isInside == [false])
    }
  }

  static let scenes: [Scene] = {
    var all: [Scene] = []
    for container in Container.allCases {
      for content in Content.allCases {
        for frame in Frame.allCases {
          for padding in Padding.allCases {
            for neighbour in Neighbour.allCases {
              for border in Border.allCases {
                all.append(
                  Scene(
                    container: container, content: content, frame: frame, padding: padding,
                    neighbour: neighbour, border: border))
              }
            }
          }
        }
      }
    }
    return SceneSpace.pairwiseAndRandom(
      all, randomCount: randomSceneCount, seed: seed
    ) {
      [
        "\($0.container)", "\($0.content)", "\($0.frame)", "\($0.padding)", "\($0.neighbour)",
        "\($0.border)",
      ]
    }
  }()

  private static func document(_ scene: Scene) -> RemoteDocument {
    let shown = RemoteVariable("shown", default: 0)
    return RemoteDocument(width: documentSide, height: documentSide) {
      switch scene.container {
      case .root: views(scene)
      case .row: RemoteHStack { views(scene) }
      case .column: RemoteVStack { views(scene) }
      case .zStack: RemoteZStack { views(scene) }
      case .ifBranch: RemoteIf(shown == 0) { views(scene) }
      case .scrollView: RemoteScrollView { views(scene) }
      }
    }
  }

  @RemoteViewBuilder private static func views(_ scene: Scene) -> some RemoteView {
    subject(scene)
    if scene.neighbour == .sibling {
      RemoteColor.green
        .frame(width: markSide, height: markSide)
        .background(.blue, in: .roundedRectangle(cornerRadius: cornerRadius))
    }
  }

  @RemoteViewBuilder private static func subject(_ scene: Scene) -> some RemoteView {
    switch scene.content {
    case .color: decorated(RemoteColor.green, scene)
    case .text: decorated(RemoteText("Label"), scene)
    case .row:
      decorated(
        RemoteHStack {
          RemoteColor.green.frame(width: markSide, height: markSide)
          RemoteColor.blue.frame(width: markSide, height: markSide)
        }, scene)
    case .canvas:
      decorated(
        RemoteCanvas { context, size in context.fill(.rect(size.bounds), with: .green) }, scene)
    case .image:
      decorated(
        RemoteImage(png: png, pixelWidth: imagePixelSide, pixelHeight: imagePixelSide), scene)
    }
  }

  @RemoteViewBuilder private static func decorated(
    _ view: some RemoteView, _ scene: Scene
  ) -> some RemoteView {
    switch scene.frame {
    case .none: backed(view, scene)
    case .exact: backed(view.frame(width: frameWidth, height: frameHeight), scene)
    case .infinity: backed(view.frame(maxWidth: .infinity, maxHeight: .infinity), scene)
    }
  }

  @RemoteViewBuilder private static func backed(
    _ view: some RemoteView, _ scene: Scene
  ) -> some RemoteView {
    let shape = RemoteShape.roundedRectangle(cornerRadius: cornerRadius)
    switch scene.padding {
    case .none: bordered(view.background(.red, in: shape), scene)
    case .beforeBackground:
      bordered(view.padding(paddingLength).background(.red, in: shape), scene)
    case .afterBackground:
      // The border, if any, goes between the background and this padding.
      switch scene.border {
      case .none:
        surrounded(view.background(.red, in: shape).padding(paddingLength), scene)
      case .afterBackground:
        surrounded(
          view.background(.red, in: shape).border(.black, width: borderWidth)
            .padding(paddingLength), scene)
      case .afterAPadding:
        surrounded(
          view.background(.red, in: shape).padding(paddingLength)
            .border(.black, width: borderWidth), scene)
      }
    }
  }

  @RemoteViewBuilder private static func bordered(
    _ view: some RemoteView, _ scene: Scene
  ) -> some RemoteView {
    switch scene.border {
    case .none: surrounded(view, scene)
    case .afterBackground: surrounded(view.border(.black, width: borderWidth), scene)
    case .afterAPadding:
      surrounded(view.padding(paddingLength).border(.black, width: borderWidth), scene)
    }
  }

  @RemoteViewBuilder private static func surrounded(
    _ view: some RemoteView, _ scene: Scene
  ) -> some RemoteView {
    if scene.neighbour == .secondBackground {
      view.background(.blue, in: .roundedRectangle(cornerRadius: cornerRadius))
    } else {
      view
    }
  }
}
