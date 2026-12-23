import Foundation

public enum CloudSyncError: LocalizedError {
    case invalidBaseURL
    case missingToken
    case loginFailed(String)
    case httpStatus(Int, String)
    case network(Error)

    public var errorDescription: String? {
        switch self {
        case .invalidBaseURL:
            return "CDT-server 地址无效，请输入完整的 http(s):// URL"
        case .missingToken:
            return "请先登录 CDT 账号"
        case .loginFailed(let msg):
            return "CDT 登录失败：\(msg)"
        case .httpStatus(let code, let detail):
            return detail.isEmpty ? "云同步失败 (HTTP \(code))" : "云同步失败 (HTTP \(code)): \(detail)"
        case .network(let err):
            return "云同步网络错误：\(err.localizedDescription)"
        }
    }
}

public enum CloudSyncClient {
    public static func normalizeBaseURL(_ raw: String) -> URL? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              (scheme == "https" || scheme == "http"),
              url.host != nil else {
            return nil
        }
        return url
    }

    /// Checks CDT-server root (`GET /`), falling back to `GET /health` for standalone deployments.
    public static func checkHealth(baseURL: String) async throws -> Bool {
        guard let base = normalizeBaseURL(baseURL) else {
            throw CloudSyncError.invalidBaseURL
        }
        if (try? await ping(url: base)) == true {
            return true
        }
        return try await ping(url: base.appendingPathComponent("health"))
    }

    private static func ping(url: URL) async throws -> Bool {
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 10
        do {
            let (_, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse else { return false }
            return (200..<300).contains(http.statusCode)
        } catch {
            throw CloudSyncError.network(error)
        }
    }

    /// Signs in using an existing CDT-server account and returns the issued session JWT.
    public static func loginToCDT(
        baseURL: String,
        email: String,
        password: String,
        turnstileToken: String? = nil
    ) async throws -> (token: String, username: String?) {
        guard let base = normalizeBaseURL(baseURL) else {
            throw CloudSyncError.invalidBaseURL
        }
        let url = base.appendingPathComponent("api/auth/login")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 15
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        var body: [String: Any] = [
            "email": email.trimmingCharacters(in: .whitespacesAndNewlines),
            "password": password,
            "device_id": "wearbar-macos",
            "device_name": Host.current().localizedName ?? "Mac",
            "platform": "macos"
        ]
        if let token = turnstileToken?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty {
            body["turnstile_token"] = token
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])

        let data: Data
        let resp: URLResponse
        do {
            (data, resp) = try await URLSession.shared.data(for: req)
        } catch {
            throw CloudSyncError.network(error)
        }

        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard let http = resp as? HTTPURLResponse else {
            throw CloudSyncError.loginFailed("无效响应")
        }
        guard (200..<300).contains(http.statusCode),
              let token = json?["token"] as? String,
              !token.isEmpty else {
            let msg = (json?["error"] as? String) ?? "HTTP \(http.statusCode)"
            throw CloudSyncError.loginFailed(msg)
        }
        let user = json?["user"] as? [String: Any]
        return (token: token, username: user?["username"] as? String)
    }

    /// Fetches the server-side sync watermark cursor so WearBar can send only changed/new records.
    public static func fetchCursor(
        baseURL: String,
        token: String
    ) async throws -> SyncCursor {
        guard let base = normalizeBaseURL(baseURL) else {
            throw CloudSyncError.invalidBaseURL
        }
        let cleanToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanToken.isEmpty else {
            throw CloudSyncError.missingToken
        }

        let url = base.appendingPathComponent("api/wearbar/cursor")
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 10
        req.setValue("Bearer \(cleanToken)", forHTTPHeaderField: "Authorization")

        let data: Data
        let resp: URLResponse
        do {
            (data, resp) = try await URLSession.shared.data(for: req)
        } catch {
            throw CloudSyncError.network(error)
        }

        guard let http = resp as? HTTPURLResponse else {
            throw CloudSyncError.httpStatus(0, "无效响应")
        }
        guard (200..<300).contains(http.statusCode) else {
            let snippet = String(data: data.prefix(200), encoding: .utf8) ?? ""
            throw CloudSyncError.httpStatus(http.statusCode, snippet)
        }
        return try JSONDecoder().decode(SyncCursor.self, from: data)
    }

    /// Fetches historical sleep, daily metrics, and activities in `[startDay, endDay]` from CDT-server.
    public static func fetchHistory(
        startDay: String,
        endDay: String,
        baseURL: String,
        token: String
    ) async throws -> CloudHistoryResponse {
        guard let base = normalizeBaseURL(baseURL) else {
            throw CloudSyncError.invalidBaseURL
        }
        let cleanToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanToken.isEmpty else {
            throw CloudSyncError.missingToken
        }

        var components = URLComponents(url: base.appendingPathComponent("api/wearbar/history"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "start_day", value: startDay),
            URLQueryItem(name: "end_day", value: endDay)
        ]
        guard let url = components.url else {
            throw CloudSyncError.invalidBaseURL
        }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 15
        req.setValue("Bearer \(cleanToken)", forHTTPHeaderField: "Authorization")

        let data: Data
        let resp: URLResponse
        do {
            (data, resp) = try await URLSession.shared.data(for: req)
        } catch {
            throw CloudSyncError.network(error)
        }

        guard let http = resp as? HTTPURLResponse else {
            throw CloudSyncError.httpStatus(0, "无效响应")
        }
        guard (200..<300).contains(http.statusCode) else {
            let snippet = String(data: data.prefix(200), encoding: .utf8) ?? ""
            throw CloudSyncError.httpStatus(http.statusCode, snippet)
        }
        return try LocalHistoryStore.makeDecoder().decode(CloudHistoryResponse.self, from: data)
    }

    /// Pushes normalized health data to CDT-server (`POST /api/wearbar/sync`).
    /// Accepts either a CDT session JWT or a read-write `cdt_mcp_...` token with `health` scope.
    public static func pushSync(
        payload: SyncPayload,
        baseURL: String,
        token: String
    ) async throws -> SyncResult {
        guard let base = normalizeBaseURL(baseURL) else {
            throw CloudSyncError.invalidBaseURL
        }
        let cleanToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanToken.isEmpty else {
            throw CloudSyncError.missingToken
        }

        let url = base.appendingPathComponent("api/wearbar/sync")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 20
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(cleanToken)", forHTTPHeaderField: "Authorization")

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        req.httpBody = try encoder.encode(payload)

        let data: Data
        let resp: URLResponse
        do {
            (data, resp) = try await URLSession.shared.data(for: req)
        } catch {
            throw CloudSyncError.network(error)
        }

        guard let http = resp as? HTTPURLResponse else {
            throw CloudSyncError.httpStatus(0, "无效响应")
        }
        guard (200..<300).contains(http.statusCode) else {
            let snippet = String(data: data.prefix(200), encoding: .utf8) ?? ""
            throw CloudSyncError.httpStatus(http.statusCode, snippet)
        }
        return try JSONDecoder().decode(SyncResult.self, from: data)
    }
}
