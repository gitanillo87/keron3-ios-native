import Foundation

struct StremioStream: Decodable { let name: String?; let title: String?; let description: String?; let url: String?; let infoHash: String?; let fileIdx: Int? }
struct StremioStreamResponse: Decodable { let streams: [StremioStream]? }

final class SourceService {
    static let shared = SourceService()

    // Mismos orígenes que Android (SourcesApi.DEFAULT_BASES / SOURCES / OPTIONAL)
    private let TORRENTIO_DEFAULT = "https://torrentio.strem.fun/providers=yts,eztv,rarbg,1337x,thepiratebay,kickasstorrents,torrentgalaxy,magnetdl,nyaasi,mejortorrent,wolfmax4k,cinecalidad,besttorrents|language=spanish"
    private let PEERFLIX = "https://addon.peerflix.mov"
    private let PEERFLIX_COPY = "https://peerflix.mov"
    private let LINKANOL = "https://8bcec99c5d97-spanish-links-addon.baby-beamup.club"
    private let METEOR = "https://meteorfortheweebs.midnightignite.me/stremio"

    func getSources(kind: String, tmdbId: Int, season: Int?, episode: Int?, title: String, settings: AppSettings) async -> [SourceItem] {
        appLog("SourceService: buscando imdb para tmdb=\(tmdbId) kind=\(kind)")
        guard let imdb = await TMDBService.shared.imdbId(kind: kind, id: tmdbId, settings: settings) else {
            appLog("SourceService: sin imdb para tmdb=\(tmdbId)")
            return []
        }
        let type = kind == "movie" ? "movie" : "series"
        let id = (type == "series" && season != nil && episode != nil) ? "\(imdb):\(season!):\(episode!)" : imdb
        var bases: [(String,String)] = []
        if settings.torrentio { bases.append(("Torrentio", torrentioBase(settings))) }
        // Peerflix (obligatoria) + copia estática como fallback (igual que Android)
        bases.append(("Peerflix", PEERFLIX))
        // Opcionales siempre consultadas (como Android OPTIONAL)
        bases.append(("Linkañol", LINKANOL))
        bases.append(("Meteor", METEOR))
        if !settings.pelisManifest.isEmpty { bases.append(("PeLis", normalize(settings.pelisManifest))) }
        if !settings.extraManifest.isEmpty { bases.append(("Addon", normalize(settings.extraManifest))) }

        appLog("SourceService: imdb=\(imdb) id=\(id) fuentes=\(bases.map{$0.0}.joined(separator:","))")

        var out: [SourceItem] = []
        await withTaskGroup(of: [SourceItem].self) { group in
            for (name, base) in bases {
                group.addTask { await self.fetchAddon(name: name, base: base, type: type, id: id) }
            }
            for await items in group { out.append(contentsOf: items) }
        }

        // Si Peerflix no dio nada, intentar copia estática
        if !out.contains(where: { $0.provider == "Peerflix" }) {
            let copy = await fetchAddon(name: "Peerflix", base: PEERFLIX_COPY, type: type, id: id)
            if !copy.isEmpty { appLog("SourceService: Peerflix copia aportó \(copy.count)"); out.append(contentsOf: copy) }
        }

        appLog("SourceService: total bruto=\(out.count)")

        out.sort { a,b in
            if settings.onlySpanish && a.spanish != b.spanish { return a.spanish }
            if a.resolution != b.resolution { return a.resolution > b.resolution }
            if a.seeders != b.seeders { return a.seeders > b.seeders }
            return a.sizeGB > b.sizeGB
        }
        var seen = Set<String>()
        let filtered = out.filter { let k = $0.infoHash.isEmpty ? $0.url : $0.infoHash.lowercased(); if k.isEmpty || seen.contains(k) { return false }; seen.insert(k); return true }
        appLog("SourceService: tras dedupe=\(filtered.count) (es=\(filtered.filter{$0.spanish}.count))")
        return filtered
    }

    private func fetchAddon(name: String, base: String, type: String, id: String) async -> [SourceItem] {
        let urlStr = "\(normalize(base))/stream/\(type)/\(id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id).json"
        guard let url = URL(string: urlStr) else { return [] }
        do {
            var req = URLRequest(url: url)
            req.timeoutInterval = name == "Linkañol" || name == "Meteor" ? 8 : 15
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 404 { appLog("SourceService: \(name) 404 (sin resultados)"); return [] }
            guard (200...299).contains(code) else { appLog("SourceService: \(name) HTTP \(code)"); return [] }
            let res = try JSONDecoder().decode(StremioStreamResponse.self, from: data)
            let items = (res.streams ?? []).compactMap { (s: StremioStream) -> SourceItem? in
                let raw = (s.title ?? s.description ?? "").replacingOccurrences(of: "\n", with: " ")
                let addon = (s.name ?? name).replacingOccurrences(of: "\n", with: " ")
                let hash = (s.infoHash ?? "").lowercased()
                let u = (s.url ?? "").replacingOccurrences(of: " ", with: "%20")
                if raw.isEmpty && hash.isEmpty && u.isEmpty { return nil }
                let full = (addon + " " + raw).lowercased()
                let spanish = ["spanish","castellano","latino","spa","español","esp","🇪🇸"].contains { full.contains($0) }
                return SourceItem(provider: name, addon: addon, title: raw, quality: quality(raw), resolution: reso(raw), sizeGB: size(raw), seeders: seeds(raw), spanish: spanish, url: u, infoHash: hash)
            }
            appLog("SourceService: \(name) -> \(items.count) streams")
            return items
        } catch {
            appLog("SourceService: \(name) error \(error.localizedDescription)")
            return []
        }
    }

    private func normalize(_ base: String) -> String {
        var b = base.trimmingCharacters(in: .whitespacesAndNewlines)
        if b.hasSuffix("/") { b.removeLast() }
        if b.hasSuffix("/manifest.json") { b = String(b.dropLast("/manifest.json".count)) }
        return b
    }
    private func torrentioBase(_ s: AppSettings) -> String {
        var cfg = s.torrentioProviders.trimmingCharacters(in: .whitespacesAndNewlines)
        if cfg.isEmpty { return TORRENTIO_DEFAULT }
        if !cfg.contains("providers=") { cfg = "providers=" + cfg }
        let parts = cfg.split(separator: "|")
        let providers = parts.first(where: { $0.hasPrefix("providers=") }) ?? Substring(cfg)
        let lang = parts.first(where: { $0.hasPrefix("language=") }).map { "&\($0)" } ?? "&language=spanish"
        return "https://torrentio.strem.fun/\(providers)\(lang)"
    }
    private func reso(_ t: String) -> Int {
        let l = t.lowercased()
        if l.contains("2160") || l.contains("4k") { return 2160 }
        if l.contains("1080") { return 1080 }
        if l.contains("720") { return 720 }
        if l.contains("480") { return 480 }
        return 0
    }
    private func size(_ t: String) -> Double {
        let p = try? NSRegularExpression(pattern: "([0-9]+(?:\\.[0-9]+)?)\\s*(GB|MB)", options: .caseInsensitive)
        let ns = t as NSString
        guard let m = p?.firstMatch(in: t, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges == 3 else { return 0 }
        let n = Double(ns.substring(with: m.range(at: 1))) ?? 0
        let u = ns.substring(with: m.range(at: 2)).uppercased()
        return u == "GB" ? n : n/1024.0
    }
    private func seeds(_ t: String) -> Int {
        let p = try? NSRegularExpression(pattern: "👤\\s*([0-9]+)")
        let ns = t as NSString
        guard let m = p?.firstMatch(in: t, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges == 2 else { return 0 }
        return Int(ns.substring(with: m.range(at: 1))) ?? 0
    }
    private func quality(_ t: String) -> String {
        var parts: [String] = []
        let r = reso(t); if r > 0 { parts.append("\(r)p") }
        for tag in ["HDR","DV","REMUX","WEB-DL","BluRay","WEBDL"] { if t.lowercased().contains(tag.lowercased()) { parts.append(tag) } }
        return parts.isEmpty ? "Fuente" : parts.joined(separator: " ")
    }
}
