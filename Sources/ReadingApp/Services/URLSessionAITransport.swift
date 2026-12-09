import Foundation
import ReadingCore

/// Production `AIHTTPTransport` backed by `URLSession`.
public final class URLSessionAITransport: AIHTTPTransport, @unchecked Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func send(_ request: URLRequest) async throws -> AIHTTPResponse {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AIError.networkError("收到無效的 HTTP 回應。")
        }
        var headers: [String: String] = [:]
        for (k, v) in http.allHeaderFields {
            headers[String(describing: k)] = String(describing: v)
        }
        return AIHTTPResponse(statusCode: http.statusCode, data: data, headers: headers)
    }
}
