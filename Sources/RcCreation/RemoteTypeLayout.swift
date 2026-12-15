import RcSwiftRuntime

/// A struct's stored fields from its field records, as SwiftUI finds dynamic properties.
// Written from the Swift ABI at swift-6.4.2-RELEASE; it follows, without copying, the walk in
// https://github.com/jcmosc/Compute/blob/a2e67d1c/Sources/ComputeCxx/Swift/Metadata.cpp#L520-L538.
enum RemoteTypeLayout {
  /// The offset and type of each stored field of `type`, in declaration order. Empty for a type
  /// that is not a struct, or a struct built with `-disable-reflection-metadata`: its descriptor
  /// has no field records (`isReflectable`, Metadata.h:4062).
  static func storedFields(of type: Any.Type) -> [RemoteStoredField] {
    let metadata = unsafeBitCast(type, to: UnsafeRawPointer.self)
    guard metadata.load(as: UInt.self) == structMetadataKind else { return [] }
    let descriptor = typeDescriptor(ofMetadata: metadata)
    let fieldCount = Int(descriptor.load(fromByteOffset: fieldCountOffset, as: UInt32.self))
    let offsetVectorWords = Int(
      descriptor.load(fromByteOffset: fieldOffsetVectorOffset, as: UInt32.self))
    guard fieldCount > 0, offsetVectorWords > 0,
      let records = relativeTarget(at: descriptor + fieldDescriptorOffset)
    else { return [] }
    let offsets = (metadata + offsetVectorWords * wordSize).assumingMemoryBound(to: UInt32.self)
    let recordSize = Int(records.load(fromByteOffset: recordSizeOffset, as: UInt16.self))
    return (0..<fieldCount).map { index in
      RemoteStoredField(
        offset: Int(offsets[index]),
        type: fieldType(
          record: records + recordsOffset + index * recordSize, metadata: metadata,
          descriptor: descriptor))
    }
  }

  /// `MetadataKind::Struct`: 0 | `MetadataKindIsNonHeap` (MetadataKind.def:44,
  /// MetadataValues.h:87).
  private static let structMetadataKind: UInt = 0x200
  private static let wordSize = MemoryLayout<UnsafeRawPointer>.size
  /// `TargetStructDescriptor`: `Flags`, `Parent`, `Name`, `AccessFunctionPtr`, `Fields`, then
  /// `NumFields` and `FieldOffsetVectorOffset`, 32 bits each (Metadata.h:3096-3099, 4046-4060,
  /// 4832-4836).
  private static let fieldDescriptorOffset = 16
  private static let fieldCountOffset = 20
  private static let fieldOffsetVectorOffset = 24
  /// `TargetFieldDescriptor`: `MangledTypeName`, `Superclass`, `Kind`, `FieldRecordSize`,
  /// `NumFields`, then the records (Records.h:181-194).
  private static let recordSizeOffset = 10
  private static let recordsOffset = 16
  /// `TargetFieldRecord`: `Flags`, then the relative `MangledTypeName` (Records.h:87-90).
  private static let recordTypeNameOffset = 4
  /// A struct's generic arguments follow its kind and descriptor words (TypeMetadata.rst:72-75).
  private static let genericArgumentsOffset = 2 * wordSize

  /// The descriptor word after the kind, which arm64e signs (`TargetValueMetadata::Description`,
  /// Metadata.h:1346; `__ptrauth_swift_type_descriptor`, Config.h:283-285).
  private static func typeDescriptor(ofMetadata metadata: UnsafeRawPointer) -> UnsafeRawPointer {
    rc_swift_strip_pointer_auth(metadata.load(fromByteOffset: wordSize, as: UnsafeRawPointer.self))
  }

  /// Where a 32-bit relative pointer at `address` points, or `nil` for a null one.
  private static func relativeTarget(at address: UnsafeRawPointer) -> UnsafeRawPointer? {
    let offset = Int(address.load(as: Int32.self))
    return offset == 0 ? nil : address + offset
  }

  /// The type of the field `record` describes in its owner's generic context, as Compute resolves
  /// it (Metadata.cpp:380-383); `nil` when the runtime cannot.
  private static func fieldType(
    record: UnsafeRawPointer, metadata: UnsafeRawPointer, descriptor: UnsafeRawPointer
  ) -> Any.Type? {
    guard
      let mangledName = relativeTarget(at: record + recordTypeNameOffset)?
        .assumingMemoryBound(to: UInt8.self)
    else { return nil }
    return _getTypeByMangledNameInContext(
      mangledName, UInt(length(ofMangledName: mangledName)), genericContext: descriptor,
      genericArguments: metadata + genericArgumentsOffset)
  }

  /// The bytes of a mangled name up to its terminator, stepping over symbolic references, whose
  /// operands may hold 0 (Mangling.rst:57-71: 0x01...0x17 a 32-bit relative reference,
  /// 0x18...0x1F an absolute pointer).
  private static func length(ofMangledName name: UnsafePointer<UInt8>) -> Int {
    var length = 0
    while name[length] != 0 {
      let operandLength =
        switch name[length] {
        case 0x01...0x17: MemoryLayout<Int32>.size
        case 0x18...0x1F: MemoryLayout<UnsafeRawPointer>.size
        default: 0
        }
      length += 1 + operandLength
    }
    return length
  }
}

/// One stored property of a struct: its byte offset, and its type unless the runtime could not
/// resolve it.
struct RemoteStoredField {
  let offset: Int
  let type: Any.Type?
}
