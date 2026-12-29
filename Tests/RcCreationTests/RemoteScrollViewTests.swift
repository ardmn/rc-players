import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import RcWireOperations
import Testing

@testable import RcCreation

/// `RemoteScrollView` writes AndroidX's scroll modifier, read back through the native player.
@Suite struct RemoteScrollViewTests {
  private func flatten(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
    [node] + node.children.flatMap(flatten)
  }

  private func scrolled(_ document: RemoteDocument) throws -> NativeSwiftNodeSnapshot {
    let session = try NativeSwiftDocumentSession.open(data: document.encodedData())
    return try #require(flatten(session.snapshot().root).first { $0.scrollDirection != nil })
  }

  private func rows() -> some RemoteView {
    RemoteForEach(1...20) { index in RemoteText("Row \(index)").padding(12) }
  }

  @Test func aVerticalScrollViewIsAScrolledColumn() throws {
    let document = RemoteDocument(width: 200, height: 200) {
      RemoteScrollView { rows() }
    }
    let node = try scrolled(document)
    #expect(node.scrollDirection == .vertical)
    #expect(node.scrollOffset == 0)
    // A column, whose content holds the rows.
    #expect(node.kind == .column)
    #expect(node.children.first?.children.count == 20)
  }

  @Test func aHorizontalScrollViewStartsAtItsOffsetInPixels() throws {
    let document = RemoteDocument(width: 200, height: 100, displayScale: 2) {
      RemoteScrollView(.horizontal, initialOffset: 50) { rows() }
    }
    let node = try scrolled(document)
    #expect(node.scrollDirection == .horizontal)
    #expect(node.scrollOffset == 100)
    // The touch expression starts there too, for a player that applies it before a touch.
    let operations = try WireDocument.load(from: document.encode()).operations
    let touch = operations.compactMap { operation -> TouchExpression? in
      if case .touchExpression(let touch) = operation { touch } else { nil }
    }
    #expect(touch.map(\.value) == [100])
  }

  /// The modifier's shape, as AndroidX's writer has it: a clip, the scroll, and the position as a
  /// touch expression that is the scroll container's only child, decelerating after a fling.
  @Test func theScrollModifierIsAndroidXs() throws {
    let document = RemoteDocument(width: 200, height: 200) {
      RemoteScrollView { rows() }
    }
    let operations = try WireDocument.load(from: document.encode()).operations
    let scroll = try #require(
      operations.firstIndex {
        if case .scrollModifierOperation = $0 { true } else { false }
      })
    guard case .clipRectModifierOperation = operations[scroll - 1],
      case .scrollModifierOperation(let modifier) = operations[scroll],
      case .touchExpression(let touch) = operations[scroll + 1],
      case .containerEnd = operations[scroll + 2]
    else {
      Issue.record(
        "unexpected operations around the scroll: \(operations[scroll - 1...scroll + 2])")
      return
    }
    #expect(modifier.direction == 0)
    #expect(RemoteWriter.reference(touch.id).bitPattern == modifier.position.bitPattern)
    #expect(touch.max.bitPattern == modifier.max.bitPattern)
    #expect(
      touch.expression.map(\.bitPattern) == [
        RemoteWriter.reference(RemoteContextIds.idTouchPosY).bitPattern, Float(-1).bitPattern,
        FloatExpressionOperator.mul.bitPattern,
      ])
    #expect(touch.stopMode == RemoteWriter.TouchStopMode.gently)
  }

  @Test func aNegativeOffsetIsRefused() {
    let document = RemoteDocument(width: 200, height: 200) {
      RemoteScrollView(initialOffset: -1) { rows() }
    }
    #expect(throws: RemoteEncodingError.invalidScrollOffset(-1)) { try document.encode() }
  }

  /// A position reads the scroll's offset, in points, as the player moves it.
  @Test func aPositionReadsTheOffsetInPoints() throws {
    let position = RemoteScrollPosition()
    let document = RemoteDocument(width: 200, height: 200, displayScale: 2) {
      RemoteVStack {
        RemoteText("\(position.offset, decimals: 0)")
        RemoteScrollView(position: position) { rows() }
      }
    }
    let session = try NativeSwiftDocumentSession.open(data: document.encodedData())
    func shown() throws -> [String] {
      try flatten(session.snapshot().root).compactMap(\.text?.value)
    }
    #expect(try shown().first == "0")
    let node = try #require(flatten(session.snapshot().root).first { $0.scrollDirection != nil })
    let id = try #require(node.scrollPositionID)
    // The player writes pixels; the document reads points.
    #expect(session.setFloat(240, forID: id))
    #expect(try shown().first == "120")
  }

  @Test func aPositionReadsTheScrollsLengthsInPoints() throws {
    let position = RemoteScrollPosition()
    let document = RemoteDocument(width: 200, height: 100, displayScale: 2) {
      RemoteVStack {
        RemoteText("\(position.maximumOffset, decimals: 0)")
        RemoteText("\(position.contentLength, decimals: 0)")
        RemoteScrollView(position: position) { rows() }
      }
    }
    let scroll = try OpenedScroll(document)
    let layout = scroll.layout(hostDimension: 200, contentDimension: 1400)

    let root = try scroll.session.snapshot(measuredComponents: layout).root

    #expect(flatten(root).compactMap(\.text?.value).prefix(2) == ["600", "700"])
  }

  /// Paging snaps to even notches over the content's length, one per page, as AndroidX's
  /// `RemoteScrollState(notches:)` writes them.
  @Test func pagingSnapsToEvenNotches() throws {
    let position = RemoteScrollPosition()
    let document = RemoteDocument(width: 200, height: 100) {
      RemoteScrollView(.horizontal, position: position, pageCount: 4) { rows() }
      RemoteText("\(position.contentLength, decimals: 0)")
    }
    let operations = try WireDocument.load(from: document.encode()).operations
    let modifier = try #require(
      operations.compactMap { operation -> ScrollModifierOperation? in
        if case .scrollModifierOperation(let modifier) = operation { modifier } else { nil }
      }.first)
    let touch = try #require(
      operations.compactMap { operation -> TouchExpression? in
        if case .touchExpression(let touch) = operation { touch } else { nil }
      }.first)
    #expect(touch.stopMode == RemoteWriter.TouchStopMode.notchesEven)
    #expect(
      touch.stopSpec.map(\.bitPattern) == [Float(4).bitPattern, modifier.notchMax.bitPattern])
    #expect(modifier.direction == 1)
  }

  /// A host's write of the maximum is what readers see after later layouts, as an AndroidX
  /// override outlives `updateFloat`.
  @Test func aHostWriteOfTheMaximumWinsOverLayout() throws {
    let reader = try OpenedScroll(scrollWithMaximumReadout())
    let content: Float = 700
    let viewport: Float = 100
    let shorterViewport: Float = 50
    // Any value no layout of this content would produce.
    let hostMaximum: Float = 123

    #expect(
      try reader.maximum(after: reader.layout(hostDimension: viewport, contentDimension: content))
        == content - viewport)
    #expect(reader.session.setFloat(hostMaximum, forID: try #require(reader.node.scrollMaxID)))
    // A shorter viewport changes only the maximum, which the host's write now owns.
    let shorterLayout = reader.scroll(hostDimension: shorterViewport, contentDimension: content)
    #expect(!reader.session.publishScrollLayout([reader.node.componentID: shorterLayout]))
    #expect(
      try reader.maximum(
        after: reader.layout(hostDimension: shorterViewport, contentDimension: content))
        == hostMaximum)
  }

  /// AndroidX's layout loads every scroll's extents, so a host's measurement of a scroll nothing
  /// reads is still loaded.
  @Test func aMeasurementOfAnUnreadScrollIsStillLoaded() throws {
    let pager = try OpenedScroll(unreadPager())
    // Four pages of the viewport's width.
    let viewport: Float = 200
    let content = 4 * viewport

    #expect(
      try pager.maximum(after: pager.layout(hostDimension: viewport, contentDimension: content))
        == content - viewport)
  }

  /// A host measures a scroll only for what reads its layout's extents, such as a readout. A plain
  /// scroll or a pager nothing reads costs no measurement.
  @Test func onlyAScrollWhoseExtentsAreReadIsMeasured() throws {
    #expect(try !OpenedScroll(plainScroll()).isMeasured)
    #expect(try !OpenedScroll(unreadPager()).isMeasured)
    #expect(try OpenedScroll(scrollWithMaximumReadout()).isMeasured)
    #expect(try OpenedScroll(scrollWhoseTapCopiesTheMaximum()).isMeasured)
  }

  /// Layouts published from other tasks while frames resolve: every frame reads a maximum some
  /// layout published (the session's lock serialises both), and the next frame after a publish
  /// reads that publish, not a cached frame.
  @Test func framesReadOnlyPublishedMaximumsWhileLayoutsArrive() async throws {
    let reader = try OpenedScroll(scrollWithMaximumReadout())
    let viewport: Float = 100
    // Enough concurrent publishes to interleave with frames on every run.
    let publishCount = 64
    let overflows = (1...publishCount).map(Float.init)
    let published = Set(overflows).union([0])
    let maximumsSeen: [Float?] = try await withThrowingTaskGroup(of: Float??.self) { group in
      for overflow in overflows {
        group.addTask {
          reader.session.publishScrollLayout(
            [
              reader.node.componentID: reader.scroll(
                hostDimension: viewport, contentDimension: viewport + overflow)
            ])
          return nil
        }
        group.addTask { try reader.maximum() }
      }
      // A publishing task returns nil; a frame returns the maximum it read.
      return try await group.compactMap { $0 }.reduce(into: []) { $0.append($1) }
    }
    #expect(maximumsSeen.count == overflows.count)
    #expect(maximumsSeen.allSatisfy { $0.map(published.contains) ?? false })
    let finalContent: Float = 300
    reader.session.publishScrollLayout(
      [
        reader.node.componentID: reader.scroll(
          hostDimension: viewport, contentDimension: finalContent)
      ])
    #expect(try reader.maximum() == finalContent - viewport)
  }

  @Test func aPositionBelongsToOneScrollView() {
    let position = RemoteScrollPosition()
    let document = RemoteDocument(width: 200, height: 200) {
      RemoteScrollView(position: position) { rows() }
      RemoteScrollView(position: position) { rows() }
    }
    #expect(throws: RemoteEncodingError.scrollPositionReused) { try document.encode() }
  }

  @Test func aPageCountBelowOneIsRefused() {
    let document = RemoteDocument(width: 200, height: 200) {
      RemoteScrollView(pageCount: 0) { rows() }
    }
    #expect(throws: RemoteEncodingError.invalidPageCount(0)) { try document.encode() }
  }

  /// A deep document encodes from a thread with a small stack: the writer runs on its own large
  /// one, as a 512 KiB secondary thread on Apple platforms would otherwise overflow.
  @Test func aDeepDocumentEncodesFromASmallStack() throws {
    var view = AnyRemoteView(RemoteText("leaf"))
    for _ in 0..<80 {
      let inner = view
      view = AnyRemoteView(RemoteVStack { inner }.padding(1))
    }
    let document = RemoteDocument(width: 200, height: 200) { view }
    final class Result: @unchecked Sendable { var bytes = 0 }
    let result = Result()
    let done = DispatchSemaphore(value: 0)
    let thread = Thread {
      result.bytes = (try? document.encode().count) ?? -1
      done.signal()
    }
    thread.stackSize = 192 << 10
    thread.start()
    done.wait()
    #expect(result.bytes > 0)
  }

  // MARK: - Scroll documents and their session

  private func plainScroll() -> RemoteDocument {
    RemoteDocument(width: 200, height: 100) { RemoteScrollView { rows() } }
  }

  /// Pages nothing reads: the pager's touch expression names the content length, but only to snap.
  private func unreadPager() -> RemoteDocument {
    RemoteDocument(width: 200, height: 100) {
      RemoteScrollView(.horizontal, pageCount: 4) { rows() }
    }
  }

  private func scrollWithMaximumReadout() -> RemoteDocument {
    let position = RemoteScrollPosition()
    return RemoteDocument(width: 200, height: 100) {
      RemoteVStack {
        RemoteText("\(position.maximumOffset, decimals: 0)")
        RemoteScrollView(position: position) { rows() }
      }
    }
  }

  /// A tap action reads the maximum when it runs.
  private func scrollWhoseTapCopiesTheMaximum() -> RemoteDocument {
    let jumpedTo = RemoteVariable("jumpedTo", default: 0.0)
    let position = RemoteScrollPosition()
    return RemoteDocument(width: 200, height: 100) {
      RemoteScrollView(position: position) { rows() }
        .onTapGesture(.set(jumpedTo, to: position.maximumOffset))
    }
  }

  /// A document's session and its first scroll, with what a host's layout would hand it.
  private struct OpenedScroll: Sendable {
    let session: NativeSwiftDocumentSession
    let node: NativeSwiftNodeSnapshot
    private let opened: NativeSwiftDocumentSnapshot

    init(_ document: RemoteDocument) throws {
      session = try NativeSwiftDocumentSession.open(data: document.encodedData())
      opened = try session.snapshot()
      node = try #require(Self.firstScroll(in: opened.root))
    }

    /// Whether the host is asked to measure the scroll.
    var isMeasured: Bool {
      get throws { try session.snapshot().boundComponents.contains(node.componentID) }
    }

    func scroll(hostDimension: Float, contentDimension: Float) -> NativeSwiftScrollMeasurement {
      NativeSwiftScrollMeasurement(
        hostDimension: hostDimension, contentDimension: contentDimension, maxScrollPosition: nil)
    }

    /// A host's layout that measured this scroll, filling the document, and nothing else.
    func layout(hostDimension: Float, contentDimension: Float) -> [Int: NativeSwiftMeasuredSize] {
      [
        node.componentID: NativeSwiftMeasuredSize(
          width: Float(opened.width), height: Float(opened.height),
          scroll: scroll(hostDimension: hostDimension, contentDimension: contentDimension))
      ]
    }

    /// The scroll's maximum in the frame resolved with `layout`.
    func maximum(after layout: [Int: NativeSwiftMeasuredSize] = [:]) throws -> Float? {
      Self.firstScroll(in: try session.snapshot(measuredComponents: layout).root)?.scrollMaximum
    }

    private static func firstScroll(in node: NativeSwiftNodeSnapshot) -> NativeSwiftNodeSnapshot? {
      node.scrollDirection != nil ? node : node.children.lazy.compactMap(firstScroll).first
    }
  }
}
