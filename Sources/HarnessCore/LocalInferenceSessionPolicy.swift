import Foundation

public enum LocalInferenceSessionPolicy {
    public static func configuration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpMaximumConnectionsPerHost = 1
        return configuration
    }

    public static func session() -> URLSession {
        URLSession(configuration: configuration(), delegate: LocalOnlyRedirectDelegate.shared, delegateQueue: nil)
    }
}

/// A local server must not bounce an inference request — prompt included — to the cloud (OpenSky boundary,
/// 2026-12-15): redirects are followed only while they stay on this Mac.
final class LocalOnlyRedirectDelegate: NSObject, URLSessionTaskDelegate {
    static let shared = LocalOnlyRedirectDelegate()

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(request.url.map(LocalModelEndpoint.isLoopback) == true ? request : nil)
    }
}
