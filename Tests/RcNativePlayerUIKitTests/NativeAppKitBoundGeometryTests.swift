#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerCore
  import Testing

  @testable import RcNativePlayerUIKit

  /// A document that binds a component's measured size is resolved twice on AppKit: once before
  /// layout, then refined against the laid-out geometry. The refinement has to resolve the frame it
  /// is refining, at that frame's instant and wall clock, not whatever the process clock says.
  @MainActor @Suite struct NativeAppKitBoundGeometryTests {
    /// Animated, and binds its canvas's `componentWidth` / `componentHeight`.
    private static let animatedBoundDocument = "IndeterminateCircularProgress-400x400.rc"

    /// The indicator animates off `CONTINUOUS_SEC`, which a supplied wall clock owns, so a frozen
    /// `.capture` clock draws every instant alike. Each frame's wall clock is the capture instant
    /// advanced by the frame's own time, as a live host's would be.
    private func render(_ name: String, at timeSeconds: TimeInterval) throws -> Data {
      let wallClock = NativeSwiftWallClock(
        epochMillis: NativeSwiftWallClock.capture.epochMillis + Int64(timeSeconds * 1000))
      return try NativeAppKitWindowController.renderFrame(
        data: NativeTestFixtures.data(name), timeSeconds: timeSeconds, wallClock: wallClock,
        executionLimits: .init()
      ).png
    }

    @Test func aRefinedFrameIsTheRequestedInstant() throws {
      let first = try render(Self.animatedBoundDocument, at: 0.35)
      let again = try render(Self.animatedBoundDocument, at: 0.35)
      let start = try render(Self.animatedBoundDocument, at: 0)
      // The same instant and capture clock render the same pixels however long the process has run.
      #expect(first == again)
      // And the refinement kept the requested instant rather than falling back to the process's
      // own elapsed time, which is close to zero for both captures.
      #expect(first != start)
    }

    @Test func aStaticBoundDocumentRendersDeterministically() throws {
      let first = try render("TitleCardRemote-640x480.rc", at: 0)
      let again = try render("TitleCardRemote-640x480.rc", at: 0)
      #expect(first == again)
    }

    private let oversizedClipFixture = "RoundedClipOversized-80x44.rc"
    private let normalViewport = CGSize(width: 80, height: 44)
    private let shortViewportHeight: CGFloat = 20

    @Test func oversizedRoundedClipMatchesThePillSilhouette() throws {
      let png = try NativeAppKitWindowController.renderPNG(
        data: NativeTestFixtures.data(oversizedClipFixture),
        pixelWidth: Int(normalViewport.width), pixelHeight: Int(normalViewport.height), density: 1)
      let image = try #require(NSBitmapImageRep(data: png))
      let redThreshold: CGFloat = 0.75
      let otherChannelLimit: CGFloat = 0.37
      var redPixels = 0
      for y in 0..<image.pixelsHigh {
        for x in 0..<image.pixelsWide {
          let color = try #require(image.colorAt(x: x, y: y))
          if color.redComponent > redThreshold && color.greenComponent < otherChannelLimit
            && color.blueComponent < otherChannelLimit && color.alphaComponent > 0.5
          {
            redPixels += 1
          }
        }
      }
      // SwiftUI's circular rectangle and AndroidX both paint about 3,100 red pixels.
      #expect((3_075...3_135).contains(redPixels))
    }

    @Test func roundedClipTracksTheSameViewThroughViewportResizes() throws {
      let view = try NativeAppKitWindowController.makeView(
        data: NativeTestFixtures.data(oversizedClipFixture))
      view.frame.size = normalViewport
      view.layoutSubtreeIfNeeded()
      let clipped = try #require(roundedClipView(in: view))
      let layer = try #require(clipped.layer)
      #expect(layer.cornerRadius == normalViewport.height / 2)

      view.frame.size.height = shortViewportHeight
      view.layoutSubtreeIfNeeded()
      #expect(roundedClipView(in: view) === clipped)
      #expect(layer.cornerRadius == shortViewportHeight / 2)

      view.frame.size = normalViewport
      view.layoutSubtreeIfNeeded()
      #expect(layer.cornerRadius == normalViewport.height / 2)
    }

    private func roundedClipView(in view: NSView) -> NSView? {
      if view.layer?.masksToBounds == true { return view }
      for child in view.subviews {
        if let clipped = roundedClipView(in: child) { return clipped }
      }
      return nil
    }

    /// Layouts each test here drives: more than any of its documents needs to settle.
    private static let layoutCount = 12

    /// A measurement that comes back after another while the document's values still change is no
    /// cycle: the layouts refine until the values settle, as AndroidX repaints until nothing changes.
    @Test func anEarlierMeasurementComingBackKeepsRefiningUntilTheValuesSettle() throws {
      let widthsBeforeSettling = BoundGeometryDocument.widthsRepeatingBeforeTheySettle
      let host = try LaidOutPlayer(
        BoundGeometryDocument.data(widthsBeforeSettling: widthsBeforeSettling))

      let widths = try host.boxWidths(afterLayouts: Self.layoutCount)

      #expect(widths.last == widthsBeforeSettling.last.map { CGFloat($0) })
      #expect(host.errors.isEmpty)
    }

    /// A coordinate magnitude limit the never-settling box reaches within a few layouts.
    private static let magnitudeLimit: Double = 300

    /// A pass the policy refuses is not installed: the last good frame stays through later
    /// layouts, and the error is reported once.
    @Test func aRefusedPassKeepsTheLastGoodFrameThroughLaterLayouts() throws {
      let host = try LaidOutPlayer(
        BoundGeometryDocument.data(.growthWithoutLimit),
        executionLimits: RemoteComposeNativeExecutionLimits().copy(
          maximumCoordinateMagnitude: Self.magnitudeLimit))
      let layoutsPastTheLimit =
        Int(Self.magnitudeLimit / Double(BoundGeometryDocument.step)) + Self.layoutCount

      let widths = try host.boxWidths(afterLayouts: layoutsPastTheLimit)

      #expect(host.errors.count == 1)
      #expect(
        host.errors.first?.contains("the magnitude limit is \(Self.magnitudeLimit)") == true)
      let lastGoodWidth = try #require(widths.last)
      #expect(lastGoodWidth <= CGFloat(Self.magnitudeLimit))
      #expect(widths.suffix(Self.layoutCount).allSatisfy { $0 == lastGoodWidth })
    }

    /// How a host changes the size AppKit lays the player out at.
    enum SizeChange: CaseIterable {
      case frame, bounds

      func apply(width: CGFloat, to player: NSView) {
        switch self {
        case .frame: player.setFrameSize(NSSize(width: width, height: player.frame.height))
        case .bounds: player.setBoundsSize(NSSize(width: width, height: player.bounds.height))
        }
      }
    }

    /// A limit between twice the document's width and twice `refusedPlayerWidth`.
    private static let playerWidthMagnitudeLimit: Double = 500
    /// A player width whose box, at twice it, is past `playerWidthMagnitudeLimit`.
    private static let refusedPlayerWidth: CGFloat = 300
    /// A player width whose box, at twice it, is within `playerWidthMagnitudeLimit`.
    private static let shrunkPlayerWidth: CGFloat = 100

    /// A refused pass stays refused only for the size it was refused at: shrinking the player,
    /// by frame or by bounds (AppKit lays out by bounds), refines again, as AndroidX re-measures on
    /// any size change (CoreDocument.java:2415-2418 @eea249910d72).
    @Test(arguments: SizeChange.allCases)
    func aSizeChangeAfterARefusedPassRefinesAgain(change: SizeChange) throws {
      let geometry = BoundGeometryDocument.Geometry.twiceThePlayerWidth
      let host = try LaidOutPlayer(
        BoundGeometryDocument.data(geometry),
        executionLimits: RemoteComposeNativeExecutionLimits().copy(
          maximumCoordinateMagnitude: Self.playerWidthMagnitudeLimit))
      _ = try host.boxWidths(afterLayouts: Self.layoutCount)
      SizeChange.frame.apply(width: Self.refusedPlayerWidth, to: host.player)
      _ = try host.boxWidths(afterLayouts: Self.layoutCount)

      change.apply(width: Self.shrunkPlayerWidth, to: host.player)
      let widths = try host.boxWidths(afterLayouts: Self.layoutCount)

      #expect(host.errors.count == 1)
      #expect(widths.last == geometry.nextWidth(measuring: Self.shrunkPlayerWidth))
    }

    /// How much a live resize widens the player per step; any width past `refusedPlayerWidth`
    /// refuses.
    private static let liveResizeStep: CGFloat = 10
    /// The steps of a live resize: each refuses the pass except the `shrunkPlayerWidth` one.
    private static let liveResizeWidths: [CGFloat] = [
      refusedPlayerWidth, refusedPlayerWidth + liveResizeStep, shrunkPlayerWidth,
      refusedPlayerWidth + 2 * liveResizeStep,
    ]

    /// Each refused step of a live resize keeps the last good frame and an accepted step refines,
    /// but the document reports a refused pass once, not once per step.
    @Test func aRefusalAtEveryStepOfALiveResizeIsReportedOnce() throws {
      let geometry = BoundGeometryDocument.Geometry.twiceThePlayerWidth
      let host = try LaidOutPlayer(
        BoundGeometryDocument.data(geometry),
        executionLimits: RemoteComposeNativeExecutionLimits().copy(
          maximumCoordinateMagnitude: Self.playerWidthMagnitudeLimit))
      let firstWidth = try #require(try host.boxWidths(afterLayouts: Self.layoutCount).last)

      let widthsAfterEachStep = try Self.liveResizeWidths.map { playerWidth in
        SizeChange.frame.apply(width: playerWidth, to: host.player)
        return try #require(try host.boxWidths(afterLayouts: Self.layoutCount).last)
      }

      #expect(host.errors.count == 1)
      let shrunkWidth = geometry.nextWidth(measuring: Self.shrunkPlayerWidth)
      #expect(widthsAfterEachStep == [firstWidth, firstWidth, shrunkWidth, shrunkWidth])
    }

    /// Each document reports its own first refused pass: one player's report does not silence
    /// the next document's.
    @Test func eachNewDocumentReportsItsFirstRefusedPass() throws {
      let players = try (1...2).map { _ in
        try LaidOutPlayer(
          BoundGeometryDocument.data(.twiceThePlayerWidth),
          executionLimits: RemoteComposeNativeExecutionLimits().copy(
            maximumCoordinateMagnitude: Self.playerWidthMagnitudeLimit))
      }

      for host in players {
        SizeChange.frame.apply(width: Self.refusedPlayerWidth, to: host.player)
        _ = try host.boxWidths(afterLayouts: Self.layoutCount)
      }

      #expect(players.map(\.errors.count) == [1, 1])
    }
  }

  /// A player laid out by hand, without a window.
  @MainActor final class LaidOutPlayer {
    let player: NSView
    private let log = ErrorLog()
    /// The errors the player reported, in order.
    var errors: [String] { log.errors }

    init(_ data: Data, executionLimits: RemoteComposeNativeExecutionLimits = .init()) throws {
      let log = log
      player = try NativeAppKitWindowController.makeView(
        data: data, executionLimits: executionLimits, onError: { log.errors.append($0) })
    }

    func boxWidth() throws -> CGFloat {
      try #require(player.componentView(withID: BoundGeometryDocument.boxID)).frame.width
    }

    /// The box's width after each of `count` layouts.
    func boxWidths(afterLayouts count: Int) throws -> [CGFloat] {
      try (0..<count).map { _ in
        player.needsLayout = true
        player.layoutSubtreeIfNeeded()
        return try boxWidth()
      }
    }
  }
#endif
