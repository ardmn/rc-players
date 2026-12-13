import RcSwiftRuntime

/// A struct's stored fields or an enum's payload cases from its type metadata (swift/ABI/Metadata.h),
/// as SwiftUI's `DynamicPropertyCache` finds them, so a custom mirror plays no part.
enum RemoteTypeLayout {
  /// A class, another kind, or a type built without field records (`-disable-reflection-metadata`):
  /// no state SwiftUI or the writer can find.
  case unsupported
  /// A field or payload, named here, whose type the runtime could not resolve.
  case unresolvedFieldType(field: String)
  case structFields([RemoteStoredField])
  /// The payload cases, in tag order.
  case enumCases([RemoteEnumCase])

  init(of type: Any.Type) {
    let metadata = Self.metadata(of: type)
    switch metadata.load(as: UInt.self) {
    case Self.structMetadataKind: self = Self.structLayout(metadata)
    case Self.enumMetadataKind, Self.optionalMetadataKind: self = Self.enumLayout(metadata)
    default: self = .unsupported
    }
  }

  private static func structLayout(_ metadata: UnsafeRawPointer) -> Self {
    let descriptor = typeDescriptor(ofMetadata: metadata)
    let fieldCount = Int(descriptor.load(fromByteOffset: fieldCountOffset, as: UInt32.self))
    if fieldCount == 0 { return .structFields([]) }
    guard let records = fieldRecords(of: descriptor),
      let offsets = fieldOffsets(of: metadata, descriptor: descriptor)
    else { return .unsupported }
    var fields: [RemoteStoredField] = []
    for index in 0..<fieldCount {
      let record = records.record(index)
      guard let type = record.type(in: metadata, descriptor) else {
        return .unresolvedFieldType(field: record.name)
      }
      fields.append(
        RemoteStoredField(
          name: record.name, offset: Int(offsets[index]), isRemoteState: isRemoteState(type),
          isVariable: record.isVariable))
    }
    return .structFields(fields)
  }

  private static func enumLayout(_ metadata: UnsafeRawPointer) -> Self {
    let descriptor = typeDescriptor(ofMetadata: metadata)
    let payloadCaseCount = Int(
      descriptor.load(fromByteOffset: payloadCaseCountOffset, as: UInt32.self)
        & payloadCaseCountMask)
    if payloadCaseCount == 0 { return .enumCases([]) }
    guard let records = fieldRecords(of: descriptor) else { return .unsupported }
    var cases: [RemoteEnumCase] = []
    for tag in 0..<payloadCaseCount {
      let record = records.record(tag)
      guard let payload = record.type(in: metadata, descriptor) else {
        return .unresolvedFieldType(field: record.name)
      }
      cases.append(
        RemoteEnumCase(
          name: record.name, stateOffsets: stateOffsets(inPayload: payload),
          boxedPayload: record.isIndirectCase
            ? RemoteEnumCase.BoxedPayload(type: payload, offset: boxedPayloadOffset(of: payload))
            : nil))
    }
    return .enumCases(cases)
  }

  /// Where an indirect case's heap box holds a payload of `type`: after the heap object header,
  /// rounded up to the payload's alignment, as Compute's `IAGTypeApplyMutableEnumData` reads it.
  private static func boxedPayloadOffset(of type: Any.Type) -> Int {
    func alignment<Payload>(_: Payload.Type) -> Int { MemoryLayout<Payload>.alignment }
    let alignMask = alignment(type) - 1
    return (heapObjectHeaderSize + alignMask) & ~alignMask
  }

  /// Where a payload of `type` holds its `RemoteState`s: the payload itself, or tuple elements.
  private static func stateOffsets(inPayload type: Any.Type) -> [Int] {
    if isRemoteState(type) { return [0] }
    let tuple = self.metadata(of: type)
    guard tuple.load(as: UInt.self) == tupleMetadataKind else { return [] }
    let count = tuple.load(fromByteOffset: wordSize, as: Int.self)
    return (0..<count).compactMap { index in
      let element = tuple + tupleElementsOffset + index * tupleElementSize
      let elementType = unsafeBitCast(element.load(as: UnsafeRawPointer.self), to: Any.Type.self)
      guard isRemoteState(elementType) else { return nil }
      // TargetTupleTypeMetadata::Element in swift/ABI/Metadata.h uses a word on Darwin and a
      // UInt32 offset followed by padding on other targets.
      #if canImport(Darwin)
        return element.load(fromByteOffset: wordSize, as: Int.self)
      #else
        return Int(element.load(fromByteOffset: wordSize, as: UInt32.self))
      #endif
    }
  }

  private static func isRemoteState(_ type: Any.Type) -> Bool {
    let metadata = self.metadata(of: type)
    return metadata.load(as: UInt.self) == structMetadataKind
      && typeDescriptor(ofMetadata: metadata) == remoteStateDescriptor
  }

  /// `MetadataKind` values (swift/ABI/MetadataKind.def).
  private static let structMetadataKind: UInt = 0x200
  private static let enumMetadataKind: UInt = 0x201
  private static let optionalMetadataKind: UInt = 0x202
  private static let tupleMetadataKind: UInt = 0x301
  private static let wordSize = MemoryLayout<UnsafeRawPointer>.size
  /// `TargetStructDescriptor`: flags, parent, name, access function, fields, then these counts.
  private static let fieldDescriptorOffset = 16
  private static let fieldCountOffset = 20
  private static let fieldOffsetVectorOffset = 24
  /// `TargetEnumDescriptor`: the payload case count, in the low 24 bits after the same header.
  private static let payloadCaseCountOffset = 20
  private static let payloadCaseCountMask: UInt32 = 0x00FF_FFFF
  /// `TargetTupleTypeMetadata`: kind, element count, labels, then (type, offset) per element.
  private static let tupleElementsOffset = 3 * wordSize
  private static let tupleElementSize = 2 * wordSize
  /// swift/shims/HeapObject.h: a metadata pointer and the reference counts.
  private static let heapObjectHeaderSize = 2 * wordSize
  /// A value type's generic arguments follow its kind and descriptor words.
  private static let genericArgumentsOffset = 2 * wordSize

  /// `RemoteState`'s context descriptor, which every `RemoteState<Value>` shares.
  nonisolated(unsafe) private static let remoteStateDescriptor = typeDescriptor(
    ofMetadata: metadata(of: RemoteState<RemoteBool>.self))

  private static func metadata(of type: Any.Type) -> UnsafeRawPointer {
    unsafeBitCast(type, to: UnsafeRawPointer.self)
  }

  private static func typeDescriptor(ofMetadata metadata: UnsafeRawPointer) -> UnsafeRawPointer {
    // arm64e signs the descriptor pointer in metadata (`__ptrauth_swift_type_descriptor`).
    rc_swift_strip_pointer_auth(metadata.load(fromByteOffset: wordSize, as: UnsafeRawPointer.self))
  }

  private static func fieldRecords(of descriptor: UnsafeRawPointer) -> FieldRecords? {
    relativeTarget(at: descriptor + fieldDescriptorOffset).map(FieldRecords.init)
  }

  /// The field offset vector, one `UInt32` per field for a struct; `nil` when it has none.
  private static func fieldOffsets(of metadata: UnsafeRawPointer, descriptor: UnsafeRawPointer)
    -> UnsafePointer<UInt32>?
  {
    let words = Int(descriptor.load(fromByteOffset: fieldOffsetVectorOffset, as: UInt32.self))
    guard words > 0 else { return nil }
    return (metadata + words * wordSize).assumingMemoryBound(to: UInt32.self)
  }

  /// Where a 32-bit relative pointer at `address` points, or `nil` for a null one.
  fileprivate static func relativeTarget(at address: UnsafeRawPointer) -> UnsafeRawPointer? {
    let offset = Int(address.load(as: Int32.self))
    return offset == 0 ? nil : address + offset
  }

  /// A type's `FieldDescriptor` (swift/RemoteInspection/Records.h): mangled type name, superclass,
  /// kind, record size, count, then the records.
  private struct FieldRecords {
    let descriptor: UnsafeRawPointer

    func record(_ index: Int) -> FieldRecord {
      let size = Int(descriptor.load(fromByteOffset: Self.recordSizeOffset, as: UInt16.self))
      return FieldRecord(address: descriptor + Self.recordsOffset + index * size)
    }

    private static let recordSizeOffset = 10
    private static let recordsOffset = 16
  }

  /// A `FieldRecord`: flags, mangled type name, field name.
  private struct FieldRecord {
    let address: UnsafeRawPointer

    var name: String {
      RemoteTypeLayout.relativeTarget(at: address + Self.nameOffset)
        .map { String(cString: $0.assumingMemoryBound(to: CChar.self)) } ?? ""
    }

    var isVariable: Bool { address.load(as: UInt32.self) & Self.isVariableFlag != 0 }

    var isIndirectCase: Bool { address.load(as: UInt32.self) & Self.indirectCaseFlag != 0 }

    /// The field's type, resolved by the runtime in the generic context of its owner.
    // Swift 6.4's LLVM verifier rejects an optimized call site where this lookup is inlined
    // alongside the compiler's own concrete type-metadata lookup.
    @inline(never)
    func type(in metadata: UnsafeRawPointer, _ descriptor: UnsafeRawPointer) -> Any.Type? {
      guard
        let mangledName = RemoteTypeLayout.relativeTarget(at: address + Self.typeOffset)?
          .assumingMemoryBound(to: UInt8.self)
      else { return nil }
      return _getTypeByMangledNameInContext(
        mangledName, UInt(Self.length(ofMangledName: mangledName)), genericContext: descriptor,
        genericArguments: metadata + RemoteTypeLayout.genericArgumentsOffset)
    }

    /// The bytes of a mangled name up to its terminator, stepping over symbolic references,
    /// whose operands may hold 0 (swift/docs/ABI/Mangling.rst: 0x01...0x17 a 32-bit relative
    /// reference, 0x18...0x1F an absolute pointer).
    private static func length(ofMangledName name: UnsafePointer<UInt8>) -> Int {
      var length = 0
      while name[length] != 0 { length += 1 + operandLength(of: name[length]) }
      return length
    }

    /// How many bytes follow `byte` as its symbolic reference's operand: none for a plain byte.
    private static func operandLength(of byte: UInt8) -> Int {
      switch byte {
      case 0x01...0x17: MemoryLayout<Int32>.size
      case 0x18...0x1F: MemoryLayout<UnsafeRawPointer>.size
      default: 0
      }
    }

    private static let typeOffset = 4
    private static let nameOffset = 8
    private static let indirectCaseFlag: UInt32 = 0x1
    private static let isVariableFlag: UInt32 = 0x2
  }
}

/// One stored property of a struct: its name, byte offset, and whether it is a ``RemoteState``.
struct RemoteStoredField {
  let name: String
  let offset: Int
  let isRemoteState: Bool
  let isVariable: Bool
}

/// One payload case of an enum: its name and where its payload holds ``RemoteState``s.
struct RemoteEnumCase {
  let name: String
  let stateOffsets: [Int]
  /// An indirect case's typed payload and where the heap box holds it.
  struct BoxedPayload {
    let type: Any.Type
    let offset: Int
  }

  let boxedPayload: BoxedPayload?
}
