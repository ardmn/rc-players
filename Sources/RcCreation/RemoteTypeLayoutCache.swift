#if canImport(Darwin)
  import Darwin
#elseif canImport(Glibc)
  import Glibc
#elseif canImport(Musl)
  import Musl
#endif

/// Each view type's layout, read once per process and shared by every writer, as SwiftUI's
/// `DynamicPropertyCache` keeps its fields under a lock (OpenSwiftUI DynamicProperty.swift:196).
final class RemoteTypeLayoutCache: @unchecked Sendable {
  static let shared = RemoteTypeLayoutCache()

  /// Guards `layoutsByType`; never destroyed, as `shared` lives for the process.
  private let mutex = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)
  private var layoutsByType: [ObjectIdentifier: RemoteTypeLayout] = [:]

  private init() {
    mutex.initialize(to: pthread_mutex_t())
    pthread_mutex_init(mutex, nil)
  }

  func layout(of type: Any.Type) -> RemoteTypeLayout {
    let key = ObjectIdentifier(type)
    if let cached = locked({ layoutsByType[key] }) { return cached }
    // Read outside the lock: two threads may both read a new type, and both get the same layout.
    let layout = RemoteTypeLayout(of: type)
    locked { layoutsByType[key] = layout }
    return layout
  }

  private func locked<Result>(_ body: () -> Result) -> Result {
    pthread_mutex_lock(mutex)
    defer { pthread_mutex_unlock(mutex) }
    return body()
  }
}
