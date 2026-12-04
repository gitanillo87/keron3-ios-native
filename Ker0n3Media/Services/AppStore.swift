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
    var provider: String = "alldebrid" // alldebrid|realdebrid|torbox|none
    var adKey: String = ""
    var rdKey: String = ""
    var tbKey: String = ""
    var onlySpanish: Bool = true
    // Opciones extra para parecerse a Android
    var mdblistKey: String = ""
    var traktEnabled: Bool = false
    var autoTrailer: Bool = true
    var trailerSound: Bool = false
    var subtitleSize: Double = 22
}

@MainActor
final class AppStore: ObservableObject {
    @Published var settings: AppSettings { didSet { save(settings, key: "settings") } }
    @Published var favorites: [FavoriteItem] { didSet { save(favorites, key: "favorites") } }
    @Published var history: [HistoryItem] { didSet { save(history, key: "history") } }

    init() {
        settings = Self.load("settings") ?? AppSettings()
        favorites = Self.load("favorites") ?? []
        history = Self.load("history") ?? []
    }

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

    private func save<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: key) }
    }
    private static func load<T: Decodable>(_ key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}
