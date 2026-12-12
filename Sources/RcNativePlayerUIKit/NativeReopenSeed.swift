import Foundation

#if canImport(RcNativePlayerCore)
  @_spi(RemoteComposeController) import RcNativePlayerCore
#endif

/// A named value a new session starts from, by the name the document declares it under.
struct NativeStartingValue: Equatable {
  let name: String
  let namedValue: NativeSwiftNamedValue
  /// Nil for an incoming host value. Carried float values keep their previous owner.
  let overridesFloat: Bool?
  /// Nil for host writes. Carried editor text waits for a change to its producer's inputs.
  let editedTextState: NativeSwiftEditedTextState?

  init(
    name: String, namedValue: NativeSwiftNamedValue, overridesFloat: Bool? = nil,
    editedTextState: NativeSwiftEditedTextState? = nil
  ) {
    self.name = name
    self.namedValue = namedValue
    self.overridesFloat = overridesFloat
    self.editedTextState = editedTextState
  }

  /// `values`, then `later`, without an earlier entry for a name `later` sets again; the last
  /// entry of a name wins. Linear: one set of the later names, one pass over each list.
  static func merging(_ values: [Self], with later: [Self]) -> [Self] {
    let names = Set(later.map(\.name))
    return values.filter { !names.contains($0.name) } + later
  }
}

/// A seeding host's write of a name, or its clear (nil), and which of its writes to that name it
/// was (the player's `hostWriteCounts`).
struct NativeHostValue: Equatable {
  let writtenValue: NativeSwiftNamedValue?
  let writeNumber: UInt64
}

extension NativeHostValue {
  /// A host's reopen seed keyed by `declarations`, each entry numbered by `hostWriteCounts`.
  static func seedWrites(
    _ seed: [(name: String, value: RemoteComposeNativeNamedValue?)],
    by declarations: NativeSwiftNamedVariableDeclarations?, hostWriteCounts: [String: UInt64]
  ) -> [(name: String, seedWrite: NativeHostValue)] {
    seed.map { entry in
      let name = NativeHostNameKey.key(entry.name, by: declarations)
      let seedWrite = NativeHostValue(
        writtenValue: entry.value?.coreValue, writeNumber: hostWriteCounts[name] ?? 0)
      return (name: name, seedWrite: seedWrite)
    }
  }
}

/// What a session over the same bytes starts from.
struct NativeCarriedValues {
  static let none = NativeCarriedValues(values: [], takenHostWrites: [:])
  /// Applied, in order, before its first frame.
  let values: [NativeStartingValue]
  /// The seeding host's write of each name the sessions so far took: a seed entry equal to it is
  /// not applied again, as the session's own value may be newer.
  let takenHostWrites: [String: NativeHostValue]

  /// These values keyed by the names `declarations` declares them under; two host names of one
  /// variable leave it no taken write, as their counts are not comparable. Linear in the names.
  func keyed(by declarations: NativeSwiftNamedVariableDeclarations) -> NativeCarriedValues {
    var keyedHostWrites: [String: NativeHostValue] = [:]
    var collided: Set<String> = []
    for (name, hostWrite) in takenHostWrites {
      let key = NativeHostNameKey.key(name, by: declarations)
      if keyedHostWrites[key] != nil || collided.contains(key) {
        keyedHostWrites[key] = nil
        collided.insert(key)
      } else {
        keyedHostWrites[key] = hostWrite
      }
    }
    return NativeCarriedValues(
      values: values.map {
        NativeStartingValue(
          name: NativeHostNameKey.key($0.name, by: declarations), namedValue: $0.namedValue,
          overridesFloat: $0.overridesFloat, editedTextState: $0.editedTextState)
      },
      takenHostWrites: keyedHostWrites)
  }

  /// What a reopen over the same bytes starts from: these values, keyed by `declarations` once a
  /// session has read them, merged with the host's `seed` (`seeded(with:)`).
  func reopened(
    keyedBy declarations: NativeSwiftNamedVariableDeclarations?,
    seed: [(name: String, seedWrite: NativeHostValue)]
  ) -> NativeCarriedValues {
    (declarations.map { keyed(by: $0) } ?? self).seeded(with: seed)
  }

  /// What a reopened session starts from: these values, then each `seed` entry the sessions so far
  /// did not take — a value set last, a clear dropping the carried one. Linear in both lists.
  func seeded(with seed: [(name: String, seedWrite: NativeHostValue)]) -> NativeCarriedValues {
    var seededValues: [NativeStartingValue] = []
    var clearedNames: Set<String> = []
    var takenHostWrites = self.takenHostWrites
    for (name, seedWrite) in seed where self.takenHostWrites[name] != seedWrite {
      if let writtenValue = seedWrite.writtenValue {
        seededValues.append(NativeStartingValue(name: name, namedValue: writtenValue))
      } else {
        clearedNames.insert(name)
      }
      takenHostWrites[name] = seedWrite
    }
    return NativeCarriedValues(
      values: NativeStartingValue.merging(
        values.filter { !clearedNames.contains($0.name) }, with: seededValues),
      takenHostWrites: takenHostWrites)
  }
}

/// The key of every per-name record of the player: the name the document declares once its
/// declarations are known ("x" and "USER:x" can be one variable), otherwise the name as written.
enum NativeHostNameKey {
  static func key(
    _ name: String, by declarations: NativeSwiftNamedVariableDeclarations?
  ) -> String {
    declarations?.declaredName(for: name) ?? name
  }
}
