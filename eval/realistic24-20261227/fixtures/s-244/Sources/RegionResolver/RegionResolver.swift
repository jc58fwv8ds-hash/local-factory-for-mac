public struct ServerConfig: Sendable {
    public let name: String
    public let region: String?
    public init(name: String, region: String?) {
        self.name = name
        self.region = region
    }
}

public enum RegionResolver {
    // BUG: force-unwraps region, crashes whenever a config has no region.
    public static func resolve(_ configs: [ServerConfig]) -> [String: String] {
        var result: [String: String] = [:]
        for c in configs {
            result[c.name] = c.region!
        }
        return result
    }
}
