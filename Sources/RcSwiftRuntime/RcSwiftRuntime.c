#include "RcSwiftRuntime.h"

#include <stddef.h>

#if defined(__arm64e__) && __has_include(<ptrauth.h>)
#include <ptrauth.h>
#else
#define __ptrauth_swift_value_witness_function_pointer(discriminator)
#endif

// swift/include/swift/ABI/MetadataValues.h SpecialPointerAuthDiscriminators.
#define VALUE_WITNESS_TABLE_DISCRIMINATOR 0x2e3f
#define GET_ENUM_TAG_DISCRIMINATOR 0xa3b5
#define DESTRUCTIVE_PROJECT_ENUM_DATA_DISCRIMINATOR 0x041d
#define DESTRUCTIVE_INJECT_ENUM_TAG_DISCRIMINATOR 0xb2e4

/// swift/include/swift/ABI/ValueWitness.def: the eight required witness functions, the layout
/// fields, then the enum witnesses. Only the enum witnesses are called.
typedef struct {
  const void *requiredFunctions[8];
  size_t size;
  size_t stride;
  unsigned flags;
  unsigned extraInhabitantCount;
  unsigned (*__ptrauth_swift_value_witness_function_pointer(GET_ENUM_TAG_DISCRIMINATOR)
                getEnumTag)(const void *value, const void *metadata);
  void (*__ptrauth_swift_value_witness_function_pointer(
      DESTRUCTIVE_PROJECT_ENUM_DATA_DISCRIMINATOR) destructiveProjectEnumData)(void *value,
                                                                              const void *metadata);
  void (*__ptrauth_swift_value_witness_function_pointer(
      DESTRUCTIVE_INJECT_ENUM_TAG_DISCRIMINATOR) destructiveInjectEnumTag)(void *value,
                                                                          unsigned tag,
                                                                          const void *metadata);
} EnumValueWitnessTable;

/// The table the word before `metadata` points to, signed on arm64e against its own address.
static const EnumValueWitnessTable *witnesses(const void *metadata) {
  const void *const *slot = (const void *const *)metadata - 1;
#if defined(__arm64e__) && __has_include(<ptrauth.h>)
  return (const EnumValueWitnessTable *)ptrauth_auth_data(
      *slot, ptrauth_key_process_independent_data,
      ptrauth_blend_discriminator(slot, VALUE_WITNESS_TABLE_DISCRIMINATOR));
#else
  return (const EnumValueWitnessTable *)*slot;
#endif
}

unsigned rc_swift_enum_tag(const void *value, const void *metadata) {
  return witnesses(metadata)->getEnumTag(value, metadata);
}

void rc_swift_enum_project_payload(void *value, const void *metadata) {
  witnesses(metadata)->destructiveProjectEnumData(value, metadata);
}

void rc_swift_enum_inject_tag(void *value, unsigned tag, const void *metadata) {
  witnesses(metadata)->destructiveInjectEnumTag(value, tag, metadata);
}

const void *rc_swift_strip_pointer_auth(const void *pointer) {
#if defined(__arm64e__) && __has_include(<ptrauth.h>)
  // swift/Runtime/Config.h `__ptrauth_swift_type_descriptor`: a process-independent data key.
  return ptrauth_strip(pointer, ptrauth_key_process_independent_data);
#else
  return pointer;
#endif
}
