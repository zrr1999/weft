import Foundation
import IOKit
import Security
import SQLite3

/// Chromium's macOS v10 provider uses this service and account (keychain-service-name.patch).
/// Only older Weft data folders with the old marker need to read the previous item.
enum SafeStorage {
    static let service = "Weft Safe Storage"
    static let legacyService = "Cra Safe Storage"
    static let account = "Chromium"
    private(set) static var usesKeychain = false
    private(set) static var key: Data?

    static let developmentSecret = "mock_password"
    private static let mockKey = ChromiumCrypto.key(fromSecret: developmentSecret)
    private static let metaKey = "weft_safe_storage"
    private static let databases = ["Cookies", "Network/Cookies", "Extension Cookies", "Safe Browsing Cookies",
                                    "Login Data", "Login Data For Account", "Web Data", "Account Web Data"]
    private static let preferenceFiles = ["Secure Preferences", "Preferences"]

    /// Run before opening Chromium. Never create an item for an already encrypted profile.
    static func prepare(profileIsFree: Bool, signed: Bool = isSignedByTeam,
                        matchingEngine: @autoclosure () -> Bool = frameworkUsesWeftItem,
                        deviceID: String? = platformUUID,
                        secret: (String, Bool) -> String? = { keychainSecret($0, create: $1) }) -> Bool {
        let root = AppPaths.chromiumCache
        let marker = root.appendingPathComponent(service)
        let legacy = root.appendingPathComponent(legacyService)
        let pending = marker.appendingPathExtension("pending")
        let fm = FileManager.default
        let plan = ProfileEncryption.plan(weft: fm.fileExists(atPath: marker.path),
                                          legacy: fm.fileExists(atPath: legacy.path),
                                          pending: fm.fileExists(atPath: pending.path),
                                          signed: signed, matchingEngine: matchingEngine(), profileIsFree: profileIsFree)
        key = nil
        usesKeychain = false
        switch plan {
        case .unavailable:
            return false
        case .development:
            // Ad-hoc signatures change on every rebuild. Only unmarked dev profiles use the mock provider.
            key = mockKey
            return true
        case .keychain:
            guard let existing = secret(service, false) else { return false }
            key = ChromiumCrypto.key(fromSecret: existing)
        case .migrate(let fromLegacyItem, let createIfMissing):
            let oldKey: Data
            if fromLegacyItem {
                guard let previous = secret(legacyService, false) else { return false }
                oldKey = ChromiumCrypto.key(fromSecret: previous)
            } else {
                oldKey = mockKey
            }
            guard let current = secret(service, createIfMissing) else { return false }
            let newKey = ChromiumCrypto.key(fromSecret: current)
            do {
                try fm.createDirectory(at: root, withIntermediateDirectories: true)
                try Data().write(to: pending, options: .atomic)
                guard migrate(from: oldKey, to: newKey, deviceID: deviceID) else { return false }
                try fm.moveItem(at: pending, to: marker)
                // Only the old marker inside Weft. Never remove the previous Keychain item.
                if fromLegacyItem { try? fm.removeItem(at: legacy) }
            } catch {
                NSLog("Weft: could not finish the profile encryption upgrade")
                return false
            }
            key = newKey
        }
        usesKeychain = true
        return true
    }

    typealias ItemOperation = (CFDictionary, UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus

    /// The item's secret, made the way Chromium makes one (16 random bytes, base64) when
    /// there is none yet. Weft creates it, so macOS lets Weft read it without asking.
    static func keychainSecret(_ service: String, create: Bool,
                               read: ItemOperation = SecItemCopyMatching, add: ItemOperation = SecItemAdd) -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: account, kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        var result: AnyObject?
        let status = read(query as CFDictionary, &result)
        if status == errSecSuccess, let data = result as? Data { return String(data: data, encoding: .utf8) }
        guard status == errSecItemNotFound, create, service == self.service else {
            NSLog("Weft: reading the \(service) Keychain item failed (\(status))")
            return nil
        }
        var bytes = [UInt8](repeating: 0, count: 16)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { return nil }
        let secret = Data(bytes).base64EncodedString()
        let item: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                   kSecAttrAccount as String: account, kSecAttrLabel as String: service,
                                   kSecValueData as String: Data(secret.utf8)]
        let added = add(item as CFDictionary, nil)
        if added == errSecDuplicateItem {
            // Another signed launch created the shared item after our lookup.
            // Discard our candidate. Read once, without permission to create a replacement.
            return keychainSecret(service, create: false, read: read, add: add)
        }
        guard added == errSecSuccess else {
            NSLog("Weft: creating the \(service) Keychain item failed (\(added))")
            return nil
        }
        return secret
    }

    /// Signed with a Developer ID (a team), so the Keychain keeps trusting Weft across updates.
    private static var isSignedByTeam: Bool {
        var code: SecCode?
        var staticCode: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
              SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess
        else { return false }
        return (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] is String
    }

    /// A framework that still looks for "Chromium Safe Storage" would make its own secret
    /// and lose everything this migration re-encrypts.
    private static var frameworkUsesWeftItem: Bool {
        guard let url = EngineFramework.binaryURL,
              let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return false }
        let name = Array("\(service)\0".utf8)
        let found = data.withUnsafeBytes { memmem($0.baseAddress, $0.count, name, name.count) != nil }
        if !found { NSLog("Weft: \(url.lastPathComponent) does not use \(service); run scripts/fetch-engine.sh") }
        return found
    }

    /// Chromium on macOS seeds `protection.super_mac` with IOPlatformUUID.
    private static var platformUUID: String? {
        let entry = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        guard entry != 0 else { return nil }
        defer { IOObjectRelease(entry) }
        guard let value = IORegistryEntryCreateCFProperty(entry, kIOPlatformUUIDKey as CFString, kCFAllocatorDefault, 0) else {
            return nil
        }
        return value.takeRetainedValue() as? String
    }

    /// A database records its own successful upgrade in the same transaction as its rows.
    /// A retry after a partial commit must never decrypt a migrated row with the old key.
    private static func migrate(from oldKey: Data, to newKey: Data, deviceID: String?) -> Bool {
        let fm = FileManager.default
        let root = AppPaths.chromiumCache
        guard let folders = try? fm.contentsOfDirectory(atPath: root.path) else { return false }
        let resolvedRoot = DataFolderPath.resolved(root).path + "/"
        let profiles = folders.sorted().filter { $0 == "Default" || $0.hasPrefix("Profile ") }
        var open: [OpaquePointer] = []
        defer { open.forEach { sqlite3_close($0) } } // SQLite rolls back uncommitted transactions.
        for profile in profiles {
            for name in databases {
                let file = root.appendingPathComponent(profile).appendingPathComponent(name)
                guard fm.fileExists(atPath: file.path) else { continue }
                // Do not follow a linked database out of Weft into another browser's profile.
                guard DataFolderPath.resolved(file).path.hasPrefix(resolvedRoot) else { return false }
                var handle: OpaquePointer?
                guard sqlite3_open_v2(file.path, &handle, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let db = handle else {
                    sqlite3_close(handle)
                    return false
                }
                open.append(db)
                sqlite3_busy_timeout(db, 500)
                guard sqlite3_exec(db, "BEGIN IMMEDIATE", nil, nil, nil) == SQLITE_OK,
                      let meta = SQLite.checkedRows(db, "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'meta'") else { return false }
                if !meta.isEmpty {
                    guard let migrated = SQLite.checkedRows(db, "SELECT 1 FROM meta WHERE key = '\(metaKey)'") else { return false }
                    if !migrated.isEmpty { continue }
                }
                guard let count = reencrypt(db, from: oldKey, to: newKey) else { return false }
                if !meta.isEmpty {
                    let sql = "INSERT INTO meta (key, value) VALUES ('\(metaKey)', 'keychain')"
                    guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { return false }
                } else if count > 0 {
                    // An empty SQLite file is fine. Without Chromium's meta table we cannot mark a changed database.
                    return false
                }
            }
        }
        // Validate and re-encrypt every preference file in memory before mutating disk or committing SQLite.
        var preferenceUpdates: [(url: URL, data: Data)] = []
        for profile in profiles {
            for name in preferenceFiles {
                let file = root.appendingPathComponent(profile).appendingPathComponent(name)
                guard fm.fileExists(atPath: file.path) else { continue }
                guard DataFolderPath.resolved(file).path.hasPrefix(resolvedRoot) else { return false }
                guard let data = try? Data(contentsOf: file) else { return false }
                switch SecurePreferencesEncryption.migrate(
                    data,
                    deviceID: deviceID,
                    decryptOld: { ChromiumCrypto.decrypt($0, key: oldKey) },
                    decryptNew: { ChromiumCrypto.decrypt($0, key: newKey) },
                    encryptNew: { ChromiumCrypto.encrypt($0, key: newKey) }
                ) {
                case .unchanged:
                    break
                case .migrated(let updated):
                    preferenceUpdates.append((file, updated))
                case .failed:
                    return false
                }
            }
        }
        guard CredentialImport.reencryptPending(from: oldKey, to: newKey) else { return false }
        for update in preferenceUpdates {
            do {
                try update.data.write(to: update.url, options: .atomic)
                try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: update.url.path)
            } catch {
                return false
            }
        }
        return open.allSatisfy { sqlite3_exec($0, "COMMIT", nil, nil, nil) == SQLITE_OK }
    }

    /// Query only tables with rowids. Chromium stores no v10 values in WITHOUT ROWID tables.
    private static func reencrypt(_ db: OpaquePointer, from old: Data, to new: Data) -> Int? {
        var changed = 0
        let query = "SELECT name FROM pragma_table_list WHERE schema = 'main' AND type = 'table' AND wr = 0 AND name NOT LIKE 'sqlite_%'"
        guard let tables = SQLite.checkedRows(db, query) else { return nil }
        for entry in tables {
            guard let table = entry["name"] as? String else { return nil }
            let quoted = table.replacingOccurrences(of: "'", with: "''")
            guard let columns = SQLite.checkedRows(db, "SELECT name FROM pragma_table_info('\(quoted)')") else { return nil }
            let name = table.replacingOccurrences(of: "\"", with: "\"\"")
            for field in columns {
                guard let column = (field["name"] as? String)?.replacingOccurrences(of: "\"", with: "\"\"") else { return nil }
                let sql = "SELECT rowid AS r, \"\(column)\" AS v FROM \"\(name)\" WHERE typeof(\"\(column)\") = 'blob' AND substr(\"\(column)\", 1, 3) = X'763130'"
                guard let rows = SQLite.checkedRows(db, sql) else { return nil }
                for row in rows {
                    guard let rowid = row["r"] as? Int64, let blob = row["v"] as? Data,
                          let plain = ChromiumCrypto.decrypt(blob, key: old) else { return nil }
                    let replacement = ChromiumCrypto.encrypt(plain, key: new)
                    guard replacement.count > 3 else { return nil }
                    var stmt: OpaquePointer?
                    guard sqlite3_prepare_v2(db, "UPDATE \"\(name)\" SET \"\(column)\" = ? WHERE rowid = ?", -1, &stmt, nil) == SQLITE_OK else { return nil }
                    SQLite.bind(stmt, [replacement, rowid])
                    let done = sqlite3_step(stmt) == SQLITE_DONE
                    sqlite3_finalize(stmt)
                    guard done else { return nil }
                    changed += 1
                }
            }
        }
        return changed
    }
}
