import Foundation
import Testing

@testable import RcNativePlayerCore

/// A component's link to its parent does not keep the parent alive, so every component of a decoded
/// document has to be held by the one it links to, up to the root the document holds.
@Suite struct NativeSwiftComponentParentTests {
  /// The bundled documents: played ones, and ones whose components have no root of their own, so
  /// the decoder makes it before, between or after them.
  private static let documents: [String] = {
    let bundled = try? FileManager.default.contentsOfDirectory(
      atPath: NativeTestFixtures.url("").path)
    return (bundled ?? []).filter { $0.hasSuffix(".rc") }.sorted()
  }()

  @Test func theDocumentsAreBundled() {
    #expect(Self.documents.contains("rootless-canvas-2-boxes.rc"))
    #expect(Self.documents.contains("rooted-box-and-input.rc"))
    #expect(Self.documents.contains("demo-tile.rc"))
  }

  @Test(arguments: documents)
  func everyComponentIsHeldByItsParent(name: String) throws {
    let document = try NativeSwiftDocumentDecoder.decode(
      NativeTestFixtures.data(name), toleratingRootlessData: true)

    var held: Set<ObjectIdentifier> = [ObjectIdentifier(document.root)]
    var unvisited = [document.root]
    while let component = unvisited.popLast() {
      for child in component.children {
        #expect(child.parent === component, "component \(child.componentID)")
        held.insert(ObjectIdentifier(child))
        unvisited.append(child)
      }
    }

    #expect(document.root.parent == nil)
    let loose = document.nodes.values.filter { !held.contains(ObjectIdentifier($0)) }
    #expect(loose.map(\.componentID).isEmpty)
  }
}
