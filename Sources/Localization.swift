import Foundation

enum SnowTaleResources {
    static let isApplicationBundle = Bundle.main.bundleURL.pathExtension == "app"

    static let directory: URL = {
        let main = Bundle.main
        let resources = isApplicationBundle ? main.resourceURL : main.executableURL?
            .deletingLastPathComponent().appendingPathComponent("Resources", isDirectory: true)
        return resources ?? main.bundleURL
    }()
}

struct LocalizationCatalog {
    static let fallbackLanguage = "en"

    let language: String
    let locale: Locale
    private let selectedBundle: Bundle?
    private let fallbackBundle: Bundle?
    private let fallbackLocale: Locale

    static func availableLanguages(in resources: URL) -> [String] {
        let languageDirectories = (try? FileManager.default.contentsOfDirectory(at: resources, includingPropertiesForKeys: nil)) ?? []
        let languages = languageDirectories.filter { $0.pathExtension == "lproj" }
            .map { $0.deletingPathExtension().lastPathComponent }
            .filter { $0 != "Base" && $0 != fallbackLanguage }
            .sorted()
        return [fallbackLanguage] + languages
    }

    init(resources: URL, preferences: [String]) {
        language = Bundle.preferredLocalizations(from: Self.availableLanguages(in: resources),
                                                  forPreferences: preferences).first ?? Self.fallbackLanguage
        locale = Self.formattingLocale(for: language)
        fallbackLocale = Self.formattingLocale(for: Self.fallbackLanguage)

        selectedBundle = Bundle(url: resources.appendingPathComponent("\(language).lproj", isDirectory: true))
        fallbackBundle = Bundle(url: resources.appendingPathComponent("\(Self.fallbackLanguage).lproj", isDirectory: true))
    }

    private static func formattingLocale(for language: String) -> Locale {
        var components = Locale.Components(locale: .current)
        components.languageComponents = Locale.Language.Components(identifier: language)
        return Locale(components: components)
    }

    private func translation(for key: String) -> (value: String, locale: Locale) {
        if let value = selectedBundle?.localizedString(forKey: key, value: nil, table: nil), value != key {
            return (value, locale)
        }
        let fallback = fallbackBundle?.localizedString(forKey: key, value: nil, table: nil) ?? key
        return (fallback, fallbackLocale)
    }

    func text(_ key: String) -> String {
        translation(for: key).value
    }

    func format(_ key: String, arguments: [CVarArg]) -> String {
        let translation = translation(for: key)
        return String(format: translation.value, locale: translation.locale, arguments: arguments)
    }
}

enum L10n {
    private static let preferenceKey = "snowtale.interfaceLanguage"
    private static let lock = NSLock()
    static let availableLanguages = LocalizationCatalog.availableLanguages(in: SnowTaleResources.directory)

    private static var selection: (language: String?, catalog: LocalizationCatalog) = {
        if let override = ProcessInfo.processInfo.environment["SNOWTALE_LANGUAGE"], !override.isEmpty {
            let catalog = makeCatalog(preferences: [override])
            return (catalog.language, catalog)
        }
        let saved = UserDefaults.standard.string(forKey: preferenceKey)
        let language = saved.flatMap { availableLanguages.contains($0) ? $0 : nil }
        return (language, makeCatalog(preferences: language.map { [$0] } ?? systemPreferences))
    }()

    private static var systemPreferences: [String] {
        (SnowTaleResources.isApplicationBundle ? Bundle.main.preferredLocalizations : []) + Locale.preferredLanguages
    }

    private static func makeCatalog(preferences: [String]) -> LocalizationCatalog {
        LocalizationCatalog(resources: SnowTaleResources.directory, preferences: preferences)
    }

    private static var catalog: LocalizationCatalog { lock.withLock { selection.catalog } }
    static var preferredLanguage: String? { lock.withLock { selection.language } }

    @MainActor static func selectLanguage(_ language: String?) -> Bool {
        if let language, !availableLanguages.contains(language) { return false }
        let catalog = makeCatalog(preferences: language.map { [$0] } ?? systemPreferences)
        let languageChanged = lock.withLock {
            let languageChanged = selection.catalog.language != catalog.language
            selection = (language, catalog)
            return languageChanged
        }
        UserDefaults.standard.set(language, forKey: preferenceKey)
        return languageChanged
    }

    static var locale: Locale { catalog.locale }
    static func text(_ key: String) -> String { catalog.text(key) }

    static func format(_ key: String, _ arguments: CVarArg...) -> String {
        catalog.format(key, arguments: arguments)
    }
}
