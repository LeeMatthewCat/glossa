import Foundation

/// 假網路攔截器的回應腳本。
enum FakeNetworkReply {
    /// 正常的 HTTP 回應（可指定狀態碼、標頭、內容）。
    case http(status: Int = 200, headers: [String: String] = [:], body: Data = Data())
    /// 模擬網路錯誤（斷網、逾時、找不到主機、憑證異常…）。
    case failure(URLError.Code)
    /// 模擬 HTTP 轉址，`URLSession` 會自動跟著去新網址。
    case redirect(to: URL, status: Int = 302)
    /// 回傳不是 HTTP 的回應（用來測試非 HTTP 保護）。
    case nonHTTP(mimeType: String? = nil, body: Data = Data())
}

/// 可重複使用的假網路：給你一個「看起來像真的」的 `URLSession`，
/// 所有請求都不會真的出網路，而是交給測試自己寫的 handler 決定回什麼。
/// 每個實例彼此獨立，同時跑多個測試也不會互相干擾。
final class FakeNetwork: @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) -> FakeNetworkReply

    fileprivate static let idHeader = "X-Fake-Network-Id"

    private static let registryLock = NSLock()
    nonisolated(unsafe) private static var registry: [String: FakeNetwork] = [:]

    fileprivate static func instance(for id: String) -> FakeNetwork? {
        registryLock.withLock { registry[id] }
    }

    let session: URLSession
    private let id = UUID().uuidString
    private let handler: Handler
    private let lock = NSLock()
    private var _requests: [URLRequest] = []

    init(handler: @escaping Handler) {
        self.handler = handler
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FakeNetworkURLProtocol.self]
        config.httpAdditionalHeaders = [Self.idHeader: id]
        config.timeoutIntervalForRequest = 5
        self.session = URLSession(configuration: config)
        Self.registryLock.withLock { Self.registry[id] = self }
    }

    /// 依序收到的請求（已拿掉內部用的識別標頭）。
    var requests: [URLRequest] { lock.withLock { _requests } }

    func invalidate() {
        session.invalidateAndCancel()
        Self.registryLock.withLock { _ = Self.registry.removeValue(forKey: id) }
    }

    fileprivate func respond(to request: URLRequest) -> FakeNetworkReply {
        var clean = request
        clean.setValue(nil, forHTTPHeaderField: Self.idHeader)
        lock.withLock { _requests.append(clean) }
        return handler(clean)
    }
}

final class FakeNetworkURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard
            let id = request.value(forHTTPHeaderField: FakeNetwork.idHeader),
            let network = FakeNetwork.instance(for: id),
            let url = request.url
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }

        switch network.respond(to: request) {
        case let .http(status, headers, body):
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        case let .failure(code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case let .redirect(target, status):
            let response = HTTPURLResponse(
                url: url, statusCode: status, httpVersion: "HTTP/1.1",
                headerFields: ["Location": target.absoluteString]
            )!
            var next = URLRequest(url: target)
            next.allHTTPHeaderFields = request.allHTTPHeaderFields
            client?.urlProtocol(self, wasRedirectedTo: next, redirectResponse: response)
        case let .nonHTTP(mimeType, body):
            let response = URLResponse(url: url, mimeType: mimeType, expectedContentLength: body.count, textEncodingName: nil)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}
