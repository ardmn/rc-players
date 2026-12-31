import Foundation

/// Every stored field of `subject`, down to its numbers and texts, by its path. A snapshot has no
/// equality of its own, and a list of fields to compare would miss the next one added.
func storedFields(of subject: Any) -> [String: String] {
  var reader = StoredFieldReader()
  reader.read(subject, at: "")
  return reader.fields
}

private struct StoredFieldReader {
  private(set) var fields: [String: String] = [:]
  /// The objects above the one being read, so that a cycle ends.
  private var openObjects: Set<ObjectIdentifier> = []

  mutating func read(_ subject: Any, at path: String) {
    switch subject {
    // By bits: a NaN equals itself, and 0 is not -0.
    case let number as Float: fields[path] = "\(number) \(number.bitPattern)"
    case let number as Double: fields[path] = "\(number) \(number.bitPattern)"
    case let encoded as Data: fields[path] = encoded.base64EncodedString()
    default: readChildren(of: subject, at: path)
    }
  }

  private mutating func readChildren(of subject: Any, at path: String) {
    let mirror = Mirror(reflecting: subject)
    let object = mirror.displayStyle == .class ? ObjectIdentifier(subject as AnyObject) : nil
    if let object, !openObjects.insert(object).inserted { return }
    defer { if let object { openObjects.remove(object) } }

    switch mirror.displayStyle {
    case .set, .dictionary:
      // Their order is not theirs: two equal ones may differ in it.
      let entries = mirror.children.map { storedFields(of: $0.value).sorted { $0.key < $1.key } }
      fields[path] = entries.map { "\($0)" }.sorted().joined(separator: "; ")
    case .class where mirror.children.isEmpty: fields[path] = "\(mirror.subjectType)"
    case _ where mirror.children.isEmpty: fields[path] = "\(subject)"
    default:
      fields[path] = "\(mirror.subjectType)"
      for (index, child) in mirror.children.enumerated() {
        read(child.value, at: "\(path).\(child.label ?? "\(index)")")
      }
    }
  }
}
