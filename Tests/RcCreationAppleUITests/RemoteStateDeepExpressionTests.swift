#if RemoteState
  import Foundation
  @testable import RcCreation
  import RcCreationAppleUI
  import Testing

  /// A state's initial value folds a sum of any depth without recursion, as the player computes the
  /// same sum written directly.
  @Suite struct RemoteStateDeepExpressionTests {
    /// A sum of host variables folds to what the player computes for the same sum written
    /// directly: 100 terms each defaulting to 1 show "100" both ways.
    @Test func sumFoldsAsThePlayerComputesIt() throws {
      let sum = Self.sum(ofOnes: 100)

      let computed = try ControlSessionProbe(
        RemoteDocument.stateTestScreen { RemoteText("\(sum)") }
      ).texts()
      let folded = try ControlSessionProbe(
        RemoteDocument.stateTestScreen { SeededCount(sum) }
      ).texts()

      #expect(computed == ["100"])
      #expect(folded == computed)
    }

    /// A sum too deep for a recursive fold to survive on a small stack still folds to its
    /// arithmetic sum, because the folds keep no recursion (the writer still hashes trees recursively).
    @Test func deepSumFoldsToItsArithmeticSum() throws {
      let termCount = Self.termCountBeyondRecursiveEquality

      let folded = try Self.onThread(stackBytes: Self.largeStackBytes) {
        let sum = Self.sum(ofOnes: termCount)
        return try Self.onThread(stackBytes: Self.smallStackBytes) {
          try ControlSessionProbe(RemoteDocument.stateTestScreen { SeededCount(sum) }).texts()
        }
      }

      #expect(folded == ["\(termCount)"])
    }

    /// The folds that compare two trees (`a != a` is false) keep no recursion either: two equal
    /// deep sums are one value, so a condition on their `!=` shows its else branch.
    @Test func comparingTwoEqualDeepSumsDoesNotRecurse() throws {
      let termCount = Self.termCountBeyondRecursiveEquality

      let shown = try Self.onThread(stackBytes: Self.largeStackBytes) {
        let left = Self.sum(ofOnes: termCount)
        let right = Self.sum(ofOnes: termCount)
        return try Self.onThread(stackBytes: Self.smallStackBytes) {
          let unequal = left != right
          return try ControlSessionProbe(
            RemoteDocument.stateTestScreen {
              RemoteIf(unequal) {
                RemoteText("unequal")
              } else: {
                RemoteText("equal")
              }
            }
          ).texts()
        }
      }

      #expect(shown == ["equal"])
    }

    /// A select of two equal deep texts folds without recursing: a recursive `==` of two deep
    /// trees overflows the small stack the select runs on.
    @Test func selectOfTwoEqualDeepTextsFoldsToTheText() throws {
      let isFolded = try Self.onThread(stackBytes: Self.largeStackBytes) {
        let ifTrue = Self.deepNumberText()
        let ifFalse = Self.deepNumberText()
        // Both deep branches live on this large stack until the small one returns only a Bool.
        return try withExtendedLifetime((ifTrue, ifFalse)) {
          try Self.onThread(stackBytes: Self.smallStackBytes) {
            let flag = RemoteBool(RemoteVariable("flag", default: true))
            if case .select = flag.select(ifTrue: ifTrue, ifFalse: ifFalse).node { return false }
            return true
          }
        }
      }

      #expect(isFolded)
    }

    /// A text of a sum of `termCountBeyondRecursiveEquality` reads of one host variable.
    private static func deepNumberText() -> RemoteString {
      RemoteString(RemoteFloat(sum(ofOnes: termCountBeyondRecursiveEquality)))
    }

    /// Runs `body` on a new thread with the given stack and returns its result. A tree is built
    /// and released on a large stack, as releasing a node recurses through its children.
    private static func onThread<Output: Sendable>(
      stackBytes: Int, _ body: @escaping @Sendable () throws -> Output
    ) throws -> Output {
      let work = StackWork<Output>(body: body)
      let done = DispatchSemaphore(value: 0)
      let thread = Thread {
        if let run = work.body {
          work.result = Result { try run() }
        }
        done.signal()
      }
      thread.stackSize = stackBytes
      thread.start()
      done.wait()
      // The box still holds `body`, so nothing the closure captured is freed on the small stack;
      // it is released here, on the caller's large stack.
      work.body = nil
      return try #require(work.result).get()
    }

    /// The closure a thread runs and its result. The semaphore in `onThread` orders every access:
    /// the thread touches it before `signal()`, the caller after `wait()`.
    private final class StackWork<Output>: @unchecked Sendable {
      var body: (@Sendable () throws -> Output)?
      var result: Result<Output, any Error>?

      init(body: @escaping @Sendable () throws -> Output) {
        self.body = body
      }
    }

    private static let bytesPerKibibyte = 1_024
    private static let bytesPerMebibyte = 1_024 * bytesPerKibibyte
    /// Holds the deep trees while they are built and released: 64 MiB.
    private static let largeStackBytes = 64 * bytesPerMebibyte
    /// The stack the compared or folded sums run on: 512 KiB, where a recursive `==` of the nodes
    /// overflows at about 650 terms in Debug (measured with `sum == sum`).
    private static let smallStackBytes = 512 * bytesPerKibibyte
    /// About 30 times the 650 terms a recursive `==` survives on `smallStackBytes` in Debug, so
    /// it overflows in Release and under sanitizers too.
    private static let termCountBeyondRecursiveEquality = 20_000

    /// `termCount` reads of host variable "term", defaulting to 1, added left to right.
    private static func sum(ofOnes termCount: Int) -> RemoteInt {
      let term = RemoteInt(RemoteVariable("term", default: 1))
      return (0..<termCount).reduce(RemoteInt(0)) { partialSum, _ in partialSum + term }
    }
  }
#endif
