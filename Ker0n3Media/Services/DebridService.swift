import Foundation

enum DebridError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let m) = self { return m }; return "Error" }
}

final class DebridService {
    static let shared = DebridService()

    func resolve(_ source: SourceItem, settings: AppSettings, season: Int? = nil, episode: Int? = nil) async throws -> URL {
        let direct = source.url
        let provider = resolvedProvider(settings)
        appLog("Resolver: providerCfg=\(settings.provider) resolved=\(provider?.label ?? "nil") hash=\(source.infoHash.prefix(12)) url=\(direct.prefix(100))")

        if provider == nil {
            if let u = URL(string: direct), direct.hasPrefix("http"), !direct.hasPrefix("magnet:") { return u }
            appLog("ERROR: sin cuenta vinculada")
            throw DebridError.message("No hay ninguna cuenta de descarga vinculada. Añade una en Ajustes > Cuentas.")
        }
        guard let provider else {
            throw DebridError.message("No hay ninguna cuenta de descarga vinculada. Añade una en Ajustes > Cuentas.")
        }

        let key = PlayAccount.key(for: provider, settings: settings)
        appLog("Cuenta \(provider.label) keyLen=\(key.count)")
        if key.isEmpty {
            if let u = URL(string: direct), direct.hasPrefix("http"), !direct.hasPrefix("magnet:") { return u }
            throw DebridError.message("Falta la clave de \(provider.label) en Ajustes > Cuentas.")
        }
        if direct.hasPrefix("http"), !direct.hasPrefix("magnet:"), source.infoHash.isEmpty {
            if let u = URL(string: direct) { return u }
        }
        let magnet = source.infoHash.isEmpty ? direct : "magnet:?xt=urn:btih:\(source.infoHash)&dn=\(source.title.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "Ker0n3")"
        guard magnet.hasPrefix("magnet:") else { throw DebridError.message("La fuente no tiene magnet/enlace válido.") }
        appLog("Magnet listo: \(magnet.prefix(90))...")
        do {
            let url: URL
            switch provider {
            case .alldebrid: url = try await resolveAllDebrid(magnet: magnet, key: key, season: season, episode: episode, filename: source.title)
            case .realdebrid: url = try await resolveRealDebrid(magnet: magnet, key: key)
            case .torbox: url = try await resolveTorbox(magnet: magnet, key: key)
            }
            appLog("OK URL: \(url.absoluteString.prefix(140))")
            return url
        } catch {
            appLog("ERROR resolve \(provider.label): \(error.localizedDescription)")
            throw error
        }
    }

    /// Resuelve qué proveedor usar: "auto" = primero vinculado (orden Android); uno concreto; "none" = ninguno.
    private func resolvedProvider(_ s: AppSettings) -> PlayProvider? {
        switch s.provider {
        case "none": return nil
        case "auto": return PlayAccount.anyLinked(settings: s) ? PlayAccount.active(settings: s) : nil
        case "alldebrid": return .alldebrid
        case "realdebrid": return .realdebrid
        case "torbox": return .torbox
        default:
            return PlayAccount.anyLinked(settings: s) ? PlayAccount.active(settings: s) : nil
        }
    }

    private func json(_ url: URL, method: String = "GET", headers: [String:String] = [:], body: Data? = nil) async throws -> [String: Any] {
        var req = URLRequest(url: url); req.httpMethod = method; req.httpBody = body
        for (k,v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let txt = String(data: data, encoding: .utf8) ?? "HTTP error"
            throw DebridError.message(txt)
        }
        return (try JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    // MARK: - AllDebrid (flujo como Android: upload -> files -> pick -> unlock)

    private func resolveAllDebrid(magnet: String, key: String, season: Int?, episode: Int?, filename: String) async throws -> URL {
        // 1) subir magnet
        let up = try await json(URL(string: "https://api.alldebrid.com/v4/magnet/upload?agent=keron3&apikey=\(key)&magnets[]=\(magnet.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")")!)
        guard let data = up["data"] as? [String:Any], let magnets = data["magnets"] as? [[String:Any]], let id = magnets.first?["id"] as? Int else {
            appLog("AD upload inesperado: \(up)")
            throw DebridError.message("AllDebrid no aceptó el magnet.")
        }
        let ready = (magnets.first?["ready"] as? Bool) ?? false
        appLog("AD magnet id=\(id) ready=\(ready)")

        // 2) esperar a que esté listo (consulta /magnet/status con id)
        var isReady = ready
        if !isReady {
            for i in 0..<60 {
                let st = try await json(URL(string: "https://api.alldebrid.com/v4/magnet/status?agent=keron3&apikey=\(key)&id=\(id)")!)
                let mag = parseADMagnetStatus(st, id: id)
                let status = (mag["status"] as? String ?? "").lowercased()
                let code = (mag["statusCode"] as? NSNumber)?.intValue ?? -1
                if i % 2 == 0 { appLog("AD status=\(status) code=\(code) id=\(id)") }
                if status == "ready" || code == 4 {
                    isReady = true
                    break
                }
                // 5-15 suelen ser errores/fallidos en AllDebrid
                if status.contains("error") || code >= 5 {
                    appLog("AD error status=\(status) code=\(code) raw=\(mag)")
                    throw DebridError.message("AllDebrid: \(status.isEmpty ? "error \(code)" : status)")
                }
                try await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
        guard isReady else { throw DebridError.message("AllDebrid tardó demasiado en preparar el magnet.") }

        // 3) obtener ficheros
        let filesResp = try await json(URL(string: "https://api.alldebrid.com/v4/magnet/files?agent=keron3&apikey=\(key)&id[]=\(id)")!)
        let files = parseADFiles(filesResp)
        appLog("AD files=\(files.count)")
        guard !files.isEmpty else { throw DebridError.message("AllDebrid no devolvió ficheros para este magnet.") }

        // 4) elegir fichero
        let chosen = pickFile(files, season: season, episode: episode, filename: filename)
        guard let chosen else { throw DebridError.message("No se encontró el fichero de vídeo en el magnet.") }
        appLog("AD elegido: \(chosen.name.prefix(80)) size=\(chosen.size)")
        guard let link = chosen.link, !link.isEmpty else { throw DebridError.message("El fichero no tiene enlace en AllDebrid.") }

        // 5) desbloquear enlace
        let un = try await json(URL(string: "https://api.alldebrid.com/v4/link/unlock?agent=keron3&apikey=\(key)&link=\(link.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")")!)
        let final = ((un["data"] as? [String:Any])?["link"] as? String) ?? link
        guard let u = URL(string: final) else { throw DebridError.message("Enlace inválido.") }
        return u
    }

    private func parseADMagnetStatus(_ st: [String: Any], id: Int) -> [String: Any] {
        let dataObj = st["data"] as? [String: Any] ?? [:]
        if let arr = dataObj["magnets"] as? [[String: Any]] {
            return arr.first(where: { ($0["id"] as? NSNumber)?.intValue == id }) ?? arr.first ?? [:]
        } else if let m = dataObj["magnets"] as? [String: Any] {
            if m["status"] != nil || m["statusCode"] != nil || m["links"] != nil {
                return m
            } else if let byId = m[String(id)] as? [String: Any] {
                return byId
            } else {
                let found = m.values.compactMap { $0 as? [String: Any] }.first(where: { ($0["id"] as? NSNumber)?.intValue == id || $0["status"] != nil })
                return found ?? m
            }
        } else if dataObj["status"] != nil {
            return dataObj
        }
        appLog("AD status raw keys data=\(dataObj.keys.sorted()) magnetsType=\(type(of: dataObj["magnets"] as Any))")
        return [:]
    }

    private struct ADFile { let name: String; let size: Int64; let link: String? }

    private func parseADFiles(_ resp: [String: Any]) -> [ADFile] {
        let data = resp["data"] as? [String: Any] ?? [:]
        let magnetsRaw = data["magnets"]
        let magnets: [[String: Any]]
        if let arr = magnetsRaw as? [[String: Any]] { magnets = arr }
        else if let dict = magnetsRaw as? [String: Any] { magnets = dict.values.compactMap { $0 as? [String: Any] } }
        else { magnets = [] }
        return magnets.flatMap { flattenADFiles($0["files"] as? [[String: Any]]) }
    }

    private func flattenADFiles(_ arr: [[String: Any]]?) -> [ADFile] {
        guard let arr else { return [] }
        var out: [ADFile] = []
        for o in arr {
            if let children = o["e"] as? [[String: Any]] {
                out.append(contentsOf: flattenADFiles(children))
            } else {
                let name = o["n"] as? String ?? ""
                let link = o["l"] as? String
                let size = (o["s"] as? NSNumber)?.int64Value ?? 0
                let lower = name.lowercased()
                let isVideo = [".mkv",".mp4",".avi",".m2ts",".ts",".mov"].contains { lower.hasSuffix($0) }
                let isSample = lower.contains("sample") || lower.contains("trailer")
                if isVideo && !isSample { out.append(ADFile(name: name, size: size, link: link)) }
            }
        }
        return out
    }

    private func pickFile(_ files: [ADFile], season: Int?, episode: Int?, filename: String) -> ADFile? {
        guard !files.isEmpty else { return nil }
        var flat = files
        if let season, let episode {
            let tag = "s\(String(format: "%02d", season))e\(String(format: "%02d", episode))".lowercased()
            let tag2 = "\(season)x\(String(format: "%02d", episode))".lowercased()
            let tagged = flat.filter { f in
                let n = f.name.lowercased()
                return n.contains(tag) || n.contains(tag2)
            }
            if !tagged.isEmpty { flat = tagged }
        }
        // prefer exact filename match
        if !filename.isEmpty {
            let clean = filename.lowercased()
            if let exact = flat.first(where: { $0.name.lowercased() == clean || clean.contains($0.name.lowercased()) }) {
                return exact
            }
        }
        // largest
        return flat.max(by: { $0.size < $1.size })
    }

    // MARK: - Real-Debrid

    private func resolveRealDebrid(magnet: String, key: String) async throws -> URL {
        let addBody = "magnet=\(magnet.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")".data(using: .utf8)
        let add = try await json(URL(string: "https://api.real-debrid.com/rest/1.0/torrents/addMagnet")!, method: "POST", headers: ["Authorization":"Bearer \(key)", "Content-Type":"application/x-www-form-urlencoded"], body: addBody)
        guard let id = add["id"] as? String else { throw DebridError.message("Real-Debrid no aceptó el magnet.") }
        _ = try? await json(URL(string: "https://api.real-debrid.com/rest/1.0/torrents/selectFiles/\(id)")!, method: "POST", headers: ["Authorization":"Bearer \(key)", "Content-Type":"application/x-www-form-urlencoded"], body: "files=all".data(using: .utf8))
        for _ in 0..<60 {
            let info = try await json(URL(string: "https://api.real-debrid.com/rest/1.0/torrents/info/\(id)")!, headers: ["Authorization":"Bearer \(key)"])
            let status = info["status"] as? String ?? ""
            if status == "downloaded", let links = info["links"] as? [String], let link = links.first {
                let un = try await json(URL(string: "https://api.real-debrid.com/rest/1.0/unrestrict/link")!, method: "POST", headers: ["Authorization":"Bearer \(key)", "Content-Type":"application/x-www-form-urlencoded"], body: "link=\(link.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")".data(using: .utf8))
                guard let dl = un["download"] as? String, let u = URL(string: dl) else { throw DebridError.message("No se pudo desbloquear enlace.") }
                return u
            }
            if ["error","dead","magnet_error"].contains(status) { throw DebridError.message("Real-Debrid: \(status)") }
            try await Task.sleep(nanoseconds: 2_000_000_000)
        }
        throw DebridError.message("Real-Debrid tardó demasiado.")
    }

    // MARK: - TorBox

    private func resolveTorbox(magnet: String, key: String) async throws -> URL {
        let body = try JSONSerialization.data(withJSONObject: ["magnet": magnet, "seed": 1, "allow_zip": false])
        let create = try await json(URL(string: "https://api.torbox.app/v1/api/torrents/createtorrent")!, method: "POST", headers: ["Authorization":"Bearer \(key)", "Content-Type":"application/json"], body: body)
        let data = create["data"] as? [String:Any]
        guard let tid = data?["torrent_id"] as? Int ?? data?["id"] as? Int else { throw DebridError.message("TorBox no aceptó el magnet.") }
        for _ in 0..<60 {
            let info = try await json(URL(string: "https://api.torbox.app/v1/api/torrents/mylist?id=\(tid)&bypass_cache=true")!, headers: ["Authorization":"Bearer \(key)"])
            if let d = info["data"] as? [String:Any], (d["download_finished"] as? Bool == true), let files = d["files"] as? [[String:Any]], let f = files.first, let fid = f["id"] as? Int {
                let dl = try await json(URL(string: "https://api.torbox.app/v1/api/torrents/requestdl?token=\(key)&torrent_id=\(tid)&file_id=\(fid)&zip_link=false")!, headers: ["Authorization":"Bearer \(key)"])
                let s = (dl["data"] as? String) ?? ((dl["data"] as? [String:Any])?["url"] as? String) ?? ""
                guard let u = URL(string: s) else { throw DebridError.message("TorBox no devolvió URL.") }
                return u
            }
            try await Task.sleep(nanoseconds: 2_000_000_000)
        }
        throw DebridError.message("TorBox tardó demasiado.")
    }
}
