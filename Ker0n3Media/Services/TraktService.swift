import Foundation

struct TraktDeviceCode {
    let deviceCode: String
    let userCode: String
    let verificationUrl: String
    let expiresIn: Int
    let interval: Int
}

enum TraktPollResult {
    case pending
    case slowDown
    case expired
    case denied
    case approved(accessToken: String, refreshToken: String, expiresIn: Int64)
}

enum TraktServiceError: LocalizedError {
    case missingClientId
    case badResponse
    case http(Int)
    var errorDescription: String? {
        switch self {
        case .missingClientId: return "Falta el Client ID de Trakt."
        case .badResponse: return "Respuesta inválida de Trakt."
        case .http(let c): return "Error de Trakt (HTTP \(c))."
        }
    }
}

final class TraktService {
    static let shared = TraktService()
    private init() {}

    // Pon aquí el Client ID de Trakt de tu app (el mismo que usa la app original), o configúralo en Ajustes.
    static let defaultClientId = "ETNFZWo5jed2f8tOD0UPylD8Ds1YmJfqSvy19ubuHro"

    private let base = "https://api.trakt.tv"

    func resolvedClientId(_ settings: AppSettings) -> String {
        let fromSettings = settings.traktClientId.trimmingCharacters(in: .whitespacesAndNewlines)
        if !fromSettings.isEmpty { return fromSettings }
        return Self.defaultClientId
    }

    func hasClientId(_ settings: AppSettings) -> Bool {
        !resolvedClientId(settings).isEmpty
    }

    func deviceCode(settings: AppSettings) async throws -> TraktDeviceCode {
        let cid = resolvedClientId(settings)
        guard !cid.isEmpty else { throw TraktServiceError.missingClientId }
        let body = ["client_id": cid]
        let (data, resp) = try await post("/oauth/device/code", body: body)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw TraktServiceError.http((resp as? HTTPURLResponse)?.statusCode ?? 0)
        }
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        guard let deviceCode = json["device_code"] as? String,
              let userCode = json["user_code"] as? String else { throw TraktServiceError.badResponse }
        let url = (json["verification_url"] as? String) ?? (json["verification_uri"] as? String) ?? "https://trakt.tv/activate"
        let expires = (json["expires_in"] as? Int) ?? 600
        let interval = (json["interval"] as? Int) ?? 5
        return TraktDeviceCode(deviceCode: deviceCode, userCode: userCode, verificationUrl: url, expiresIn: expires, interval: interval)
    }

    func pollToken(deviceCode: String, settings: AppSettings) async throws -> TraktPollResult {
        let cid = resolvedClientId(settings)
        guard !cid.isEmpty else { throw TraktServiceError.missingClientId }
        let body = ["code": deviceCode, "client_id": cid]
        let (data, resp) = try await post("/oauth/device/token", body: body)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        switch code {
        case 200:
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
            guard let access = json["access_token"] as? String, !access.isEmpty else { return .pending }
            let refresh = (json["refresh_token"] as? String) ?? ""
            let expires = Int64((json["expires_in"] as? Int) ?? 0)
            return .approved(accessToken: access, refreshToken: refresh, expiresIn: expires)
        case 400: return .pending
        case 409: return .expired
        case 410: return .expired
        case 418: return .denied
        case 429: return .slowDown
        case 404: return .expired
        default:
            // Algunos errores llegan como 200 con cuerpo raro, o como otros códigos.
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let access = json["access_token"] as? String, !access.isEmpty {
                let refresh = (json["refresh_token"] as? String) ?? ""
                let expires = Int64((json["expires_in"] as? Int) ?? 0)
                return .approved(accessToken: access, refreshToken: refresh, expiresIn: expires)
            }
            return .pending
        }
    }

    func scrobble(action: String, context: DetailView.SourceContext, progress: Double, settings: AppSettings) async {
        guard hasClientId(settings), !settings.traktAccessToken.isEmpty else { return }
        let p = min(100, max(0, progress))
        var body: [String: Any] = ["progress": p]
        if context.kind == "movie" {
            body["movie"] = ["ids": ["tmdb": context.tmdbId]]
        } else {
            // prefer show + season/episode
            if let season = context.season, let episode = context.episode {
                body["show"] = ["ids": ["tmdb": context.tmdbId]]
                body["episode"] = ["season": season, "number": episode]
            } else {
                // can't scrobble episode without season/episode
                return
            }
        }
        do {
            let (data, resp) = try await authedPost("/scrobble/\(action)", body: body, settings: settings)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if (200...299).contains(code) {
                appLog("Trakt: scrobble \(action) ok (\(Int(p))%)")
            } else {
                let msg = String(data: data, encoding: .utf8) ?? ""
                appLog("Trakt: scrobble \(action) HTTP \(code) \(msg.prefix(120))")
            }
        } catch {
            appLog("Trakt: scrobble \(action) error: \(error.localizedDescription)")
        }
    }

    private func authedPost(_ path: String, body: [String: Any], settings: AppSettings) async throws -> (Data, URLResponse) {
        let cid = resolvedClientId(settings)
        guard let url = URL(string: base + path) else { throw TraktServiceError.badResponse }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("2", forHTTPHeaderField: "trakt-api-version")
        req.setValue(cid, forHTTPHeaderField: "trakt-api-key")
        req.setValue("Bearer \(settings.traktAccessToken)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        req.timeoutInterval = 20
        appLog("Trakt: POST \(path)")
        return try await URLSession.shared.data(for: req)
    }

    private func post(_ path: String, body: [String: String]) async throws -> (Data, URLResponse) {
        guard let url = URL(string: base + path) else { throw TraktServiceError.badResponse }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("2", forHTTPHeaderField: "trakt-api-version")
        let cid = body["client_id"] ?? ""
        if !cid.isEmpty { req.setValue(cid, forHTTPHeaderField: "trakt-api-key") }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        req.timeoutInterval = 20
        appLog("Trakt: POST \(path)")
        return try await URLSession.shared.data(for: req)
    }

    // MARK: - Authenticated GET

    private func authedGet(_ path: String, settings: AppSettings, query: [URLQueryItem] = []) async throws -> (Data, HTTPURLResponse) {
        let cid = resolvedClientId(settings)
        guard !cid.isEmpty else { throw TraktServiceError.missingClientId }
        guard !settings.traktAccessToken.isEmpty else { throw TraktServiceError.http(401) }
        var comps = URLComponents(string: base + path)
        if !query.isEmpty { comps?.queryItems = query }
        guard let url = comps?.url else { throw TraktServiceError.badResponse }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("2", forHTTPHeaderField: "trakt-api-version")
        req.setValue(cid, forHTTPHeaderField: "trakt-api-key")
        req.setValue("Bearer \(settings.traktAccessToken)", forHTTPHeaderField: "Authorization")
        req.timeoutInterval = 20
        appLog("Trakt: GET \(path)")
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw TraktServiceError.badResponse }
        return (data, http)
    }

    func refreshTokenIfNeeded(settings: inout AppSettings) async {
        let now = Int64(Date().timeIntervalSince1970)
        guard !settings.traktRefreshToken.isEmpty, !settings.traktAccessToken.isEmpty else { return }
        // refresh if expires in less than 2 days or already expired
        if settings.traktExpiresAt > 0 && settings.traktExpiresAt - now > 172800 { return }
        let cid = resolvedClientId(settings)
        guard !cid.isEmpty else { return }
        let body: [String: String] = [
            "refresh_token": settings.traktRefreshToken,
            "client_id": cid,
            "grant_type": "refresh_token"
        ]
        do {
            guard let url = URL(string: base + "/oauth/token") else { return }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("2", forHTTPHeaderField: "trakt-api-version")
            req.setValue(cid, forHTTPHeaderField: "trakt-api-key")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            req.timeoutInterval = 20
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200...299).contains(code),
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let access = json["access_token"] as? String, !access.isEmpty else {
                appLog("Trakt: refresh token fall? HTTP \(code)")
                return
            }
            settings.traktAccessToken = access
            if let refresh = json["refresh_token"] as? String, !refresh.isEmpty { settings.traktRefreshToken = refresh }
            let expires = Int64((json["expires_in"] as? Int) ?? 0)
            if expires > 0 { settings.traktExpiresAt = Int64(Date().timeIntervalSince1970) + expires }
            appLog("Trakt: token refrescado")
        } catch {
            appLog("Trakt: refresh token error: \(error.localizedDescription)")
        }
    }

    struct PlaybackItem {
        let kind: String      // "movie" or "tv"
        let tmdbId: Int
        let title: String
        let year: String
        let progress: Double
        let season: Int?
        let episode: Int?
    }

    func playbackMovies(settings: AppSettings) async -> [PlaybackItem] {
        await playback(kind: "movies", settings: settings)
    }

    func playbackEpisodes(settings: AppSettings) async -> [PlaybackItem] {
        await playback(kind: "episodes", settings: settings)
    }

    // MARK: - Watchlist / History / Watched

    func watchlistMovies(settings: AppSettings) async -> [PlaybackItem] { await listItems(path: "/sync/watchlist/movies/rank/asc", kind: "movies", settings: settings) }
    func watchlistShows(settings: AppSettings) async -> [PlaybackItem] { await listItems(path: "/sync/watchlist/shows/rank/asc", kind: "shows", settings: settings) }
    func watchedMovies(settings: AppSettings) async -> [PlaybackItem] { await listItems(path: "/sync/watched/movies", kind: "movies", settings: settings) }
    func watchedShows(settings: AppSettings) async -> [PlaybackItem] { await listItems(path: "/sync/watched/shows", kind: "shows", settings: settings) }
    func historyMovies(settings: AppSettings) async -> [PlaybackItem] { await listItems(path: "/sync/history/movies?limit=40", kind: "movies", settings: settings) }
    func historyShows(settings: AppSettings) async -> [PlaybackItem] { await listItems(path: "/sync/history/shows?limit=40", kind: "shows", settings: settings) }
    func collectionMovies(settings: AppSettings) async -> [PlaybackItem] { await listItems(path: "/sync/collection/movies", kind: "movies", settings: settings) }
    func collectionShows(settings: AppSettings) async -> [PlaybackItem] { await listItems(path: "/sync/collection/shows", kind: "shows", settings: settings) }

    private func listItems(path: String, kind: String, settings: AppSettings) async -> [PlaybackItem] {
        do {
            let (data, http) = try await authedGet(path, settings: settings)
            guard (200...299).contains(http.statusCode) else {
                appLog("Trakt: \(path) HTTP \(http.statusCode)")
                return []
            }
            guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
            var out: [PlaybackItem] = []
            for obj in arr {
                if kind == "movies" {
                    guard let movie = obj["movie"] as? [String: Any],
                          let ids = movie["ids"] as? [String: Any],
                          let tmdb = ids["tmdb"] as? Int else { continue }
                    let title = (movie["title"] as? String) ?? "Pel?cula"
                    let year = (movie["year"] as? Int).map(String.init) ?? (movie["year"] as? String) ?? ""
                    out.append(PlaybackItem(kind: "movie", tmdbId: tmdb, title: title, year: year, progress: 0, season: nil, episode: nil))
                } else {
                    guard let show = obj["show"] as? [String: Any],
                          let ids = show["ids"] as? [String: Any],
                          let tmdb = ids["tmdb"] as? Int else { continue }
                    let title = (show["title"] as? String) ?? "Serie"
                    let year = (show["year"] as? Int).map(String.init) ?? (show["year"] as? String) ?? ""
                    out.append(PlaybackItem(kind: "tv", tmdbId: tmdb, title: title, year: year, progress: 0, season: nil, episode: nil))
                }
            }
            var seen = Set<Int>()
            let deduped = out.filter { seen.insert($0.tmdbId).inserted }
            appLog("Trakt: \(path) -> \(deduped.count) items")
            return deduped
        } catch {
            appLog("Trakt: \(path) error: \(error.localizedDescription)")
            return []
        }
    }

    private func playback(kind: String, settings: AppSettings) async -> [PlaybackItem] {
        do {
            let (data, http) = try await authedGet("/sync/playback/\(kind)", settings: settings)
            guard (200...299).contains(http.statusCode) else {
                appLog("Trakt: playback/\(kind) HTTP \(http.statusCode)")
                return []
            }
            guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
            var out: [PlaybackItem] = []
            for obj in arr {
                let progress = (obj["progress"] as? Double) ?? 0
                if kind == "movies" {
                    guard let movie = obj["movie"] as? [String: Any],
                          let ids = movie["ids"] as? [String: Any],
                          let tmdb = ids["tmdb"] as? Int else { continue }
                    let title = (movie["title"] as? String) ?? "Pel?cula"
                    let year = (movie["year"] as? Int).map(String.init) ?? (movie["year"] as? String) ?? ""
                    out.append(PlaybackItem(kind: "movie", tmdbId: tmdb, title: title, year: year, progress: progress, season: nil, episode: nil))
                } else {
                    guard let show = obj["show"] as? [String: Any],
                          let ids = show["ids"] as? [String: Any],
                          let tmdb = ids["tmdb"] as? Int else { continue }
                    let title = (show["title"] as? String) ?? "Serie"
                    let year = (show["year"] as? Int).map(String.init) ?? (show["year"] as? String) ?? ""
                    let ep = obj["episode"] as? [String: Any]
                    let season = ep?["season"] as? Int
                    let episode = ep?["number"] as? Int
                    out.append(PlaybackItem(kind: "tv", tmdbId: tmdb, title: title, year: year, progress: progress, season: season, episode: episode))
                }
            }
            // dedupe by tmdbId keeping first (most recent)
            var seen = Set<Int>()
            let deduped = out.filter { seen.insert($0.tmdbId).inserted }
            appLog("Trakt: playback/\(kind) -> \(deduped.count) items")
            return deduped
        } catch {
            appLog("Trakt: playback/\(kind) error: \(error.localizedDescription)")
            return []
        }
    }
}
