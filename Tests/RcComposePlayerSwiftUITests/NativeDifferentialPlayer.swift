import Foundation

@testable import RcComposePlayerSwiftUI
@_spi(Conformance) @_spi(RemoteComposeController) @testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// The native fallback's controller and session. Each accepted write reaches the session at once;
/// the real host's per-turn batching is not modelled.
@MainActor
final class NativeDifferentialPlayer {
  /// The native side did something the replay cannot compare.
  struct ReplayFailure: Error, CustomStringConvertible {
    let reason: String
    var description: String { "named-value differential replay: \(reason)" }
  }

  /// The animation time of every click, frame and probe, as the Kotlin side's frames.
  private static let fixedTimeSeconds: TimeInterval = 0
  /// What Kotlin's `RcPlayerState.color` answers for a colour it does not hold.
  private static let unsetColor: UInt32 = 0

  private let preparedDocument: NativeSwiftPreparedDocument
  private let fixture: DifferentialFixture
  private let controller = RemoteComposePlayerController()
  private var session: NativeSwiftDocumentSession
  /// Names whose write or clear the controller accepted and the session then refused.
  private var sessionRefusedNames: [String] = []
  /// Per declared name, how many writes and clears the controller handed over, as the player
  /// counts the seeding host's writes (`hostWriteCounts`).
  private var hostWriteCounts: [String: UInt64] = [:]
  /// Per declared name, the controller's write or clear the session took, which a reopen's seed
  /// merge leaves out (`NativeCarriedValues.takenHostWrites`).
  private var takenHostWrites: [String: NativeHostValue] = [:]

  init(fixture: DifferentialFixture) throws {
    preparedDocument = try NativeSwiftPreparedDocument.decode(data: fixture.document)
    self.fixture = fixture
    session = NativeSwiftDocumentSession.open(prepared: preparedDocument)
    controller.backend.attach(session.namedVariableDeclarations)
    // `unowned`: this player owns the controller, so the handler never outlives it.
    controller.backend.installUpdateHandler(
      { [unowned self] name, written in self.deliver(written, for: name) },
      for: ObjectIdentifier(self))
  }

  /// Runs `op`; the controller's answer for a host write, nil for any other step.
  func perform(_ op: DifferentialOp) throws -> Bool? {
    let answer = try controllerAnswer(to: op)
    guard sessionRefusedNames.isEmpty else {
      throw ReplayFailure(
        reason: "\(op): the session refused \(sessionRefusedNames), which the controller accepted")
    }

    return answer
  }

  private func controllerAnswer(to op: DifferentialOp) throws -> Bool? {
    switch op {
    case .setFloat(let name, let float): return controller.setFloat(float, for: name)
    case .setInteger(let name, let integer): return controller.setInteger(Int(integer), for: name)
    case .setBoolean(let name, let boolean): return controller.setBoolean(boolean, for: name)
    case .setString(let name, let index):
      return controller.setString(fixture.strings[index], for: name)
    case .setColor(let name, let argb): return controller.setColor(argb, for: name)
    case .setLong(let name, let long): return controller.setLong(long, for: name)
    case .setFloatArray(let name, let floats): return controller.setFloatArray(floats, for: name)
    case .clear(let name): return controller.clear(name)
    case .click(let component):
      try click(component)
      return nil
    case .reopen:
      try reopen()
      return nil
    case .frame:
      _ = try session.snapshot(timeSeconds: Self.fixedTimeSeconds)
      return nil
    }
  }

  /// The index of the variable a step writes; nil for a reopen, a frame or an undeclared name.
  func targetVariableIndex(of op: DifferentialOp) -> Int? {
    switch op {
    case .setFloat(let name, _), .setInteger(let name, _), .setBoolean(let name, _),
      .setString(let name, _), .setColor(let name, _), .setLong(let name, _),
      .setFloatArray(let name, _), .clear(let name):
      session.namedVariableDeclarations.declaredName(for: name).flatMap { declared in
        fixture.variables.firstIndex { $0.name == declared }
      }
    case .click(let component):
      fixture.clicks[component]?.targetVariableIndex
    case .reopen, .frame:
      nil
    }
  }

  /// Every variable, spelled as the Kotlin side spells it.
  func observedValues() throws -> [String] {
    let probe = try session.probeValues(timeSeconds: Self.fixedTimeSeconds)
    return try fixture.variables.map { variable in
      switch variable.type {
      case .integer:
        DifferentialSpelling.integer(
          probe.integers[variable.variableID], floatView: probe.floats[variable.variableID])
      case .float:
        DifferentialSpelling.float(probe.floats[variable.variableID])
      case .string:
        DifferentialSpelling.string(probe.texts[variable.variableID], in: fixture.strings)
      case .color:
        DifferentialSpelling.color(probe.colors[variable.variableID] ?? Self.unsetColor)
      case .long:
        DifferentialSpelling.long(session.probeLong(id: variable.variableID))
      case .floatArray:
        DifferentialSpelling.floatArray(
          try session.probeFloatList(
            id: variable.variableID, dynamic: false, timeSeconds: Self.fixedTimeSeconds))
      }
    }
  }

  /// Hands the session a write or a clear (nil) the controller accepted through the entry
  /// `NativePlayerEngine.apply` uses, counts it as the player counts a host's writes, and records
  /// whether the session took or refused it.
  private func deliver(_ written: ControllerNamedValue?, for name: String) {
    let key = NativeHostNameKey.key(name, by: session.namedVariableDeclarations)
    let writeNumber = (hostWriteCounts[key] ?? 0) + 1
    hostWriteCounts[key] = writeNumber
    let coreValue = written?.nativeValue.coreValue
    let taken =
      if let coreValue {
        session.setNamedValue(coreValue, for: name)
      } else {
        session.clearNamedValue(name)
      }
    if taken {
      takenHostWrites[key] = NativeHostValue(writtenValue: coreValue, writeNumber: writeNumber)
    } else {
      sessionRefusedNames.append(name)
    }
  }

  /// A click the core does not dispatch would compare nothing, so it fails the replay.
  private func click(_ component: Int) throws {
    guard try session.click(componentID: component, timeSeconds: Self.fixedTimeSeconds) != nil
    else { throw ReplayFailure(reason: "click(\(component)) was not dispatched") }
  }

  /// The native player's reopen: the old session's written values, merged with the controller's
  /// seed (`namedValueSeed`) by the player's own `seedWrites` and `seeded(with:)`, restored into
  /// a new session over the same document. A refused restore fails the replay.
  private func reopen() throws {
    let declarations = session.namedVariableDeclarations
    let seed = NativeHostValue.seedWrites(
      controller.backend.seedValues(for: ObjectIdentifier(self)), by: declarations,
      hostWriteCounts: hostWriteCounts)
    let writtenValues = session.carriedNamedValues().map {
      NativeStartingValue(
        name: $0.name, namedValue: $0.value, overridesFloat: $0.overridesFloat,
        editedTextState: $0.editedTextState)
    }
    let carried = NativeCarriedValues(values: writtenValues, takenHostWrites: takenHostWrites)
    // Not `reopened`: its `keyed(by:)` moves a document's bare `count` onto `USER:count` (tracked
    // separately); the session's written names are already declared names.
    let startingValues = carried.seeded(with: seed)
    takenHostWrites = startingValues.takenHostWrites
    session = NativeSwiftDocumentSession.open(prepared: preparedDocument)
    let refusedNames = session.restoreNamedValues(startingValues.values)
    guard refusedNames.isEmpty else {
      throw ReplayFailure(reason: "reopen did not restore \(refusedNames)")
    }
  }
}
