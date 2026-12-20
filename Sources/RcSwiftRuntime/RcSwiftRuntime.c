#include "RcSwiftRuntime.h"

#include <stddef.h>
#include <stdint.h>

// Swift ABI at swift-6.4.2-RELEASE: the value witness table and its enum witnesses
// (include/swift/ABI/ValueWitness.def:102-292, ValueWitnessTable.h:95-108 and 245-262), and their
// signing on arm64e (Runtime/Config.h:279-280, MetadataValues.h:1722-1724).
#if defined(__arm64e__) && __has_include(<ptrauth.h>)
#include <ptrauth.h>
#define RC_VALUE_WITNESS(discriminator) __ptrauth(ptrauth_key_function_pointer, 1, discriminator)
// The metadata's table pointer: process-independent data key, address-diversified, 0x2e3f
// (lib/IRGen/IRGen.cpp:971-973, include/swift/ABI/MetadataValues.h:1700-1703).
#define RC_VALUE_WITNESS_TABLE __ptrauth(ptrauth_key_process_independent_data, 1, 0x2e3f)
#else
#define RC_VALUE_WITNESS(discriminator)
#define RC_VALUE_WITNESS_TABLE
#endif

typedef struct {
  void *requiredFunctions[8];
  size_t size;
  size_t stride;
  uint32_t flags;
  uint32_t extraInhabitantCount;
  unsigned (*RC_VALUE_WITNESS(0xa3b5) getEnumTag)(const void *value, const void *metadata);
  void (*RC_VALUE_WITNESS(0x041d) destructiveProjectEnumData)(void *value, const void *metadata);
  void (*RC_VALUE_WITNESS(0xb2e4) destructiveInjectEnumTag)(
      void *value, unsigned tag, const void *metadata);
} EnumValueWitnessTable;

/// The table is the word before the metadata's address point (Metadata.h:151-154), signed on
/// arm64e, so reading it through this type authenticates it as Swift does
/// (lib/IRGen/GenMeta.cpp:5890-5900).
static const EnumValueWitnessTable *enumWitnesses(const void *metadata) {
  return ((const EnumValueWitnessTable *RC_VALUE_WITNESS_TABLE const *)metadata)[-1];
}

/// A box and its value, as `swift_makeBoxUnique` returns them (Runtime/HeapObject.h:95-98).
typedef struct {
  void *object;
  void *buffer;
} BoxPair;

// Swift calling convention; available in every Swift runtime (Runtime/HeapObject.h:110-117,
// RuntimeFunctions.def:59-67 marks it AlwaysAvailable).
extern __attribute__((swiftcall)) BoxPair swift_makeBoxUnique(
    void *buffer, const void *type, size_t alignMask);

const void *rc_swift_strip_pointer_auth(const void *pointer) {
#if defined(__arm64e__) && __has_include(<ptrauth.h>)
  // `__ptrauth_swift_type_descriptor` signs with the process-independent data key
  // (swift/include/swift/Runtime/Config.h:283-285 at swift-6.4.2-RELEASE).
  return ptrauth_strip(pointer, ptrauth_key_process_independent_data);
#else
  return pointer;
#endif
}

unsigned rc_swift_enum_tag(const void *value, const void *metadata) {
  return enumWitnesses(metadata)->getEnumTag(value, metadata);
}

void rc_swift_enum_project_payload(void *value, const void *metadata) {
  enumWitnesses(metadata)->destructiveProjectEnumData(value, metadata);
}

void rc_swift_enum_inject_tag(void *value, unsigned tag, const void *metadata) {
  enumWitnesses(metadata)->destructiveInjectEnumTag(value, tag, metadata);
}

void *rc_swift_make_box_unique(void *field, const void *payload, size_t alignMask) {
  return swift_makeBoxUnique(field, payload, alignMask).buffer;
}
