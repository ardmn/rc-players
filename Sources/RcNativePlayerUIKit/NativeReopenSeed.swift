import Foundation

#if canImport(RcNativePlayerCore)
  @_spi(RemoteComposeController) import RcNativePlayerCore
#endif

/// A named value a new session starts from, by the name the document declares it under.
struct NativeStartingValue: Equatable {
  let name: String
  let value: NativeSwiftNamedValue

  /// `values`, then `later`, without an earlier entry for a name `later` sets again. Entries of
  /// one name within `later` are all kept, in order, so the last of them is the value applied.
  /// Linear: one set of the later names, one pass over each list.
  static func merging(_ values: [Self], with later: [Self]) -> [Self] {
    let names = Set(later.map(\.name))
    return values.filter { !names.contains($0.name) } + later
  }
}

/// A value the seeding host wrote to a name, or its clear of the name (nil), and which of its
/// writes to that name it was.
struct NativeHostValue: Equatable {
  let value: NativeSwiftNamedValue?
  /// The player's count of the host's writes to the name when this one reached it
  /// (`hostWriteCounts`).
  let writeNumber: UInt64
}

/// What a session over the same bytes starts from.
struct NativeCarriedValues {
  static let none = NativeCarriedValues(values: [], takenHostWrites: [:])
  /// Applied, in order, before its first frame.
  let values: [NativeStartingValue]
  /// The seeding host's write of each name the sessions so far took — through `submit`, or
  /// from a seed — keyed as every per-name record is (`NativeHostNameKey`). A seed value is not
  /// applied again when it is that same write: the session's own value, which the document may
  /// have changed since, is newer. It is applied when the host has written the name since, even
  /// back to an equal value.
  let takenHostWrites: [String: NativeHostValue]

  /// These values keyed by the names `declarations` declares them under. Idempotent: a declared
  /// name resolves to itself. Two host names that resolve to one variable leave no host value
  /// for it — their write counts are not comparable — so the seed's write of it is applied.
  /// O(n log n) in the number of names, once per open.
  func keyed(by declarations: NativeSwiftNamedVariableDeclarations) -> NativeCarriedValues {
    var keyedHostWrites: [String: NativeHostValue] = [:]
    var collided: Set<String> = []
    for name in takenHostWrites.keys.sorted() {  // lint-ok: cost stated above
      let key = NativeHostNameKey.key(name, by: declarations)
      if keyedHostWrites[key] != nil || collided.contains(key) {
        keyedHostWrites[key] = nil
        collided.insert(key)
      } else {
        keyedHostWrites[key] = takenHostWrites[name]
      }
    }
    return NativeCarriedValues(
      values: values.map {
        NativeStartingValue(
          name: NativeHostNameKey.key($0.name, by: declarations), value: $0.value)
      },
      takenHostWrites: keyedHostWrites)
  }
}

/// The one rule every per-name record of the player uses — host write counts, host values, seed
/// and cleared names, carried, left-out and failed values: the name the document declares,
/// once its declarations are known ("shown" and "USER:shown" can be one variable, as the Kotlin
/// player resolves a host name), otherwise the name as written.
enum NativeHostNameKey {
  static func key(
    _ name: String, by declarations: NativeSwiftNamedVariableDeclarations?
  ) -> String {
    declarations?.declaredName(for: name) ?? name
  }
}

extension NativeCarriedValues {
  /// What a reopened session starts from: these values, with each `seed` entry the sessions so far
  /// did not take applied after them — a value set last, a clear dropping the carried one. Linear
  /// in the seed and the values.
  func seeded(with seed: [(name: String, seedWrite: NativeHostValue)]) -> NativeCarriedValues {
    var seededValues: [NativeStartingValue] = []
    var clearedNames: Set<String> = []
    var takenHostWrites = self.takenHostWrites
    for (name, seedWrite) in seed where self.takenHostWrites[name] != seedWrite {
      if let value = seedWrite.value {
        seededValues.append(NativeStartingValue(name: name, value: value))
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
