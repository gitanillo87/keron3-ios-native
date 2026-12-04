import Foundation

enum DebridError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let m) = self { return m }; return "Error" }
}

final class DebridService {
    static let shared = DebridService()

    func resolve(_ source: SourceItem, settings: AppSettings) async throws -> URL {
        let direct = source.url
        let provider = resolvedProvider(settings)
        appLog("Resolver: providerCfg=\(settings.provider) resolved=\(provider?.label ?? "nil") hash=\(source.infoHash.prefix(12)) url=\(direct.prefix(100))")

        if provider == nil {
            if let u = URL(string: direct), direct.hasPrefix("http"), !direct.hasPrefix("magnet:") { return u }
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
        switch provider {
        case .alldebrid: return try await resolveAllDebrid(magnet: magnet, key: key)
        case .realdebrid: return try await resolveRealDebrid(magnet: magnet, key: key)
        case .torbox: return try await resolveTorbox(magnet: magnet, key: key)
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

    private func resolveAllDebrid(magnet: String, key: String) async throws -> URL {
        let up = try await json(URL(string: "https://api.alldebrid.com/v4/magnet/upload?agent=keron3&apikey=\(key)&magnets[]=\(magnet.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")")!)
        appLog("AD upload resp: \(up.keys.sorted())"); guard let data = up["data"] as? [String:Any], let magnets = data["magnets"] as? [[String:Any]], let id = magnets.first?["id"] as? Int else { appLog("AD upload inesperado: \(up)"); throw DebridError.message("AllDebrid no aceptó el magnet.") }
        appLog("AD magnet id=\(id)")
        for _ in 0..<60 {
            let st = try await json(URL(string: "https://api.alldebrid.com/v4/magnet/status?agent=keron3&apikey=\(key)&id=\(id)")!)
            let dataObj = st["data"] as? [String: Any] ?? [:]
            let d: [String: Any]
            if let arr = dataObj["magnets"] as? [[String: Any]] {
                d = arr.first(where: { ($0["id"] as? Int) == id || ($0["id"] as? NSNumber)?.intValue == id }) ?? arr.first ?? [:]
            } else if let m = dataObj["magnets"] as? [String: Any] {
                // puede ser el magnet directo, o un dict keyed por id
                if m["status"] != nil || m["statusCode"] != nil || m["links"] != nil {
                    d = m
                } else if let byId = m[String(id)] as? [String: Any] {
                    d = byId
                } else {
                    // buscar cualquier valor que parezca un magnet
                    let found = m.values.compactMap { $0 as? [String: Any] }.first(where: { ($0["id"] as? NSNumber)?.intValue == id || $0["status"] != nil })
                    d = found ?? m
                }
            } else if dataObj["status"] != nil {
                d = dataObj
            } else {
                d = [:]
                appLog("AD status raw keys data=\(dataObj.keys.sorted()) magnetsType=\(type(of: dataObj["magnets"] as Any))")
            }
            if d["status"] == nil && d["statusCode"] == nil {
                appLog("AD status sin campos. keys=\(d.keys.sorted())")
            }
            let status = (d["status"] as? String ?? "").lowercased()
            let statusCode = (d["statusCode"] as? NSNumber)?.intValue ?? -1
            appLog("AD status=\(status) code=\(statusCode) id=\(id)")
            if status == "ready" || statusCode == 4 {
                let links = (d["links"] as? [[String:Any]] ?? []).compactMap { $0["link"] as? String }
                appLog("AD links=\(links.count)")
                guard let link = links.first else { throw DebridError.message("AllDebrid no devolvió enlaces.") }
                let un = try await json(URL(string: "https://api.alldebrid.com/v4/link/unlock?agent=keron3&apikey=\(key)&link=\(link.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")")!)
                let final = ((un["data"] as? [String:Any])?["link"] as? String) ?? link
                guard let u = URL(string: final) else { throw DebridError.message("Enlace inválido.") }
                return u
            }
            if status.contains("error") || statusCode >= 5 {
                appLog("AD error status=\(status) code=\(statusCode) raw=\(d)")
                throw DebridError.message("AllDebrid: \(status.isEmpty ? "error \(statusCode)" : status)")
            }
            try await Task.sleep(nanoseconds: 2_000_000_000)
        }
        throw DebridError.message("AllDebrid tardó demasiado.")
    }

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



