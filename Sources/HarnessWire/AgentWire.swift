import CryptoKit
import Foundation
import Network

/// Pairing a device with the agent (2026-11-02), after Casement (casement.win/security, 2026-10-17): no relay and no
/// account; the first connection shows the same 6 digits on the Mac and on the device, and only a device the user allows
/// on the Mac is kept. From then on each device has its own key and every connection proves it (TLS with that key).
///
/// The digits come from an X25519 exchange: both sides hash the shared secret with both public keys. Someone between them
/// would hold two different secrets, so the two screens would show different digits (numeric comparison, as in
/// Bluetooth pairing). The device key is derived from the same secret and never travels over the network.
public struct AgentPairing: Sendable {
    public let privateKey: Curve25519.KeyAgreement.PrivateKey

    public init(privateKey: Curve25519.KeyAgreement.PrivateKey = .init()) { self.privateKey = privateKey }

    public var publicKey: Data { privateKey.publicKey.rawRepresentation }

    public struct Result: Equatable, Sendable {
        /// The 6 digits both screens show.
        public let code: String
        /// The device's key for later connections (32 bytes).
        public let deviceKey: Data
    }

    /// `macKey` and `deviceKey` are the two public keys in a fixed order, so both sides hash the same bytes.
    public func complete(peerPublicKey: Data, macKey: Data, deviceKey: Data) throws -> Result {
        let peer = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: peerPublicKey)
        let secret = try privateKey.sharedSecretFromKeyAgreement(with: peer)
        let transcript = Data("local-factory-agent-pairing-v1".utf8) + macKey + deviceKey
        let check = secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: transcript, sharedInfo: Data("code".utf8), outputByteCount: 8)
        let number = check.withUnsafeBytes { bytes in bytes.reduce(UInt64(0)) { $0 << 8 | UInt64($1) } }
        let key = secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: transcript, sharedInfo: Data("device-key".utf8), outputByteCount: 32)
        return Result(code: String(format: "%06llu", number % 1_000_000), deviceKey: key.withUnsafeBytes { Data($0) })
    }
}

/// The messages between the Mac and a paired device, one JSON object per line (2026-12-08: generalized from
/// Computer-Use-only so the same link also carries the selected project's conversation; see `Target`). Shared between
/// the Mac app (HarnessCore re-exports this module) and HarnessRemote (iOS) so both sides decode exactly the same
/// fields from one source instead of two hand-kept copies.
public enum AgentWire {
    public static let port: UInt16 = 47_820
    public static let bonjourType = "_lfagent._tcp"
    /// The pairing port (port + 1) while it is open.
    public static let pairingBonjourType = "_lfagent-pair._tcp"
    public static let maximumLine = 64 * 1024

    /// What a command or event is about: the Computer-Use agent (the original, single global conversation) or the
    /// project currently selected on the Mac (`WorkspaceStore.library.selectedRecord`). Absent on the wire means
    /// `.agent`, so the original Computer-Use messages need no change.
    public enum Target: String, Codable, Sendable {
        case agent
        case project
    }

    /// Device → Mac.
    public struct Command: Codable, Equatable, Sendable {
        public enum Kind: String, Codable, Sendable { case pair, request, approve, interrupt, history }
        public var kind: Kind
        /// Which conversation this is about; `nil` means `.agent`.
        public var target: Target?
        public var text: String?
        public var id: UUID?
        public var allowed: Bool?
        /// pair: the device's name and public key.
        public var deviceName: String?
        public var publicKey: Data?

        public init(
            kind: Kind, target: Target? = nil, text: String? = nil, id: UUID? = nil, allowed: Bool? = nil,
            deviceName: String? = nil, publicKey: Data? = nil
        ) {
            self.kind = kind; self.target = target; self.text = text; self.id = id
            self.allowed = allowed; self.deviceName = deviceName; self.publicKey = publicKey
        }

        /// The op for the agent core, or nil for the link's own commands (pair, history) or for a project-target command.
        public var op: AgentOp? {
            guard target == nil || target == .agent else { return nil }
            switch kind {
            case .request: return text.map { .request($0, .remote) }
            case .approve: return id.map { .approve($0, allowed ?? false) }
            case .interrupt: return .interrupt
            case .pair, .history: return nil
            }
        }
    }

    /// Mac → device.
    public struct Event: Codable, Equatable, Sendable {
        public enum Kind: String, Codable, Sendable { case paired, receipt, entry, history, state }
        public var kind: Kind
        /// Which conversation this is about; `nil` means `.agent`.
        public var target: Target?
        public var text: String?
        public var entries: [AgentEntry]?
        /// history (project target): the selected project's whole conversation, sent again on every change (no diffing).
        public var messages: [ConversationMessage]?
        /// project target: which project `messages`/state is about, so the screen can show its name.
        public var projectID: UUID?
        public var projectName: String?
        /// pair: the Mac's public key and the device's id for later connections.
        public var publicKey: Data?
        public var deviceID: UUID?
        /// state: agent target is whether a request is running; project target is whether the selected project is generating.
        public var running: Bool?
        public var approvalID: UUID?
        /// state: when the running request should be done, going by earlier ones (the iPhone shows the time left).
        public var expectedEnd: Date?

        public init(
            kind: Kind, target: Target? = nil, text: String? = nil, entries: [AgentEntry]? = nil,
            messages: [ConversationMessage]? = nil, projectID: UUID? = nil, projectName: String? = nil,
            publicKey: Data? = nil, deviceID: UUID? = nil, running: Bool? = nil, approvalID: UUID? = nil,
            expectedEnd: Date? = nil
        ) {
            self.kind = kind; self.target = target; self.text = text; self.entries = entries
            self.messages = messages; self.projectID = projectID; self.projectName = projectName
            self.publicKey = publicKey; self.deviceID = deviceID
            self.running = running; self.approvalID = approvalID; self.expectedEnd = expectedEnd
        }
    }

    public static func line<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(value) + Data([0x0A])
    }

    public static func decode<T: Decodable>(_ type: T.Type, from line: Data) throws -> T {
        guard line.count <= maximumLine else { throw CocoaError(.coderValueNotFound) }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: line)
    }

    /// The device side of pairing: X25519, then 6 digits and the device key from the shared secret and both public
    /// keys (Mac's first). Mirrors `AgentPairing.complete` from the Mac's own private key.
    public static func pairingResult(privateKey: Curve25519.KeyAgreement.PrivateKey, macKey: Data) throws -> (code: String, deviceKey: Data) {
        let deviceKey = privateKey.publicKey.rawRepresentation
        let secret = try privateKey.sharedSecretFromKeyAgreement(with: .init(rawRepresentation: macKey))
        let transcript = Data("local-factory-agent-pairing-v1".utf8) + macKey + deviceKey
        let check = secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: transcript, sharedInfo: Data("code".utf8), outputByteCount: 8)
        let number = check.withUnsafeBytes { bytes in bytes.reduce(UInt64(0)) { $0 << 8 | UInt64($1) } }
        let key = secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: transcript, sharedInfo: Data("device-key".utf8), outputByteCount: 32)
        return (String(format: "%06llu", number % 1_000_000), key.withUnsafeBytes { Data($0) })
    }

    /// The device side's TLS: 1.2 with its own key, as the Mac's listener expects.
    public static func tlsParameters(id: UUID, key: Data) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let keyData = key.withUnsafeBytes { DispatchData(bytes: $0) }
        let identity = Data(id.uuidString.utf8).withUnsafeBytes { DispatchData(bytes: $0) }
        sec_protocol_options_add_pre_shared_key(tls.securityProtocolOptions, keyData as __DispatchData, identity as __DispatchData)
        sec_protocol_options_append_tls_ciphersuite(tls.securityProtocolOptions,
                                                    tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!)
        sec_protocol_options_set_max_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        // Keepalive (2026-11-04): a Wi-Fi link that went quiet while the agent worked is noticed and opened again.
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true; tcp.keepaliveIdle = 10; tcp.keepaliveInterval = 5; tcp.keepaliveCount = 3
        return NWParameters(tls: tls, tcp: tcp)
    }
}
