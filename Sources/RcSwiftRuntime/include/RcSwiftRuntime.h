#ifndef RC_SWIFT_RUNTIME_H
#define RC_SWIFT_RUNTIME_H

#include <stddef.h>

/// `pointer` without its pointer-authentication code, as type metadata stores a type descriptor.
/// Only clang can strip it on arm64e; elsewhere it is `pointer`.
const void *_Nonnull rc_swift_strip_pointer_auth(const void *_Nonnull pointer);

/// The case tag of the enum `value` of type `metadata`, which indexes its field records.
unsigned rc_swift_enum_tag(const void *_Nonnull value, const void *_Nonnull metadata);

/// Leaves only the payload in `value`, at its start, clearing tag bits the enum keeps in the
/// payload's spare bits. Restore the enum with `rc_swift_enum_inject_tag`.
void rc_swift_enum_project_payload(void *_Nonnull value, const void *_Nonnull metadata);

/// Puts `tag` back into `value` after `rc_swift_enum_project_payload`.
void rc_swift_enum_inject_tag(void *_Nonnull value, unsigned tag, const void *_Nonnull metadata);

/// The value of the box at `field`, an indirect enum case's payload of type `payload`. Unless
/// `field` holds the box's only reference, the payload is first copied into a new box stored in
/// `field`, and `field`'s reference to the shared box is released.
void *_Nonnull rc_swift_make_box_unique(
    void *_Nonnull field, const void *_Nonnull payload, size_t alignMask);

#endif
