#ifndef RC_SWIFT_RUNTIME_H
#define RC_SWIFT_RUNTIME_H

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

/// The value inside the box an indirect enum case holds.
void *_Nonnull rc_swift_project_box(const void *_Nonnull box);

/// A new box: the heap object, retained once, and its uninitialized value.
typedef struct {
  const void *_Nonnull object;
  void *_Nonnull buffer;
} RcSwiftBox;

/// A new box for a value of type `metadata`.
RcSwiftBox rc_swift_alloc_box(const void *_Nonnull metadata);

/// Releases one reference to the heap object `object`.
void rc_swift_release(const void *_Nonnull object);

#endif
