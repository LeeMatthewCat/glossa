import Foundation
import ReadingCore

/// Real URLSession-backed implementation of `WebContentFetching` for macOS app runtime (#33).
public final class URLSessionWebFetcher: WebContentFetching, @unchecked Sendable {
    private let session: URLSession

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 20
            config.timeoutIntervalForResource = 45
            config.httpMaximumConnectionsPerHost = 4
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            self.session = URLSession(configuration: config)
        }
    }

    public func fetch(url: URL) async throws -> WebFetchResponse {
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
            forHTTPHeaderField: "User-Agent"
        )
        let acceptHeader = (url.host?.lowercased() == "api.fxtwitter.com")
            ? "application/json,text/plain;q=0.9,*/*;q=0.8"
            : "text/html,application/xhtml+xml,application/xml;q=0.9,application/json;q=0.8,image/*;q=0.8,*/*;q=0.7"
        request.setValue(acceptHeader, forHTTPHeaderField: "Accept")
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw WebImportError.networkFailure(Self.friendlyURLError(error))
        } catch {
            throw WebImportError.networkFailure(error.localizedDescription)
        }

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw WebImportError.httpStatus(http.statusCode)
        }

        return WebFetchResponse(
            data: data,
            finalURL: response.url ?? url,
            mimeType: response.mimeType,
            textEncodingName: response.textEncodingName
        )
    }

    private static func friendlyURLError(_ error: URLError) -> String {
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost:
            return "目前沒有網路連線，請確認連線後再試。"
        case .timedOut:
            return "連線逾時，網站回應過慢。"
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
            return "找不到此網址或無法連線到伺服器。"
        case .secureConnectionFailed, .serverCertificateUntrusted:
            return "無法建立安全連線（HTTPS 憑證異常）。"
        default:
            return error.localizedDescription
        }
    }
}
