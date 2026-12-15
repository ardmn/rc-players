#include "RcSwiftRuntime.h"

#if defined(__arm64e__) && __has_include(<ptrauth.h>)
#include <ptrauth.h>
#endif

const void *rc_swift_strip_pointer_auth(const void *pointer) {
#if defined(__arm64e__) && __has_include(<ptrauth.h>)
  // `__ptrauth_swift_type_descriptor` signs with the process-independent data key
  // (swift/include/swift/Runtime/Config.h:283-285 at swift-6.4.2-RELEASE).
  return ptrauth_strip(pointer, ptrauth_key_process_independent_data);
#else
  return pointer;
#endif
}
