import Foundation

public final class LockedBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: T

    public init(_ value: T) {
        self._value = value
    }

    public var value: T {
        get { lock.withLock { _value } }
        set { lock.withLock { _value = newValue } }
    }

    public func withLock<R>(_ body: (inout T) -> R) -> R {
        lock.withLock { body(&_value) }
    }
}

public final class MutableClock: @unchecked Sendable {
    private let box: LockedBox<Date>

    public init(_ initial: Date) {
        self.box = LockedBox(initial)
    }

    public var now: Date {
        get { box.value }
        set { box.value = newValue }
    }

    public func advance(by seconds: TimeInterval) {
        box.withLock { $0 = $0.addingTimeInterval(seconds) }
    }
}
