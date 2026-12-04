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

enum HomeMenuStore {
    private static let key = "home_menu_config"

    static func load() -> HomeMenuConfig? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(HomeMenuConfig.self, from: data)
    }

    static func save(_ config: HomeMenuConfig) {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    static func reset() {
        UserDefaults.standard.removeObject(forKey: key)
    }

    /// Construye la config por defecto a partir del listas.json del bundle.
    static func defaultConfig(from file: CatalogFile) -> HomeMenuConfig {
        let rows = file.lists
            .filter { isSupported(ep: $0.ep) }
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

    /// Fusiona la config guardada con el catálogo actual (por si el catálogo trae filas nuevas).
    static func merged(saved: HomeMenuConfig?, file: CatalogFile) -> HomeMenuConfig {
        let defaults = defaultConfig(from: file)
        guard var saved else { return defaults }
        let savedKeys = Set(saved.rows.map { $0.key })
        let deleted = Set(saved.deletedDefaults)
        // Añadir filas nuevas del catálogo que no estén guardadas ni borradas
        let newOnes = defaults.rows.filter { !savedKeys.contains($0.key) && !deleted.contains($0.key) }
        if !newOnes.isEmpty {
            saved.rows.append(contentsOf: newOnes)
        }
        // Quitar filas que ya no existen en el catálogo y no son custom
        let defaultKeys = Set(defaults.rows.map { $0.key })
        saved.rows.removeAll { !$0.isCustom && !defaultKeys.contains($0.key) }
        return saved
    }

    static func isSupported(ep: String) -> Bool {
        ep.range(of: "^(trending|movie|tv|discover|search)/", options: .regularExpression) != nil
    }
}
