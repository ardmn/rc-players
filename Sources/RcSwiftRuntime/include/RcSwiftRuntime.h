#ifndef RC_SWIFT_RUNTIME_H
#define RC_SWIFT_RUNTIME_H

/// Swift runtime calls that need clang's pointer authentication on arm64e. The enum value
/// witnesses are called as Swift's own C++ interop header calls them
/// (swift/lib/PrintAsClang/PrintSwiftToClangCoreScaffold.cpp); `metadata` is the enum's metadata.

/// The case of `value`: payload cases first, in declaration order, then the empty ones.
unsigned rc_swift_enum_tag(const void *_Nonnull value, const void *_Nonnull metadata);

/// Clears the tag from `value`, leaving only its payload at offset 0.
void rc_swift_enum_project_payload(void *_Nonnull value, const void *_Nonnull metadata);

/// Stores `tag` back into a projected `value`.
void rc_swift_enum_inject_tag(void *_Nonnull value, unsigned tag, const void *_Nonnull metadata);

/// `pointer` without its pointer-authentication code, as metadata stores a type descriptor.
const void *_Nonnull rc_swift_strip_pointer_auth(const void *_Nonnull pointer);

#endif
