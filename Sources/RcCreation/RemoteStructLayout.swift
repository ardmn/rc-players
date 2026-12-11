/// A struct's stored properties, read from its type metadata as SwiftUI finds a view's dynamic
/// properties (OpenSwiftUI `DynamicPropertyCache.fields(of:)`), so a custom mirror plays no part.
///
/// The layouts are Swift's stable ABI, swift/include/swift/ABI/Metadata.h: `StructMetadata`
/// (kind, descriptor, field offset vector), `TargetStructDescriptor` and the `FieldDescriptor`
/// records of swift/include/swift/RemoteInspection/Records.h.
enum RemoteStructLayout {
  /// A class, an enum or any other kind: SwiftUI installs no state in them either.
  case notAStruct
  /// A struct with stored properties but no field records: built without reflection metadata.
  case withoutFieldMetadata
  case fields([RemoteStoredField])

  init(of type: Any.Type) {
    let metadata = unsafeBitCast(type, to: UnsafeRawPointer.self)
    guard metadata.load(as: UInt.self) == Self.structMetadataKind else {
      self = .notAStruct
      return
    }
    let descriptor = Self.typeDescriptor(ofMetadata: metadata)
    let fieldCount = Int(descriptor.load(fromByteOffset: Self.fieldCountOffset, as: UInt32.self))
    guard fieldCount > 0 else {
      self = .fields([])
      return
    }
    guard
      let records = Self.relativeTarget(at: descriptor + Self.fieldDescriptorOffset),
      let offsets = Self.fieldOffsets(of: metadata, descriptor: descriptor)
    else {
      self = .withoutFieldMetadata
      return
    }
    let recordSize = Int(records.load(fromByteOffset: Self.recordSizeOffset, as: UInt16.self))
    self = .fields(
      (0..<fieldCount).map { index in
        let record = records + Self.recordsOffset + index * recordSize
        let name =
          Self.relativeTarget(at: record + Self.recordNameOffset)
          .map { String(cString: $0.assumingMemoryBound(to: CChar.self)) } ?? ""
        let isRemoteState =
          Self.relativeTarget(at: record + Self.recordTypeOffset)
          .map(Self.namesRemoteState) ?? false
        return RemoteStoredField(
          name: name, offset: Int(offsets[index]), isRemoteState: isRemoteState)
      })
  }

  /// `MetadataKind::Struct` (swift/ABI/MetadataKind.def).
  private static let structMetadataKind: UInt = 0x200
  /// `TargetStructDescriptor`: flags, parent, name, access function, fields, then these counts.
  private static let fieldDescriptorOffset = 16
  private static let fieldCountOffset = 20
  private static let fieldOffsetVectorOffset = 24
  /// `FieldDescriptor`: mangled type name, superclass, kind, record size, count, then records.
  private static let recordSizeOffset = 10
  private static let recordsOffset = 16
  /// `FieldRecord`: flags, mangled type name, field name.
  private static let recordTypeOffset = 4
  private static let recordNameOffset = 8
  /// Symbolic references to a context descriptor (swift/docs/ABI/Mangling.rst).
  private static let directSymbolicReference: UInt8 = 0x01
  private static let indirectSymbolicReference: UInt8 = 0x02
  /// Mangling.rst: bytes 0x01...0x17 start a 32-bit relative reference, 0x18...0x1F an absolute
  /// pointer.
  private static let relativeSymbolicReferences: ClosedRange<UInt8> = 0x01...0x17
  private static let absoluteSymbolicReferences: ClosedRange<UInt8> = 0x18...0x1F
  /// A bound generic type's mangling ends its arguments with `G`.
  private static let boundGenericEnd = UInt8(ascii: "G")

  /// `RemoteState`'s context descriptor, which every `RemoteState<Value>` shares.
  nonisolated(unsafe) private static let remoteStateDescriptor = typeDescriptor(
    ofMetadata: unsafeBitCast(RemoteState<RemoteBool>.self as Any.Type, to: UnsafeRawPointer.self))

  private static func typeDescriptor(ofMetadata metadata: UnsafeRawPointer) -> UnsafeRawPointer {
    unsigned(
      metadata.load(fromByteOffset: MemoryLayout<UnsafeRawPointer>.size, as: UnsafeRawPointer.self))
  }

  /// `pointer` without its pointer-authentication code: arm64e signs the descriptor pointers in
  /// metadata and indirect references (`__ptrauth_swift_type_descriptor`, ABI/PointerAuth.h).
  private static func unsigned(_ pointer: UnsafeRawPointer) -> UnsafeRawPointer {
    #if _ptrauth(_arm64e)
      // An Apple user-space address fits in 47 bits (MACH_VM_MAX_ADDRESS 0x7FFFFE000000); the code
      // is in the bits above.
      let addressBits: UInt = (1 << 47) - 1
      return UnsafeRawPointer(bitPattern: UInt(bitPattern: pointer) & addressBits) ?? pointer
    #else
      return pointer
    #endif
  }

  /// The field offset vector, one `UInt32` per field for a struct; `nil` when it has none.
  private static func fieldOffsets(of metadata: UnsafeRawPointer, descriptor: UnsafeRawPointer)
    -> UnsafePointer<UInt32>?
  {
    let words = Int(descriptor.load(fromByteOffset: fieldOffsetVectorOffset, as: UInt32.self))
    guard words > 0 else { return nil }
    return (metadata + words * MemoryLayout<UnsafeRawPointer>.size)
      .assumingMemoryBound(to: UInt32.self)
  }

  /// Where a 32-bit relative pointer at `address` points, or `nil` for a null one. A symbolic
  /// reference's operand follows its one-byte kind, so it may be unaligned.
  private static func relativeTarget(at address: UnsafeRawPointer) -> UnsafeRawPointer? {
    let offset = Int(address.loadUnaligned(as: Int32.self))
    return offset == 0 ? nil : address + offset
  }

  /// Whether a field's mangled type name is `RemoteState<Value>`: a symbolic reference to its
  /// descriptor, then its argument and `G`, so `RemoteState<Value>?` (ending `Sg`) is not.
  private static func namesRemoteState(_ mangledName: UnsafeRawPointer) -> Bool {
    let name = mangledName.assumingMemoryBound(to: UInt8.self)
    let referenced: UnsafeRawPointer? =
      switch name[0] {
      case directSymbolicReference: relativeTarget(at: mangledName + 1)
      case indirectSymbolicReference:
        relativeTarget(at: mangledName + 1).map { unsigned($0.load(as: UnsafeRawPointer.self)) }
      default: nil
      }
    guard referenced == remoteStateDescriptor else { return false }
    return lastByte(ofMangledName: name) == boundGenericEnd
  }

  /// The last byte of a mangled name, stepping over symbolic references, whose operands may hold 0.
  private static func lastByte(ofMangledName name: UnsafePointer<UInt8>) -> UInt8 {
    var index = 0
    var last: UInt8 = 0
    while name[index] != 0 {
      last = name[index]
      index += 1 + operandLength(of: name[index])
    }
    return last
  }

  /// How many bytes follow `byte` as its symbolic reference's operand: none for a plain byte.
  private static func operandLength(of byte: UInt8) -> Int {
    switch byte {
    case relativeSymbolicReferences: MemoryLayout<Int32>.size
    case absoluteSymbolicReferences: MemoryLayout<UnsafeRawPointer>.size
    default: 0
    }
  }
}

/// One stored property of a struct: its name, byte offset, and whether it is a ``RemoteState``.
struct RemoteStoredField {
  let name: String
  let offset: Int
  let isRemoteState: Bool
}
