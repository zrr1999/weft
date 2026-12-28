import CryptoKit
import Foundation

/// Re-encrypts Chromium's `Secure Preferences` protection hashes when Weft moves a
/// profile from one Safe Storage key to another.
///
/// Chromium tracks extensions and settings with `*_encrypted_hash` entries under
/// `protection.macs`, sealed by `protection.super_encrypted_hash` (SHA-256 of the pruned
/// encrypted-hash subtree) and `protection.super_mac` (HMAC-SHA256 of the pruned full
/// `protection.macs` dictionary, prefixed by macOS's `IOPlatformUUID`). Leaving these
/// hashes on the previous key causes Chromium's `PrefHashFilter` to reset tracked
/// preferences—including installed extensions—on the first launch after key upgrade.
public enum SecurePreferencesEncryption {
    public enum MigrationResult: Equatable, Sendable {
        case unchanged
        case migrated(Data)
        case failed
    }

    private static let encryptedHashSuffix = "_encrypted_hash"

    public static func migrate(
        _ data: Data,
        deviceID: String?,
        hmacSeed: Data = Data(),
        decryptOld: (Data) -> Data?,
        decryptNew: (Data) -> Data?,
        encryptNew: (Data) -> Data
    ) -> MigrationResult {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return .failed
        }
        guard let rawProtection = root["protection"] else { return .unchanged }
        guard var protection = rawProtection as? [String: Any],
              let protectionRange = topLevelValueRange(forKey: "protection", in: data) else {
            return .failed
        }

        let oldMacs: [String: Any]
        if let rawMacs = protection["macs"] {
            guard let dict = rawMacs as? [String: Any] else { return .failed }
            oldMacs = dict
        } else {
            oldMacs = [:]
        }

        let oldSuperHash: String?
        if let rawSuperHash = protection["super_encrypted_hash"] {
            guard let string = rawSuperHash as? String else { return .failed }
            oldSuperHash = string
        } else {
            oldSuperHash = nil
        }

        let oldSuperMac: String?
        if let rawSuperMac = protection["super_mac"] {
            guard let string = rawSuperMac as? String else { return .failed }
            oldSuperMac = string
        } else {
            oldSuperMac = nil
        }

        guard let leafCount = countEncryptedLeaves(in: oldMacs) else { return .failed }
        if leafCount == 0 && oldSuperHash == nil { return .unchanged }

        if let oldSuperHash {
            guard let superBlob = Data(base64Encoded: oldSuperHash),
                  let oldEncJSON = canonicalJSON(encryptedHashSubtree(of: oldMacs)) else {
                return .failed
            }
            let expectedOldDigest = Data(SHA256.hash(data: oldEncJSON))
            if decryptNew(superBlob) == expectedOldDigest {
                guard allEncryptedLeavesDecrypt(in: oldMacs, using: decryptNew) else { return .failed }
                return .unchanged
            }
            guard decryptOld(superBlob) == expectedOldDigest else { return .failed }
        } else if allEncryptedLeavesDecrypt(in: oldMacs, using: decryptNew) {
            return .unchanged
        }

        guard let newMacs = reencryptLeaves(in: oldMacs, decryptOld: decryptOld, encryptNew: encryptNew) else {
            return .failed
        }
        if protection["macs"] != nil {
            protection["macs"] = newMacs
        }

        if oldSuperHash != nil {
            guard let newEncJSON = canonicalJSON(encryptedHashSubtree(of: newMacs)) else { return .failed }
            let newSuperDigest = Data(SHA256.hash(data: newEncJSON))
            let newSuperBlob = encryptNew(newSuperDigest)
            guard newSuperBlob.count > 3 else { return .failed }
            protection["super_encrypted_hash"] = newSuperBlob.base64EncodedString()
        }

        if let oldSuperMac,
           let oldFullJSON = canonicalJSON(prunedDictionary(oldMacs)),
           let newFullJSON = canonicalJSON(prunedDictionary(newMacs)),
           let updated = updatedSuperMac(
               existing: oldSuperMac,
               oldMacsJSON: oldFullJSON,
               newMacsJSON: newFullJSON,
               deviceID: deviceID,
               hmacSeed: hmacSeed
           ) {
            protection["super_mac"] = updated
        }

        // Splice only the top-level `"protection"` value so every other preference stays
        // byte-for-byte intact (Foundation's JSONSerialization rewrites `1.0` as `1`, which
        // would alter Chromium's typed hash of double-valued tracked preferences).
        guard let newProtectionData = canonicalJSON(protection) else {
            return .failed
        }

        var output = Data()
        output.reserveCapacity(data.count - protectionRange.count + newProtectionData.count)
        output.append(data.prefix(protectionRange.lowerBound))
        output.append(newProtectionData)
        output.append(data.dropFirst(protectionRange.upperBound))
        return .migrated(output)
    }

    // MARK: - Encrypted leaf traversal

    private static func countEncryptedLeaves(in dict: [String: Any]) -> Int? {
        var total = 0
        for (key, value) in dict {
            if key.hasSuffix(encryptedHashSuffix) {
                if value is String {
                    total += 1
                } else if let split = value as? [String: Any] {
                    for subValue in split.values {
                        guard subValue is String else { return nil }
                        total += 1
                    }
                } else {
                    return nil
                }
            } else if let sub = value as? [String: Any] {
                guard let count = countEncryptedLeaves(in: sub) else { return nil }
                total += count
            }
        }
        return total
    }

    private static func decryptDigest(_ encoded: String, using decrypt: (Data) -> Data?) -> Data? {
        guard let blob = Data(base64Encoded: encoded),
              let plain = decrypt(blob),
              plain.count == SHA256.Digest.byteCount else {
            return nil
        }
        return plain
    }

    private static func allEncryptedLeavesDecrypt(in dict: [String: Any], using decrypt: (Data) -> Data?) -> Bool {
        for (key, value) in dict {
            if key.hasSuffix(encryptedHashSuffix) {
                if let encoded = value as? String {
                    guard decryptDigest(encoded, using: decrypt) != nil else { return false }
                } else if let split = value as? [String: Any] {
                    for subValue in split.values {
                        guard let encoded = subValue as? String,
                              decryptDigest(encoded, using: decrypt) != nil else { return false }
                    }
                } else {
                    return false
                }
            } else if let sub = value as? [String: Any] {
                guard allEncryptedLeavesDecrypt(in: sub, using: decrypt) else { return false }
            }
        }
        return true
    }

    private static func reencryptLeaves(
        in dict: [String: Any],
        decryptOld: (Data) -> Data?,
        encryptNew: (Data) -> Data
    ) -> [String: Any]? {
        var out: [String: Any] = [:]
        out.reserveCapacity(dict.count)
        for (key, value) in dict {
            if key.hasSuffix(encryptedHashSuffix) {
                if let encoded = value as? String {
                    guard let replaced = reencryptSingle(encoded, decryptOld: decryptOld, encryptNew: encryptNew) else {
                        return nil
                    }
                    out[key] = replaced
                } else if let split = value as? [String: Any] {
                    var newSplit: [String: Any] = [:]
                    newSplit.reserveCapacity(split.count)
                    for (subKey, subValue) in split {
                        guard let encoded = subValue as? String,
                              let replaced = reencryptSingle(encoded, decryptOld: decryptOld, encryptNew: encryptNew) else {
                            return nil
                        }
                        newSplit[subKey] = replaced
                    }
                    out[key] = newSplit
                } else {
                    return nil
                }
            } else if let sub = value as? [String: Any] {
                guard let replaced = reencryptLeaves(in: sub, decryptOld: decryptOld, encryptNew: encryptNew) else {
                    return nil
                }
                out[key] = replaced
            } else {
                out[key] = value
            }
        }
        return out
    }

    private static func reencryptSingle(
        _ encoded: String,
        decryptOld: (Data) -> Data?,
        encryptNew: (Data) -> Data
    ) -> String? {
        guard let plain = decryptDigest(encoded, using: decryptOld) else { return nil }
        let replacement = encryptNew(plain)
        guard replacement.count > 3 else { return nil }
        return replacement.base64EncodedString()
    }

    // MARK: - Canonical JSON and Chromium pruning

    /// Mirrors Chromium's `RemoveEmptyValueDictsAndLists` over the `*_encrypted_hash` subtree.
    private static func encryptedHashSubtree(of dict: [String: Any]) -> [String: Any] {
        var out: [String: Any] = [:]
        for (key, value) in dict {
            if key.hasSuffix(encryptedHashSuffix) {
                if let sub = value as? [String: Any] {
                    let cleaned = prunedDictionary(sub)
                    if !cleaned.isEmpty { out[key] = cleaned }
                } else {
                    out[key] = value
                }
            } else if let sub = value as? [String: Any] {
                let kept = encryptedHashSubtree(of: sub)
                if !kept.isEmpty { out[key] = kept }
            }
        }
        return out
    }

    /// Mirrors Chromium's `RemoveEmptyValueDictsAndLists` for dictionaries.
    private static func prunedDictionary(_ dict: [String: Any]) -> [String: Any] {
        var out: [String: Any] = [:]
        for (key, value) in dict {
            if let sub = value as? [String: Any] {
                let cleaned = prunedDictionary(sub)
                if !cleaned.isEmpty { out[key] = cleaned }
            } else if let list = value as? [Any] {
                let cleaned = prunedList(list)
                if !cleaned.isEmpty { out[key] = cleaned }
            } else {
                out[key] = value
            }
        }
        return out
    }

    private static func prunedList(_ list: [Any]) -> [Any] {
        var out: [Any] = []
        for item in list {
            if let sub = item as? [String: Any] {
                let cleaned = prunedDictionary(sub)
                if !cleaned.isEmpty { out.append(cleaned) }
            } else if let nested = item as? [Any] {
                let cleaned = prunedList(nested)
                if !cleaned.isEmpty { out.append(cleaned) }
            } else {
                out.append(item)
            }
        }
        return out
    }

    private static func canonicalJSON(_ dict: [String: Any]) -> Data? {
        guard JSONSerialization.isValidJSONObject(dict) else { return nil }
        return try? JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys, .withoutEscapingSlashes])
    }

    // MARK: - Super MAC

    private static func updatedSuperMac(
        existing: String,
        oldMacsJSON: Data,
        newMacsJSON: Data,
        deviceID: String?,
        hmacSeed: Data
    ) -> String? {
        var prefixes: [Data] = []
        if let deviceID, !deviceID.isEmpty {
            prefixes.append(Data(deviceID.utf8))
        }
        prefixes.append(Data())
        let key = SymmetricKey(data: hmacSeed)
        for prefix in prefixes {
            var oldMessage = prefix
            oldMessage.append(oldMacsJSON)
            if hmacHexUpper(oldMessage, key: key) == existing {
                var newMessage = prefix
                newMessage.append(newMacsJSON)
                return hmacHexUpper(newMessage, key: key)
            }
        }
        return nil
    }

    private static func hmacHexUpper(_ message: Data, key: SymmetricKey) -> String {
        let code = HMAC<SHA256>.authenticationCode(for: message, using: key)
        return Data(code).map { String(format: "%02X", $0) }.joined()
    }

    // MARK: - Lossless top-level JSON value locator

    /// Returns the UTF-8 byte range of a unique top-level key's value in a valid JSON object.
    private static func topLevelValueRange(forKey target: String, in data: Data) -> Range<Int>? {
        let bytes = Array(data)
        let n = bytes.count
        let literalTarget = Array("\"\(target)\"".utf8)
        var i = 0

        func skipWS() {
            while i < n {
                switch bytes[i] {
                case 0x20, 0x09, 0x0A, 0x0D: i += 1
                default: return
                }
            }
        }

        func skipString() -> Range<Int>? {
            guard i < n, bytes[i] == 0x22 else { return nil }
            let start = i
            i += 1
            while i < n {
                if bytes[i] == 0x5C {
                    i += 2
                    if i > n { return nil }
                } else if bytes[i] == 0x22 {
                    i += 1
                    return start..<i
                } else {
                    i += 1
                }
            }
            return nil
        }

        func skipValue() -> Range<Int>? {
            skipWS()
            guard i < n else { return nil }
            let start = i
            switch bytes[i] {
            case 0x22:
                return skipString()
            case 0x7B, 0x5B:
                var depth = 0
                while i < n {
                    switch bytes[i] {
                    case 0x22:
                        guard skipString() != nil else { return nil }
                    case 0x7B, 0x5B:
                        depth += 1
                        i += 1
                    case 0x7D, 0x5D:
                        depth -= 1
                        i += 1
                        if depth == 0 { return start..<i }
                    default:
                        i += 1
                    }
                }
                return nil
            default:
                while i < n {
                    switch bytes[i] {
                    case 0x20, 0x09, 0x0A, 0x0D, 0x2C, 0x7D, 0x5D:
                        return start < i ? start..<i : nil
                    default:
                        i += 1
                    }
                }
                return start < i ? start..<i : nil
            }
        }

        func matchesTarget(_ keyRange: Range<Int>) -> Bool {
            let slice = bytes[keyRange]
            if slice.elementsEqual(literalTarget) { return true }
            guard slice.contains(0x5C),
                  let decoded = (try? JSONSerialization.jsonObject(with: Data(slice), options: .fragmentsAllowed)) as? String else {
                return false
            }
            return decoded == target
        }

        skipWS()
        guard i < n, bytes[i] == 0x7B else { return nil }
        i += 1
        var matched: Range<Int>?
        while true {
            skipWS()
            guard i < n else { return nil }
            if bytes[i] == 0x7D { return matched }
            guard let keyRange = skipString() else { return nil }
            skipWS()
            guard i < n, bytes[i] == 0x3A else { return nil }
            i += 1
            guard let valueRange = skipValue() else { return nil }
            if matchesTarget(keyRange) {
                guard matched == nil else { return nil }
                matched = valueRange
            }
            skipWS()
            guard i < n else { return nil }
            if bytes[i] == 0x2C {
                i += 1
            } else if bytes[i] == 0x7D {
                return matched
            } else {
                return nil
            }
        }
    }
}
