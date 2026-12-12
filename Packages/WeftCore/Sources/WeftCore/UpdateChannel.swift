import Foundation

/// Sparkle always includes unlabelled releases. Only an explicit opt-in adds Nightly.
/// The former "new" setting followed public releases, so it stays on Stable.
public enum UpdateChannel: String, CaseIterable, Sendable {
    case stable
    case nightly

    public init(stored: String?) {
        self = stored.flatMap(UpdateChannel.init(rawValue:)) ?? .stable
    }

    public var allowedChannels: Set<String> { self == .nightly ? [rawValue] : [] }

    public var title: String {
        switch self {
        case .stable: String(localized: "Stable")
        case .nightly: String(localized: "Nightly")
        }
    }
}

/// The stable download Settings can offer to a Mac ahead of the current release.
public struct AppcastRelease: Equatable, Sendable {
    /// "0.1.43" (`sparkle:shortVersionString`).
    public var version: String
    /// "202611131845" (`sparkle:version`), what Sparkle compares.
    public var build: String
    /// The update archive (`weft.zip`).
    public var archiveURL: String

    public init(version: String, build: String, archiveURL: String) {
        self.version = version
        self.build = build
        self.archiveURL = archiveURL
    }

    /// The disk image released beside the archive (`Weft.zip` → `Weft.dmg`), what a person downloads to install it.
    public var diskImageURL: String? {
        archiveURL.hasSuffix(".zip") ? String(archiveURL.dropLast(4)) + ".dmg" : nil
    }

    /// Whether this release is older than `build`. Sparkle never installs an older release, so Settings offers its
    /// disk image instead.
    public func isOlder(than build: String) -> Bool {
        self.build.compare(build, options: .numeric) == .orderedAscending
    }

    /// Unlabelled releases in feed order. An item without a version or an archive is left out.
    public static func stableReleases(_ data: Data) -> [AppcastRelease] {
        let reader = FeedReader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.parse()
        return reader.releases
    }
}

private final class FeedReader: NSObject, XMLParserDelegate {
    var releases: [AppcastRelease] = []
    private var inItem = false
    private var hasChannel = false
    private var text = ""
    private var version: String?
    private var build: String?
    private var archive: String?

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String] = [:]) {
        text = ""
        switch qualifiedName ?? name {
        case "item":
            inItem = true
            hasChannel = false
            (version, build, archive) = (nil, nil, nil)
        case "sparkle:channel" where inItem:
            hasChannel = true
        case "enclosure" where inItem:
            archive = attributes["url"]
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch qualifiedName ?? name {
        case "sparkle:shortVersionString" where inItem: version = value
        case "sparkle:version" where inItem: build = value
        case "item":
            inItem = false
            if !hasChannel, let version, let build, let archive {
                releases.append(AppcastRelease(version: version, build: build, archiveURL: archive))
            }
        default:
            break
        }
        text = ""
    }
}
