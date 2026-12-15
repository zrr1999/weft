import Observation

/// Reads the live model now and schedules one refresh after its next write. Views can
/// then read again, or stop watching while hidden. A pending refresh never retains the
/// owner. Use the callback parameter instead of capturing the owner in the closure.
@MainActor
public func observeNextChange<Owner: AnyObject & Sendable, Value>(
    for owner: Owner, _ read: @MainActor () -> Value,
    onChange: @escaping @MainActor (Owner) -> Void
) -> Value {
    withObservationTracking(read) { [weak owner] in
        Task { @MainActor in
            if let owner { onChange(owner) }
        }
    }
}

/// Calls `apply` with what `read` returns now, then again whenever that value changes, for as
/// long as the app runs. Observation reports a change on every write to a stored property, and
/// SidebarStore.settings is one struct: an observer of `settings.httpsOnly` fires on any settings
/// write. Unchanged values stop here, so a side effect (a Chromium preference) runs only for a
/// real change, not on every write during onboarding or at quit (#36).
@MainActor
public func observeChanges<Value: Equatable>(of read: @escaping @MainActor () -> Value,
                                             apply: @escaping @MainActor (Value) -> Void) {
    var last: Value?
    func track() {
        let value = withObservationTracking(read) {
            Task { @MainActor in track() }
        }
        if value != last {
            last = value
            apply(value)
        }
    }
    track()
}
