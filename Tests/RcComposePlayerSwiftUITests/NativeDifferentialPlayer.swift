import Foundation

@testable import RcComposePlayerSwiftUI
@_spi(Conformance) @_spi(RemoteComposeController) @testable import RcNativePlayerCore

/// The controller and the native session behind it, driven as the native fallback drives them.
@MainActor
final class NativeDifferentialPlayer {
  /// The instant every click, frame and probe runs at, as the Kotlin side's stopped clock.
  private static let fixedTimeSeconds: TimeInterval = 0

  private let preparedDocument: NativeSwiftPreparedDocument
  private let fixture: DifferentialFixture
  private let controller = RemoteComposePlayerController()
  private var session: NativeSwiftDocumentSession

  init(fixture: DifferentialFixture) throws {
    preparedDocument = try NativeSwiftPreparedDocument.decode(data: fixture.document)
    self.fixture = fixture
    session = NativeSwiftDocumentSession.open(prepared: preparedDocument)
    controller.backend.attach(session.namedVariableDeclarations)
    // `unowned`: this player owns the controller, so the handler never outlives it.
    controller.backend.installUpdateHandler { [unowned self] name, value in
      self.deliver(value, for: name)
    }
  }

  /// Runs `op`; the controller's answer for a host write, nil for any other step.
  func apply(_ op: DifferentialOp) throws -> Bool? {
    switch op {
    case .setFloat(let name, let value): return controller.setFloat(value, for: name)
    case .setInteger(let name, let value): return controller.setInteger(Int(value), for: name)
    case .setBoolean(let name, let value): return controller.setBoolean(value, for: name)
    case .setString(let name, let index):
      return controller.setString(fixture.strings[index], for: name)
    case .setColor(let name, let argb): return controller.setColor(argb, for: name)
    case .click(let component):
      try click(component)
      return nil
    case .reopen:
      reopen()
      return nil
    case .frame:
      _ = try session.snapshot(timeSeconds: Self.fixedTimeSeconds)
      return nil
    }
  }

  /// The index of the variable a step writes; nil for a reopen, a frame or an undeclared name.
  func targetVariable(of op: DifferentialOp) -> Int? {
    switch op {
    case .setFloat(let name, _), .setInteger(let name, _), .setBoolean(let name, _),
      .setString(let name, _), .setColor(let name, _):
      session.namedVariableDeclarations.declaredName(for: name).flatMap { declared in
        fixture.variables.firstIndex { $0.name == declared }
      }
    case .click(let component):
      fixture.clicks[component]?.targetVariable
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
          probe.integers[variable.id], floatView: probe.floats[variable.id])
      case .float:
        DifferentialSpelling.float(probe.floats[variable.id])
      case .string:
        DifferentialSpelling.string(probe.texts[variable.id], in: fixture.strings)
      case .color:
        DifferentialSpelling.color(probe.colors[variable.id] ?? 0)
      }
    }
  }

  /// What the native player hands its session for a write or a clear (nil) the controller
  /// accepted, as `NativePlayerEngine` does.
  private func deliver(_ value: ControllerNamedValue?, for name: String) {
    guard let value else {
      session.clearNamedValue(name)
      return
    }
    switch value.nativeValue {
    case .float(let value): _ = session.setFloat(value, for: name)
    case .text(let value): _ = session.setString(value, for: name)
    case .color(let argb): _ = session.setColor(argb, for: name)
    case .integer(let value): _ = session.setInteger(value, for: name)
    case .long(let value): _ = session.setLong(value, for: name)
    case .floatArray(let values): _ = session.setFloatArray(values, for: name)
    }
  }

  /// A click the core does not dispatch would compare nothing, so it fails the replay.
  private func click(_ component: Int) throws {
    guard try session.click(componentID: component, timeSeconds: Self.fixedTimeSeconds) != nil
    else { throw DifferentialFixture.Malformed(reason: "click(\(component)) was not dispatched") }
  }

  /// A new session over the same document, carrying the written values, as the native player does.
  private func reopen() {
    let carriedValues = session.writtenNamedValues()
    session = NativeSwiftDocumentSession.open(prepared: preparedDocument)
    for (name, value) in carriedValues { session.restoreNamedValue(value, forDeclaredName: name) }
  }
}

/// How both suites spell an observed value; the Kotlin side's `DifferentialSpelling` must agree.
enum DifferentialSpelling {
  static let none = "-"
  static let nan = "nan"
  static let stringIndexPrefix = "#"
  static let unknownStringPrefix = "?"
  private static let hex = 16

  /// Its bits in hex, `nan` for any NaN.
  static func float(_ value: Float?) -> String {
    guard let value else { return none }

    return value.isNaN ? nan : String(value.bitPattern, radix: hex)
  }

  static func integer(_ value: Int?, floatView: Float?) -> String {
    "\(value.map(String.init) ?? none)/\(float(floatView))"
  }

  static func string(index: Int) -> String { "\(stringIndexPrefix)\(index)" }

  /// By UTF-8 bytes, as Kotlin's `indexOf` compares: Swift's `==` equates composed and decomposed
  /// forms.
  static func string(_ text: String?, in strings: [String]) -> String {
    guard let text else { return none }

    return strings.firstIndex { $0.utf8.elementsEqual(text.utf8) }.map(string(index:))
      ?? "\(unknownStringPrefix)\(text)"
  }

  static func color(_ argb: UInt32) -> String { String(argb, radix: hex) }
}
