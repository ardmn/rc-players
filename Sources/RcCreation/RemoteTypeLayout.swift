#if RemoteState
  import RcSwiftRuntime

  /// A struct's stored fields and an enum's case payloads, as SwiftUI finds dynamic properties.
  // From the Swift ABI at swift-6.4.2-RELEASE, following without copying Compute's walk (https://github.com/jcmosc/Compute/blob/a2e67d1c/Sources/ComputeCxx/Swift/Metadata.cpp#L520-L575).
  enum RemoteTypeLayout {
    /// The offset and type of each stored field of `type`, in declaration order. Empty for a type
    /// that is not a struct, or a struct built with `-disable-reflection-metadata`: its descriptor
    /// has no field records (`isReflectable`, Metadata.h:4062).
    static func storedFields(of type: Any.Type) -> [RemoteStoredField] {
      let metadata = unsafeBitCast(type, to: UnsafeRawPointer.self)
      guard metadata.load(as: UInt.self) == structMetadataKind else { return [] }
      let descriptor = typeDescriptor(ofMetadata: metadata)
      let offsetVectorWords = Int(
        descriptor.load(fromByteOffset: fieldOffsetVectorOffset, as: UInt32.self))
      guard offsetVectorWords > 0 else { return [] }
      let offsets = (metadata + offsetVectorWords * wordSize).assumingMemoryBound(to: UInt32.self)
      return fieldRecords(metadata: metadata, descriptor: descriptor).enumerated().map {
        index, record in
        RemoteStoredField(offset: Int(offsets[index]), type: record.type)
      }
    }

    /// The payload cases of enum `type`, each with its tag and the elements of its payload: the
    /// payload itself, or each element of a tuple payload, as SwiftUI's `DynamicPropertyCache`
    /// reads them. Empty for a type that is not an enum.
    static func casePayloads(of type: Any.Type) -> [RemoteEnumCase] {
      let metadata = unsafeBitCast(type, to: UnsafeRawPointer.self)
      guard metadata.load(as: UInt.self) == enumMetadataKind else { return [] }
      let descriptor = typeDescriptor(ofMetadata: metadata)
      // A tag indexes the field records, payload cases first (ReflectionMirror.cpp:587-592,
      // GenReflection.cpp:1062-1068).
      return fieldRecords(metadata: metadata, descriptor: descriptor).enumerated().compactMap {
        tag, record in
        record.type.map { payload in
          RemoteEnumCase(
            tag: UInt32(tag), payload: payload, isIndirect: record.isIndirect,
            elements: elements(of: payload))
        }
      }
    }

    /// `MetadataKind::Struct`, `Enum` and `Tuple`: 0, 1 and 1 | `MetadataKindIsRuntimePrivate`,
    /// each with `MetadataKindIsNonHeap` (MetadataKind.def:44-62, MetadataValues.h:87-96).
    private static let structMetadataKind: UInt = 0x200
    private static let enumMetadataKind: UInt = 0x201
    private static let tupleMetadataKind: UInt = 0x301
    private static let wordSize = MemoryLayout<UnsafeRawPointer>.size
    /// `TargetStructDescriptor` and `TargetEnumDescriptor`: `Flags`, `Parent`, `Name`,
    /// `AccessFunctionPtr`, `Fields`, then two more 32-bit fields (Metadata.h:3096-3099,
    /// 4046-4060, 4832-4836, 4995-4998).
    private static let fieldDescriptorOffset = 16
    private static let fieldOffsetVectorOffset = 24
    /// `TargetFieldDescriptor`: `MangledTypeName`, `Superclass`, `Kind`, `FieldRecordSize`,
    /// `NumFields`, then the records (Records.h:181-194).
    private static let recordSizeOffset = 10
    private static let recordCountOffset = 12
    private static let recordsOffset = 16
    /// `TargetFieldRecord`: `Flags`, then the relative `MangledTypeName` (Records.h:87-90).
    private static let recordTypeNameOffset = 4
    /// `FieldRecordFlags::IsIndirectCase` (Records.h:36).
    private static let indirectCaseFlag: UInt32 = 0x1
    /// A value type's generic arguments follow its kind and descriptor words
    /// (TypeMetadata.rst:72-75).
    private static let genericArgumentsOffset = 2 * wordSize
    /// `TargetTupleTypeMetadata`: kind, `NumElements`, `Labels`, then two words per element, its
    /// type and its offset, which is 32 bits off Apple platforms (Metadata.h:1766-1803).
    private static let tupleElementCountOffset = wordSize
    private static let tupleElementsOffset = 3 * wordSize
    private static let tupleElementSize = 2 * wordSize

    /// The descriptor word after the kind, which arm64e signs (`TargetValueMetadata::Description`,
    /// Metadata.h:1346; `__ptrauth_swift_type_descriptor`, Config.h:283-285).
    private static func typeDescriptor(ofMetadata metadata: UnsafeRawPointer) -> UnsafeRawPointer {
      rc_swift_strip_pointer_auth(
        metadata.load(fromByteOffset: wordSize, as: UnsafeRawPointer.self))
    }

    /// One field record: its type, unless the runtime could not resolve it or it is a case without
    /// a payload, and whether it is an indirect case.
    private struct FieldRecord {
      let type: Any.Type?
      let isIndirect: Bool
    }

    private static func fieldRecords(
      metadata: UnsafeRawPointer, descriptor: UnsafeRawPointer
    ) -> [FieldRecord] {
      guard let records = relativeTarget(at: descriptor + fieldDescriptorOffset) else { return [] }
      let recordSize = Int(records.load(fromByteOffset: recordSizeOffset, as: UInt16.self))
      let count = Int(records.load(fromByteOffset: recordCountOffset, as: UInt32.self))
      return (0..<count).map { (index) -> FieldRecord in
        let record = records + recordsOffset + index * recordSize
        return FieldRecord(
          type: fieldType(record: record, metadata: metadata, descriptor: descriptor),
          isIndirect: record.load(as: UInt32.self) & indirectCaseFlag != 0)
      }
    }

    /// A payload's elements: each of a tuple's, or the payload itself at offset 0.
    private static func elements(of payload: Any.Type) -> [RemoteStoredField] {
      let metadata = unsafeBitCast(payload, to: UnsafeRawPointer.self)
      guard metadata.load(as: UInt.self) == tupleMetadataKind else {
        return [RemoteStoredField(offset: 0, type: payload)]
      }
      let count = Int(metadata.load(fromByteOffset: tupleElementCountOffset, as: UInt.self))
      return (0..<count).map { (index) -> RemoteStoredField in
        let element = metadata + tupleElementsOffset + index * tupleElementSize
        return RemoteStoredField(
          offset: Int(element.load(fromByteOffset: wordSize, as: UInt32.self)),
          type: unsafeBitCast(element.load(as: UnsafeRawPointer.self), to: Any.Type.self))
      }
    }

    /// Where a 32-bit relative pointer at `address` points, or `nil` for a null one.
    private static func relativeTarget(at address: UnsafeRawPointer) -> UnsafeRawPointer? {
      let offset = Int(address.load(as: Int32.self))
      return offset == 0 ? nil : address + offset
    }

    /// The type of the field `record` describes in its owner's generic context, as Compute resolves
    /// it (Metadata.cpp:380-383); `nil` when the runtime cannot, or the record has no type.
    private static func fieldType(
      record: UnsafeRawPointer, metadata: UnsafeRawPointer, descriptor: UnsafeRawPointer
    ) -> Any.Type? {
      guard
        let mangledName = relativeTarget(at: record + recordTypeNameOffset)?
          .assumingMemoryBound(to: UInt8.self),
        mangledName[0] != 0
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

  /// One stored property of a struct, or one element of an enum case's payload: its byte offset,
  /// and its type unless the runtime could not resolve it.
  struct RemoteStoredField {
    let offset: Int
    let type: Any.Type?
  }

  /// An enum case with a payload: the tag the enum's witnesses use for it, whether its payload is
  /// boxed (`indirect`), and the payload's elements.
  struct RemoteEnumCase {
    let tag: UInt32
    let payload: Any.Type
    let isIndirect: Bool
    let elements: [RemoteStoredField]
  }

  /// Where a type keeps its ``RemoteState`` properties: a struct's fields, or the payload elements
  /// of each enum case.
  struct RemoteStateLayout {
    private let fields: [RemoteStateField]
    /// The ``RemoteState`` fields of each enum case's payload, and the payload's type if it is boxed.
    private let casesByTag: [UInt32: (boxedPayload: Any.Type?, fields: [RemoteStateField])]

    init(of type: Any.Type) {
      fields = Self.stateFields(RemoteTypeLayout.storedFields(of: type))
      casesByTag = RemoteTypeLayout.casePayloads(of: type).reduce(into: [:]) {
        (cases, enumCase) -> Void in
        let fields = Self.stateFields(enumCase.elements)
        if !fields.isEmpty {
          cases[enumCase.tag] = (enumCase.isIndirect ? enumCase.payload : nil, fields)
        }
      }
    }

    /// Gives each ``RemoteState`` in `value`, of `type`, new storage declared by `writer`. An enum's
    /// payload is projected out first and its tag put back after, as SwiftUI updates an enum view's
    /// properties: the tag may sit in the payload's spare bits (TypeLayout.rst:220-245).
    func install(in value: UnsafeMutableRawPointer, of type: Any.Type, by writer: RemoteWriter)
      throws(RemoteEncodingError)
    {
      for field in fields { try field.type.install(at: value + field.offset, by: writer) }
      if casesByTag.isEmpty { return }
      let metadata = unsafeBitCast(type, to: UnsafeRawPointer.self)
      let tag = rc_swift_enum_tag(value, metadata)
      guard let payload = casesByTag[tag] else { return }
      rc_swift_enum_project_payload(value, metadata)
      defer { rc_swift_enum_inject_tag(value, tag, metadata) }
      let storage = payload.boxedPayload.map { boxed in Self.unshareBox(at: value, holding: boxed) }
      for field in payload.fields {
        try field.type.install(at: (storage ?? value) + field.offset, by: writer)
      }
    }

    /// Gives the boxed payload at `field` a box of its own and returns its value: every copy of an
    /// indirect case shares one box, which installing state must not write.
    private static func unshareBox(at field: UnsafeMutableRawPointer, holding payload: Any.Type)
      -> UnsafeMutableRawPointer
    {
      rc_swift_make_box_unique(
        field, unsafeBitCast(payload, to: UnsafeRawPointer.self), alignmentMask(of: payload))
    }

    /// The mask `swift_makeBoxUnique` rounds a box's header up with: `Payload`'s alignment less one.
    private static func alignmentMask<Payload>(of type: Payload.Type) -> Int {
      MemoryLayout<Payload>.alignment - 1
    }

    private static func stateFields(_ fields: [RemoteStoredField]) -> [RemoteStateField] {
      fields.compactMap { field in
        (field.type as? any RemoteStateProperty.Type).map {
          RemoteStateField(offset: field.offset, type: $0)
        }
      }
    }
  }

  /// A ``RemoteState`` field: its byte offset in its owner and its type.
  struct RemoteStateField {
    let offset: Int
    let type: any RemoteStateProperty.Type
  }
#endif
