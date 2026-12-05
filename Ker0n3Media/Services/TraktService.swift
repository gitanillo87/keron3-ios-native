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
        case 409: return .alreadyUsed()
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

    private func alreadyUsed() -> TraktPollResult { .expired }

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
}
