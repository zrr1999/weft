/// No loaded Chromium profile. Tests decide when its history answers.
public enum WeftCEFRuntime {
    public static func preference(_ pref: String, forProfile: String?) -> String? { nil }
    public static func setPreference(_ pref: String, json: String, forProfile: String?) -> Bool { false }
    public static func deleteHistoryURL(_ url: String, profilePath: String?) -> Bool { true }
    public static var searches: [([[String: Any]]) -> Void] = []
    public static func searchHistory(_ query: String, profilePath: String?, maxCount: Int, done: @escaping ([[String: Any]]) -> Void) {
        searches.append(done)
    }
}
