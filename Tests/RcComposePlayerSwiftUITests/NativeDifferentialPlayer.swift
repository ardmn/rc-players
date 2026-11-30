import Foundation

@testable import RcComposePlayerSwiftUI
@_spi(Conformance) @_spi(RemoteComposeController) @testable import RcNativePlayerCore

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
  /// Names whose write the controller accepted and the session then refused.
  private var sessionRefusedNames: [String] = []

  init(fixture: DifferentialFixture) throws {
    preparedDocument = try NativeSwiftPreparedDocument.decode(data: fixture.document)
    self.fixture = fixture
    session = NativeSwiftDocumentSession.open(prepared: preparedDocument)
    controller.backend.attach(session.namedVariableDeclarations)
    // `unowned`: this player owns the controller, so the handler never outlives it.
    controller.backend.installUpdateHandler { [unowned self] name, written in
      self.deliver(written, for: name)
    }
  }

  /// Runs `op`; the controller's answer for a host write, nil for any other step.
  func apply(_ op: DifferentialOp) throws -> Bool? {
    let answer = try run(op)
    guard sessionRefusedNames.isEmpty else {
      throw ReplayFailure(
        reason: "\(op): the session refused \(sessionRefusedNames), which the controller accepted")
    }

    return answer
  }

  private func run(_ op: DifferentialOp) throws -> Bool? {
    switch op {
    case .setFloat(let name, let float): return controller.setFloat(float, for: name)
    case .setInteger(let name, let integer): return controller.setInteger(Int(integer), for: name)
    case .setBoolean(let name, let boolean): return controller.setBoolean(boolean, for: name)
    case .setString(let name, let index):
      return controller.setString(fixture.strings[index], for: name)
    case .setColor(let name, let argb): return controller.setColor(argb, for: name)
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
      .setString(let name, _), .setColor(let name, _):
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
    return fixture.variables.map { variable in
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
      }
    }
  }

  /// Hands the session a write or a clear (nil) the controller accepted, as `NativePlayerEngine`
  /// does, and records a write the session refuses.
  private func deliver(_ written: ControllerNamedValue?, for name: String) {
    guard let written else {
      session.clearNamedValue(name)
      return
    }

    let sessionAccepted =
      switch written.nativeValue {
      case .float(let float): session.setFloat(float, for: name)
      case .text(let text): session.setString(text, for: name)
      case .color(let argb): session.setColor(argb, for: name)
      case .integer(let integer): session.setInteger(integer, for: name)
      case .long(let milliseconds): session.setLong(milliseconds, for: name)
      case .floatArray(let values): session.setFloatArray(values, for: name)
      }
    if !sessionAccepted { sessionRefusedNames.append(name) }
  }

  /// A click the core does not dispatch would compare nothing, so it fails the replay.
  private func click(_ component: Int) throws {
    guard try session.click(componentID: component, timeSeconds: Self.fixedTimeSeconds) != nil
    else { throw ReplayFailure(reason: "click(\(component)) was not dispatched") }
  }

  /// A new session over the same document, carrying the written values, as the native player does
  /// when its scene comes back. A value the new session does not restore fails the replay.
  private func reopen() throws {
    let carriedValues = session.writtenNamedValues()
    session = NativeSwiftDocumentSession.open(prepared: preparedDocument)
    for (name, value) in carriedValues
    where !session.restoreNamedValue(value, forDeclaredName: name) {
      throw ReplayFailure(reason: "reopen did not restore \(name)")
    }
  }
}

/// How both suites spell an observed value; the Kotlin side's `DifferentialSpelling` must agree.
enum DifferentialSpelling {
  static let none = "-"
  static let nan = "nan"
  static let stringIndexPrefix = "#"
  static let unknownStringPrefix = "?"
  private static let hexRadix = 16

  /// Its bits in hex, `nan` for any NaN.
  static func float(_ float: Float?) -> String {
    guard let float else { return none }

    return float.isNaN ? nan : String(float.bitPattern, radix: hexRadix)
  }

  static func integer(_ integer: Int?, floatView: Float?) -> String {
    "\(integer.map(String.init) ?? none)/\(float(floatView))"
  }

  static func string(index: Int) -> String { "\(stringIndexPrefix)\(index)" }

  /// By UTF-8 bytes, as Kotlin's `indexOf` compares: Swift's `==` equates composed and decomposed
  /// forms.
  static func string(_ text: String?, in strings: [String]) -> String {
    guard let text else { return none }

    return strings.firstIndex { $0.utf8.elementsEqual(text.utf8) }.map(string(index:))
      ?? "\(unknownStringPrefix)\(text)"
  }

  static func color(_ argb: UInt32) -> String { String(argb, radix: hexRadix) }
}
