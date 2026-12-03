import CryptoKit
import Foundation

// Embed the fork's release key at build time. When signing, check the enclosure against the
// key the installed app will actually use, even when the signer comes from a CI secret.
do {
    let args = CommandLine.arguments
    guard args.count == 2 || args.count == 4 else { throw KeyError.usage }
    let file = URL(fileURLWithPath: args[1])
    guard var plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as? [String: Any] else { throw KeyError.plist }
    let signing = args.count == 4
    let encoded = signing ? plist["SUPublicEDKey"] as? String : ProcessInfo.processInfo.environment["SPARKLE_PUBLIC_KEY"]
    guard let encoded, let bytes = Data(base64Encoded: encoded), bytes.count == 32 else { throw KeyError.publicKey }
    let key = try Curve25519.Signing.PublicKey(rawRepresentation: bytes)
    if signing {
        let archive = try Data(contentsOf: URL(fileURLWithPath: args[2]), options: .mappedIfSafe)
        guard let signature = Data(base64Encoded: args[3]), key.isValidSignature(signature, for: archive) else { throw KeyError.signature }
    } else {
        plist["SUPublicEDKey"] = encoded
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: file, options: .atomic)
    }
} catch {
    FileHandle.standardError.write(Data(("Sparkle signing: " + error.localizedDescription + "\n").utf8))
    exit(1)
}

private enum KeyError: LocalizedError {
    case usage, plist, publicKey, signature

    var errorDescription: String? {
        switch self {
        case .usage: "expected Info.plist [archive signature]"
        case .plist: "the app's Info.plist could not be read"
        case .publicKey: "set SPARKLE_PUBLIC_KEY to the fork's 32-byte Ed25519 public key in Base64"
        case .signature: "the update signature does not match the public key in the app"
        }
    }
}
