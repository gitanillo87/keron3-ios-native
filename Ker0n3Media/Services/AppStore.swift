import Foundation
import SwiftUI

struct AppSettings: Codable {
    var tmdbKey: String = "f090bb54758cabf231fb605d3e3e0468"
    var language: String = "es-ES"
    var region: String = "ES"
    var torrentioProviders: String = "providers=yts,eztv,rarbg,1337x,thepiratebay,kickasstorrents,torrentgalaxy,magnetdl,nyaasi,mejortorrent,wolfmax4k,cinecalidad,besttorrents|language=spanish"
    var peerflix: Bool = true
    var torrentio: Bool = true
    var extraManifest: String = ""
    var pelisManifest: String = ""
    var provider: String = "auto" // auto|alldebrid|realdebrid|torbox|none
    var adKey: String = ""
    var rdKey: String = ""
    var tbKey: String = ""
    // Nombres/estado de cuenta (como Android k3_*_user)
    var adUser: String = ""
    var rdUser: String = ""
    var tbUser: String = ""
    var onlySpanish: Bool = true
    // Opciones extra
    var mdblistKey: String = ""
    var traktEnabled: Bool = false
    var traktUser: String = ""
    var traktClientId: String = "" // si vacío, usa el valor por defecto de la app
    var traktAccessToken: String = ""
    var traktRefreshToken: String = ""
    var traktExpiresAt: Int64 = 0
    var autoTrailer: Bool = true
    var trailerSound: Bool = false
    var subtitleSize: Double = 22
    // Reproduccion
    var autoPlaySource: Bool = true
    var excludedQualities: String = "" // coma-separado: cam,sd,720p,1080p,2160p

    enum CodingKeys: String, CodingKey {
        case tmdbKey, language, region, torrentioProviders, peerflix, torrentio, extraManifest, pelisManifest
        case provider, adKey, rdKey, tbKey, adUser, rdUser, tbUser
        case onlySpanish, mdblistKey, traktEnabled, traktUser, traktClientId, traktAccessToken, traktRefreshToken, traktExpiresAt, autoTrailer, trailerSound, subtitleSize
        case autoPlaySource, excludedQualities
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        tmdbKey = try c.decodeIfPresent(String.self, forKey: .tmdbKey) ?? d.tmdbKey
        language = try c.decodeIfPresent(String.self, forKey: .language) ?? d.language
        region = try c.decodeIfPresent(String.self, forKey: .region) ?? d.region
        torrentioProviders = try c.decodeIfPresent(String.self, forKey: .torrentioProviders) ?? d.torrentioProviders
        peerflix = try c.decodeIfPresent(Bool.self, forKey: .peerflix) ?? d.peerflix
        torrentio = try c.decodeIfPresent(Bool.self, forKey: .torrentio) ?? d.torrentio
        extraManifest = try c.decodeIfPresent(String.self, forKey: .extraManifest) ?? d.extraManifest
        pelisManifest = try c.decodeIfPresent(String.self, forKey: .pelisManifest) ?? d.pelisManifest
        provider = try c.decodeIfPresent(String.self, forKey: .provider) ?? d.provider
        adKey = try c.decodeIfPresent(String.self, forKey: .adKey) ?? d.adKey
        rdKey = try c.decodeIfPresent(String.self, forKey: .rdKey) ?? d.rdKey
        tbKey = try c.decodeIfPresent(String.self, forKey: .tbKey) ?? d.tbKey
        adUser = try c.decodeIfPresent(String.self, forKey: .adUser) ?? d.adUser
        rdUser = try c.decodeIfPresent(String.self, forKey: .rdUser) ?? d.rdUser
        tbUser = try c.decodeIfPresent(String.self, forKey: .tbUser) ?? d.tbUser
        onlySpanish = try c.decodeIfPresent(Bool.self, forKey: .onlySpanish) ?? d.onlySpanish
        mdblistKey = try c.decodeIfPresent(String.self, forKey: .mdblistKey) ?? d.mdblistKey
        traktEnabled = try c.decodeIfPresent(Bool.self, forKey: .traktEnabled) ?? d.traktEnabled
        traktUser = try c.decodeIfPresent(String.self, forKey: .traktUser) ?? d.traktUser
        traktClientId = try c.decodeIfPresent(String.self, forKey: .traktClientId) ?? d.traktClientId
        traktAccessToken = try c.decodeIfPresent(String.self, forKey: .traktAccessToken) ?? d.traktAccessToken
        traktRefreshToken = try c.decodeIfPresent(String.self, forKey: .traktRefreshToken) ?? d.traktRefreshToken
        traktExpiresAt = try c.decodeIfPresent(Int64.self, forKey: .traktExpiresAt) ?? d.traktExpiresAt
        autoTrailer = try c.decodeIfPresent(Bool.self, forKey: .autoTrailer) ?? d.autoTrailer
        trailerSound = try c.decodeIfPresent(Bool.self, forKey: .trailerSound) ?? d.trailerSound
        subtitleSize = try c.decodeIfPresent(Double.self, forKey: .subtitleSize) ?? d.subtitleSize
        autoPlaySource = try c.decodeIfPresent(Bool.self, forKey: .autoPlaySource) ?? d.autoPlaySource
        excludedQualities = try c.decodeIfPresent(String.self, forKey: .excludedQualities) ?? d.excludedQualities
    }
}

@MainActor
final class AppStore: ObservableObject {
    @Published var settings: AppSettings { didSet { save(settings, key: "settings") } }
    @Published var favorites: [FavoriteItem] { didSet { save(favorites, key: "favorites") } }
    @Published var history: [HistoryItem] { didSet { save(history, key: "history") } }
    @Published var homeMenu: HomeMenuConfig { didSet { persistHomeMenu(homeMenu, scope: .home) } }
    @Published var moviesMenu: HomeMenuConfig { didSet { persistHomeMenu(moviesMenu, scope: .movies) } }
    @Published var seriesMenu: HomeMenuConfig { didSet { persistHomeMenu(seriesMenu, scope: .series) } }

    init() {
        settings = Self.load("settings") ?? AppSettings()
        favorites = Self.load("favorites") ?? []
        history = Self.load("history") ?? []
        let file = Self.loadCatalog()
        homeMenu = HomeMenuStore.merged(saved: HomeMenuStore.load(scope: .home), file: file, scope: .home)
        moviesMenu = HomeMenuStore.merged(saved: HomeMenuStore.load(scope: .movies), file: file, scope: .movies)
        seriesMenu = HomeMenuStore.merged(saved: HomeMenuStore.load(scope: .series), file: file, scope: .series)
    }

    // MARK: Favorites / history

    func isFavorite(kind: String, id: Int) -> Bool { favorites.contains { $0.kind == kind && $0.tmdbId == id } }
    func toggleFavorite(_ item: FavoriteItem) {
        if let idx = favorites.firstIndex(where: { $0.id == item.id }) { favorites.remove(at: idx) }
        else { favorites.insert(item, at: 0) }
    }
    func pushHistory(_ item: HistoryItem) {
        history.removeAll { $0.id == item.id }
        history.insert(item, at: 0)
        if history.count > 100 { history = Array(history.prefix(100)) }
    }

    // MARK: Home menu

    func visibleHomeRows() -> [HomeRowConfig] {
        homeMenu.rows.filter { $0.enabled }
    }

    func menuConfig(for scope: MenuScope) -> HomeMenuConfig {
        switch scope { case .home: return homeMenu; case .movies: return moviesMenu; case .series: return seriesMenu }
    }

    func setMenuConfig(_ config: HomeMenuConfig, for scope: MenuScope) {
        switch scope { case .home: homeMenu = config; case .movies: moviesMenu = config; case .series: seriesMenu = config }
    }

    func enabledDefs(for scope: MenuScope) -> [CatalogDef] {
        menuConfig(for: scope).rows.filter { $0.enabled }.map { $0.toCatalogDef() }
    }

    func resetMenu(scope: MenuScope) {
        setMenuConfig(HomeMenuStore.defaultConfig(from: Self.loadCatalog(), scope: scope), for: scope)
    }

    func moveRows(scope: MenuScope, from source: IndexSet, to destination: Int) {
        var cfg = menuConfig(for: scope)
        cfg.rows.move(fromOffsets: source, toOffset: destination)
        setMenuConfig(cfg, for: scope)
    }

    func addRow(scope: MenuScope, def: CatalogDef) {
        var cfg = menuConfig(for: scope)
        guard !cfg.rows.contains(where: { $0.key == def.key }) else { return }
        guard cfg.rows.count < HomeMenuConfig.maxRows else { return }
        cfg.rows.append(HomeRowConfig(
            key: def.key, label: def.label, kind: def.kind, ep: def.ep, extra: def.extra,
            enabled: true, isCustom: false, originalLabel: def.label
        ))
        setMenuConfig(cfg, for: scope)
    }

    func resetHomeMenu() {
        homeMenu = HomeMenuStore.defaultConfig(from: Self.loadCatalog())
    }

    func moveHomeRows(from source: IndexSet, to destination: Int) {
        homeMenu.rows.move(fromOffsets: source, toOffset: destination)
    }

    func removeHomeRow(at offsets: IndexSet) {
        for i in offsets {
            let row = homeMenu.rows[i]
            if !row.isCustom { homeMenu.deletedDefaults.append(row.key) }
        }
        homeMenu.rows.remove(atOffsets: offsets)
    }

    func addHomeRow(def: CatalogDef) {
        guard !homeMenu.rows.contains(where: { $0.key == def.key }) else { return }
        guard homeMenu.rows.count < HomeMenuConfig.maxRows else { return }
        homeMenu.rows.append(HomeRowConfig(
            key: def.key, label: def.label, kind: def.kind, ep: def.ep, extra: def.extra,
            enabled: true, isCustom: false, originalLabel: def.label
        ))
        homeMenu.deletedDefaults.removeAll { $0 == def.key }
    }

    func addCustomHomeRow(label: String, def: CatalogDef) {
        guard homeMenu.rows.count < HomeMenuConfig.maxRows else { return }
        // crea una fila custom basada en una def del catálogo
        let base = def.key
        var newKey = "custom-\(base)"
        var n = 2
        let existing = Set(homeMenu.rows.map { $0.key })
        while existing.contains(newKey) { newKey = "custom-\(base)-\(n)"; n += 1 }
        homeMenu.rows.append(HomeRowConfig(
            key: newKey, label: label.isEmpty ? def.label : label, kind: def.kind, ep: def.ep, extra: def.extra,
            enabled: true, isCustom: true, originalLabel: def.label
        ))
    }

    // MARK: Accounts helpers

    func isLinked(_ p: PlayProvider) -> Bool { PlayAccount.isLinked(p, settings: settings) }
    func isTraktLinked() -> Bool { settings.traktEnabled && !settings.traktAccessToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func accountStatus(_ p: PlayProvider) -> String {
        let key = PlayAccount.key(for: p, settings: settings)
        if key.isEmpty { return "Sin vincular" }
        let name = PlayAccount.userName(for: p, settings: settings)
        return name.isEmpty ? AccountFormat.linked : name
    }

    func setAccountKey(_ p: PlayProvider, key: String, user: String) {
        switch p {
        case .alldebrid:
            settings.adKey = key
            settings.adUser = user
        case .realdebrid:
            settings.rdKey = key
            settings.rdUser = user
        case .torbox:
            settings.tbKey = key
            settings.tbUser = user
        }
    }

    func clearAccount(_ p: PlayProvider) {
        setAccountKey(p, key: "", user: "")
    }

    // MARK: Persistence


    func removeRows(scope: MenuScope, at offsets: IndexSet) {
        var cfg = menuConfig(for: scope)
        for i in offsets {
            guard cfg.rows.indices.contains(i) else { continue }
            let row = cfg.rows[i]
            if !row.isCustom { cfg.deletedDefaults.append(row.key) }
        }
        cfg.rows.remove(atOffsets: offsets)
        setMenuConfig(cfg, for: scope)
    }

    func addCustomRow(scope: MenuScope, name: String, def: CatalogDef) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var cfg = menuConfig(for: scope)
        guard cfg.rows.count < HomeMenuConfig.maxRows else { return }
        let base = def.key
        var customKey = "custom_" + base
        var n = 2
        let existing = Set(cfg.rows.map { $0.key })
        while existing.contains(customKey) { customKey = "custom_" + base + "_" + String(n); n += 1 }
        cfg.rows.append(HomeRowConfig(
            key: customKey, label: trimmed, kind: def.kind, ep: def.ep, extra: def.extra,
            enabled: true, isCustom: true, originalLabel: def.label
        ))
        setMenuConfig(cfg, for: scope)
    }
    private func persistHomeMenu(_ config: HomeMenuConfig, scope: MenuScope) {
        HomeMenuStore.save(config, scope: scope)
    }

    private func save<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: key) }
    }
    private static func load<T: Decodable>(_ key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    static func loadCatalog() -> CatalogFile {
        guard let url = Bundle.main.url(forResource: "listas", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(CatalogFile.self, from: data) else {
            return CatalogFile(lists: [], groups: [])
        }
        return file
    }
}
