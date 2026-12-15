import Foundation

/// Safety boundary (OpenSky, 2026-12-15): a model endpoint is loopback only, so a prompt can never leave this Mac
/// through configuration. Every inference URL — hardcoded, or the HARNESS_OPENAI_COMPATIBLE_URL environment
/// override — passes `validated(_:)` before a request is built, and the inference session refuses redirects to
/// anywhere else (`LocalInferenceSessionPolicy`). A cloud endpoint is not a setting this app has.
public enum LocalModelEndpoint {
    /// True only for http(s) URLs whose host is this machine: `localhost` (or a `.localhost` name), `::1`, or a
    /// canonical dotted quad in 127.0.0.0/8. Lookalikes are refused: userinfo (`http://127.0.0.1@evil.example`),
    /// integer/octal/hex address forms (`2130706433`, `0177.0.0.1`), `0.0.0.0`, and LAN addresses.
    public static func isLoopback(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              url.user == nil, url.password == nil,
              var host = url.host?.lowercased(), !host.isEmpty else { return false }
        if host.hasSuffix(".") { host.removeLast() }
        if host == "localhost" || host.hasSuffix(".localhost") { return true }
        if host == "::1" { return true }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        var octets: [Int] = []
        for part in parts {
            // Canonical decimal only: no empty part, no sign, no leading zero (the octal reading of 0177 is 127).
            guard !part.isEmpty, part.allSatisfy(\.isNumber),
                  !(part.count > 1 && part.hasPrefix("0")),
                  let octet = Int(part), (0...255).contains(octet) else { return false }
            octets.append(octet)
        }
        return octets[0] == 127
    }

    /// The URL unchanged when it stays on this Mac; otherwise the request is never built.
    public static func validated(_ url: URL) throws -> URL {
        guard isLoopback(url) else { throw InferenceError.nonLocalEndpoint(url.absoluteString) }
        return url
    }
}
