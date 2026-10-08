import Foundation

/// Caches the first non-nil result of `read`; while the value is unknown, every `get` reads again.
/// The lock guards only the stored value, never the read, so a stalled read never blocks other
/// callers. Two threads may both read the first time; the first known value stored wins, and a read
/// that ends after it (with a different value or none) returns the stored value instead.
final class CachedValue<T>: @unchecked Sendable {
    private let read: () -> T?
    private let lock = NSLock()
    private var value: T?

    init(_ read: @escaping () -> T?) {
        self.read = read
    }

    func get() -> T? {
        lock.lock()
        let cached = value
        lock.unlock()
        if let cached { return cached }
        let fresh = read()
        lock.lock()
        defer { lock.unlock() }
        // Another caller may have stored a value while this one was reading, even if this read failed.
        if let stored = value { return stored }
        value = fresh
        return fresh
    }
}
