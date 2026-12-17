import Foundation
import HarnessCore

/// Read-only observation tools for analysis work (2026-12-17).
///
/// The harness side of an investigation: it only *looks* — lists, reads, searches, parses
/// plists and crash reports, and runs a fixed allowlist of read-only system commands.
/// It contains no diagnosis logic; what the evidence means is the model's job.
/// Safety boundary: file access is jailed to `root` (symlinks resolved before the check),
/// credential-shaped files are refused, live system commands are off unless explicitly
/// enabled, every command is an allowlisted argv (never a shell string), and every
/// result is byte-capped with truncation stated in the text the model reads.
public struct ObservationRequest: Codable, Equatable, Sendable {
    public var kind: String
    public var path: String?
    public var pattern: String?
    public var startLine: Int?
    public var lineCount: Int?
    public var keyPath: String?
    public var name: String?
    public var minutes: Int?
    public var process: String?

    public init(kind: String, path: String? = nil, pattern: String? = nil, startLine: Int? = nil,
                lineCount: Int? = nil, keyPath: String? = nil, name: String? = nil,
                minutes: Int? = nil, process: String? = nil) {
        self.kind = kind; self.path = path; self.pattern = pattern; self.startLine = startLine
        self.lineCount = lineCount; self.keyPath = keyPath; self.name = name
        self.minutes = minutes; self.process = process
    }
}

public struct ObservationResult: Codable, Equatable, Sendable {
    public let kind: String
    public let ok: Bool
    public let text: String
    public let truncated: Bool
    public var bytes: Int { text.utf8.count }
}

public struct ObservationToolbox: Sendable {
    public let root: URL
    public let allowLiveCommands: Bool
    /// Hard cap on what one observation returns to the model.
    public static let maximumTextCharacters = 12_000
    static let maximumReadLines = 200
    static let maximumSearchMatches = 60
    static let maximumSearchFiles = 500
    static let maximumFileBytes = 2_000_000

    public init(root: URL, allowLiveCommands: Bool = false) {
        self.root = root.standardizedFileURL.resolvingSymlinksInPath()
        self.allowLiveCommands = allowLiveCommands
    }

    public func perform(_ request: ObservationRequest) async -> ObservationResult {
        switch request.kind {
        case "list": return list(request)
        case "read": return read(request)
        case "search": return search(request)
        case "plist": return plist(request)
        case "crash": return crash(request)
        case "metadata": return metadata(request)
        case "command": return await command(request)
        default:
            return failure(request.kind, "unknown observation kind '\(request.kind)'. "
                + "Kinds: list, read, search, plist, crash, metadata, command.")
        }
    }

    // MARK: - Path jail

    enum JailError: Error { case outsideRoot, sensitive, missing }

    /// Resolve `path` (relative to root, or absolute inside root) and refuse escapes,
    /// symlink escapes and credential-shaped files.
    func jailedURL(_ path: String?) throws -> URL {
        let relative = (path ?? ".").trimmingCharacters(in: .whitespaces)
        let candidate = relative.hasPrefix("/")
            ? URL(fileURLWithPath: relative)
            : root.appendingPathComponent(relative)
        let resolved = candidate.standardizedFileURL.resolvingSymlinksInPath()
        guard resolved.path == root.path || resolved.path.hasPrefix(root.path + "/") else {
            throw JailError.outsideRoot
        }
        let name = resolved.lastPathComponent.lowercased()
        let sensitive = name.hasPrefix(".env") || name.hasSuffix(".pem") || name.hasSuffix(".key")
            || name.hasSuffix(".p12") || name.hasPrefix("id_rsa") || name.hasPrefix("id_ed25519")
            || name.contains("credential") || name.contains("keychain-db")
            || name == ".netrc" || name == "authorized_keys"
        if sensitive { throw JailError.sensitive }
        return resolved
    }

    func relativePath(_ url: URL) -> String {
        url.path == root.path ? "." : String(url.path.dropFirst(root.path.count + 1))
    }

    // MARK: - File observations

    func list(_ request: ObservationRequest) -> ObservationResult {
        do {
            let url = try jailedURL(request.path)
            let entries = try FileManager.default.contentsOfDirectory(
                at: url, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey])
            var lines: [String] = []
            for entry in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }).prefix(200) {
                let values = try? entry.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                if values?.isDirectory == true {
                    lines.append(entry.lastPathComponent + "/")
                } else {
                    lines.append("\(entry.lastPathComponent) (\(values?.fileSize ?? 0) bytes)")
                }
            }
            if entries.count > 200 { lines.append("… (\(entries.count - 200) more entries omitted)") }
            return success(request.kind, lines.isEmpty ? "(empty directory)" : lines.joined(separator: "\n"))
        } catch { return failure(request.kind, describe(error)) }
    }

    func read(_ request: ObservationRequest) -> ObservationResult {
        do {
            let url = try jailedURL(request.path)
            let text = try boundedText(url)
            let all = text.components(separatedBy: "\n")
            let start = max(1, request.startLine ?? 1)
            let count = min(Self.maximumReadLines, max(1, request.lineCount ?? Self.maximumReadLines))
            guard start <= all.count else {
                return failure(request.kind, "startLine \(start) is past the end (\(all.count) lines).")
            }
            let slice = all[(start - 1)..<min(all.count, start - 1 + count)]
            var lines = slice.enumerated().map { "\(start + $0.offset): \($0.element)" }
            if start - 1 + count < all.count {
                lines.append("… (\(all.count - (start - 1 + count)) more lines; read again with startLine=\(start + count))")
            }
            return success(request.kind, lines.joined(separator: "\n"))
        } catch { return failure(request.kind, describe(error)) }
    }

    func search(_ request: ObservationRequest) -> ObservationResult {
        guard let pattern = request.pattern, !pattern.isEmpty else {
            return failure(request.kind, "search needs a non-empty literal pattern.")
        }
        do {
            let base = try jailedURL(request.path)
            var files: [URL] = []
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: base.path, isDirectory: &isDirectory), !isDirectory.boolValue {
                files = [base]
            } else if let walker = FileManager.default.enumerator(
                at: base, includingPropertiesForKeys: [.isRegularFileKey]) {
                for case let url as URL in walker {
                    if files.count >= Self.maximumSearchFiles { break }
                    if (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                        files.append(url)
                    }
                }
            }
            var matches: [String] = []
            for file in files.sorted(by: { $0.path < $1.path }) {
                guard matches.count < Self.maximumSearchMatches,
                      let text = try? boundedText(file) else { continue }
                for (index, line) in text.components(separatedBy: "\n").enumerated()
                where line.range(of: pattern, options: .caseInsensitive) != nil {
                    matches.append("\(relativePath(file)):\(index + 1): \(line.trimmingCharacters(in: .whitespaces).prefix(200))")
                    if matches.count >= Self.maximumSearchMatches { break }
                }
            }
            if matches.isEmpty { return success(request.kind, "(no matches for '\(pattern)')") }
            if matches.count >= Self.maximumSearchMatches {
                matches.append("… (stopped at \(Self.maximumSearchMatches) matches; narrow the pattern or path)")
            }
            return success(request.kind, matches.joined(separator: "\n"))
        } catch { return failure(request.kind, describe(error)) }
    }

    func plist(_ request: ObservationRequest) -> ObservationResult {
        do {
            let url = try jailedURL(request.path)
            let data = try boundedData(url)
            let object = try PropertyListSerialization.propertyList(from: data, format: nil)
            var current: Any = object
            if let keyPath = request.keyPath, !keyPath.isEmpty {
                for key in keyPath.split(separator: ".").map(String.init) {
                    if let dict = current as? [String: Any], let next = dict[key] {
                        current = next
                    } else if let array = current as? [Any], let index = Int(key),
                              array.indices.contains(index) {
                        current = array[index]
                    } else {
                        return failure(request.kind, "keyPath '\(keyPath)' not found (stopped at '\(key)').")
                    }
                }
                return success(request.kind, render(current))
            }
            if let dict = object as? [String: Any] {
                let lines = dict.keys.sorted().map { "\($0) = \(render(dict[$0]!).prefix(160))" }
                return success(request.kind, lines.joined(separator: "\n"))
            }
            return success(request.kind, render(object))
        } catch { return failure(request.kind, describe(error)) }
    }

    /// Generic .ips crash-report summary: header facts, exception, termination and the
    /// faulting thread's top frames. Facts only — no interpretation.
    func crash(_ request: ObservationRequest) -> ObservationResult {
        do {
            let url = try jailedURL(request.path)
            let text = try boundedText(url)
            let lines = text.components(separatedBy: "\n")
            guard lines.count >= 2,
                  let header = jsonObject(lines[0]),
                  let body = jsonObject(lines.dropFirst().joined(separator: "\n")) else {
                return success(request.kind,
                    "(not a parseable .ips; first lines)\n" + lines.prefix(40).joined(separator: "\n"))
            }
            var out: [String] = []
            for key in ["app_name", "procName", "bundleID", "app_version", "os_version", "timestamp", "incident_id"] {
                if let value = header[key] ?? body[key] { out.append("\(key): \(value)") }
            }
            if let exception = body["exception"] as? [String: Any] {
                out.append("exception: \(render(exception))")
            }
            if let termination = body["termination"] as? [String: Any] {
                out.append("termination: \(render(termination))")
            }
            if let faulting = body["faultingThread"] as? Int {
                out.append("faultingThread: \(faulting)")
                let threads = body["threads"] as? [[String: Any]] ?? []
                if threads.indices.contains(faulting) {
                    let thread = threads[faulting]
                    if let name = thread["name"] { out.append("faulting thread name: \(name)") }
                    if let queue = thread["queue"] { out.append("faulting thread queue: \(queue)") }
                    let images = body["binaryImages"] as? [[String: Any]] ?? []
                    let frames = thread["frames"] as? [[String: Any]] ?? []
                    out.append("faulting thread frames (top \(min(12, frames.count)) of \(frames.count)):")
                    for (index, frame) in frames.prefix(12).enumerated() {
                        var imageName = "?"
                        if let imageIndex = frame["imageIndex"] as? Int, images.indices.contains(imageIndex) {
                            imageName = (images[imageIndex]["name"] as? String) ?? "?"
                        }
                        let symbol = (frame["symbol"] as? String) ?? "(no symbol)"
                        out.append("  \(index) \(imageName) \(symbol)")
                    }
                }
            }
            if let images = body["binaryImages"] as? [[String: Any]] {
                out.append("binaryImages: \(images.count)")
            }
            return success(request.kind, out.joined(separator: "\n"))
        } catch { return failure(request.kind, describe(error)) }
    }

    func metadata(_ request: ObservationRequest) -> ObservationResult {
        do {
            let url = try jailedURL(request.path)
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            let formatter = ISO8601DateFormatter()
            var lines = [
                "path: \(relativePath(url))",
                "size: \(attributes[.size] as? Int ?? 0) bytes",
                "modified: \((attributes[.modificationDate] as? Date).map(formatter.string) ?? "?")",
                "type: \(attributes[.type] as? String ?? "?")",
            ]
            if let permissions = attributes[.posixPermissions] as? Int {
                lines.append("permissions: \(String(permissions, radix: 8))")
            }
            return success(request.kind, lines.joined(separator: "\n"))
        } catch { return failure(request.kind, describe(error)) }
    }

    // MARK: - Live system commands (allowlist only)

    /// The complete allowlist. Each entry is a fixed argv; the only model-supplied
    /// values are a validated process name, a bounded minute count and a jailed path.
    func command(_ request: ObservationRequest) async -> ObservationResult {
        guard allowLiveCommands else {
            return failure(request.kind, "live system commands are disabled for this run; "
                + "work from the evidence files.")
        }
        let argv: (String, [String])?
        switch request.name {
        case "power": argv = ("/usr/bin/pmset", ["-g", "batt"])
        case "powerAssertions": argv = ("/usr/bin/pmset", ["-g", "assertions"])
        case "processes": argv = ("/bin/ps", ["-Ao", "pid,%cpu,rss,comm", "-r"])
        case "memory": argv = ("/usr/bin/vm_stat", [])
        case "disk": argv = ("/bin/df", ["-h", "/"])
        case "bootTime": argv = ("/usr/sbin/sysctl", ["-n", "kern.boottime"])
        case "swap": argv = ("/usr/sbin/sysctl", ["-n", "vm.swapusage"])
        case "keychains": argv = ("/usr/bin/security", ["list-keychains"])
        case "logShow":
            guard let process = request.process,
                  process.range(of: #"^[A-Za-z0-9_.\-]{1,64}$"#, options: .regularExpression) != nil else {
                return failure(request.kind, "logShow needs a plain process name.")
            }
            let minutes = min(120, max(1, request.minutes ?? 10))
            argv = ("/usr/bin/log", ["show", "--last", "\(minutes)m", "--style", "compact",
                                     "--predicate", "process == \"\(process)\""])
        case "codesign", "xattr":
            do {
                let url = try jailedURL(request.path)
                argv = request.name == "codesign"
                    ? ("/usr/bin/codesign", ["-dv", "--verbose=2", url.path])
                    : ("/usr/bin/xattr", ["-l", url.path])
            } catch { return failure(request.kind, describe(error)) }
        default: argv = nil
        }
        guard let (executable, arguments) = argv else {
            return failure(request.kind, "command '\(request.name ?? "")' is not on the read-only allowlist. "
                + "Allowed: power, powerAssertions, processes, memory, disk, bootTime, swap, keychains, "
                + "logShow (process, minutes), codesign (path), xattr (path).")
        }
        do {
            let result = try await BoundedCommandRunner(timeout: .seconds(15), maximumOutputBytes: 60_000)
                .run(executableURL: URL(fileURLWithPath: executable), arguments: arguments,
                     environment: ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"], inheritEnvironment: false)
            return success(request.kind,
                "$ \(executable) \(arguments.joined(separator: " "))\n(exit \(result.exitCode))\n\(result.output)")
        } catch {
            return failure(request.kind, "command failed: \(error)")
        }
    }

    // MARK: - Helpers

    func boundedData(_ url: URL) throws -> Data {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        if let size = attributes[.size] as? Int, size > Self.maximumFileBytes {
            throw JailError.missing
        }
        return try Data(contentsOf: url)
    }

    func boundedText(_ url: URL) throws -> String {
        let data = try boundedData(url)
        guard !data.prefix(4_096).contains(0) else { throw JailError.missing }
        return String(decoding: data, as: UTF8.self)
    }

    func jsonObject(_ text: String) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
    }

    func render(_ value: Any) -> String {
        if let string = value as? String { return string }
        if JSONSerialization.isValidJSONObject(value),
           let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]) {
            return String(decoding: data, as: UTF8.self)
        }
        return String(describing: value)
    }

    func success(_ kind: String, _ text: String) -> ObservationResult {
        if text.count > Self.maximumTextCharacters {
            return ObservationResult(kind: kind, ok: true,
                text: String(text.prefix(Self.maximumTextCharacters))
                    + "\n… (observation truncated at \(Self.maximumTextCharacters) characters; narrow the request)",
                truncated: true)
        }
        return ObservationResult(kind: kind, ok: true, text: text, truncated: false)
    }

    func failure(_ kind: String, _ message: String) -> ObservationResult {
        ObservationResult(kind: kind, ok: false, text: "observation failed: \(message)", truncated: false)
    }

    func describe(_ error: Error) -> String {
        switch error {
        case JailError.outsideRoot: return "path is outside the evidence root; refused."
        case JailError.sensitive: return "credential-shaped file; refused."
        case JailError.missing: return "file is missing, binary, or over the size cap."
        default: return String(describing: error)
        }
    }
}
