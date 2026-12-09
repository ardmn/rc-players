import Foundation
import Testing

@testable import RcNativePlayerCore

/// `usesComponentGeometry` marks only a draw read from its own component's size; any other size is
/// drawn as given, as AndroidX does (CanvasLayout.java:214-229@eea249910d72).
@Suite struct NativeSwiftComponentGeometryFlagTests {
  /// The component that draws, the one whose width it reads, and the value holding that width.
  private static let drawingID = 16
  private static let measuredID = 5
  private static let measuredWidthID = 90

  /// Whether the rect drawn by `drawingID` in the document `layout` builds is flagged.
  private static func flagsTheDraw(_ layout: (Writer) -> Void) throws -> Bool {
    let session = try ResolutionTestDocument.session { document in
      document.root(layout)
    }
    let snapshot = try session.snapshot()
    let drawing = try #require(snapshot.root.node(withComponentID: drawingID))
    return try #require(drawing.commands.first).usesComponentGeometry
  }

  @Test func aCanvasDrawingItsOwnWidthIsFlagged() throws {
    let flagged = try Self.flagsTheDraw { root in
      root.componentWidth(of: Self.drawingID, into: Self.measuredWidthID)
      root.canvas(componentID: Self.drawingID) { $0.drawRect(widthFrom: Self.measuredWidthID) }
    }

    #expect(flagged)
  }

  @Test func aCanvasDrawingASiblingsWidthIsNotFlagged() throws {
    let flagged = try Self.flagsTheDraw { root in
      root.componentWidth(of: Self.measuredID, into: Self.measuredWidthID)
      root.box(componentID: Self.measuredID)
      root.canvas(componentID: Self.drawingID) { $0.drawRect(widthFrom: Self.measuredWidthID) }
    }

    #expect(!flagged)
  }

  @Test func aCanvasDrawingAnEnclosingBoxsWidthIsNotFlagged() throws {
    let flagged = try Self.flagsTheDraw { root in
      root.componentWidth(of: Self.measuredID, into: Self.measuredWidthID)
      root.box(componentID: Self.measuredID) { box in
        box.canvas(componentID: Self.drawingID) { $0.drawRect(widthFrom: Self.measuredWidthID) }
      }
    }

    #expect(!flagged)
  }

  @Test func aContentDrawingItsChildsWidthIsNotFlagged() throws {
    let flagged = try Self.flagsTheDraw { root in
      root.componentWidth(of: Self.measuredID, into: Self.measuredWidthID)
      root.content(componentID: Self.drawingID) { content in
        content.drawRect(widthFrom: Self.measuredWidthID)
        content.box(componentID: Self.measuredID)
      }
    }

    #expect(!flagged)
  }
}
