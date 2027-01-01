#if RemoteState
  import RcCreation
  import RcWireOperations
  import Testing

  /// A state reads as its first value until its view is written, and as a variable from then on, so
  /// a framed stack does not go by the children the first value shows.
  @Suite struct RemoteFramedStackStateTests {
    private struct Square: RemoteView {
      var body: some RemoteView { RemoteColor.black.frame(width: 20, height: 20) }
    }

    private struct TwoSquaresOnceWritten: RemoteView {
      @RemoteState private var isExpanded: RemoteBool = false

      var body: some RemoteView {
        Square()
        if isExpanded != RemoteBool(false) { Square() }
      }
    }

    private struct TwoSquares: RemoteView {
      var body: some RemoteView {
        Square()
        Square()
      }
    }

    @Test func aRowIsCentredByTheChildrenAViewWithAStateWrites() throws {
      let withState = RemoteHStack(spacing: 4) { TwoSquaresOnceWritten() }.frame(width: 100)
      let withoutState = RemoteHStack(spacing: 4) { TwoSquares() }.frame(width: 100)

      #expect(try boxCount(withState) == boxCount(withoutState))
    }

    @Test func aColumnIsCentredByTheChildrenAViewWithAStateWrites() throws {
      let withState = RemoteVStack(spacing: 4) { TwoSquaresOnceWritten() }.frame(height: 100)
      let withoutState = RemoteVStack(spacing: 4) { TwoSquares() }.frame(height: 100)

      #expect(try boxCount(withState) == boxCount(withoutState))
    }

    private func boxCount(_ view: some RemoteView) throws -> Int {
      let bytes = try RemoteDocument(width: 200, height: 200) { view }.encode()
      return try WireDocument.load(from: bytes).operations.count { $0.opCode == .boxLayout }
    }
  }
#endif
