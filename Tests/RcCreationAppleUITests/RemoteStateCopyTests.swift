#if RemoteState
  import RcCreation
  import RcWireOperations
  import Testing

  /// A numeric binding reads its source at the tap, then keeps the copy when the source changes.
  @Suite struct RemoteStateCopyTests {
    /// Add, Copy, Add shows "Source 2 1.0" and "Copy 1 0.5", as AndroidX 4cd983e9 `CoreDocument`
    /// plays the same document; each copy action names an expression, never the source's storage.
    @Test func copyReadsTheCurrentStateOnce() throws {
      let document = RemoteDocument.stateTestScreen { CopyNumbers() }
      // AndroidX 4cd983e9 CoreDocument.java:683-712 resolves only expression IDs for these actions.
      let operations = try WireDocument.load(from: document.encode()).operations
      let floats = Set(
        operations.compactMap { operation -> Int32? in
          if case .floatExpression(let expression) = operation { expression.id } else { nil }
        })
      let integers = Set(
        operations.compactMap { operation -> Int32? in
          if case .integerExpression(let expression) = operation { expression.id } else { nil }
        })
      for operation in operations {
        switch operation {
        case .valueFloatExpressionChangeActionOperation(let action):
          #expect(floats.contains(action.valueExpressionId))
        case .valueIntegerExpressionChangeActionOperation(let action):
          #expect(integers.contains(Int32(truncatingIfNeeded: action.valueExpressionId)))
        default: break
        }
      }

      let probe = try ControlSessionProbe(document)
      try probe.tap("Add")
      try probe.tap("Copy")
      try probe.tap("Add")

      #expect(try probe.texts() == ["Add", "Copy", "Source 2 1.0", "Copy 1 0.5"])
    }
  }

  private struct CopyNumbers: RemoteView {
    @RemoteState private var count = 0
    @RemoteState private var level = RemoteFloat(0.0)
    @RemoteState private var savedCount = 0
    @RemoteState private var savedLevel = RemoteFloat(0.0)

    var body: some RemoteView {
      RemoteVStack(spacing: 0) {
        RemoteButton("Add", action: $count.set(to: count + 1), $level.set(to: level + 0.5))
        RemoteButton("Copy", action: $savedCount.set(to: count), $savedLevel.set(to: level))
        RemoteText("Source \(count) \(level, decimals: 1)")
        RemoteText("Copy \(savedCount) \(savedLevel, decimals: 1)")
      }
    }
  }
#endif
