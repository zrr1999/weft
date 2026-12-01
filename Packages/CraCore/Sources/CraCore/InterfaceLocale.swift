import Foundation

extension Locale {
    /// The language selected for the app can differ from the system language.
    public static var weftInterface: Locale {
        Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
    }
}
