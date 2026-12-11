#ifndef RC_SWIFT_ENUM_WITNESSES_H
#define RC_SWIFT_ENUM_WITNESSES_H

/// The three enum value witnesses of a Swift enum type, called as Swift's own C++ interop header
/// calls them (swift/lib/PrintAsClang/PrintSwiftToClangCoreScaffold.cpp), so that Swift code can
/// reach a case's payload without knowing the enum's layout. `metadata` is the enum's type metadata.

/// The case of `value`: payload cases first, in declaration order, then the empty ones.
unsigned rc_swift_enum_tag(const void *_Nonnull value, const void *_Nonnull metadata);

/// Clears the tag from `value`, leaving only its payload at offset 0.
void rc_swift_enum_project_payload(void *_Nonnull value, const void *_Nonnull metadata);

/// Stores `tag` back into a projected `value`.
void rc_swift_enum_inject_tag(void *_Nonnull value, unsigned tag, const void *_Nonnull metadata);

#endif
