#include "RcSwiftRuntime.h"

#include <stddef.h>
#include <stdint.h>

// Swift ABI at swift-6.4.2-RELEASE: the value witness table and its enum witnesses
// (include/swift/ABI/ValueWitness.def:102-292, ValueWitnessTable.h:95-108 and 245-262), and their
// signing on arm64e (Runtime/Config.h:279-280, MetadataValues.h:1722-1724).
#if defined(__arm64e__) && __has_include(<ptrauth.h>)
#include <ptrauth.h>
#define RC_VALUE_WITNESS(discriminator) __ptrauth(ptrauth_key_function_pointer, 1, discriminator)
#else
#define RC_VALUE_WITNESS(discriminator)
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

/// The table is the word before the metadata's address point (Metadata.h:151-154).
static const EnumValueWitnessTable *enumWitnesses(const void *metadata) {
  return ((const EnumValueWitnessTable *const *)metadata)[-1];
}

// `swift_projectBox`, `swift_allocBox` (Swift calling convention) and `swift_release`
// (Runtime/HeapObject.h:95-108, 170-178, 343-347).
extern void *swift_projectBox(const void *object);
extern __attribute__((swiftcall)) RcSwiftBox swift_allocBox(const void *metadata);
extern void swift_release(const void *object);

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

void *rc_swift_project_box(const void *box) { return swift_projectBox(box); }

RcSwiftBox rc_swift_alloc_box(const void *metadata) { return swift_allocBox(metadata); }

void rc_swift_release(const void *object) { swift_release(object); }
