import Foundation

extension Locale {
    /// Display names use the app's language and dates and numbers keep the user's region.
    public static var weftInterface: Locale {
        let current = Locale.current
        var components = Locale.Components(locale: current)
        components.languageComponents = .init(identifier: Bundle.main.preferredLocalizations.first ?? "en")
        components.region = current.region
        return Locale(components: components)
    }
}
