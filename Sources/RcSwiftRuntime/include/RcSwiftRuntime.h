#ifndef RC_SWIFT_RUNTIME_H
#define RC_SWIFT_RUNTIME_H

/// `pointer` without its pointer-authentication code, as type metadata stores a type descriptor.
/// Only clang can strip it on arm64e; elsewhere it is `pointer`.
const void *_Nonnull rc_swift_strip_pointer_auth(const void *_Nonnull pointer);

#endif
