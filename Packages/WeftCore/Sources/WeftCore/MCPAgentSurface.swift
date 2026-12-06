import Foundation
import CoreFoundation

/// A page an agent is not allowed to be shown. It has no conversion into `MCPAgentResult`.
public struct MCPIncognitoPage: Equatable, Sendable {
    public var title: String
    public var url: String
    public var body: String
    public init(title: String, url: String, body: String) {
        self.title = title
        self.url = url
        self.body = body
    }
}

/// A password, a control's current value, or an incognito page. Tool results are a different
/// type: nothing here conforms to `MCPAgentReturnable`, and `MCPAgentResult` has no case that
/// stores one.
public enum MCPSecret: Equatable, Sendable {
    case password(String)
    case fieldValue(String)
    case incognito(MCPIncognitoPage)
}

/// Values held back while a tool result is built. They are not a tool result.
public struct MCPSecrets: Equatable, Sendable {
    public var items: [MCPSecret]
    public static let none = MCPSecrets(items: [])

    public init(items: [MCPSecret] = []) { self.items = items }

    public init(passwords: [String] = [], fieldValues: [String] = [], incognito: [MCPIncognitoPage] = []) {
        self.items = passwords.filter { !$0.isEmpty }.map { MCPSecret.password($0) }
            + fieldValues.filter { !$0.isEmpty }.map { MCPSecret.fieldValue($0) }
            + incognito.map { MCPSecret.incognito($0) }
    }

    public func union(_ other: MCPSecrets) -> MCPSecrets {
        MCPSecrets(items: items + other.items)
    }

    /// The shape the page collector returns (`{passwords, fields}`). Nil when that shape is
    /// missing, so a caller can fail closed instead of showing a script result it could not check.
    public static func collected(_ value: Any) -> MCPSecrets? {
        guard let object = value as? [String: Any],
              let passwords = object["passwords"] as? [String],
              let fields = object["fields"] as? [String] else { return nil }
        return MCPSecrets(passwords: passwords, fieldValues: fields)
    }
}

/// What an agent tool is allowed to return. `MCPSecret` and `MCPIncognitoPage` do not conform.
public protocol MCPAgentReturnable: Sendable {
    func agentResult() -> MCPAgentResult
}

/// Text that has already had secrets withheld. Only this file can create one, and only after
/// `MCPSecrets` has been applied, so a password or a field value cannot be written in from
/// another module.
public struct MCPDisclosedText: Equatable, Sendable {
    public let value: String
    fileprivate init(_ value: String) { self.value = value }
}

/// One JSON value in a tool result. A withheld node stores the kind and not the characters.
public enum MCPAgentValue: Equatable, Sendable {
    public enum Withheld: String, Equatable, Sendable {
        case password
        case fieldValue
        case incognito
    }

    case null
    case bool(Bool)
    case number(Double)
    /// A fragment shorter than this is withheld only when the whole string is that fragment,
    /// so a one-character field does not punch holes in every other string.
    public static let substringFloor = 4
    static let marker = "…"

    case text(MCPDisclosedText)
    case list([MCPAgentValue])
    case object([String: MCPAgentValue])
    case withheld(Withheld)

    public static func disclosed(_ raw: Any, secrets: MCPSecrets) -> MCPAgentValue {
        disclose(raw, pieces: Piece.make(secrets))
    }

    func jsonObject() -> Any {
        switch self {
        case .null: return NSNull()
        case .bool(let value): return value
        case .number(let value):
            if value.isFinite, value.rounded() == value, abs(value) < 1e15 { return Int64(value) }
            return value
        case .text(let text): return text.value
        case .list(let values): return values.map { $0.jsonObject() }
        case .object(let fields):
            var out: [String: Any] = [:]
            for (key, value) in fields { out[key] = value.jsonObject() }
            return out
        case .withheld(let kind): return ["withheld": kind.rawValue]
        }
    }

    private static func disclose(_ raw: Any, pieces: [Piece]) -> MCPAgentValue {
        if raw is NSNull { return .null }
        if let number = raw as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return .bool(number.boolValue) }
            let text = canonical(number)
            if let kind = pieces.first(where: { $0.text == text })?.kind { return .withheld(kind) }
            return .number(number.doubleValue)
        }
        if let bool = raw as? Bool { return .bool(bool) }
        if let text = raw as? String { return disclose(text, pieces: pieces) }
        if let list = raw as? [Any] { return .list(list.map { disclose($0, pieces: pieces) }) }
        if let object = raw as? [String: Any] {
            var out: [String: MCPAgentValue] = [:]
            for (key, value) in object {
                var name = disclose(key, pieces: pieces).keyName
                if out[name] != nil {
                    var n = 2
                    while out["\(name)-\(n)"] != nil { n += 1 }
                    name = "\(name)-\(n)"
                }
                out[name] = disclose(value, pieces: pieces)
            }
            return .object(out)
        }
        return .null
    }

    private static func disclose(_ text: String, pieces: [Piece]) -> MCPAgentValue {
        if let exact = pieces.first(where: { $0.text == text }) { return .withheld(exact.kind) }
        var redacted = text
        var kind: Withheld?
        for piece in pieces where piece.text.count >= substringFloor && redacted.contains(piece.text) {
            redacted = redacted.replacingOccurrences(of: piece.text, with: marker)
            if kind == nil { kind = piece.kind }
        }
        if redacted == text { return .text(MCPDisclosedText(text)) }
        if redacted.isEmpty || redacted == marker, let kind { return .withheld(kind) }
        return .text(MCPDisclosedText(redacted))
    }

    private static func canonical(_ number: NSNumber) -> String {
        let value = number.doubleValue
        if value.isFinite, value.rounded() == value, abs(value) < 1e15 { return String(Int64(value)) }
        return String(value)
    }

    private var keyName: String {
        switch self {
        case .text(let text): return text.value.isEmpty ? "withheld" : text.value
        case .withheld: return "withheld"
        case .null, .bool, .number, .list, .object: return "withheld"
        }
    }

    private struct Piece {
        var text: String
        var kind: Withheld

        static func make(_ secrets: MCPSecrets) -> [Piece] {
            var seen: Set<String> = []
            var pieces: [Piece] = []
            func add(_ text: String, _ kind: Withheld) {
                guard !text.isEmpty, text != MCPAgentValue.marker, seen.insert(text).inserted else { return }
                pieces.append(Piece(text: text, kind: kind))
                // btoa(secret) is the obvious way to carry the characters out without the
                // literal. The encoding is withheld with the same kind and still stores no secret.
                guard text.count >= MCPAgentValue.substringFloor, let data = text.data(using: .utf8) else { return }
                let encoded = data.base64EncodedString()
                if encoded != text, seen.insert(encoded).inserted {
                    pieces.append(Piece(text: encoded, kind: kind))
                }
            }
            for item in secrets.items {
                switch item {
                case .password(let text): add(text, .password)
                case .fieldValue(let text): add(text, .fieldValue)
                case .incognito(let page):
                    add(page.title, .incognito)
                    add(page.url, .incognito)
                    add(page.body, .incognito)
                }
            }
            return pieces.sorted { $0.text.count > $1.text.count }
        }
    }
}

/// A tool result an agent may receive. Built by withholding `MCPSecrets`, or from ordinary
/// tabs and snapshot rows, which have no field for an incognito page, a password, or a
/// control's current value.
public struct MCPAgentResult: Equatable, Sendable, MCPAgentReturnable {
    public var value: MCPAgentValue
    public var failed: Bool

    init(value: MCPAgentValue, failed: Bool) {
        self.value = value
        self.failed = failed
    }

    public func agentResult() -> MCPAgentResult { self }

    public static func disclosing(_ raw: Any, secrets: MCPSecrets, failed: Bool = false) -> MCPAgentResult {
        MCPAgentResult(value: .disclosed(raw, secrets: secrets), failed: failed)
    }

    /// Ordinary tabs are copied. An incognito page is not a row, and its title, URL and body
    /// are not read into the result.
    public static func tabs(_ sources: [MCPTabSource]) -> MCPAgentResult {
        var rows: [MCPAgentValue] = []
        for source in sources {
            switch source {
            case .ordinary(let tab): rows.append(tab.value)
            case .incognito: break
            }
        }
        return MCPAgentResult(value: .list(rows), failed: false)
    }

    public func encodedText() -> String {
        let payload = value.jsonObject()
        let object: Any = (payload is [Any] || payload is [String: Any]) ? payload : ["value": payload]
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// The MCP `tools/call` result. The text is `encodedText()`, so a withheld secret is not in it.
    public func content() -> [String: Any] {
        let text = encodedText()
        guard !text.isEmpty else { return MCPProtocol.content("Result could not be shown.", failed: true) }
        return MCPProtocol.content(text, failed: failed)
    }
}

/// One sidebar or windowless tab an agent may be listed. There is no incognito case and no
/// page body: keys other than the listing fields are dropped, including a smuggled value.
public struct MCPListedTab: Equatable, Sendable {
    public static let keys = ["id", "title", "url", "space", "section", "folder", "owned", "loaded", "closed",
                              "windowless", "selected", "active", "webPage", "splitId", "splitPaneIndex",
                              "splitPaneCount", "dialog"]
    public var value: MCPAgentValue

    public init(json: [String: Any]) {
        var fields: [String: Any] = [:]
        for key in Self.keys where json[key] != nil { fields[key] = json[key] }
        value = .disclosed(fields, secrets: .none)
    }

    public func object() -> [String: Any] {
        value.jsonObject() as? [String: Any] ?? [:]
    }
}

public enum MCPTabSource: Equatable, Sendable {
    case ordinary(MCPListedTab)
    /// Not representable as a listed tab. `MCPAgentResult.tabs` drops it without copying the page.
    case incognito(MCPIncognitoPage)
}

/// One `page_snapshot` row. `value` is not a property: an accessibility value passed in
/// `properties` is ignored, along with any other key that is not a state flag.
public struct MCPAgentElement: Equatable, Sendable, MCPAgentReturnable {
    private static let stateKeys = ["checked", "selected", "expanded", "disabled", "focused", "required", "level"]
    public var value: MCPAgentValue

    public init(role: String, name: String, ref: String? = nil, frame: Int? = nil, crossSite: String? = nil, properties: [String: Any] = [:]) {
        var fields: [String: Any] = ["role": role, "name": name]
        if let ref { fields["ref"] = ref }
        if let frame { fields["frame"] = frame }
        if let crossSite { fields["crossSite"] = crossSite }
        for key in Self.stateKeys {
            if let property = properties[key] { fields[key] = property }
        }
        value = .disclosed(fields, secrets: .none)
    }

    public func object() -> [String: Any] {
        value.jsonObject() as? [String: Any] ?? [:]
    }

    public func agentResult() -> MCPAgentResult {
        MCPAgentResult(value: value, failed: false)
    }
}
