import CoreFoundation
import Foundation

/// Best-effort filtering for one page_evaluate call. Only the script's data and display
/// strings are page content. CDP's keys and type tags must never depend on a form value.
public struct MCPEvaluationRedactor: Sendable {
    public struct Fields: Sendable {
        fileprivate let passwords: [String]
        fileprivate let fields: [String]

        /// A missing or malformed collection is different from a page with no controls.
        public init?(_ collection: Any) {
            guard let data = collection as? [String: [String]],
                  let passwords = data["passwords"], let fields = data["fields"] else { return nil }
            self.passwords = passwords
            self.fields = fields
        }
    }

    private enum Kind: String, Sendable { case password, fieldValue }
    private let matches: [String: Kind]
    private let fragments: [String]

    public init(before: Fields, after: Fields) {
        var matches: [String: Kind] = [:]
        func add(_ value: String, as kind: Kind) {
            guard !value.isEmpty, matches[value] != kind else { return }
            matches[value] = kind
            if value.count >= 4 { matches[Data(value.utf8).base64EncodedString()] = kind }
        }
        for value in before.fields + after.fields { add(value, as: .fieldValue) }
        for value in before.passwords + after.passwords { add(value, as: .password) }
        self.matches = matches
        // Replace longer matches first. Short values like "1" only match a whole value.
        fragments = matches.keys.filter { $0.count >= 4 }.sorted { $0.count > $1.count }
    }

    /// Runtime.evaluate returns a RemoteObject. Its description can repeat the value,
    /// including for numbers. Keep display fields as strings even when withholding them.
    public func response(_ reply: [String: Any]) -> [String: Any]? {
        guard var result = reply["result"] as? [String: Any], result["type"] is String else { return nil }
        if let value = result["value"] { result["value"] = filtered(value) }
        for key in ["description", "unserializableValue", "className"] {
            if let text = result[key] as? String { result[key] = redacted(text) }
        }
        return ["result": result]
    }

    public func redacted(_ text: String) -> String {
        if matches[text] != nil { return "…" }
        var output = text
        for fragment in fragments where output.contains(fragment) {
            output = output.replacingOccurrences(of: fragment, with: "…")
        }
        return output
    }

    private func filtered(_ value: Any) -> Any {
        if let text = value as? String {
            if let kind = matches[text] { return ["withheld": kind.rawValue] }
            return redacted(text)
        }
        if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
           let kind = matches[number.stringValue] {
            return ["withheld": kind.rawValue]
        }
        if let list = value as? [Any] { return list.map(filtered) }
        if let object = value as? [String: Any] {
            // Script-defined keys can themselves contain field data. Omit such entries
            // instead of renaming them and colliding with an unrelated key.
            var output: [String: Any] = [:]
            for (key, item) in object where redacted(key) == key {
                output[key] = filtered(item)
            }
            return output
        }
        return value
    }
}
