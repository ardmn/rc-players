import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import RcWireOperations
import Testing

@testable import RcCreation

/// Toggling a host Bool and writing a compared operand, read back from the document and player.
/// Spec: AndroidX `RemoteBoolean.kt` at be1fd5a015b8 (`fromRemoteInt` 214-224: 0 is false and
/// non-zero is true; `not` 301-311) and `IntRpnLowering.kt` 625-660 (a duplicated operand is read
/// by id).
@Suite struct RemoteConditionOperandTests {
  private static let canvasSize = 100.0

  private func components(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
    node.children.flatMap { child in child.kind == .content ? components(child) : [child] }
  }

  private func visibilities(of session: NativeSwiftDocumentSession, count: Int) throws -> [Int?] {
    let stack = try #require(components(try session.snapshot().root).first)
    return components(stack).prefix(count).map(\.visibility)
  }

  private func tap(_ session: NativeSwiftDocumentSession) throws {
    let stack = try #require(components(try session.snapshot().root).first)
    let button = try #require(components(stack).last)
    _ = try session.click(componentID: button.componentID, timeSeconds: 0)
  }

  // MARK: Toggle of a host Bool

  private static let isOnHostInts: [(host: Int, afterToggle: Bool)] = [
    (0, true), (1, false), (2, false), (-1, false), (Int(Int32.min), false),
    (Int(Int32.max), false),
  ]

  @Test(arguments: isOnHostInts.map(\.host))
  func toggleMakesAFalseBoolTrueAndAnyNonZeroBoolFalse(host: Int) throws {
    let isOn = RemoteVariable("isOn", default: false)
    let document = RemoteDocument(width: Self.canvasSize, height: Self.canvasSize) {
      RemoteVStack {
        RemoteColor.green.frame(width: 10, height: 10)
          .visible(if: RemoteBool(isOn))
        RemoteColor.red.frame(width: 10, height: 10).visible(if: !isOn)
        RemoteColor.blue.frame(width: 40, height: 20).onTapGesture(.toggle(isOn))
      }
    }
    let session = try NativeSwiftDocumentSession.open(data: document.encodedData())
    #expect(session.setInteger(host, for: isOn.name))

    try tap(session)

    let expectsOn = host == 0
    #expect(
      try visibilities(of: session, count: 2)
        == (expectsOn
          ? [NativeSwiftVisibility.visible, NativeSwiftVisibility.gone]
          : [NativeSwiftVisibility.gone, NativeSwiftVisibility.visible]))
  }

  // MARK: A view's own Bool state

  #if RemoteState
    private struct StateConditions: RemoteView {
      @RemoteState private var isOn = false
      let flag: RemoteVariable<Bool>

      var body: some RemoteView {
        RemoteVStack {
          RemoteColor.green.frame(width: 10, height: 10).visible(if: isOn)
          RemoteColor.red.frame(width: 10, height: 10).visible(if: !isOn)
          RemoteColor.orange.frame(width: 10, height: 10).visible(if: isOn && RemoteBool(flag))
          RemoteColor.purple.frame(width: 10, height: 10).visible(if: isOn || RemoteBool(flag))
          RemoteColor.blue.frame(width: 40, height: 20).onTapGesture($isOn.toggle())
        }
      }
    }

    @Test func aStateBoolsNotAndOrGiveTheLogicalValues() throws {
      let flag = RemoteVariable("flag", default: false)
      let document = RemoteDocument(width: Self.canvasSize, height: Self.canvasSize) {
        StateConditions(flag: flag)
      }
      let session = try NativeSwiftDocumentSession.open(data: document.encodedData())
      let (visible, gone) = (NativeSwiftVisibility.visible, NativeSwiftVisibility.gone)

      #expect(try visibilities(of: session, count: 4) == [gone, visible, gone, gone])
      try tap(session)
      #expect(try visibilities(of: session, count: 4) == [visible, gone, gone, visible])
      #expect(session.setInteger(1, for: flag.name))
      #expect(try visibilities(of: session, count: 4) == [visible, gone, visible, visible])
      try tap(session)
      #expect(try visibilities(of: session, count: 4) == [gone, visible, gone, visible])
    }
  #endif

  // MARK: A compound operand is written once

  private let intX = RemoteVariable("intX", default: 0)
  private let intA = RemoteVariable("intA", default: 0)
  private let intB = RemoteVariable("intB", default: 0)
  private let intC = RemoteVariable("intC", default: 0)

  /// How many times `word` appears as an operator in the document's integer expressions.
  private func integerOperatorCount(_ word: Int32, in document: RemoteDocument) throws -> Int {
    try WireDocument.load(from: document.encode()).operations.reduce(0) { count, operation in
      guard case .integerExpression(let expression) = operation else { return count }
      let operators = zip(expression.values, 0...).filter { value, index in
        expression.mask & (Int32(1) << Int32(index)) != 0 && value == word
      }
      return count + operators.count
    }
  }

  private func document(showing condition: RemoteBool) -> RemoteDocument {
    RemoteDocument(width: Self.canvasSize, height: Self.canvasSize) {
      RemoteVStack {
        RemoteColor.green.frame(width: 10, height: 10).visible(if: condition)
      }
    }
  }

  @Test func aCompoundOperandOfAnIntComparisonIsWrittenOnce() throws {
    let compound = RemoteInt(intA) * RemoteInt(intB) + RemoteInt(intC)

    let document = document(showing: RemoteInt(intX) < compound)

    #expect(try integerOperatorCount(IntegerExpressionOperator.iMul, in: document) == 1)
  }

  @Test(arguments: [-1, 0, 1, 5, 6, 7, Int(Int32.max)])
  func aCompoundOperandStillComparesExactly(hostX: Int) throws {
    let compound = RemoteInt(intA) * RemoteInt(intB) + RemoteInt(intC)
    let hosts = [(intA.name, 2), (intB.name, 3), (intC.name, 0)]
    let session = try NativeSwiftDocumentSession.open(
      data: document(showing: RemoteInt(intX) < compound).encodedData())
    #expect(session.setInteger(hostX, for: intX.name))
    for (name, value) in hosts { #expect(session.setInteger(value, for: name)) }

    let shown = try visibilities(of: session, count: 1)

    let six = 2 * 3 + 0
    #expect(shown == [hostX < six ? NativeSwiftVisibility.visible : NativeSwiftVisibility.gone])
  }
}
