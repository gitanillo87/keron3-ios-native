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
        case .movies: return "Pel?culas"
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
    // Fijas por defecto (como Android: tops/clave visibles) + un peque?o grupo aleatorio.
    private static let homeFixedKeys: Set<String> = [
        "tendencias-pelis-semana", "tendencias-series-semana",
        "populares-pelis", "populares-series",
        "top10-pelis", "top10-series",
        "novedades-pelis", "ultimas-pelis",
        "nuevas-series", "actualizadas-series",
        "emision-series", "cines-pelis"
    ]
    private static let moviesFixedKeys: Set<String> = [
        "tendencias-pelis-semana", "populares-pelis", "top10-pelis",
        "novedades-pelis", "ultimas-pelis", "cines-pelis", "recomendadas-pelis"
    ]
    private static let seriesFixedKeys: Set<String> = [
        "tendencias-series-semana", "populares-series", "top10-series",
        "nuevas-series", "actualizadas-series", "emision-series", "recomendadas-series"
    ]

    static func isSupported(ep: String) -> Bool {
        let e = ep.trimmingCharacters(in: .whitespacesAndNewlines)
        if e.isEmpty { return false }
        // Soporta endpoints TMDB usados por listas.json (discover/movie|tv, movie/*, tv/*, trending/*)
        let okPrefixes = ["discover/", "movie/", "tv/", "trending/"]
        return okPrefixes.contains(where: { e.hasPrefix($0) })
    }

    static func load(scope: MenuScope = .home) -> HomeMenuConfig? {
        guard let data = UserDefaults.standard.data(forKey: scope.storageKey) else { return nil }
        return try? JSONDecoder().decode(HomeMenuConfig.self, from: data)
    }

    static func save(_ config: HomeMenuConfig, scope: MenuScope = .home) {
        let clamped = HomeMenuConfig(rows: Array(config.rows.prefix(HomeMenuConfig.maxRows)), deletedDefaults: config.deletedDefaults)
        if let data = try? JSONEncoder().encode(clamped) {
            UserDefaults.standard.set(data, forKey: scope.storageKey)
        }
    }

    static func localDefs(scope: MenuScope) -> [CatalogDef] {
        switch scope {
        case .home:
            return [
                CatalogDef(key: "local-continue-movies", label: "Pel?culas en seguimiento", kind: "movie", ep: "local://continue-movies", extra: nil),
                CatalogDef(key: "local-continue-series", label: "Series en seguimiento", kind: "tv", ep: "local://continue-series", extra: nil),
            ]
        case .movies:
            return [
                CatalogDef(key: "local-continue-movies", label: "Pel?culas en seguimiento", kind: "movie", ep: "local://continue-movies", extra: nil),
            ]
        case .series:
            return [
                CatalogDef(key: "local-continue-series", label: "Series en seguimiento", kind: "tv", ep: "local://continue-series", extra: nil),
            ]
        }
    }

    static func defaults(from defs: [CatalogDef], scope: MenuScope = .home) -> HomeMenuConfig {
        let filtered = defs.filter { def in
            switch scope {
            case .home: return true
            case .movies: return def.kind == "movie"
            case .series: return def.kind == "tv"
            }
        }
        let fixed: Set<String>
        let randomCount: Int
        switch scope {
        case .home:
            fixed = homeFixedKeys
            randomCount = 4
        case .movies:
            fixed = moviesFixedKeys
            randomCount = 4
        case .series:
            fixed = seriesFixedKeys
            randomCount = 4
        }

        let fixedRows = filtered.filter { fixed.contains($0.key) }
        let rest = filtered.filter { !fixed.contains($0.key) }.shuffled()
        let randomRows = Array(rest.prefix(randomCount))
        let enabledKeys = Set((fixedRows + randomRows).map(\.key))

        var rows: [HomeRowConfig] = []

        // Filas locales (seguimiento) al principio
        for def in localDefs(scope: scope) {
            rows.append(HomeRowConfig(
                key: def.key, label: def.label, kind: def.kind, ep: def.ep, extra: def.extra,
                enabled: true, isCustom: false, originalLabel: def.label
            ))
        }

        for def in filtered {
            rows.append(HomeRowConfig(
                key: def.key,
                label: def.label,
                kind: def.kind,
                ep: def.ep,
                extra: def.extra,
                enabled: enabledKeys.contains(def.key),
                isCustom: false,
                originalLabel: def.label
            ))
        }
        return HomeMenuConfig(rows: rows, deletedDefaults: [])
    }

    // Compat con AppStore actual
    static func defaultConfig(from file: CatalogFile, scope: MenuScope = .home) -> HomeMenuConfig {
        defaults(from: file.lists, scope: scope)
    }

    static func merged(saved: HomeMenuConfig?, file: CatalogFile, scope: MenuScope = .home) -> HomeMenuConfig {
        merge(defaults: file.lists, saved: saved, scope: scope)
    }

    static func merge(defaults defs: [CatalogDef], saved: HomeMenuConfig?, scope: MenuScope = .home) -> HomeMenuConfig {
        guard let saved else { return defaults(from: defs, scope: scope) }

        // Migraci?n: configs antiguas que ven?an con TODO habilitado (sin personalizaci?n real)
        // se reemplazan por los nuevos defaults (fijas + pocas aleatorias).
        let customCount = saved.rows.filter { $0.isCustom }.count
        let enabledCount = saved.rows.filter { $0.enabled }.count
        let looksLegacyAllEnabled = customCount == 0 && saved.deletedDefaults.isEmpty && !saved.rows.isEmpty && enabledCount == saved.rows.count
        if looksLegacyAllEnabled {
            return defaults(from: defs, scope: scope)
        }
        var byKey = Dictionary(uniqueKeysWithValues: defs.map { ($0.key, $0) })
        let local = Dictionary(uniqueKeysWithValues: localDefs(scope: scope).map { ($0.key, $0) })
        var out: [HomeRowConfig] = []
        for row in saved.rows {
            if row.isCustom {
                out.append(row)
            } else if let def = byKey[row.key] {
                // Mantener el orden del usuario, pero refrescar metadatos del cat?logo
                let enabled = row.enabled
                let label = row.label.isEmpty ? def.label : row.label
                out.append(HomeRowConfig(key: def.key, label: label, kind: def.kind, ep: def.ep, extra: def.extra, enabled: enabled, isCustom: false, originalLabel: def.label))
                byKey.removeValue(forKey: row.key)
            } else if let def = local[row.key] {
                let label = row.label.isEmpty ? def.label : row.label
                out.append(HomeRowConfig(key: def.key, label: label, kind: def.kind, ep: def.ep, extra: def.extra, enabled: row.enabled, isCustom: false, originalLabel: def.label))
            }
        }
        // Asegurar que las filas locales existan (si no fueron borradas)
        let existingKeys = Set(out.map(\.key))
        for def in localDefs(scope: scope) where !existingKeys.contains(def.key) {
            if saved.deletedDefaults.contains(def.key) { continue }
            out.insert(HomeRowConfig(key: def.key, label: def.label, kind: def.kind, ep: def.ep, extra: def.extra, enabled: true, isCustom: false, originalLabel: def.label), at: 0)
        }
        // A?adir filas nuevas del cat?logo que no exist?an (no eliminadas por el usuario)
        for def in defs where byKey[def.key] != nil {
            if saved.deletedDefaults.contains(def.key) { continue }
            let allowed: Bool
            switch scope {
            case .home: allowed = true
            case .movies: allowed = def.kind == "movie"
            case .series: allowed = def.kind == "tv"
            }
            guard allowed else { continue }
            out.append(HomeRowConfig(key: def.key, label: def.label, kind: def.kind, ep: def.ep, extra: def.extra, enabled: false, isCustom: false, originalLabel: def.label))
        }
        return HomeMenuConfig(rows: out, deletedDefaults: saved.deletedDefaults)
    }
}
