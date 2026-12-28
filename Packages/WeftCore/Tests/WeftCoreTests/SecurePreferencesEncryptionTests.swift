import CryptoKit
import Foundation
import Testing
import WeftCore

struct SecurePreferencesEncryptionTests {
    // Deterministic v10-framed test cipher so WeftCore tests need no CommonCrypto/Keychain.
    // The 4-byte key tag verifies key matching without false positives; flipping the payload
    // with a keystream also exercises base64 strings containing '/'.
    private struct TestCipher {
        let key: Data

        init(_ secret: String) {
            self.key = Data(SHA256.hash(data: Data(secret.utf8)))
        }

        func encrypt(_ plain: Data) -> Data {
            var out = Data("v10".utf8)
            out.append(key.prefix(4))
            for (index, byte) in plain.enumerated() {
                out.append(byte ^ key[index % key.count])
            }
            return out
        }

        func decrypt(_ blob: Data) -> Data? {
            guard blob.count > 7,
                  blob.prefix(3) == Data("v10".utf8),
                  blob.dropFirst(3).prefix(4) == key.prefix(4) else {
                return nil
            }
            let body = blob.dropFirst(7)
            var out = Data(capacity: body.count)
            for (index, byte) in body.enumerated() {
                out.append(byte ^ key[index % key.count])
            }
            return out
        }
    }

    private func digest(_ text: String) -> Data {
        Data(SHA256.hash(data: Data(text.utf8)))
    }

    private func hmacHex(_ text: String, seed: Data = Data()) -> String {
        let code = HMAC<SHA256>.authenticationCode(for: Data(text.utf8), using: SymmetricKey(data: seed))
        return Data(code).map { String(format: "%02X", $0) }.joined()
    }

    private func canonical(_ object: [String: Any]) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
        return try #require(String(data: data, encoding: .utf8))
    }

    @Test func reencryptsAtomicAndSplitHashesSuperHashAndSuperMac() throws {
        let old = TestCipher("old-key")
        let new = TestCipher("new-key")
        let deviceID = "EEA00E04-BE80-55DB-9636-D2E84DDA53AA"
        let extID = "bpoadfkcbjbfhfodiogcnhhhpibjhbnh"

        // Pick digests whose ciphertexts contain '/' in base64 to verify .withoutEscapingSlashes.
        let extDigest = Data(repeating: 0xFF, count: 32)
        let pinnedDigest = digest("pinned_tabs[]")
        let homeDigest = digest("account_values.homepage\"https://example.com\"")

        let oldExtHash = old.encrypt(extDigest).base64EncodedString()
        let oldPinnedHash = old.encrypt(pinnedDigest).base64EncodedString()
        let oldHomeHash = old.encrypt(homeDigest).base64EncodedString()
        let newExtHashExpected = new.encrypt(extDigest).base64EncodedString()
        #expect(oldExtHash.contains("/") || newExtHashExpected.contains("/"))

        let oldEncOnly: [String: Any] = [
            "account_values": ["homepage_encrypted_hash": oldHomeHash],
            "extensions": ["settings_encrypted_hash": [extID: oldExtHash]],
            "pinned_tabs_encrypted_hash": oldPinnedHash,
        ]
        let oldSuperHash = old.encrypt(digest(try canonical(oldEncOnly))).base64EncodedString()

        let oldMacs: [String: Any] = [
            "account_values": [
                "homepage": "AAAA",
                "homepage_encrypted_hash": oldHomeHash,
            ],
            "extensions": [
                "settings": [extID: "BBBB"],
                "settings_encrypted_hash": [extID: oldExtHash],
            ],
            "pinned_tabs": "CCCC",
            "pinned_tabs_encrypted_hash": oldPinnedHash,
        ]
        let oldSuperMac = hmacHex(deviceID + (try canonical(oldMacs)))

        let protectionJSON = try canonical([
            "macs": oldMacs,
            "super_encrypted_hash": oldSuperHash,
            "super_mac": oldSuperMac,
        ])
        // Include a .0 float, an Int64 > 2^53, booleans, null, Unicode, and braces/escapes inside strings
        // outside `"protection"` to prove lossless byte-for-byte preservation.
        let prefix = "{\"double_pref\":1.0,\"flag\":true,\"empty\":null,\"escaped\":\"quote\\\"{braces}[list]沉浸式翻译\",\"schedule_to_flush_to_disk\":13442466600959842,\"protection\":"
        let suffix = ",\"trailing\":[\"a\",\"b\"]}"
        let original = Data((prefix + protectionJSON + suffix).utf8)

        let result = SecurePreferencesEncryption.migrate(
            original,
            deviceID: deviceID,
            decryptOld: old.decrypt,
            decryptNew: new.decrypt,
            encryptNew: new.encrypt
        )
        guard case .migrated(let migrated) = result else {
            Issue.record("expected .migrated, got \(result)")
            return
        }

        let migratedText = try #require(String(data: migrated, encoding: .utf8))
        #expect(migratedText.hasPrefix(prefix))
        #expect(migratedText.hasSuffix(suffix))
        #expect(!migratedText.contains("\\/"))

        let parsed = try #require(JSONSerialization.jsonObject(with: migrated) as? [String: Any])
        let prot = try #require(parsed["protection"] as? [String: Any])
        let macs = try #require(prot["macs"] as? [String: Any])
        let newExtHash = try #require(((macs["extensions"] as? [String: Any])?["settings_encrypted_hash"] as? [String: Any])?[extID] as? String)
        let newPinnedHash = try #require(macs["pinned_tabs_encrypted_hash"] as? String)
        let newHomeHash = try #require((macs["account_values"] as? [String: Any])?["homepage_encrypted_hash"] as? String)
        let newSuperHash = try #require(prot["super_encrypted_hash"] as? String)
        let newSuperMac = try #require(prot["super_mac"] as? String)

        #expect(new.decrypt(try #require(Data(base64Encoded: newExtHash))) == extDigest)
        #expect(new.decrypt(try #require(Data(base64Encoded: newPinnedHash))) == pinnedDigest)
        #expect(new.decrypt(try #require(Data(base64Encoded: newHomeHash))) == homeDigest)
        // Legacy HMACs stay intact.
        #expect(macs["pinned_tabs"] as? String == "CCCC")
        #expect(((macs["extensions"] as? [String: Any])?["settings"] as? [String: Any])?[extID] as? String == "BBBB")

        let expectedNewEncOnly: [String: Any] = [
            "account_values": ["homepage_encrypted_hash": newHomeHash],
            "extensions": ["settings_encrypted_hash": [extID: newExtHash]],
            "pinned_tabs_encrypted_hash": newPinnedHash,
        ]
        #expect(new.decrypt(try #require(Data(base64Encoded: newSuperHash))) == digest(try canonical(expectedNewEncOnly)))
        #expect(newSuperMac == hmacHex(deviceID + (try canonical(macs))))

        // Retrying after a partial upgrade must detect the new key and do nothing.
        let retry = SecurePreferencesEncryption.migrate(
            migrated,
            deviceID: deviceID,
            decryptOld: old.decrypt,
            decryptNew: new.decrypt,
            encryptNew: new.encrypt
        )
        #expect(retry == .unchanged)

        // Same key on both sides is also a no-op.
        let sameKey = SecurePreferencesEncryption.migrate(
            migrated,
            deviceID: deviceID,
            decryptOld: new.decrypt,
            decryptNew: new.decrypt,
            encryptNew: new.encrypt
        )
        #expect(sameKey == .unchanged)
    }

    @Test func superMacFallbackEmptyPrefixCustomSeedAndUnknownPreservation() throws {
        let old = TestCipher("old")
        let new = TestCipher("new")
        let pinnedDigest = digest("pinned_tabs[]")
        let oldHash = old.encrypt(pinnedDigest).base64EncodedString()
        let oldSuperHash = old.encrypt(digest(try canonical(["pinned_tabs_encrypted_hash": oldHash]))).base64EncodedString()
        let oldMacs: [String: Any] = ["pinned_tabs_encrypted_hash": oldHash]
        let oldMacsJSON = try canonical(oldMacs)

        // 1. super_mac computed with empty deviceID even though a non-empty deviceID is supplied.
        let emptyPrefixDoc = try JSONSerialization.data(withJSONObject: [
            "protection": [
                "macs": oldMacs,
                "super_encrypted_hash": oldSuperHash,
                "super_mac": hmacHex(oldMacsJSON),
            ],
        ], options: [.sortedKeys, .withoutEscapingSlashes])
        guard case .migrated(let migratedEmpty) = SecurePreferencesEncryption.migrate(
            emptyPrefixDoc, deviceID: "SOME-UUID",
            decryptOld: old.decrypt, decryptNew: new.decrypt, encryptNew: new.encrypt
        ) else {
            Issue.record("expected migration with empty-prefix super_mac")
            return
        }
        let parsedEmpty = try #require(JSONSerialization.jsonObject(with: migratedEmpty) as? [String: Any])
        let protEmpty = try #require(parsedEmpty["protection"] as? [String: Any])
        let newMacsEmpty = try #require(protEmpty["macs"] as? [String: Any])
        #expect(protEmpty["super_mac"] as? String == hmacHex(try canonical(newMacsEmpty)))

        // 2. super_mac from a different machine (unmatched deviceID) stays untouched instead of failing migration.
        let otherMachineMac = hmacHex("OTHER-MACHINE-UUID" + oldMacsJSON)
        let otherMachineDoc = try JSONSerialization.data(withJSONObject: [
            "protection": [
                "macs": oldMacs,
                "super_encrypted_hash": oldSuperHash,
                "super_mac": otherMachineMac,
            ],
        ], options: [.sortedKeys, .withoutEscapingSlashes])
        guard case .migrated(let migratedOther) = SecurePreferencesEncryption.migrate(
            otherMachineDoc, deviceID: "THIS-MACHINE-UUID",
            decryptOld: old.decrypt, decryptNew: new.decrypt, encryptNew: new.encrypt
        ) else {
            Issue.record("expected migration even when super_mac belongs to another device")
            return
        }
        let protOther = try #require((JSONSerialization.jsonObject(with: migratedOther) as? [String: Any])?["protection"] as? [String: Any])
        #expect(protOther["super_mac"] as? String == otherMachineMac)

        // 3. Custom non-empty HMAC seed updates super_mac cleanly.
        let seed = Data("custom-seed".utf8)
        let seededDoc = try JSONSerialization.data(withJSONObject: [
            "protection": [
                "macs": oldMacs,
                "super_encrypted_hash": oldSuperHash,
                "super_mac": hmacHex("UUID-1" + oldMacsJSON, seed: seed),
            ],
        ], options: [.sortedKeys, .withoutEscapingSlashes])
        guard case .migrated(let migratedSeeded) = SecurePreferencesEncryption.migrate(
            seededDoc, deviceID: "UUID-1", hmacSeed: seed,
            decryptOld: old.decrypt, decryptNew: new.decrypt, encryptNew: new.encrypt
        ) else {
            Issue.record("expected migration with custom hmacSeed")
            return
        }
        let protSeeded = try #require((JSONSerialization.jsonObject(with: migratedSeeded) as? [String: Any])?["protection"] as? [String: Any])
        let newMacsSeeded = try #require(protSeeded["macs"] as? [String: Any])
        #expect(protSeeded["super_mac"] as? String == hmacHex("UUID-1" + (try canonical(newMacsSeeded)), seed: seed))
    }

    @Test func prunesEmptyDictionariesAndListsLikeChromium() throws {
        let old = TestCipher("old")
        let new = TestCipher("new")
        let pinnedDigest = digest("pinned_tabs[]")
        let oldPinnedHash = old.encrypt(pinnedDigest).base64EncodedString()

        // Empty split dict, nested empty dicts, empty lists, and lists containing empty dicts/lists.
        let oldMacs: [String: Any] = [
            "extensions": [
                "settings": [String: Any](),
                "settings_encrypted_hash": [String: Any](),
            ],
            "empty_list": [Any](),
            "nested_list": [[String: Any](), [Any](), ["keep": "X"], ["a"]],
            "pinned_tabs_encrypted_hash": oldPinnedHash,
        ]
        let prunedEncOnly: [String: Any] = ["pinned_tabs_encrypted_hash": oldPinnedHash]
        let prunedFull: [String: Any] = [
            "nested_list": [["keep": "X"], ["a"]],
            "pinned_tabs_encrypted_hash": oldPinnedHash,
        ]
        let oldSuperHash = old.encrypt(digest(try canonical(prunedEncOnly))).base64EncodedString()
        let oldSuperMac = hmacHex(try canonical(prunedFull))

        let data = try JSONSerialization.data(withJSONObject: [
            "protection": [
                "macs": oldMacs,
                "super_encrypted_hash": oldSuperHash,
                "super_mac": oldSuperMac,
            ],
        ], options: [.sortedKeys, .withoutEscapingSlashes])

        guard case .migrated(let migrated) = SecurePreferencesEncryption.migrate(
            data, deviceID: nil,
            decryptOld: old.decrypt, decryptNew: new.decrypt, encryptNew: new.encrypt
        ) else {
            Issue.record("expected .migrated with empty dicts/lists pruned")
            return
        }

        let prot = try #require((JSONSerialization.jsonObject(with: migrated) as? [String: Any])?["protection"] as? [String: Any])
        let newMacs = try #require(prot["macs"] as? [String: Any])
        let newPinnedHash = try #require(newMacs["pinned_tabs_encrypted_hash"] as? String)
        let newSuperHash = try #require(prot["super_encrypted_hash"] as? String)
        let newSuperMac = try #require(prot["super_mac"] as? String)

        #expect(new.decrypt(try #require(Data(base64Encoded: newSuperHash))) == digest(try canonical(["pinned_tabs_encrypted_hash": newPinnedHash])))
        let expectedPrunedFull: [String: Any] = [
            "nested_list": [["keep": "X"], ["a"]],
            "pinned_tabs_encrypted_hash": newPinnedHash,
        ]
        #expect(newSuperMac == hmacHex(try canonical(expectedPrunedFull)))

        // Super encrypted hash present with no macs dictionary at all (empty "{}").
        let emptySuperDoc = try JSONSerialization.data(withJSONObject: [
            "protection": [
                "super_encrypted_hash": old.encrypt(digest("{}")).base64EncodedString(),
            ],
        ])
        guard case .migrated(let migratedEmptySuper) = SecurePreferencesEncryption.migrate(
            emptySuperDoc, deviceID: nil,
            decryptOld: old.decrypt, decryptNew: new.decrypt, encryptNew: new.encrypt
        ) else {
            Issue.record("expected .migrated for empty super_encrypted_hash")
            return
        }
        let protEmptySuper = try #require((JSONSerialization.jsonObject(with: migratedEmptySuper) as? [String: Any])?["protection"] as? [String: Any])
        let newEmptySuper = try #require(protEmptySuper["super_encrypted_hash"] as? String)
        #expect(new.decrypt(try #require(Data(base64Encoded: newEmptySuper))) == digest("{}"))
        #expect(SecurePreferencesEncryption.migrate(
            migratedEmptySuper, deviceID: nil,
            decryptOld: old.decrypt, decryptNew: new.decrypt, encryptNew: new.encrypt
        ) == .unchanged)
    }

    @Test func returnsUnchangedWithoutEncryptedHashes() throws {
        let old = TestCipher("old")
        let new = TestCipher("new")

        let cases: [[String: Any]] = [
            ["profile": ["name": "Default"]],
            ["protection": ["macs": ["pinned_tabs": "ABCD"], "super_mac": "1234"]],
            ["protection": ["macs": ["extensions": ["settings_encrypted_hash": [String: Any]()]]]],
        ]
        for object in cases {
            let data = try JSONSerialization.data(withJSONObject: object)
            let result = SecurePreferencesEncryption.migrate(
                data, deviceID: "UUID",
                decryptOld: old.decrypt, decryptNew: new.decrypt, encryptNew: new.encrypt
            )
            #expect(result == .unchanged)
        }
    }

    @Test func migratesAndRetriesWhenSuperEncryptedHashIsAbsent() throws {
        let old = TestCipher("old")
        let new = TestCipher("new")
        let d1 = digest("a")
        let d2 = digest("b")
        let doc = try JSONSerialization.data(withJSONObject: [
            "protection": [
                "macs": [
                    "extensions": ["settings_encrypted_hash": ["ext1": old.encrypt(d1).base64EncodedString()]],
                    "pinned_tabs_encrypted_hash": old.encrypt(d2).base64EncodedString(),
                ],
            ],
        ])

        guard case .migrated(let migrated) = SecurePreferencesEncryption.migrate(
            doc, deviceID: nil,
            decryptOld: old.decrypt, decryptNew: new.decrypt, encryptNew: new.encrypt
        ) else {
            Issue.record("expected .migrated when super_encrypted_hash is absent")
            return
        }

        let retry = SecurePreferencesEncryption.migrate(
            migrated, deviceID: nil,
            decryptOld: old.decrypt, decryptNew: new.decrypt, encryptNew: new.encrypt
        )
        #expect(retry == .unchanged)
    }

    @Test func supportsDataSliceAndEscapedProtectionKey() throws {
        let old = TestCipher("old")
        let new = TestCipher("new")
        let d = digest("pinned")
        let oldHash = old.encrypt(d).base64EncodedString()
        let oldSuper = old.encrypt(digest(try canonical(["pinned_tabs_encrypted_hash": oldHash]))).base64EncodedString()
        let raw = "XXXX{\"a\":1,\"\\u0070rotection\":{\"macs\":{\"pinned_tabs_encrypted_hash\":\"\(oldHash)\"},\"super_encrypted_hash\":\"\(oldSuper)\"}}"
        let slice = Data(raw.utf8).dropFirst(4) // non-zero startIndex

        guard case .migrated(let migrated) = SecurePreferencesEncryption.migrate(
            slice, deviceID: nil,
            decryptOld: old.decrypt, decryptNew: new.decrypt, encryptNew: new.encrypt
        ) else {
            Issue.record("expected .migrated for non-zero Data slice with escaped protection key")
            return
        }
        let parsed = try #require(JSONSerialization.jsonObject(with: migrated) as? [String: Any])
        let prot = try #require(parsed["protection"] as? [String: Any])
        let hash = try #require((prot["macs"] as? [String: Any])?["pinned_tabs_encrypted_hash"] as? String)
        #expect(new.decrypt(try #require(Data(base64Encoded: hash))) == d)
    }

    @Test func rejectsMalformedWrongKeyOrCorruptInputs() throws {
        let old = TestCipher("old")
        let new = TestCipher("new")
        let wrong = TestCipher("wrong")
        let validDigest = digest("ok")
        let oldHash = old.encrypt(validDigest).base64EncodedString()
        let newHash = new.encrypt(validDigest).base64EncodedString()
        let wrongHash = wrong.encrypt(validDigest).base64EncodedString()
        let shortPlainHash = old.encrypt(Data("short".utf8)).base64EncodedString()

        let invalidInputs: [Data] = [
            Data("not json".utf8),
            Data("[]".utf8),
            Data("{\"protection\":123}".utf8),
            Data("{\"protection\":{\"macs\":[]}}".utf8),
            Data("{\"protection\":{\"super_encrypted_hash\":123}}".utf8),
            Data("{\"protection\":{\"super_mac\":123}}".utf8),
            Data("{\"protection\":{\"macs\":{\"pinned_tabs_encrypted_hash\":123}}}".utf8),
            Data("{\"protection\":{\"macs\":{\"extensions\":{\"settings_encrypted_hash\":{\"a\":123}}}}}".utf8),
            Data("{\"protection\":{\"macs\":{\"pinned_tabs_encrypted_hash\":\"\(oldHash)\"},\"super_encrypted_hash\":\"!!!not-base64!!!\"}}".utf8),
            Data("{\"protection\":{\"macs\":{\"pinned_tabs_encrypted_hash\":\"\(wrongHash)\"}}}".utf8),
            Data("{\"protection\":{\"macs\":{\"pinned_tabs_encrypted_hash\":\"\(shortPlainHash)\"}}}".utf8),
            // Super hash valid under old key, but wrong digest (tampered).
            try JSONSerialization.data(withJSONObject: [
                "protection": [
                    "macs": ["pinned_tabs_encrypted_hash": oldHash],
                    "super_encrypted_hash": old.encrypt(digest("tampered")).base64EncodedString(),
                ],
            ]),
            // Super hash valid under new key, but leaf cannot decrypt under new key.
            try JSONSerialization.data(withJSONObject: [
                "protection": [
                    "macs": ["pinned_tabs_encrypted_hash": oldHash],
                    "super_encrypted_hash": new.encrypt(digest(try canonical(["pinned_tabs_encrypted_hash": oldHash]))).base64EncodedString(),
                ],
            ]),
            // Super hash valid under old key, but split leaf fails decryption.
            try JSONSerialization.data(withJSONObject: [
                "protection": [
                    "macs": ["extensions": ["settings_encrypted_hash": ["ext": wrongHash]]],
                    "super_encrypted_hash": old.encrypt(digest(try canonical(["extensions": ["settings_encrypted_hash": ["ext": wrongHash]]]))).base64EncodedString(),
                ],
            ]),
            // Super hash valid under new key, but split leaf cannot decrypt under new key.
            try JSONSerialization.data(withJSONObject: [
                "protection": [
                    "macs": ["extensions": ["settings_encrypted_hash": ["ext": oldHash]]],
                    "super_encrypted_hash": new.encrypt(digest(try canonical(["extensions": ["settings_encrypted_hash": ["ext": oldHash]]]))).base64EncodedString(),
                ],
            ]),
            // Duplicate top-level protection key.
            Data("{\"protection\":{},\"protection\":{\"macs\":{\"pinned_tabs_encrypted_hash\":\"\(oldHash)\"}}}".utf8),
            // Super hash encrypted with wrong key.
            try JSONSerialization.data(withJSONObject: [
                "protection": [
                    "macs": ["pinned_tabs_encrypted_hash": newHash],
                    "super_encrypted_hash": wrong.encrypt(digest(try canonical(["pinned_tabs_encrypted_hash": newHash]))).base64EncodedString(),
                ],
            ]),
        ]

        for (index, input) in invalidInputs.enumerated() {
            let result = SecurePreferencesEncryption.migrate(
                input, deviceID: nil,
                decryptOld: old.decrypt, decryptNew: new.decrypt, encryptNew: new.encrypt
            )
            #expect(result == .failed, "case \(index) should fail")
        }

        // Encryption returning a broken short blob (<= 3 bytes) fails cleanly.
        let validDoc = try JSONSerialization.data(withJSONObject: [
            "protection": [
                "macs": ["pinned_tabs_encrypted_hash": oldHash],
                "super_encrypted_hash": old.encrypt(digest(try canonical(["pinned_tabs_encrypted_hash": oldHash]))).base64EncodedString(),
            ],
        ])
        let badLeafEncrypt = SecurePreferencesEncryption.migrate(
            validDoc, deviceID: nil,
            decryptOld: old.decrypt, decryptNew: new.decrypt,
            encryptNew: { _ in Data("v10".utf8) }
        )
        #expect(badLeafEncrypt == .failed)

        var encryptCalls = 0
        let badSuperEncrypt = SecurePreferencesEncryption.migrate(
            validDoc, deviceID: nil,
            decryptOld: old.decrypt, decryptNew: new.decrypt,
            encryptNew: { plain in
                encryptCalls += 1
                return encryptCalls == 1 ? new.encrypt(plain) : Data("v10".utf8)
            }
        )
        #expect(badSuperEncrypt == .failed)
    }
}
