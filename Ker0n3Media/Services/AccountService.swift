import Foundation

// MARK: - Models

enum PlayProvider: String, CaseIterable, Codable, Identifiable {
    case alldebrid
    case torbox
    case realdebrid

    var id: String { rawValue }

    var label: String {
        switch self {
        case .alldebrid: return "AllDebrid"
        case .torbox: return "TorBox"
        case .realdebrid: return "Real-Debrid"
        }
    }

    var site: String {
        switch self {
        case .alldebrid: return "https://alldebrid.com/pin/"
        case .torbox: return "https://torbox.app/settings"
        case .realdebrid: return "https://real-debrid.com/apitoken"
        }
    }

    /// Orden de prioridad para reproducir (como Android PlayAccount.ORDER): el primero vinculado.
    static let playOrder: [PlayProvider] = [.alldebrid, .torbox, .realdebrid]
}

enum KeyCheckResult {
    case ok(who: String)
    case badKey
    case noPremium
    case noNetwork
}

struct PinCode {
    let pin: String
    let check: String
    let expiresIn: Int
    let userUrl: String
}

struct AdUser {
    let username: String
    let isPremium: Bool
    let premiumUntil: Int64
}

struct KeyForms {
    static let torbox = try! NSRegularExpression(pattern: "^[A-Za-z0-9-]{20,80}$")
    static let realdebrid = try! NSRegularExpression(pattern: "^[A-Za-z0-9]{30,64}$")

    static func matches(_ regex: NSRegularExpression, _ value: String) -> Bool {
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        return regex.firstMatch(in: value, range: range)?.range == range
    }

    static func clean(_ text: String) -> String {
        text.components(separatedBy: .whitespacesAndNewlines).joined()
    }
}

// MARK: - Account formatting (equivalente a AdAccount.kt)

enum AccountFormat {
    static let linked = "Vinculado"

    static func safeName(_ s: String?) -> String {
        let raw = (s ?? "").replacingOccurrences(of: "[,()]", with: " ", options: .regularExpression)
        return raw.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    static func account(username: String?, isPremium: Bool, premiumUntil: Int64) -> String {
        let name = safeName(username)
        if name.isEmpty { return linked }
        if !isPremium { return "\(name) · sin premium" }
        if premiumUntil > 0 {
            let date = Date(timeIntervalSince1970: TimeInterval(premiumUntil))
            let fmt = DateFormatter()
            fmt.dateFormat = "dd/MM/yyyy"
            return "\(name) · premium hasta \(fmt.string(from: date))"
        }
        return "\(name) · premium"
    }
}

// MARK: - Account service

final class AccountService {
    static let shared = AccountService()
    private let session: URLSession = .shared
    private let agent = "keron3"

    // MARK: AllDebrid

    func adPinGet() async throws -> PinCode {
        let url = URL(string: "https://api.alldebrid.com/v4.1/pin/get?agent=\(agent)")!
        let obj = try await getJSON(url)
        let data = obj["data"] as? [String: Any] ?? [:]
        let pin = data["pin"] as? String ?? ""
        let check = data["check"] as? String ?? ""
        guard !pin.isEmpty, !check.isEmpty else { throw DebridError.message("Respuesta de AllDebrid inválida.") }
        let expires = (data["expires_in"] as? Int) ?? 600
        let userUrl = (data["user_url"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "https://alldebrid.com/pin/"
        return PinCode(pin: pin, check: check, expiresIn: expires, userUrl: userUrl)
    }

    /// Devuelve la apikey si ya se vinculó, nil si aún no, lanza si caducó/error.
    func adPinCheck(_ pin: PinCode) async throws -> String? {
        var comps = URLComponents(string: "https://api.alldebrid.com/v4/pin/check")!
        comps.queryItems = [
            URLQueryItem(name: "agent", value: agent),
            URLQueryItem(name: "check", value: pin.check),
            URLQueryItem(name: "pin", value: pin.pin),
        ]
        let obj = try await getJSON(comps.url!)
        let status = obj["status"] as? String ?? ""
        if status != "success" {
            let code = ((obj["error"] as? [String: Any])?["code"] as? String) ?? ""
            if code.hasPrefix("PIN_") { throw DebridError.message("El código ha caducado. Pide otro.") }
            throw DebridError.message("AllDebrid no ha podido comprobar el código\(code.isEmpty ? "" : " (\(code))").")
        }
        let data = obj["data"] as? [String: Any] ?? [:]
        let activated = data["activated"] as? Bool ?? false
        if !activated { return nil }
        let key = (data["apikey"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return key.isEmpty ? nil : key
    }

    func adUser(apiKey: String) async throws -> AdUser {
        var req = URLRequest(url: URL(string: "https://api.alldebrid.com/v4/user?agent=\(agent)")!)
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        let obj = try await getJSON(req)
        let status = obj["status"] as? String ?? ""
        if status != "success" {
            let code = ((obj["error"] as? [String: Any])?["code"] as? String) ?? ""
            throw mapADError(code: code, http: 200)
        }
        let user = (obj["data"] as? [String: Any])?["user"] as? [String: Any] ?? [:]
        return AdUser(
            username: user["username"] as? String ?? "",
            isPremium: user["isPremium"] as? Bool ?? false,
            premiumUntil: int64(user["premiumUntil"])
        )
    }

    func verifyAllDebrid(apiKey: String) async -> KeyCheckResult {
        do {
            let u = try await adUser(apiKey: apiKey)
            let who = AccountFormat.account(username: u.username, isPremium: u.isPremium, premiumUntil: u.premiumUntil)
            return .ok(who: who)
        } catch let e as DebridError {
            let msg = e.localizedDescription.lowercased()
            if msg.contains("no acepta") || msg.contains("clave") { return .badKey }
            if msg.contains("premium") { return .noPremium }
            return .noNetwork
        } catch { return .noNetwork }
    }

    // MARK: Real-Debrid

    func verifyRealDebrid(apiKey: String) async -> KeyCheckResult {
        do {
            var req = URLRequest(url: URL(string: "https://api.real-debrid.com/rest/1.0/user")!)
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            let (data, resp) = try await session.data(for: req)
            let http = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if http == 401 || http == 403 {
                // 403 puede ser sin premium o bloqueada; intentamos leer cuerpo
                if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                    let code = obj["error_code"] as? Int ?? 0
                    if code == 8 || http == 401 { return .badKey }
                }
                if http == 401 { return .badKey }
                return .noPremium
            }
            guard (200...299).contains(http) else { return .noNetwork }
            let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            let username = obj["username"] as? String ?? ""
            let type = obj["type"] as? String ?? ""
            let expiration = obj["expiration"] as? String ?? ""
            let who = formatRealDebridUser(username: username, type: type, expiration: expiration)
            if type != "premium" { return .noPremium }
            return .ok(who: who)
        } catch { return .noNetwork }
    }

    private func formatRealDebridUser(username: String, type: String, expiration: String) -> String {
        let name = AccountFormat.safeName(username).isEmpty ? AccountFormat.linked : AccountFormat.safeName(username)
        if type != "premium" { return "\(name) · sin premium" }
        // expiration tipo "2026-12-31T00:00:00.000Z"
        let day = String(expiration.prefix(10))
        if day.count == 10, day[day.index(day.startIndex, offsetBy: 4)] == "-" {
            let y = day.prefix(4)
            let m = day.dropFirst(5).prefix(2)
            let d = day.suffix(2)
            return "\(name) · premium hasta \(d)/\(m)/\(y)"
        }
        return "\(name) · premium"
    }

    // MARK: TorBox

    func verifyTorBox(apiKey: String) async -> KeyCheckResult {
        do {
            var req = URLRequest(url: URL(string: "https://api.torbox.app/v1/api/user/me")!)
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            let (data, resp) = try await session.data(for: req)
            let http = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if http == 401 || http == 403 { return .badKey }
            guard (200...299).contains(http) else { return .noNetwork }
            let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            if (obj["success"] as? Bool) == false {
                let code = ((obj["error"] as? String) ?? "").uppercased()
                if code.contains("AUTH") || code.contains("TOKEN") { return .badKey }
                if code.contains("PLAN") || code.contains("PREMIUM") { return .noPremium }
                return .noNetwork
            }
            let d = obj["data"] as? [String: Any] ?? [:]
            let email = d["email"] as? String ?? ""
            let plan = (d["plan"] as? NSNumber)?.intValue ?? 0
            let name = AccountFormat.safeName(email).isEmpty ? AccountFormat.linked : AccountFormat.safeName(email)
            if plan == 0 { return .ok(who: "\(name) · plan gratis") }
            return .ok(who: name)
        } catch { return .noNetwork }
    }

    // MARK: Helpers

    private func getJSON(_ url: URL) async throws -> [String: Any] {
        try await getJSON(URLRequest(url: url))
    }

    private func getJSON(_ req: URLRequest) async throws -> [String: Any] {
        let (data, resp) = try await session.data(for: req)
        let http = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if http >= 300 && http < 400 { throw DebridError.message("Respuesta inesperada del servicio.") }
        guard (200...299).contains(http) || http == 0 else {
            if http == 401 || http == 403 { throw DebridError.message("La clave no vale.") }
            throw DebridError.message("Error del servicio (\(http)).")
        }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    private func mapADError(code: String, http: Int) -> DebridError {
        if code.hasPrefix("AUTH") || http == 401 || http == 403 {
            return DebridError.message("AllDebrid no acepta la clave guardada. Vuelve a vincular la cuenta en Ajustes.")
        }
        if code.contains("PREMIUM") {
            return DebridError.message("Tu cuenta de AllDebrid no es premium ahora mismo.")
        }
        return DebridError.message("AllDebrid no ha podido con esta versión\(code.isEmpty ? "" : " (\(code))").")
    }

    private func int64(_ any: Any?) -> Int64 {
        if let n = any as? NSNumber { return n.int64Value }
        if let s = any as? String, let v = Int64(s) { return v }
        return 0
    }
}

// MARK: - PlayAccount (equivalente a PlayAccount.kt)

enum PlayAccount {
    /// Servicio activo: el primero vinculado en orden, o AllDebrid si no hay ninguno.
    static func active(settings: AppSettings) -> PlayProvider {
        for p in PlayProvider.playOrder {
            if isLinked(p, settings: settings) { return p }
        }
        return .alldebrid
    }

    static func isLinked(_ p: PlayProvider, settings: AppSettings) -> Bool {
        !key(for: p, settings: settings).isEmpty
    }

    static func anyLinked(settings: AppSettings) -> Bool {
        PlayProvider.allCases.contains { isLinked($0, settings: settings) }
    }

    static func key(for p: PlayProvider, settings: AppSettings) -> String {
        switch p {
        case .alldebrid: return settings.adKey.trimmingCharacters(in: .whitespacesAndNewlines)
        case .realdebrid: return settings.rdKey.trimmingCharacters(in: .whitespacesAndNewlines)
        case .torbox: return settings.tbKey.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    static func userName(for p: PlayProvider, settings: AppSettings) -> String {
        switch p {
        case .alldebrid: return settings.adUser
        case .realdebrid: return settings.rdUser
        case .torbox: return settings.tbUser
        }
    }
}
