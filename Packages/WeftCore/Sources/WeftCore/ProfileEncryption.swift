/// The markers are inside Weft's own Chromium root. The presence of a separate
/// Cra installation must never grant access to its Keychain item.
public enum ProfileEncryption: Equatable {
    case development
    case keychain
    case migrate(fromLegacyItem: Bool, createIfMissing: Bool)
    case unavailable

    public static func plan(weft: Bool, legacy: Bool, pending: Bool, signed: Bool,
                            matchingEngine: @autoclosure () -> Bool, profileIsFree: Bool) -> Self {
        if !signed && !weft && !legacy && !pending { return .development }
        guard matchingEngine() else { return .unavailable }
        if weft { return .keychain }
        guard signed && profileIsFree else { return .unavailable }
        // Once even one database may have committed, a replacement key would lose that data.
        return .migrate(fromLegacyItem: legacy, createIfMissing: !pending)
    }
}
