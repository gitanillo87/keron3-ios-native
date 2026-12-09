import Foundation

final class TMDBService {
    static let shared = TMDBService()
    private let base = "https://api.themoviedb.org/3"
    private let img = "https://image.tmdb.org/t/p/"

    func image(_ path: String?, size: String = "w500") -> URL? {
        guard let path, !path.isEmpty else { return nil }
        if path.hasPrefix("http") { return URL(string: path) }
        return URL(string: img + size + path)
    }

    private func get<T: Decodable>(_ path: String, query: [String:String], as: T.Type, settings: AppSettings) async throws -> T {
        var comps = URLComponents(string: base + "/" + path.trimmingCharacters(in: CharacterSet(charactersIn: "/")))!
        var items = [URLQueryItem(name: "api_key", value: settings.tmdbKey), URLQueryItem(name: "language", value: settings.language), URLQueryItem(name: "region", value: settings.region)]
        for (k,v) in query { items.append(URLQueryItem(name: k, value: v)) }
        comps.queryItems = items
        let (data, resp) = try await URLSession.shared.data(from: comps.url!)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T.self, from: data)
    }

    func catalog(def: CatalogDef, page: Int, settings: AppSettings) async throws -> TMDBListResponse {
        var q = ["page":"\(page)"]
        for (k,v) in (def.extra ?? [:]) { q[k] = resolveDates(v) }
        return try await get(def.ep, query: q, as: TMDBListResponse.self, settings: settings)
    }

    func search(_ query: String, settings: AppSettings) async throws -> [TMDBItem] {
        let res: TMDBListResponse = try await get("search/multi", query: ["query":query, "page":"1", "include_adult":"false"], as: TMDBListResponse.self, settings: settings)
        return res.results.filter { $0.mediaType == "movie" || $0.mediaType == "tv" }
    }

    func detail(kind: String, id: Int, settings: AppSettings) async throws -> TMDBDetail {
        try await get("\(kind)/\(id)", query: ["append_to_response":"external_ids,credits,videos,recommendations,similar"], as: TMDBDetail.self, settings: settings)
    }

    func season(tvId: Int, season: Int, settings: AppSettings) async throws -> TMDBSeasonDetail {
        try await get("tv/\(tvId)/season/\(season)", query: [:], as: TMDBSeasonDetail.self, settings: settings)
    }

    func imdbId(kind: String, id: Int, settings: AppSettings) async -> String? {
        if let d = try? await detail(kind: kind, id: id, settings: settings), let imdb = d.externalIds?.imdbId, !imdb.isEmpty { return imdb }
        return nil
    }

    func person(id: Int, settings: AppSettings) async throws -> TMDBPersonDetail {
        try await get("person/\(id)", query: [:], as: TMDBPersonDetail.self, settings: settings)
    }

    func personCredits(id: Int, settings: AppSettings) async throws -> TMDBPersonCredits {
        try await get("person/\(id)/combined_credits", query: [:], as: TMDBPersonCredits.self, settings: settings)
    }

    private func resolveDates(_ v: String) -> String {
        let today = Date()
        let cal = Calendar.current
        let fmt = DateFormatter(); fmt.dateFormat = "yyyy-MM-dd"
        var out = v.replacingOccurrences(of: "{hoy}", with: fmt.string(from: today))
        if let r = out.range(of: "\\{hoy-(\\d+)\\}", options: .regularExpression) {
            let m = String(out[r])
            let n = Int(m.filter(\.isNumber)) ?? 0
            if let d = cal.date(byAdding: .day, value: -n, to: today) { out = out.replacingOccurrences(of: m, with: fmt.string(from: d)) }
        }
        if let r = out.range(of: "\\{anio-(\\d+)\\}", options: .regularExpression) {
            let m = String(out[r]); let n = Int(m.filter(\.isNumber)) ?? 0
            let year = cal.component(.year, from: today) - n
            out = out.replacingOccurrences(of: m, with: String(year))
        }
        return out
    }
}
