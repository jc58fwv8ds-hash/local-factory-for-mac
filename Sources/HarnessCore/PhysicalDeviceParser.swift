import Foundation

public enum PhysicalDeviceParser {
    public static func devices(from data: Data) -> [PhysicalAppleDevice] {
        guard data.count <= 2_000_000,
              let response = try? JSONDecoder().decode(DeviceResponse.self, from: data) else {
            return []
        }

        return (response.result?.devices ?? []).compactMap(makeDevice).sorted {
            if $0.connection != $1.connection { return $0.connection == .wired }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private static func makeDevice(_ value: DeviceValue) -> PhysicalAppleDevice? {
        let hardware = value.hardwareProperties
        let properties = value.deviceProperties
        // A real device whose connection tunnel is not up yet reports no `reality` and no model name (2026-10-18,
        // iOS 27.0.1); simulators always say "simulated".
        guard (hardware?.reality?.lowercased() ?? "physical") == "physical",
              let platform = platform(from: hardware),
              let identifier = validatedIdentifier(value.identifier),
              let destinationIdentifier = validatedIdentifier(hardware?.udid),
              let name = bounded(properties?.name, fallback: platform.displayName),
              let modelName = bounded(hardware?.marketingName, fallback: platform.displayName),
              let osVersion = bounded(properties?.osVersionNumber, fallback: platformOSName(platform)) else {
            return nil
        }

        return PhysicalAppleDevice(
            id: UUID().uuidString,
            platform: platform,
            deviceIdentifier: identifier,
            destinationIdentifier: destinationIdentifier,
            name: name,
            modelName: modelName,
            osVersion: osVersion,
            connection: connection(from: value.connectionProperties?.transportType),
            isPaired: value.connectionProperties?.pairingState?.lowercased() == "paired",
            isDeveloperModeEnabled: properties?.developerModeStatus?.lowercased() == "enabled",
            isBooted: properties?.bootState?.lowercased() == "booted",
            reachability: reachability(of: value).state,
            reachabilityDetail: reachability(of: value).detail
        )
    }

    private static func platform(from hardware: DeviceHardwareProperties?) -> AppleAppPlatform? {
        let platform = hardware?.platform?.lowercased() ?? ""
        let deviceType = hardware?.deviceType?.lowercased() ?? ""
        if platform == "ios" && deviceType == "iphone" {
            return .iPhone
        }
        if platform == "watchos" || deviceType.contains("watch") {
            return .appleWatch
        }
        return nil
    }

    private static func platformOSName(_ platform: AppleAppPlatform) -> String {
        platform == .iPhone ? "iOS" : "watchOS"
    }

    private static func validatedIdentifier(_ value: String?) -> String? {
        guard let value,
              (8...80).contains(value.count),
              value.unicodeScalars.allSatisfy({
                  CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-")).contains($0)
              }) else { return nil }
        return value
    }

    private static func bounded(_ value: String?, fallback: String) -> String? {
        let cleaned = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? fallback
        guard !cleaned.isEmpty, cleaned.count <= 100 else { return nil }
        return cleaned
    }

    /// devicectl reachability (2026-12-16): a device can stay listed while `unavailable` (tunnel disconnected,
    /// no transport, last connected weeks ago). That state must reach the install report, not be read as ready.
    private static func reachability(of value: DeviceValue) -> (state: PhysicalDeviceReachability, detail: String?) {
        let connection = value.connectionProperties
        let tunnel = connection?.tunnelState?.lowercased()
        let transport = connection?.transportType?.lowercased()
        let last = boundedDate(connection?.lastConnectionDate ?? value.deviceProperties?.lastConnectionDate)
        // tunnelState "disconnected" is the normal idle state: devicectl lists such a device as
        // "available (paired)" and connects the tunnel on demand (measured 2026-12-17, iPhone and
        // Watch both localNetwork + disconnected + visibility default, installable). Only an
        // explicit unavailable marker or a missing transport means unreachable.
        let unavailable = tunnel == "unavailable"
            || value.visibilityClass?.lowercased() == "unavailable"
            || transport == nil
        if unavailable {
            let detail = ["unavailable", last.map { "最終接続 \($0)" }].compactMap { $0 }.joined(separator: "、")
            return (.unavailable, detail)
        }
        if tunnel == "connected" || ["wired", "wireless", "wifi", "localnetwork"].contains(transport ?? "") {
            return (.available, nil)
        }
        return (.unknown, last.map { "最終接続 \($0)" })
    }

    /// Only the date part of an ISO timestamp, bounded and character-checked.
    private static func boundedDate(_ value: String?) -> String? {
        guard let value else { return nil }
        let date = String(value.prefix(10))
        guard date.count == 10,
              date.allSatisfy({ $0.isNumber || $0 == "-" }) else { return nil }
        return date
    }

    private static func connection(from value: String?) -> PhysicalDeviceConnection {
        switch value?.lowercased() {
        case "wired": .wired
        case "wireless", "wifi", "localnetwork": .wireless
        default: .unknown
        }
    }
}

private struct DeviceResponse: Decodable {
    let result: DeviceResult?
}

private struct DeviceResult: Decodable {
    let devices: [DeviceValue]?
}

private struct DeviceValue: Decodable {
    let identifier: String?
    let visibilityClass: String?
    let connectionProperties: DeviceConnectionProperties?
    let deviceProperties: DeviceProperties?
    let hardwareProperties: DeviceHardwareProperties?
}

private struct DeviceConnectionProperties: Decodable {
    let pairingState: String?
    let transportType: String?
    let tunnelState: String?
    let lastConnectionDate: String?
}

private struct DeviceProperties: Decodable {
    let bootState: String?
    let developerModeStatus: String?
    let name: String?
    let osVersionNumber: String?
    let lastConnectionDate: String?
}

private struct DeviceHardwareProperties: Decodable {
    let deviceType: String?
    let marketingName: String?
    let platform: String?
    let reality: String?
    let udid: String?
}
