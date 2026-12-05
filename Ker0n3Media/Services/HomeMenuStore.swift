import Foundation

struct HomeRowConfig: Codable, Identifiable, Hashable {
    var id: String { key }
    let key: String
    var label: String
    var kind: String
    var ep: String
    var extra: [String: String]?
    var enabled: Bool
    var isCustom: Bool
    var originalLabel: String

    func toCatalogDef() -> CatalogDef {
        CatalogDef(key: key, label: label, kind: kind, ep: ep, extra: extra)
    }
}

struct HomeMenuConfig: Codable {
    var rows: [HomeRowConfig]
    var deletedDefaults: [String]

    static let maxRows = 18
}

enum MenuScope: String, CaseIterable, Identifiable {
    case home, movies, series
    var id: String { rawValue }
    var title: String {
        switch self {
        case .home: return "Inicio"
        case .movies: return "Películas"
        case .series: return "Series"
        }
    }
    var storageKey: String {
        switch self {
        case .home: return "home_menu_config"
        case .movies: return "movies_menu_config"
        case .series: return "series_menu_config"
        }
    }
}

enum HomeMenuStore {
    static func load(scope: MenuScope = .home) -> HomeMenuConfig? {
        guard let data = UserDefaults.standard.data(forKey: scope.storageKey) else { return nil }
        return try? JSONDecoder().decode(HomeMenuConfig.self, from: data)
    }

    static func save(_ config: HomeMenuConfig, scope: MenuScope = .home) {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: scope.storageKey)
        }
    }

    static func reset(scope: MenuScope = .home) {
        UserDefaults.standard.removeObject(forKey: scope.storageKey)
    }

    /// Construye la config por defecto a partir del listas.json del bundle.
    static func defaultConfig(from file: CatalogFile, scope: MenuScope = .home) -> HomeMenuConfig {
        let rows = file.lists
            .filter { isSupported(ep: $0.ep) }
            .filter { def in
                switch scope {
                case .home: return true
                case .movies: return def.kind == "movie"
                case .series: return def.kind == "tv"
                }
            }
            .map { def in
                HomeRowConfig(
                    key: def.key,
                    label: def.label,
                    kind: def.kind,
                    ep: def.ep,
                    extra: def.extra,
                    enabled: true,
                    isCustom: false,
                    originalLabel: def.label
                )
            }
        return HomeMenuConfig(rows: rows, deletedDefaults: [])
    }

    /// Fusiona la config guardada con el catalogo actual (por si trae filas nuevas).
    static func merged(saved: HomeMenuConfig?, file: CatalogFile, scope: MenuScope = .home) -> HomeMenuConfig {
        let defaults = defaultConfig(from: file, scope: scope)
        guard var saved else { return defaults }
        let savedKeys = Set(saved.rows.map { $0.key })
        let deleted = Set(saved.deletedDefaults)
        let newOnes = defaults.rows.filter { !savedKeys.contains($0.key) && !deleted.contains($0.key) }
        if !newOnes.isEmpty {
            saved.rows.append(contentsOf: newOnes)
        }
        let defaultKeys = Set(defaults.rows.map { $0.key })
        saved.rows.removeAll { !$0.isCustom && !defaultKeys.contains($0.key) }
        return saved
    }

    static func isSupported(ep: String) -> Bool {
        ep.range(of: "^(trending|movie|tv|discover|search)/", options: .regularExpression) != nil
    }
}
