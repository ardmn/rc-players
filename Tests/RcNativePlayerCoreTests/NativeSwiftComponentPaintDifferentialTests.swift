import Foundation
import Testing

@testable @_spi(LayoutAnimation) import RcNativePlayerCore

/// Over the repository's documents, `paintCommands` repaints a canvas as a full resolution at the
/// shown sizes paints it, and a canvas it leaves out paints the same at both sizes.
@Suite struct NativeSwiftComponentPaintDifferentialTests {
  /// The directories of `.rc` documents, relative to the repository root.
  private static let corpusDirectories = [
    "scripts/rc-catalog-corpus/corpus",
    "Tests/RcNativePlayerCoreTests/Fixtures",
    "Tests/RcNativePlayerCoreTests/Fixtures/size-animation",
    "Tests/RcNativePlayerUIKitTests/Fixtures",
    "rc-player/compose/src/jvmTest/resources/rc-fixtures",
    "third_party/rc-embedded-player/src/test/resources/rc-fixtures",
    "samples/apple-player/Fixtures",
  ]
  /// 721 documents were compared when this was written; far fewer means the corpus or its loading
  /// broke.
  private static let minimumComparedDocuments = 700
  /// Every bound component's laid-out size, and the sizes it is shown at: empty, wider, taller.
  private static let laidOut = NativeSwiftMeasuredSize(width: 48, height: 32)
  private static let shownSizes = [
    NativeSwiftMeasuredSize(width: 0, height: 0),
    NativeSwiftMeasuredSize(width: 61.5, height: laidOut.height),
    NativeSwiftMeasuredSize(width: laidOut.width, height: 97.25),
  ]

  private static var repositoryRoot: URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
  }

  private static func corpus() -> [URL] {
    corpusDirectories.flatMap { directory in
      let url = repositoryRoot.appendingPathComponent(directory)
      let names = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
      return names.filter { $0.hasSuffix(".rc") }.sorted().map { url.appendingPathComponent($0) }
    }
  }

  /// Each drawing node's commands by component id, depth first.
  private static func canvasCommands(
    _ snapshot: NativeSwiftDocumentSnapshot
  ) -> [Int: [[NativeSwiftDrawCommandSnapshot]]] {
    var drawingNodes: [NativeSwiftNodeSnapshot] = []
    var pending = [snapshot.root]
    while let node = pending.popLast() {
      if !node.commands.isEmpty { drawingNodes.append(node) }
      pending.append(contentsOf: node.children.reversed())
    }
    return Dictionary(grouping: drawingNodes, by: \.componentID).mapValues { $0.map(\.commands) }
  }

  /// Why a document is not compared, or the differences found in it.
  private enum Outcome {
    case notApplicable
    /// Re-resolving at the laid-out sizes paints differently, so no single replay can match.
    case notIdempotent
    /// `repaintedCanvases` counts the canvases the paint pass returned over every shown size.
    case compared(differences: [String], repaintedCanvases: Int)
  }

  private static func compare(_ data: Data) -> Outcome {
    guard let session = try? NativeSwiftDocumentSession.open(data: data),
      !session.document.componentValues.isEmpty,
      session.document.nodes.values.contains(where: { !$0.commands.isEmpty })
    else { return .notApplicable }
    let laidOutSizes = Dictionary(
      uniqueKeysWithValues: session.document.sizeBoundComponentIDs.map { ($0, laidOut) })
    guard let laidOutSnapshot = try? session.snapshot(measuredComponents: laidOutSizes) else {
      return .notApplicable
    }
    let laidOutCanvases = canvasCommands(laidOutSnapshot)
    let again = session.detachedCopy()
    again.invalidateResolution()
    guard let againSnapshot = try? again.snapshot(measuredComponents: laidOutSizes),
      canvasCommands(againSnapshot) == laidOutCanvases
    else { return .notIdempotent }

    var differences: [String] = []
    var repainted = 0
    for shown in shownSizes {
      let shownMeasurements = laidOutSizes.mapValues { _ in shown }
      // Swift refuses a non-finite expression result, so a full resolution can fail at a size.
      guard
        let controlSnapshot = try? session.detachedCopy().snapshot(
          measuredComponents: shownMeasurements)
      else { continue }
      let control = canvasCommands(controlSnapshot)
      let paint: [Int: [NativeSwiftDrawCommandSnapshot]]
      do {
        paint = try session.paintCommands(shownComponents: shownMeasurements)
      } catch {
        differences.append("\(error) at \(shown)")
        continue
      }
      repainted += paint.count
      for (componentID, controlCommands) in control {
        if let painted = paint[componentID] {
          if controlCommands.contains(where: { $0 != painted }) {
            differences.append("candidate \(componentID) at \(shown)")
          }
        } else if laidOutCanvases[componentID] != controlCommands {
          differences.append("non-candidate \(componentID) at \(shown)")
        }
      }
    }
    return .compared(differences: differences, repaintedCanvases: repainted)
  }

  @Test func eachCanvasPaintsAsAFullResolutionAtTheShownSizes() throws {
    var compared = 0
    var repainted = 0
    var notIdempotent: [String] = []
    var failures: [String] = []

    for file in Self.corpus() {
      switch Self.compare(try Data(contentsOf: file)) {
      case .notApplicable: continue
      case .notIdempotent: notIdempotent.append(file.lastPathComponent)
      case .compared(let differences, let repaintedCanvases):
        compared += 1
        repainted += repaintedCanvases
        failures += differences.map { "\(file.lastPathComponent): \($0)" }
      }
    }

    #expect(
      compared >= Self.minimumComparedDocuments,
      "\(compared) compared, not idempotent: \(notIdempotent)")
    #expect(repainted > 0)
    #expect(failures.isEmpty, "\(failures.count): \(failures.prefix(20))")
  }
}
