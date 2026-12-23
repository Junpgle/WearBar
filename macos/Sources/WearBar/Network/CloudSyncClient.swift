import Foundation

public enum CloudSyncError: LocalizedError {
    case invalidBaseURL
    case missingToken
    case httpStatus(Int, String)
    case network(Error)

    public var errorDescription: String? {
        switch self {
        case .invalidBaseURL:
            return "阿里云后端地址无效，请输入完整的 http(s):// URL"
        case .missingToken:
            return "请先配置 Sync Bearer Token"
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

    public static func checkHealth(baseURL: String) async throws -> Bool {
        guard let base = normalizeBaseURL(baseURL) else {
            throw CloudSyncError.invalidBaseURL
        }
        let url = base.appendingPathComponent("health")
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

        let url = base.appendingPathComponent("api/v1/sync")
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
